//! SSH: the saved connections, pinned ones first, then the rest in alphabetical order. Enter
//! opens the selected one with ssh in Terminal.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const config = @import("config.zig");
const pins = @import("pins.zig");
const shell = @import("shell.zig");

/// List rows that fit between the bars.
const visible_rows: usize = @divTrunc(kit.widgets.content.h - kit.ui.screen_padding.top - kit.ui.screen_padding.bottom, kit.ui.row_height);
/// Characters of a row beside the pin marker: the row's width less its padding and the gaps
/// around the value.
const row_room: usize = @divTrunc(kit.width - 2 * kit.ui.Space.small.pixels() - 2 * kit.ui.Space.medium.pixels() - 2 * kit.ui.Space.large.pixels(), kit.mono.advance) - pin_marker.len;
const pin_marker = "* ";
const max_path = 1024;
const max_config_size = 64 * 1024;
const terminal_name = "qubix-terminal" ++ (if (builtin.os.tag == .windows) ".exe" else "");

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
    /// The pins file, as pins.path finds it. Without one, pins last until the app quits.
    pins: ?[]const u8 = null,
    /// The folder of this program, where Terminal lies beside it.
    programs: ?[]const u8 = null,
    /// Whether ssh reads the same configuration by itself. If not, it is named with -F.
    config_is_default: bool = true,
    /// Shown in the title, as "user@device:~/ssh".
    user: ?[]const u8 = null,
    device: ?[]const u8 = null,
};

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

/// The title, "user@device:~/ssh", or "SSH" when either is unknown or too long.
fn writeTitle(places: Places, buffer: *[64]u8) usize {
    const user = places.user orelse "";
    const device = places.device orelse "";
    if (user.len > 0 and device.len > 0) if (std.fmt.bufPrint(buffer, "{s}@{s}:~/ssh", .{ user, device })) |title| return title.len else |_| {};
    @memcpy(buffer[0..3], "SSH");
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
    /// Whether there is a configuration file, and whether it could be read.
    config_state: enum { missing, unreadable, read } = .missing,
    pins_path: [max_path]u8 = undefined,
    pins_path_len: usize = 0,
    /// The same for the screen, with ~ for the home folder.
    pins_shown: kit.Text(40) = .{},
    /// The pins file is there, but couldn't be read. Nothing is saved over it until it can be.
    pins_are_unread: bool = false,
    /// Terminal's program, or "" when there is no folder to look in.
    terminal: [max_path]u8 = undefined,
    terminal_len: usize = 0,
    title: [64]u8 = undefined,
    title_len: usize = 0,
    /// Shown over the top of the list until the next key.
    message: ?[]const u8 = null,
    message_buffer: [64]u8 = undefined,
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

    /// Reads the pins. The ones that are known stay when the file can't be read.
    fn readPins(self: *Ssh) void {
        if (self.pins_path_len == 0) return;
        const path = self.pins_path[0..self.pins_path_len];
        const pinned = pins.load(self.io, path);
        self.pins_are_unread = std.meta.isError(pinned);
        self.pinned = pinned catch |err| return std.log.info("can't read {s}: {t}", .{ path, err });
    }

    /// Reads the configuration and the pins again.
    fn read(self: *Ssh) void {
        var kept: config.Name = .{};
        const wanted = if (self.count() > 0 and kept.set(self.hostAt(self.selected).name.slice())) kept.slice() else null;
        // One byte more says whether the file goes on.
        const buffer = struct {
            var text: [max_config_size + 1]u8 = undefined;
        };
        var is_cut = false;
        if (kit.paths.readFile(self.io, .cwd(), self.config_path[0..self.config_path_len], &buffer.text)) |text| {
            is_cut = text.len > max_config_size;
            // The start of a name is the name of another computer, so a line that isn't whole is left out.
            const whole = if (is_cut) text[0 .. std.mem.lastIndexOfScalar(u8, text, '\n') orelse 0] else text;
            config.parse(whole, &self.hosts);
            self.config_state = .read;
        } else |err| {
            self.hosts = .{};
            self.config_state = if (err == error.FileNotFound) .missing else .unreadable;
        }
        self.readPins();
        self.rearrange(wanted);
        const total = self.hosts.count + self.hosts.left_out;
        if (self.hosts.left_out > 0) self.message = std.fmt.bufPrint(&self.message_buffer, "Only {d} of {d} hosts fit here.", .{ self.hosts.count, total }) catch unreachable;
        if (is_cut) self.message = "The end of ~/.ssh/config isn't read.";
        if (self.pins_are_unread and self.count() > 0) self.message = "The pins can't be read.";
    }

    pub fn init(self: *Ssh, io: std.Io, places: Places) void {
        self.* = .{ .io = io, .config_is_default = places.config_is_default };
        var written: [max_path]u8 = undefined;
        const config_path = std.fmt.bufPrint(&written, "{s}/.ssh/config", .{places.home}) catch "";
        // Terminal starts the command in the home folder, so ssh needs the full path. A file that
        // isn't there yet keeps the path as it is, and is found once it is made.
        self.config_path_len = std.Io.Dir.cwd().realPathFile(io, config_path, &self.config_path) catch blk: {
            @memcpy(self.config_path[0..config_path.len], config_path);
            break :blk config_path.len;
        };
        if (places.pins) |file| if (file.len <= self.pins_path.len) {
            @memcpy(self.pins_path[0..file.len], file);
            self.pins_path_len = file.len;
            const below_home = if (places.home.len > 0) std.mem.cutPrefix(u8, file, places.home) else null;
            if (below_home != null and std.mem.startsWith(u8, below_home.?, "/")) self.pins_shown.print("~{s}", .{below_home.?}) else self.pins_shown.set(file);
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

    /// Back in front, such as from Editor in the app switcher: it may have changed too.
    pub fn focused(self: *Ssh, on: bool) void {
        if (on) self.read();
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
            self.message = "Terminal isn't installed.";
            return .none;
        }
        const line = self.commandFor(self.selected) orelse {
            self.message = "The command is too long.";
            return .none;
        };
        return .{ .open = .{ .path = self.terminal[0..self.terminal_len], .argument = line } };
    }

    fn togglePin(self: *Ssh) void {
        if (self.count() == 0) return;
        var kept: config.Name = .{};
        _ = kept.set(self.hostAt(self.selected).name.slice());
        self.pinned.toggle(kept.slice()) catch {
            // Those of computers that are gone from the configuration can only be removed there.
            self.message = std.fmt.bufPrint(&self.message_buffer, "Full. Edit {s}.", .{self.pins_shown.get()}) catch unreachable;
            return;
        };
        self.rearrange(kept.slice());
        if (self.pins_path_len == 0) return;
        if (self.pins_are_unread) {
            self.message = "Not saved. The pins can't be read.";
            return;
        }
        pins.save(self.io, self.pins_path[0..self.pins_path_len], &self.pinned) catch {
            self.message = "The pins couldn't be saved.";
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
        // Shift doesn't change what a letter does.
        const letter = if (event.key == .character) std.ascii.toLower(event.key.character) else 0;
        const moves = letter == 'f' or letter == 'x' or event.is(.up) or event.is(.down);
        // A held key moves, but pins, opens and leaves only once.
        if (event.repeat and !moves) return .none;
        self.message = null;
        if (event.ctrl or event.alt) return .none;
        switch (event.key) {
            .character => switch (letter) {
                'f' => self.move(false),
                'x' => self.move(true),
                'p' => self.togglePin(),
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
        self.config_state = if (example == .saved) .read else .missing;
        if (example == .empty) return self.rearrange(null);
        config.parse(example_config, &self.hosts);
        self.pinned = .parse("Workshop\nMedia\n");
        self.rearrange("Media");
    }

    /// A row of the list: the pin marker and the name, and the destination at the right.
    fn item(self: *const Ssh, ui: *kit.Ui, row: usize) kit.ui.ListItem {
        const host = self.hostAt(row);
        var destination_buffer: [256]u8 = undefined;
        var detail_buffer: [40]u8 = undefined;
        // The name keeps up to half the room, and the destination gets the rest.
        const name_room = @min(kit.cells(host.name.slice()), row_room / 2);
        const detail = kit.fit(config.destination(host, &destination_buffer), row_room - name_room, .{}, &detail_buffer);
        var name_buffer: [64]u8 = undefined;
        const name = kit.fit(host.name.slice(), row_room - kit.cells(detail), .{}, &name_buffer);
        return .{
            .label = ui.print("{s}{s}", .{ if (self.isPinned(row)) pin_marker else "  ", name }),
            .value = ui.keepBytes(detail),
        };
    }

    fn hints(self: *const Ssh) []const kit.widgets.Hint {
        if (self.count() == 0) return &.{.{ .key = "Esc", .action = "Back" }};
        return if (self.isPinned(self.selected)) &.{
            .{ .key = "F/X", .action = "Move" },
            .{ .key = "Ent", .action = "Open" },
            .{ .key = "P", .action = "Unpin" },
        } else &.{
            .{ .key = "F/X", .action = "Move" },
            .{ .key = "Ent", .action = "Open" },
            .{ .key = "P", .action = "Pin" },
        };
    }

    pub fn view(self: *const Ssh, ui: *kit.Ui) void {
        const title = self.title[0..self.title_len];
        ui.hints(self.hints());
        if (self.message) |message| ui.notification(message);
        if (self.count() == 0) {
            ui.title(title);
            const add_hosts = "Add Host entries to ~/.ssh/config to list them.";
            return ui.add(switch (self.config_state) {
                .missing => ui.emptyState("There is no ~/.ssh/config yet.", .{ .detail = add_hosts }),
                .unreadable => ui.emptyState("Can't read ~/.ssh/config.", .{ .detail = "Check that it is a file, and yours." }),
                .read => ui.emptyState("There are no saved connections.", .{ .detail = add_hosts }),
            });
        }
        // The place in the list follows the title, as in "qubix@cp0:~/ssh 2/8", and stays when a
        // long name is cut.
        ui.titleWith(title, .{ .suffix = ui.print(" {d}/{d}", .{ self.selected + 1, self.count() }) });
        const rows: kit.ListState = .{ .selected = self.selected, .rows = visible_rows, .scroll = .as_needed, .top = self.top };
        const first = rows.first(self.count());
        var items: [visible_rows]kit.ui.ListItem = undefined;
        const shown = @min(visible_rows, self.count() - first);
        for (0..shown) |offset| items[offset] = self.item(ui, first + offset);
        ui.add(ui.listWindow(&rows, items[0..shown], self.count(), .{ .scroll_bar = true }));
    }

    /// The whole frame, for the snapshots, which draw SSH outside the runtime.
    pub fn render(self: *const Ssh, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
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

test "pins that can't be read stay on the disk, and count again once they can be" {
    const io = std.testing.io;
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    const long: [16 * 1024]u8 = @splat('#');
    try scratch.directory.dir.writeFile(io, .{ .sub_path = "pins", .data = &long });
    const ssh = &test_ssh;
    ssh.init(io, scratch.places());
    try std.testing.expectEqualStrings("The pins can't be read.", ssh.message.?);
    _ = ssh.handleKey(letterKey('p'));
    try std.testing.expectEqualStrings("Not saved. The pins can't be read.", ssh.message.?);
    try std.testing.expectEqual(1, ssh.pinned_count);
    try std.testing.expectEqual(long.len, (try scratch.directory.dir.statFile(io, "pins", .{})).size);
    // Back in front, the pin that is only known here is still there.
    ssh.focused(true);
    try std.testing.expectEqual(1, ssh.pinned_count);
    try scratch.directory.dir.writeFile(io, .{ .sub_path = "pins", .data = "Workshop\nMedia\n" });
    ssh.focused(true);
    try std.testing.expectEqual(2, ssh.pinned_count);
    ssh.selected = ssh.count() - 1;
    _ = ssh.handleKey(letterKey('p'));
    try std.testing.expectEqual(null, ssh.message);
    var text: [256]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, try scratch.directory.dir.readFile(io, "pins", &text), "\nWorkshop\nMedia\n") != null);
    try std.testing.expectEqual(3, ssh.pinned_count);
}

test "the sample's own pins file puts Workshop and Media first" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_HOME", samplePath());
    var pins_buffer: [max_path]u8 = undefined;
    var places = scratch.places();
    places.pins = pins.path(&environment, &pins_buffer);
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

test "without Terminal a message shows until the next key" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    var places = scratch.places();
    places.programs = "/no/such/folder";
    const ssh = &test_ssh;
    ssh.init(std.testing.io, places);
    try std.testing.expectEqual(kit.Action.none, ssh.handleKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("Terminal isn't installed.", ssh.message.?);
    _ = ssh.handleKey(letterKey('x'));
    try std.testing.expectEqual(null, ssh.message);
}

fn hintOf(ssh: *const Ssh, key: []const u8) ?[]const u8 {
    for (ssh.hints()) |hint| if (std.mem.eql(u8, hint.key, key)) return hint.action;
    return null;
}

/// The title as the title bar shows it.
fn shownTitle(ssh: *const Ssh, buffer: *[4 * kit.ui.title_room]u8) []const u8 {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    ssh.view(&ui);
    const shown = kit.widgets.fittedTitle(ui.title_text.?, ui.title_fit, buffer);
    ui.end();
    return shown;
}

test "a held key moves, but pins and opens only once" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    const ssh = &test_ssh;
    ssh.init(std.testing.io, scratch.places());
    var again = letterKey('x');
    again.repeat = true;
    _ = ssh.handleKey(again);
    try std.testing.expectEqual(1, ssh.selected);
    // Shift doesn't change what a letter does.
    _ = ssh.handleKey(letterKey('X'));
    try std.testing.expectEqual(2, ssh.selected);
    _ = ssh.handleKey(letterKey('p'));
    again = letterKey('p');
    again.repeat = true;
    _ = ssh.handleKey(again);
    try std.testing.expect(ssh.isPinned(ssh.selected));
    again = namedKey(.enter);
    again.repeat = true;
    try std.testing.expectEqual(kit.Action.none, ssh.handleKey(again));
}

test "a configuration that can't be read isn't called missing, and Esc goes back" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home: [max_path]u8 = undefined;
    const ssh = &test_ssh;
    ssh.init(io, .{ .home = home[0..try directory.dir.realPathFile(io, ".", &home)] });
    try std.testing.expect(ssh.config_state == .missing);
    try std.testing.expectEqualStrings("Back", hintOf(ssh, "Esc").?);
    // A folder in its place can't be read, as a file of another user can't.
    try directory.dir.createDirPath(io, ".ssh/config");
    ssh.focused(true);
    try std.testing.expect(ssh.config_state == .unreadable);
    // Back in front, it reads what changed meanwhile.
    try directory.dir.deleteDir(io, ".ssh/config");
    try directory.dir.writeFile(io, .{ .sub_path = ".ssh/config", .data = "Host attic\n" });
    ssh.focused(true);
    try std.testing.expect(ssh.config_state == .read);
    try std.testing.expectEqual(1, ssh.count());
}

test "a configuration that is too long shows no half a name, and says so" {
    const io = std.testing.io;
    const filler = struct {
        var text: [max_config_size + 64]u8 = undefined;
    };
    const last = "\nHost WorkshopBackup";
    // Where the last line ends: over the limit, just before it, at it with a line after it, and at it with nothing after it.
    for ([_]struct { end: usize, more: []const u8, is_listed: bool, is_told: bool }{
        .{ .end = max_config_size + 6, .more = "", .is_listed = false, .is_told = true },
        .{ .end = max_config_size, .more = "\n#", .is_listed = true, .is_told = true },
        .{ .end = max_config_size - 1, .more = "", .is_listed = true, .is_told = false },
        .{ .end = max_config_size, .more = "", .is_listed = true, .is_told = false },
    }) |case| {
        var scratch: Scratch = undefined;
        try scratch.init();
        defer scratch.directory.cleanup();
        const start = "Host First\n";
        @memset(&filler.text, '#');
        @memcpy(filler.text[0..start.len], start);
        @memcpy(filler.text[case.end - last.len ..][0..last.len], last);
        @memcpy(filler.text[case.end..][0..case.more.len], case.more);
        try scratch.directory.dir.createDirPath(io, ".ssh");
        try scratch.directory.dir.writeFile(io, .{ .sub_path = ".ssh/config", .data = filler.text[0 .. case.end + case.more.len] });
        var places = scratch.places();
        places.home = scratch.folder[0..scratch.folder_len];
        test_ssh.init(io, places);
        var buffer: [128]u8 = undefined;
        try std.testing.expectEqualStrings(if (case.is_listed) "First WorkshopBackup" else "First", names(&test_ssh, &buffer));
        try std.testing.expectEqual(case.is_told, test_ssh.message != null);
    }
}

test "a full list of pins says where the old ones are" {
    var scratch: Scratch = undefined;
    try scratch.init();
    defer scratch.directory.cleanup();
    const home = scratch.folder[0..scratch.folder_len];
    var path: [max_path]u8 = undefined;
    var places = scratch.places();
    places.pins = try std.fmt.bufPrint(&path, "{s}/.config/qubix/ssh-pins", .{home});
    places.home = home;
    test_ssh.init(std.testing.io, places);
    config.parse("Host New\n", &test_ssh.hosts);
    for (0..pins.max_pins) |number| {
        var name: [16]u8 = undefined;
        try test_ssh.pinned.toggle(try std.fmt.bufPrint(&name, "old-{d}", .{number}));
    }
    test_ssh.rearrange(null);
    _ = test_ssh.handleKey(letterKey('p'));
    try std.testing.expect(!test_ssh.isPinned(test_ssh.selected));
    try std.testing.expectEqualStrings("Full. Edit ~/.config/qubix/ssh-pins.", test_ssh.message.?);
    try std.testing.expect(kit.mono.measure(test_ssh.message.?) <= kit.width - 2 * kit.ui.Space.medium.pixels() - 2);
    try std.testing.expectError(error.FileNotFound, scratch.directory.dir.access(std.testing.io, ".config/qubix/ssh-pins", .{}));
}

test "more hosts than fit are told" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var text: [(config.max_hosts + 3) * 16]u8 = undefined;
    var length: usize = 0;
    for (0..config.max_hosts + 3) |number| length += (try std.fmt.bufPrint(text[length..], "Host h{d}\n", .{number})).len;
    try directory.dir.createDirPath(io, ".ssh");
    try directory.dir.writeFile(io, .{ .sub_path = ".ssh/config", .data = text[0..length] });
    var home: [max_path]u8 = undefined;
    const ssh = &test_ssh;
    ssh.init(io, .{ .home = home[0..try directory.dir.realPathFile(io, ".", &home)] });
    try std.testing.expectEqualStrings("Only 128 of 131 hosts fit here.", ssh.message.?);
}

test "the place in the list stays when a long title is cut" {
    const ssh = &test_ssh;
    ssh.* = .{ .io = std.testing.io };
    ssh.showExample(.saved);
    var shown: [4 * kit.ui.title_room]u8 = undefined;
    try std.testing.expectEqualStrings("qubix@cp0:~/ssh 2/8", shownTitle(ssh, &shown));
    ssh.title_len = writeTitle(.{ .home = "", .user = "sampleuser", .device = "cardputerzero" }, &ssh.title);
    try std.testing.expectEqualStrings("sampleuser@cardpu~ 2/8", shownTitle(ssh, &shown));
}

test "a long name and a long destination share the row, each cut with the same mark" {
    const ssh = &test_ssh;
    ssh.* = .{ .io = std.testing.io };
    config.parse(
        \\Host a-connection-with-a-very-long-name
        \\    HostName a-very-long-host-name.example.org
        \\    User demo
        \\Host 工作室
        \\    HostName a-very-long-host-name.example.org
        \\
    , &ssh.hosts);
    ssh.rearrange(null);
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    const long = ssh.item(&ui, 0);
    try std.testing.expectEqualStrings("  a-connection-wi~", long.label);
    try std.testing.expectEqualStrings("demo@a-very-lon~", long.value.?);
    // A Chinese character is two cells wide, not three.
    const chinese = ssh.item(&ui, 1);
    try std.testing.expectEqualStrings("  工作室", chinese.label);
    try std.testing.expectEqualStrings("a-very-long-host-name.exa~", chinese.value.?);
    ui.end();
}

test "the title names the user and the device when both are known" {
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("pi@cp0:~/ssh", buffer[0..writeTitle(.{ .home = "", .user = "pi", .device = "cp0" }, &buffer)]);
    try std.testing.expectEqualStrings("SSH", buffer[0..writeTitle(.{ .home = "", .user = "pi" }, &buffer)]);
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
        ssh.message = "Terminal isn't installed.";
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
            const saved = try pins.load(std.testing.io, scratch.pins[0..scratch.pins_len]);
            try std.testing.expectEqual(ssh.pinned.count, saved.count);
            var environment: kit.Environment = .init();
            const before = ssh.selected;
            ssh.resumed(&environment);
            try std.testing.expectEqual(before, ssh.selected);
        }
    }
    try std.testing.expect(quits > 0 and opens > 0);
}
