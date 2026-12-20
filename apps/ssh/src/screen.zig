//! SSH: the saved connections, pinned ones first, then the rest in alphabetical order. Enter
//! opens the selected one with ssh in Terminal.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const config = @import("config.zig");
const pins = @import("pins.zig");
const shell = @import("shell.zig");

const visible_rows = 6;
const row_pitch = 22;
const row_height = 19;
const list_top = 22;
const list_left = 5;
const list_width = 306;
const scrollbar_x = 314;
const marker_x = 7;
const name_x = 23;
const right_padding = 10;
const title_bar_height = 18;
const max_path = 1024;
const max_config_size = 64 * 1024;
const terminal_name = "qubix-terminal" ++ (if (builtin.os.tag == .windows) ".exe" else "");
const hint_text_top = kit.widgets.content.y + kit.widgets.content.h + 4;

/// Screens for the documentation, with sample connections.
pub const Example = enum { saved, empty };

/// The connections of the sketch, as in sample/.ssh/config.
const example_config =
    \\Host Workshop
    \\    HostName 192.0.2.10
    \\    User pi
    \\
    \\Host Media
    \\    HostName media.example.org
    \\    User demo
    \\    Port 2222
    \\
    \\Host Archive
    \\    HostName 192.0.2.20
    \\    User pi
    \\
    \\Host Build
    \\    HostName build.example.org
    \\    User demo
    \\
    \\Host Notes
    \\    HostName 192.0.2.31
    \\    User pi
    \\
    \\Host Studio
    \\    HostName studio.example.org
    \\    User demo
    \\
    \\Host Tunnel
    \\    HostName 198.51.100.7
    \\    User demo
    \\    Port 2200
    \\
    \\Host Weather
    \\    HostName 203.0.113.12
    \\    User pi
    \\
    \\# A pattern gives defaults; it is not a connection of its own.
    \\Host *.example.org
    \\    ServerAliveInterval 30
;

/// Where the app finds what it needs. main() works these out from the environment.
pub const Places = struct {
    /// The home folder: QUBIX_HOME, or else HOME.
    home: []const u8,
    /// QUBIX_SSH_PINS, if set.
    pins: ?[]const u8 = null,
    /// The folder of this program, where Terminal lies beside it.
    programs: ?[]const u8 = null,
    /// Whether ssh reads the same configuration by itself. If not, it is named with -F.
    config_is_default: bool = true,
    /// Shown in the title, as "user@device:~/ssh".
    user: ?[]const u8 = null,
    device: ?[]const u8 = null,
};

/// A name in `room` characters; a longer one is cut and ends in ~.
fn fitted(name: []const u8, room: usize, buffer: []u8) []const u8 {
    if (name.len <= room) return name;
    const kept = @min(room -| 1, buffer.len - 1);
    @memcpy(buffer[0..kept], name[0..kept]);
    buffer[kept] = '~';
    return buffer[0 .. kept + 1];
}

/// Whether host `a` comes before `b` among the hosts that aren't pinned: alphabetical
/// without regard to case, then by bytes, so that the order is always the same.
fn alphabetical(hosts: *const config.Hosts, a: u8, b: u8) bool {
    const a_name = hosts.hosts[a].name.slice();
    const b_name = hosts.hosts[b].name.slice();
    return switch (std.ascii.orderIgnoreCase(a_name, b_name)) {
        .lt => true,
        .gt => false,
        .eq => std.mem.lessThan(u8, a_name, b_name),
    };
}

/// The order of the list: pinned hosts in the order they were pinned, then the others in
/// alphabetical order. Returns how many are pinned.
pub fn arrange(hosts: *const config.Hosts, pinned: *const pins.Pins, order: *[config.max_hosts]u8) usize {
    var length: usize = 0;
    for (pinned.names[0..pinned.count]) |*pin| {
        const index = hosts.find(pin.slice()) orelse continue;
        order[length] = @intCast(index);
        length += 1;
    }
    const pinned_count = length;
    for (0..hosts.count) |index| {
        if (pinned.position(hosts.hosts[index].name.slice()) != null) continue;
        order[length] = @intCast(index);
        length += 1;
    }
    std.mem.sort(u8, order[pinned_count..length], hosts, alphabetical);
    return pinned_count;
}

/// The title, "user@device:~/ssh", or "ssh" when either is unknown or too long.
fn writeTitle(places: Places, buffer: *[64]u8) usize {
    const user = places.user orelse "";
    const device = places.device orelse "";
    if (user.len > 0 and device.len > 0) if (std.fmt.bufPrint(buffer, "{s}@{s}:~/ssh", .{ user, device })) |title| return title.len else |_| {};
    @memcpy(buffer[0..3], "ssh");
    return 3;
}

pub const Ssh = struct {
    io: std.Io,
    hosts: config.Hosts = .{},
    pinned: pins.Pins = .{},
    order: [config.max_hosts]u8 = undefined,
    pinned_count: usize = 0,
    /// The selected row of the list.
    selected: usize = 0,
    /// The first visible row.
    top: usize = 0,
    config_path: [max_path]u8 = undefined,
    config_path_len: usize = 0,
    config_is_default: bool = true,
    /// False when there is no configuration file, or it can't be read.
    config_read: bool = false,
    pins_path: [max_path]u8 = undefined,
    pins_path_len: usize = 0,
    /// Terminal's program, or "" when there is no folder to look in.
    terminal: [max_path]u8 = undefined,
    terminal_len: usize = 0,
    title: [64]u8 = undefined,
    title_len: usize = 0,
    /// Shown in place of the key hints until the next key.
    message: ?[]const u8 = null,
    /// The command line for Terminal. The runtime uses it after handleKey returns.
    command: shell.Line = .{},

    pub fn count(self: *const Ssh) usize {
        return self.hosts.count;
    }

    /// The host on a row of the list.
    pub fn hostAt(self: *const Ssh, row: usize) *const config.Host {
        return &self.hosts.hosts[self.order[row]];
    }

    pub fn isPinned(self: *const Ssh, row: usize) bool {
        return row < self.pinned_count;
    }

    fn showSelected(self: *Ssh) void {
        if (self.selected < self.top) self.top = self.selected;
        if (self.selected >= self.top + visible_rows) self.top = self.selected + 1 - visible_rows;
        self.top = @min(self.top, self.count() -| visible_rows);
    }

    /// Orders the list again, keeping the same host selected, or the same row if it is gone.
    fn rearrange(self: *Ssh, wanted: ?[]const u8) void {
        self.pinned_count = arrange(&self.hosts, &self.pinned, &self.order);
        if (wanted) |name| if (self.hosts.find(name)) |index| {
            self.selected = std.mem.indexOfScalar(u8, self.order[0..self.count()], @intCast(index)).?;
        };
        self.selected = @min(self.selected, self.count() -| 1);
        self.showSelected();
    }

    /// Reads the configuration and the pins again.
    fn read(self: *Ssh) void {
        var kept: config.Name = .{};
        const wanted = if (self.count() > 0 and kept.set(self.hostAt(self.selected).name.slice())) kept.slice() else null;
        const buffer = struct {
            var text: [max_config_size]u8 = undefined;
        };
        if (std.Io.Dir.cwd().readFile(self.io, self.config_path[0..self.config_path_len], &buffer.text)) |text| {
            config.parse(text, &self.hosts);
            self.config_read = true;
        } else |_| {
            self.hosts = .{};
            self.config_read = false;
        }
        self.pinned = if (self.pins_path_len > 0) pins.load(self.io, self.pins_path[0..self.pins_path_len]) else .{};
        self.rearrange(wanted);
    }

    pub fn init(self: *Ssh, io: std.Io, places: Places) void {
        self.* = .{ .io = io, .config_is_default = places.config_is_default };
        const config_path = std.fmt.bufPrint(&self.config_path, "{s}/.ssh/config", .{places.home}) catch "";
        // Terminal starts the command in the home folder, so ssh needs the full path.
        self.config_path_len = std.Io.Dir.cwd().realPathFile(io, config_path, &self.config_path) catch config_path.len;
        var pins_buffer: [max_path]u8 = undefined;
        if (pins.path(places.pins, places.home, &pins_buffer)) |file| if (file.len <= self.pins_path.len) {
            @memcpy(self.pins_path[0..file.len], file);
            self.pins_path_len = file.len;
        };
        if (places.programs) |folder| {
            const terminal = std.fmt.bufPrint(&self.terminal, "{s}/{s}", .{ folder, terminal_name }) catch "";
            self.terminal_len = terminal.len;
        }
        self.title_len = writeTitle(places, &self.title);
        self.read();
    }

    /// Terminal has quit: the configuration may have changed meanwhile.
    pub fn resumed(self: *Ssh, _: *kit.Environment) void {
        self.read();
    }

    fn terminalIsInstalled(self: *const Ssh) bool {
        if (self.terminal_len == 0) return false;
        std.Io.Dir.cwd().access(self.io, self.terminal[0..self.terminal_len], .{}) catch return false;
        return true;
    }

    /// The command line for the selected host: ssh and its name, which ssh looks up in the
    /// configuration, so that keys, jumps and other options apply too.
    pub fn commandFor(self: *Ssh, row: usize) ?[]const u8 {
        self.command = .{};
        self.command.word("ssh");
        if (!self.config_is_default) {
            self.command.word("-F");
            self.command.word(self.config_path[0..self.config_path_len]);
        }
        self.command.word(self.hostAt(row).name.slice());
        return self.command.text();
    }

    fn connect(self: *Ssh) kit.Action {
        if (self.count() == 0) return .none;
        if (!self.terminalIsInstalled()) {
            self.message = "Terminal isn't installed";
            return .none;
        }
        const line = self.commandFor(self.selected) orelse {
            self.message = "The command is too long";
            return .none;
        };
        return .{ .open = .{ .path = self.terminal[0..self.terminal_len], .argument = line } };
    }

    fn togglePin(self: *Ssh) void {
        if (self.count() == 0) return;
        var kept: config.Name = .{};
        _ = kept.set(self.hostAt(self.selected).name.slice());
        self.pinned.toggle(kept.slice());
        self.rearrange(kept.slice());
        if (self.pins_path_len == 0) return;
        pins.save(self.io, self.pins_path[0..self.pins_path_len], &self.pinned) catch {
            self.message = "The pins couldn't be saved";
        };
    }

    fn move(self: *Ssh, down: bool) void {
        if (down) {
            if (self.selected + 1 < self.count()) self.selected += 1;
        } else self.selected -|= 1;
        self.showSelected();
    }

    pub fn handleKey(self: *Ssh, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        self.message = null;
        if (event.ctrl or event.alt) return .none;
        switch (event.key) {
            .character => |character| switch (character) {
                'f' => self.move(false),
                'x' => self.move(true),
                'p', 'P' => self.togglePin(),
                else => {},
            },
            .named => |named| switch (named) {
                .up => self.move(false),
                .down => self.move(true),
                .enter => return self.connect(),
                .esc => return .quit,
                else => {},
            },
        }
        return .none;
    }

    /// Puts the app in a state for a documentation snapshot, with sample connections and
    /// without files.
    pub fn showExample(self: *Ssh, example: Example) void {
        self.* = .{ .io = self.io };
        @memcpy(self.title[0..15], "qubix@cp0:~/ssh");
        self.title_len = 15;
        self.config_read = example == .saved;
        if (example == .empty) return self.rearrange(null);
        config.parse(example_config, &self.hosts);
        self.pinned = .parse("Workshop\nMedia\n");
        self.rearrange("Media");
    }

    fn renderRow(self: *const Ssh, canvas: *kit.Canvas, theme: *const kit.Theme, row: usize, place: usize) void {
        const rect: kit.Rect = .{ .x = list_left, .y = list_top + @as(i32, @intCast(place)) * row_pitch, .w = list_width, .h = row_height };
        const is_selected = row == self.selected;
        const is_filled = is_selected and theme.selected == .fill;
        if (!is_selected) {
            canvas.fill(rect, theme.tile);
            canvas.strokeCorners(rect, 4, theme.main);
        } else {
            canvas.fill(rect, theme.selected_tile);
            if (is_filled) canvas.strokeCorners(rect, 4, theme.highlight) else canvas.stroke(rect, 2, theme.main);
        }
        const text_y = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
        const name_color = if (is_filled) theme.text_on_main else theme.name;
        const detail_color = if (is_filled) theme.text_on_main else theme.text;
        if (self.isPinned(row)) kit.mono.draw(canvas, rect.x + marker_x, text_y, "*", name_color);

        const host = self.hostAt(row);
        const room: usize = @intCast(@divTrunc(rect.w - name_x - right_padding, kit.mono.advance));
        var destination_buffer: [256]u8 = undefined;
        var detail_buffer: [40]u8 = undefined;
        // The name keeps up to half the room, and the destination gets the rest.
        const name_room = @min(host.name.len, room / 2);
        const detail = fitted(config.destination(host, &destination_buffer), room - name_room - 1, &detail_buffer);
        kit.mono.drawRightAligned(canvas, rect.x + rect.w - right_padding, text_y, detail, detail_color);
        var name_buffer: [64]u8 = undefined;
        const name = fitted(host.name.slice(), room - detail.len - 1, &name_buffer);
        kit.mono.draw(canvas, rect.x + name_x, text_y, name, name_color);
    }

    fn renderScrollbar(self: *const Ssh, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        if (self.count() <= visible_rows) return;
        const track: kit.Rect = .{ .x = scrollbar_x, .y = list_top, .w = 3, .h = visible_rows * row_pitch - (row_pitch - row_height) };
        canvas.fill(track, theme.tile);
        const length: i32 = @max(6, @divTrunc(track.h * visible_rows, @as(i32, @intCast(self.count()))));
        const last_top: i32 = @intCast(self.count() - visible_rows);
        const offset = @divTrunc((track.h - length) * @as(i32, @intCast(self.top)), last_top);
        canvas.fill(.{ .x = track.x, .y = track.y + offset, .w = track.w, .h = length }, theme.highlight);
    }

    /// The title on the left and the place in the list on the right, such as "2 / 8".
    fn renderTitleBar(self: *const Ssh, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        canvas.fill(.{ .x = 0, .y = 0, .w = kit.width, .h = title_bar_height }, theme.background);
        canvas.fill(.{ .x = 0, .y = title_bar_height, .w = kit.width, .h = 1 }, theme.main);
        const top = @divTrunc(title_bar_height - kit.mono.cap_height, 2);
        kit.mono.draw(canvas, 5, top, self.title[0..self.title_len], theme.highlight);
        if (self.count() == 0) return;
        var buffer: [16]u8 = undefined;
        const place = std.fmt.bufPrint(&buffer, "{d} / {d}", .{ self.selected + 1, self.count() }) catch unreachable;
        kit.mono.drawRightAligned(canvas, kit.width - 6, top, place, theme.text);
    }

    pub fn render(self: *const Ssh, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        if (self.count() == 0) {
            const first = if (self.config_read) "No saved connections." else "No ~/.ssh/config yet.";
            kit.mono.draw(canvas, 8, 40, first, theme.name);
            kit.mono.draw(canvas, 8, 60, "Add Host entries to", theme.text);
            kit.mono.draw(canvas, 8, 76, "~/.ssh/config to list them.", theme.text);
        } else {
            const last = @min(self.top + visible_rows, self.count());
            for (self.top..last, 0..) |row, place| self.renderRow(canvas, theme, row, place);
            self.renderScrollbar(canvas, theme);
        }
        self.renderTitleBar(canvas, theme);
        if (self.message) |message| {
            kit.widgets.drawHintBar(canvas, theme, &.{}, null);
            kit.mono.draw(canvas, 8, hint_text_top, message, theme.highlight);
            return;
        }
        if (self.count() == 0) return kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "quit" }}, null);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "ent", .action = "open" },
            .{ .key = "p", .action = if (self.isPinned(self.selected)) "unpin" else "pin" },
        }, null);
    }
};

// Too large for the stack.
var test_ssh: Ssh = undefined;
var escape_ssh: Ssh = undefined;
var test_canvas: kit.Canvas = .{};
var sample_path: [max_path]u8 = undefined;

fn letterKey(letter: u8) kit.KeyEvent {
    return .{ .key = .{ .character = letter }, .down = true };
}

fn namedKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

/// The sample folder, from the app's folder or from the repository's, where the tests can run.
fn samplePath() []const u8 {
    for ([_][]const u8{ "sample", "apps/ssh/sample" }) |relative| {
        const length = std.Io.Dir.cwd().realPathFile(std.testing.io, relative, &sample_path) catch continue;
        return sample_path[0..length];
    }
    @panic("no sample folder");
}

/// The rows' names, in order, joined by spaces.
fn names(ssh: *const Ssh, buffer: []u8) []const u8 {
    var length: usize = 0;
    for (0..ssh.count()) |row| {
        const name = ssh.hostAt(row).name.slice();
        if (length > 0) {
            buffer[length] = ' ';
            length += 1;
        }
        @memcpy(buffer[length..][0..name.len], name);
        length += name.len;
    }
    return buffer[0..length];
}

/// A temporary folder with a pins file path in it, and an empty file named as Terminal.
const Scratch = struct {
    directory: std.testing.TmpDir,
    folder: [max_path]u8 = undefined,
    folder_len: usize = 0,
    pins: [max_path]u8 = undefined,
    pins_len: usize = 0,

    fn init(self: *Scratch) !void {
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = terminal_name, .data = "" });
        self.folder_len = try self.directory.dir.realPathFile(std.testing.io, ".", &self.folder);
        self.pins_len = (try std.fmt.bufPrint(&self.pins, "{s}/pins", .{self.folder[0..self.folder_len]})).len;
    }

    fn places(self: *const Scratch) Places {
        return .{
            .home = samplePath(),
            .pins = self.pins[0..self.pins_len],
            .programs = self.folder[0..self.folder_len],
            .config_is_default = false,
        };
    }
};

test "pinned hosts come first in pin order, then the others alphabetically" {
    var hosts: config.Hosts = .{};
    config.parse("Host zeta Alpha beta\nHost gamma delta\n", &hosts);
    const pinned: pins.Pins = .parse("delta\nmissing\nzeta\n");
    var order: [config.max_hosts]u8 = undefined;
    try std.testing.expectEqual(2, arrange(&hosts, &pinned, &order));
    const expected = [_][]const u8{ "delta", "zeta", "Alpha", "beta", "gamma" };
    for (expected, order[0..expected.len]) |name, index| try std.testing.expectEqualStrings(name, hosts.hosts[index].name.slice());
}

test "the sample lists its pins first, and P keeps the same host selected" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    const ssh = &test_ssh;
    ssh.init(std.testing.io, scratch.places());
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqualStrings("Archive Build Media Notes Studio Tunnel Weather Workshop", names(ssh, &buffer));
    _ = ssh.handleKey(letterKey('x'));
    _ = ssh.handleKey(letterKey('x'));
    try std.testing.expectEqualStrings("Media", ssh.hostAt(ssh.selected).name.slice());
    _ = ssh.handleKey(letterKey('p'));
    try std.testing.expectEqualStrings("Media", ssh.hostAt(ssh.selected).name.slice());
    try std.testing.expectEqual(0, ssh.selected);
    // Build is pinned after Media, and stays selected on its new row.
    _ = ssh.handleKey(namedKey(.down));
    _ = ssh.handleKey(namedKey(.down));
    _ = ssh.handleKey(letterKey('P'));
    try std.testing.expectEqualStrings("Media Build Archive Notes Studio Tunnel Weather Workshop", names(ssh, &buffer));
    try std.testing.expectEqualStrings("Build", ssh.hostAt(ssh.selected).name.slice());

    // The pins are there when the app opens again; unpinning moves the host back.
    ssh.init(std.testing.io, scratch.places());
    try std.testing.expectEqualStrings("Media Build Archive Notes Studio Tunnel Weather Workshop", names(ssh, &buffer));
    _ = ssh.handleKey(letterKey('p'));
    try std.testing.expectEqualStrings("Media", ssh.hostAt(ssh.selected).name.slice());
    try std.testing.expectEqualStrings("Build Archive Media Notes Studio Tunnel Weather Workshop", names(ssh, &buffer));
}

test "the sample's own pins file puts Workshop and Media first" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    var places = scratch.places();
    places.pins = null;
    const ssh = &test_ssh;
    ssh.init(std.testing.io, places);
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqualStrings("Workshop Media Archive Build Notes Studio Tunnel Weather", names(ssh, &buffer));
    try std.testing.expectEqual(2, ssh.pinned_count);
}

test "Enter opens ssh in Terminal, naming the configuration when ssh wouldn't find it" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    const ssh = &test_ssh;
    ssh.init(std.testing.io, scratch.places());
    const action = ssh.handleKey(namedKey(.enter));
    try std.testing.expect(std.mem.endsWith(u8, action.open.path, "/" ++ terminal_name));
    var expected: [max_path + 64]u8 = undefined;
    const config_path = ssh.config_path[0..ssh.config_path_len];
    try std.testing.expect(std.fs.path.isAbsolute(config_path));
    var line: shell.Line = .{};
    line.word(config_path);
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&expected, "ssh -F {s} Archive", .{line.text().?}), action.open.argument.?);
    ssh.config_is_default = true;
    try std.testing.expectEqualStrings("ssh Archive", ssh.handleKey(namedKey(.enter)).open.argument.?);
}

test "a name with spaces or quotes reaches ssh as one word" {
    const ssh = &test_ssh;
    ssh.* = .{ .io = std.testing.io };
    config.parse("Host \"it's mine\"\n", &ssh.hosts);
    ssh.rearrange(null);
    try std.testing.expectEqualStrings("ssh 'it'\\''s mine'", ssh.commandFor(0).?);
}

test "without Terminal a message replaces the key hints until the next key" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    var places = scratch.places();
    places.programs = "/no/such/folder";
    const ssh = &test_ssh;
    ssh.init(std.testing.io, places);
    try std.testing.expectEqual(kit.Action.none, ssh.handleKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("Terminal isn't installed", ssh.message.?);
    _ = ssh.handleKey(letterKey('x'));
    try std.testing.expectEqual(null, ssh.message);
}

test "the title names the user and the device when both are known" {
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("pi@cp0:~/ssh", buffer[0..writeTitle(.{ .home = "", .user = "pi", .device = "cp0" }, &buffer)]);
    try std.testing.expectEqualStrings("ssh", buffer[0..writeTitle(.{ .home = "", .user = "pi" }, &buffer)]);
}

test "every state renders in both themes" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        const ssh = &test_ssh;
        ssh.showExample(.saved);
        ssh.render(&test_canvas, context);
        try std.testing.expectEqualStrings("Media", ssh.hostAt(ssh.selected).name.slice());
        try std.testing.expectEqual(8, ssh.count());
        ssh.showExample(.empty);
        ssh.render(&test_canvas, context);
        var places = scratch.places();
        places.home = "/no/such/folder";
        ssh.init(std.testing.io, places);
        ssh.render(&test_canvas, context);
        try std.testing.expectEqual(kit.Action.quit, ssh.handleKey(namedKey(.esc)));
        ssh.init(std.testing.io, scratch.places());
        for (0..9) |_| {
            _ = ssh.handleKey(letterKey('x'));
            ssh.render(&test_canvas, context);
        }
        ssh.message = "Terminal isn't installed";
        ssh.render(&test_canvas, context);
    }
}

fn expectRules(ssh: *const Ssh) !void {
    const total = ssh.count();
    if (total == 0) try std.testing.expectEqual(0, ssh.selected) else try std.testing.expect(ssh.selected < total);
    try std.testing.expect(ssh.top <= ssh.selected and ssh.selected < ssh.top + visible_rows);
    try std.testing.expect(ssh.top <= total -| visible_rows);
    // Each host once.
    var seen: [config.max_hosts]bool = @splat(false);
    for (ssh.order[0..total]) |index| {
        try std.testing.expect(!seen[index]);
        seen[index] = true;
    }
    // Pins first, in pin order, then the rest in order.
    var last_pin: ?usize = null;
    for (0..total) |row| {
        const name = ssh.hostAt(row).name.slice();
        const position = ssh.pinned.position(name);
        try std.testing.expectEqual(row < ssh.pinned_count, position != null);
        if (position) |place| {
            if (last_pin) |previous| try std.testing.expect(place > previous);
            last_pin = place;
        } else if (row > ssh.pinned_count) {
            try std.testing.expect(alphabetical(&ssh.hosts, ssh.order[row - 1], ssh.order[row]));
        }
    }
}

test "thousands of random keys keep every rule" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    const ssh = &test_ssh;
    ssh.init(std.testing.io, scratch.places());
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const keys = [_]kit.KeyEvent{
        letterKey('f'),  letterKey('x'),                                  letterKey('x'), letterKey('p'),       letterKey('P'),
        letterKey('z'),  letterKey('q'),                                  namedKey(.up),  namedKey(.down),      namedKey(.down),
        namedKey(.left), namedKey(.enter),                                namedKey(.tab), namedKey(.backspace), .{ .key = .{ .character = 'p' }, .down = true, .ctrl = true },
        namedKey(.esc),  .{ .key = .{ .named = .enter }, .down = false },
    };
    var prng: std.Random.DefaultPrng = .init(0x55b);
    const random = prng.random();
    var quits: usize = 0;
    var opens: usize = 0;
    for (0..4000) |step| {
        // Not a switch: the kit may add actions that this app never asks for.
        const action = ssh.handleKey(keys[random.uintLessThan(usize, keys.len)]);
        if (action == .quit) quits += 1;
        if (action == .open) {
            opens += 1;
            try std.testing.expect(std.mem.startsWith(u8, action.open.argument.?, "ssh -F "));
            try std.testing.expect(std.mem.endsWith(u8, action.open.argument.?, ssh.hostAt(ssh.selected).name.slice()));
        }
        try expectRules(ssh);
        ssh.render(&test_canvas, context);
        if (step % 50 == 0) {
            escape_ssh = ssh.*;
            try std.testing.expectEqual(kit.Action.quit, escape_ssh.handleKey(namedKey(.esc)));
        }
        if (step % 500 == 0) {
            // What is saved is what is shown, as when the app opens again.
            const saved = pins.load(std.testing.io, scratch.pins[0..scratch.pins_len]);
            try std.testing.expectEqual(ssh.pinned.count, saved.count);
            var environment: kit.Environment = .init();
            const before = ssh.selected;
            ssh.resumed(&environment);
            try std.testing.expectEqual(before, ssh.selected);
        }
    }
    try std.testing.expect(quits > 0 and opens > 0);
}
