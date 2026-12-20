//! The Tailscale app: the active tailnet's devices, a device's connection checks, and the saved
//! tailnets to switch between. Answers come from the tailscale program, run in the background,
//! or from a folder of recorded answers in the emulator.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const checks = @import("checks.zig");
const Job = @import("job.zig").Job;
const job_outcome = @import("job.zig").Outcome;
const saved = @import("profiles.zig");
const status = @import("status.zig");

const Device = status.Device;
const History = checks.History;

/// How often the device list is read again.
const status_every_ms = 15_000;
/// How often a running command is looked at.
const busy_poll_ms = 100;
const visible_rows = 4;
const row_top = 42;
const row_height = 25;
const row_pitch = 27;
const hint_text_top = kit.widgets.content.y + kit.widgets.content.h + 4;
const chart_left = 12;
const chart_pitch = 50;
const chart_bar_width = 44;
const chart_bottom = 144;
const chart_height = 60;
const terminal_name = "qubix-terminal" ++ (if (builtin.os.tag == .windows) ".exe" else "");
const max_path = 512;
const max_queue = 40;

pub const Screen = enum { devices, details, networks, confirm };

/// Where Tailscale's answers come from.
pub const Source = union(enum) {
    /// The tailscale program, as on the device.
    command,
    /// A folder of recorded answers: switch.txt, status/<id>.json and ping/<address>.txt.
    sample: []const u8,
};

const Request = struct {
    kind: enum { status, profiles, ping, switch_to },
    /// The device to ping, or the saved tailnet to switch to.
    text_buffer: [48]u8 = undefined,
    text_len: usize = 0,

    fn with(kind: @FieldType(Request, "kind"), value: []const u8) Request {
        var made: Request = .{ .kind = kind, .text_len = @min(value.len, 48) };
        @memcpy(made.text_buffer[0..made.text_len], value[0..made.text_len]);
        return made;
    }

    fn text(self: *const Request) []const u8 {
        return self.text_buffer[0..self.text_len];
    }

    fn eql(self: *const Request, other: *const Request) bool {
        return self.kind == other.kind and std.mem.eql(u8, self.text(), other.text());
    }
};

/// What a command answered.
const Answer = struct {
    outcome: job_outcome,
    code: u8 = 0,
    text: []const u8 = "",
    reason: []const u8 = "",

    fn ok(self: Answer) bool {
        return self.outcome == .exited and self.code == 0;
    }
};

/// Why there is no device list.
const Problem = enum { checking, missing, failed };

/// What we keep about a device between readings of the list.
const Extra = struct {
    history: History = .{},
    /// Pings sent, which picks the next recorded answer in the emulator.
    sent: u32 = 0,
};

// Too large for the stack: the program's output and what the JSON parser allocates.
var output_buffer: [512 * 1024]u8 = undefined;
var parse_scratch: [1024 * 1024]u8 = undefined;
var sample_buffer: [64 * 1024]u8 = undefined;

fn isLetter(event: kit.KeyEvent, letter: u8) bool {
    return event.key == .character and std.ascii.toLower(event.key.character) == letter;
}

fn isUp(event: kit.KeyEvent) bool {
    return event.is(.up) or isLetter(event, 'f');
}

fn isDown(event: kit.KeyEvent) bool {
    return event.is(.down) or isLetter(event, 'x');
}

/// Text that fits "room" characters; a longer one is cut and ends in ~.
fn fitted(text: []const u8, room: usize, buffer: []u8) []const u8 {
    if (text.len <= room) return text;
    const kept = @min(room -| 1, buffer.len - 1);
    @memcpy(buffer[0..kept], text[0..kept]);
    buffer[kept] = '~';
    return buffer[0 .. kept + 1];
}

/// The line of a recorded ping file for the given ping, so repeated pings walk through it.
fn recordedLine(text: []const u8, index: u32) []const u8 {
    var count: u32 = 0;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |_| count += 1;
    if (count == 0) return "";
    lines.reset();
    for (0..index % count) |_| _ = lines.next();
    return lines.next().?;
}

pub const Tailscale = struct {
    io: std.Io,
    source: Source = .command,
    screen: Screen = .devices,
    tailnet: status.Tailnet = .{},
    extras: [status.max_devices]Extra = @splat(.{}),
    problem: ?Problem = .checking,
    reason_buffer: [80]u8 = undefined,
    reason_len: usize = 0,
    selected: usize = 0,
    profiles: saved.Profiles = .{},
    profiles_loaded: bool = false,
    selected_profile: usize = 0,
    /// The saved tailnet being switched to, while the switch runs.
    switching: bool = false,
    /// Each online device is checked once when a tailnet's devices first appear.
    checked_round: bool = false,
    since_status_ms: u32 = 0,
    job: Job,
    current: ?Request = null,
    queue: [max_queue]Request = undefined,
    queued: usize = 0,
    /// Shown in place of the key hints until the next key.
    message: ?[]const u8 = null,
    message_buffer: [64]u8 = undefined,
    terminal: [max_path]u8 = undefined,
    terminal_len: usize = 0,
    ssh_command: [64]u8 = undefined,
    /// The active tailnet in the emulator, where a switch only changes this.
    sample_active: [32]u8 = undefined,
    sample_active_len: usize = 0,

    /// Looks for Terminal in "terminal_folder", where the built-in apps lie side by side.
    pub fn init(self: *Tailscale, io: std.Io, source: Source, terminal_folder: ?[]const u8) void {
        self.* = .{ .io = io, .source = source, .job = .init(io, &output_buffer) };
        if (terminal_folder) |folder| {
            const path = std.fmt.bufPrint(&self.terminal, "{s}" ++ std.fs.path.sep_str ++ terminal_name, .{folder}) catch "";
            self.terminal_len = path.len;
        }
        if (source == .sample) {
            var profiles: saved.Profiles = .{};
            saved.parse(self.readSample("switch.txt", .{}), &profiles);
            if (profiles.active()) |index| self.setSampleActive(profiles.profiles[index].id());
        }
    }

    fn setSampleActive(self: *Tailscale, id: []const u8) void {
        self.sample_active_len = @min(id.len, self.sample_active.len);
        @memcpy(self.sample_active[0..self.sample_active_len], id[0..self.sample_active_len]);
    }

    fn say(self: *Tailscale, comptime format: []const u8, arguments: anytype) void {
        self.message = std.fmt.bufPrint(&self.message_buffer, format, arguments) catch format;
    }

    /// A recorded answer: a file in the sample folder, named from "format" and "arguments".
    fn readSample(self: *Tailscale, comptime format: []const u8, arguments: anytype) []const u8 {
        var name: [max_path]u8 = undefined;
        var path: [max_path]u8 = undefined;
        const relative = std.fmt.bufPrint(&name, format, arguments) catch return "";
        const full = std.fmt.bufPrint(&path, "{s}/{s}", .{ self.source.sample, relative }) catch return "";
        return std.Io.Dir.cwd().readFile(self.io, full, &sample_buffer) catch "";
    }

    pub fn selectedDevice(self: *const Tailscale) ?*const Device {
        if (self.selected >= self.tailnet.count) return null;
        return &self.tailnet.devices[self.selected];
    }

    fn isPending(self: *const Tailscale, wanted: Request) bool {
        if (self.current) |*current| if (current.eql(&wanted)) return true;
        for (self.queue[0..self.queued]) |*waiting| if (waiting.eql(&wanted)) return true;
        return false;
    }

    /// Whether a check of the device is waiting or running.
    pub fn isChecking(self: *const Tailscale, name: []const u8) bool {
        return self.isPending(.with(.ping, name));
    }

    fn sampleAnswer(self: *Tailscale, wanted: Request) Answer {
        const active = self.sample_active[0..self.sample_active_len];
        switch (wanted.kind) {
            .status => {
                const text = self.readSample("status/{s}.json", .{active});
                if (text.len == 0) return .{ .outcome = .exited, .code = 1, .reason = "no recorded status" };
                return .{ .outcome = .exited, .text = text };
            },
            .profiles => return .{ .outcome = .exited, .text = self.readSample("switch.txt", .{}) },
            .ping => {
                const index = self.tailnet.find(wanted.text()) orelse return .{ .outcome = .failed };
                const text = self.readSample("ping/{s}.txt", .{self.tailnet.devices[index].address()});
                return .{ .outcome = .exited, .text = recordedLine(text, self.extras[index].sent) };
            },
            .switch_to => {
                if (self.readSample("status/{s}.json", .{wanted.text()}).len == 0)
                    return .{ .outcome = .exited, .code = 1, .reason = "unknown profile" };
                self.setSampleActive(wanted.text());
                return .{ .outcome = .exited };
            },
        }
    }

    /// Starts the next command, if none is running.
    fn pump(self: *Tailscale) void {
        while (!self.job.isRunning() and self.queued > 0) {
            const next = self.queue[0];
            std.mem.copyForwards(Request, self.queue[0 .. self.queued - 1], self.queue[1..self.queued]);
            self.queued -= 1;
            var argv: [5][]const u8 = undefined;
            var words: []const []const u8 = undefined;
            var timeout_ms: u32 = 10_000;
            switch (next.kind) {
                .status => words = &.{ "tailscale", "status", "--json" },
                .profiles => words = &.{ "tailscale", "switch", "--list" },
                .ping => {
                    const index = self.tailnet.find(next.text()) orelse continue;
                    const device = &self.tailnet.devices[index];
                    // A device that went offline while it waited is not checked.
                    if (!device.online or device.address_len == 0) continue;
                    argv = .{ "tailscale", "ping", "--c", "1", device.address() };
                    words = &argv;
                },
                .switch_to => {
                    argv[0..3].* = .{ "tailscale", "switch", next.text() };
                    words = argv[0..3];
                    timeout_ms = 20_000;
                },
            }
            if (!self.job.start(words, timeout_ms)) continue;
            self.current = next;
        }
    }

    fn ask(self: *Tailscale, wanted: Request) void {
        if (self.source == .sample) return self.answer(wanted, self.sampleAnswer(wanted));
        if (self.isPending(wanted) or self.queued == max_queue) return;
        self.queue[self.queued] = wanted;
        self.queued += 1;
        self.pump();
    }

    fn setReason(self: *Tailscale, reason: []const u8) void {
        self.reason_len = @min(reason.len, self.reason_buffer.len);
        @memcpy(self.reason_buffer[0..self.reason_len], reason[0..self.reason_len]);
    }

    fn checkRound(self: *Tailscale) void {
        if (self.checked_round or self.tailnet.state != .running) return;
        self.checked_round = true;
        for (self.tailnet.all()) |*device| if (device.online) self.ask(.with(.ping, device.name()));
    }

    fn applyStatus(self: *Tailscale, got: Answer) void {
        if (got.outcome == .missing) {
            self.problem = .missing;
            return;
        }
        var next: status.Tailnet = .{};
        status.parse(got.text, &parse_scratch, &next) catch {
            self.problem = .failed;
            self.setReason(if (got.reason.len > 0) got.reason else "unreadable status");
            return;
        };
        // Keep each device's checks and the selection, found again by name.
        var kept_name: [status.max_name]u8 = undefined;
        var kept_len: usize = 0;
        if (self.selectedDevice()) |device| {
            kept_len = device.name_len;
            @memcpy(kept_name[0..kept_len], device.name());
        }
        var extras: [status.max_devices]Extra = @splat(.{});
        for (next.all(), 0..) |*device, index| {
            const before = self.tailnet.find(device.name()) orelse continue;
            // An offline device keeps no live readings.
            if (device.online) extras[index] = self.extras[before] else extras[index].sent = self.extras[before].sent;
        }
        self.tailnet = next;
        self.extras = extras;
        self.problem = null;
        self.selected = self.tailnet.find(kept_name[0..kept_len]) orelse @min(self.selected, self.tailnet.count -| 1);
        if (self.screen == .details and self.selectedDevice() == null) self.screen = .devices;
        self.checkRound();
    }

    fn applyProfiles(self: *Tailscale, got: Answer) void {
        if (got.outcome == .missing) return self.say("Tailscale isn't installed", .{});
        saved.parse(got.text, &self.profiles);
        if (self.source == .sample) if (self.profiles.find(self.sample_active[0..self.sample_active_len])) |index| self.profiles.activate(index);
        self.profiles_loaded = true;
        if (!got.ok() and self.profiles.count == 0) self.say("Can't list networks: {s}", .{got.reason});
        self.selected_profile = self.profiles.active() orelse 0;
    }

    fn applyPing(self: *Tailscale, name: []const u8, got: Answer) void {
        if (got.outcome == .missing) return self.say("Tailscale isn't installed", .{});
        const index = self.tailnet.find(name) orelse return;
        if (!self.tailnet.devices[index].online) return;
        const check = checks.parsePing(got.text);
        self.extras[index].history.add(check);
        self.extras[index].sent +%= 1;
    }

    fn applySwitch(self: *Tailscale, id: []const u8, got: Answer) void {
        self.switching = false;
        if (!got.ok()) {
            self.screen = .networks;
            if (got.outcome == .missing) return self.say("Tailscale isn't installed", .{});
            return self.say("Can't switch: {s}", .{if (got.reason.len > 0) got.reason else "no answer"});
        }
        if (self.profiles.find(id)) |index| self.profiles.activate(index);
        self.tailnet = .{};
        self.extras = @splat(.{});
        self.selected = 0;
        self.problem = .checking;
        self.checked_round = false;
        self.screen = .devices;
        self.ask(.with(.status, ""));
    }

    fn answer(self: *Tailscale, asked: Request, got: Answer) void {
        switch (asked.kind) {
            .status => self.applyStatus(got),
            .profiles => self.applyProfiles(got),
            .ping => self.applyPing(asked.text(), got),
            .switch_to => self.applySwitch(asked.text(), got),
        }
    }

    /// Reads the device list at once, as when the app starts.
    pub fn refresh(self: *Tailscale) void {
        self.since_status_ms = 0;
        self.ask(.with(.status, ""));
    }

    pub fn start(self: *Tailscale) kit.Action {
        self.refresh();
        return .none;
    }

    /// After Terminal closes, the devices may have changed.
    pub fn resumed(self: *Tailscale, _: *kit.Environment) void {
        self.refresh();
    }

    pub fn tickInterval(self: *const Tailscale) ?u32 {
        if (self.job.isRunning() or self.queued > 0) return busy_poll_ms;
        return status_every_ms -| self.since_status_ms;
    }

    pub fn tick(self: *Tailscale, elapsed_ms: u32) void {
        self.since_status_ms +|= elapsed_ms;
        if (self.job.finished()) {
            const done = self.current.?;
            self.current = null;
            self.answer(done, .{ .outcome = self.job.outcome, .code = self.job.code, .text = self.job.output(), .reason = self.job.reason() });
        }
        if (self.since_status_ms >= status_every_ms) self.refresh();
        self.pump();
    }

    fn openSsh(self: *Tailscale) kit.Action {
        const device = self.selectedDevice() orelse return .none;
        if (!device.online) {
            self.say("{s} is offline", .{device.name()});
            return .none;
        }
        if (self.terminal_len == 0) {
            self.say("Terminal isn't installed", .{});
            return .none;
        }
        std.Io.Dir.cwd().access(self.io, self.terminal[0..self.terminal_len], .{}) catch {
            self.say("Terminal isn't installed", .{});
            return .none;
        };
        // Terminal runs its one argument as a shell command.
        const command = std.fmt.bufPrint(&self.ssh_command, "ssh {s}", .{device.address()}) catch return .none;
        return .{ .open = .{ .path = self.terminal[0..self.terminal_len], .argument = command } };
    }

    fn ping(self: *Tailscale) void {
        const device = self.selectedDevice() orelse return;
        if (!device.online) return self.say("{s} is offline", .{device.name()});
        self.ask(.with(.ping, device.name()));
    }

    fn openNetworks(self: *Tailscale) void {
        self.screen = .networks;
        self.selected_profile = self.profiles.active() orelse 0;
        self.ask(.with(.profiles, ""));
    }

    fn handleDevices(self: *Tailscale, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc)) return .quit;
        if (isUp(event)) self.selected -|= 1;
        if (isDown(event) and self.selected + 1 < self.tailnet.count) self.selected += 1;
        if (event.is(.enter) and self.selectedDevice() != null) self.screen = .details;
        if (isLetter(event, 's')) return self.openSsh();
        if (isLetter(event, 't')) self.openNetworks();
        return .none;
    }

    fn handleDetails(self: *Tailscale, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc)) self.screen = .devices;
        if (isLetter(event, 'p')) self.ping();
        if (isLetter(event, 's')) return self.openSsh();
        return .none;
    }

    fn handleNetworks(self: *Tailscale, event: kit.KeyEvent) void {
        if (event.is(.esc)) self.screen = .devices;
        if (isUp(event)) self.selected_profile -|= 1;
        if (isDown(event) and self.selected_profile + 1 < self.profiles.count) self.selected_profile += 1;
        if (!event.is(.enter) or self.selected_profile >= self.profiles.count) return;
        // The active one needs no switch.
        self.screen = if (self.profiles.profiles[self.selected_profile].active) .devices else .confirm;
    }

    fn handleConfirm(self: *Tailscale, event: kit.KeyEvent) void {
        if (self.switching) return;
        if (event.is(.esc)) self.screen = .networks;
        if (!event.is(.enter)) return;
        self.switching = true;
        self.ask(.with(.switch_to, self.profiles.profiles[self.selected_profile].id()));
    }

    pub fn handleKey(self: *Tailscale, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        self.message = null;
        switch (self.screen) {
            .devices => return self.handleDevices(event),
            .details => return self.handleDetails(event),
            .networks => self.handleNetworks(event),
            .confirm => self.handleConfirm(event),
        }
        return .none;
    }

    // Rendering.

    fn renderNote(canvas: *kit.Canvas, theme: *const kit.Theme, first: []const u8, second: []const u8) void {
        kit.mono.draw(canvas, 10, 44, first, theme.name);
        kit.mono.draw(canvas, 10, 62, second, theme.text);
    }

    fn renderProblem(self: *const Tailscale, canvas: *kit.Canvas, theme: *const kit.Theme) bool {
        var cut: [40]u8 = undefined;
        if (self.problem) |problem| {
            switch (problem) {
                .checking => renderNote(canvas, theme, "Checking Tailscale...", ""),
                .missing => renderNote(canvas, theme, "Tailscale isn't installed.", "Install it to see your devices."),
                .failed => renderNote(canvas, theme, "Can't read Tailscale's status.", fitted(self.reason_buffer[0..self.reason_len], 37, &cut)),
            }
            return true;
        }
        switch (self.tailnet.state) {
            .running => {},
            .stopped => renderNote(canvas, theme, "Tailscale is off.", "Turn it on with: tailscale up"),
            .needs_login => renderNote(canvas, theme, "This network needs a login.", "Log in with: tailscale login"),
            .starting => renderNote(canvas, theme, "Tailscale is starting...", ""),
            .other => renderNote(canvas, theme, "Tailscale isn't running.", ""),
        }
        if (self.tailnet.state != .running) return true;
        if (self.tailnet.count == 0) {
            renderNote(canvas, theme, "No other devices on this network.", "");
            return true;
        }
        return false;
    }

    fn rowRect(row: usize) kit.Rect {
        return .{ .x = 4, .y = row_top + @as(i32, @intCast(row)) * row_pitch, .w = 308, .h = row_height };
    }

    fn renderScrollbar(canvas: *kit.Canvas, theme: *const kit.Theme, first: usize, count: usize) void {
        if (count <= visible_rows) return;
        const track: i32 = visible_rows * row_pitch - 2;
        const length = @divTrunc(track * visible_rows, @as(i32, @intCast(count)));
        const top = @divTrunc(track * @as(i32, @intCast(first)), @as(i32, @intCast(count)));
        canvas.fill(.{ .x = 315, .y = row_top, .w = 2, .h = track }, theme.tile);
        canvas.fill(.{ .x = 315, .y = row_top + top, .w = 2, .h = length }, theme.main);
    }

    /// The path and time a device's row shows: its newest check, or what Tailscale reports.
    fn rowReading(self: *const Tailscale, index: usize, buffer: []u8) struct { []const u8, []const u8 } {
        const device = &self.tailnet.devices[index];
        if (!device.online) return .{ "offline", "--" };
        const newest = self.extras[index].history.latest(0) orelse return .{ device.path.label(), "--" };
        return switch (newest) {
            .reply => |reply| .{ reply.path.label(), checks.writeTime(reply.us, buffer) },
            .no_reply => .{ "no reply", "--" },
        };
    }

    fn renderDevices(self: *const Tailscale, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        if (self.renderProblem(canvas, theme)) return;
        var header: [48]u8 = undefined;
        var cut: [32]u8 = undefined;
        const line = std.fmt.bufPrint(&header, "{s} / {d} online", .{ fitted(self.tailnet.name(), 26, &cut), self.tailnet.online() }) catch "";
        kit.mono.draw(canvas, 10, 25, line, theme.text);
        const first = (self.selected + 1) -| visible_rows;
        for (first..@min(first + visible_rows, self.tailnet.count), 0..) |index, row| {
            const device = &self.tailnet.devices[index];
            const rect = rowRect(row);
            const is_selected = index == self.selected;
            const filled = is_selected and theme.selected == .fill;
            var name: [16]u8 = undefined;
            kit.widgets.drawListItem(canvas, theme, rect, .network, fitted(device.name(), 12, &name), is_selected);
            var time: [16]u8 = undefined;
            const path, const ms = self.rowReading(index, &time);
            const strong = if (filled) theme.text_on_main else theme.name;
            const color = if (device.online and !std.mem.eql(u8, path, "relay") and !std.mem.eql(u8, path, "no reply")) strong else if (filled) theme.text_on_main else theme.text;
            const text_y = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
            kit.mono.draw(canvas, 150, text_y, path, color);
            kit.mono.drawRightAligned(canvas, 304, text_y, ms, color);
        }
        renderScrollbar(canvas, theme, first, self.tailnet.count);
    }

    fn renderReading(canvas: *kit.Canvas, y: i32, label: []const u8, check: ?checks.Check, checking: bool, color: kit.Color, theme: *const kit.Theme) void {
        kit.mono.draw(canvas, 10, y, label, theme.text);
        if (checking) return kit.mono.draw(canvas, 130, y, "checking...", color);
        const shown = check orelse return kit.mono.draw(canvas, 130, y, "--", theme.text);
        switch (shown) {
            .reply => |reply| {
                var time: [16]u8 = undefined;
                kit.mono.draw(canvas, 130, y, reply.path.label(), color);
                kit.mono.drawRightAligned(canvas, 250, y, checks.writeTime(reply.us, &time), color);
            },
            .no_reply => kit.mono.draw(canvas, 130, y, "no reply", color),
        }
    }

    fn renderChart(canvas: *kit.Canvas, theme: *const kit.Theme, history: *const History) void {
        const scale = history.scale();
        // The newest check stands at the right.
        const empty = checks.kept - history.count;
        for (history.all(), 0..) |check, index| {
            const x = chart_left + @as(i32, @intCast(empty + index)) * chart_pitch;
            const newest = index + 1 == history.count;
            switch (check) {
                .reply => |reply| {
                    const height = checks.barHeight(reply.us, scale, chart_height);
                    canvas.fill(.{ .x = x, .y = chart_bottom - height, .w = chart_bar_width, .h = height }, if (newest) theme.highlight else theme.main);
                },
                .no_reply => kit.mono.draw(canvas, x + @divTrunc(chart_bar_width - kit.mono.measure("--"), 2), chart_bottom - kit.mono.cap_height - 2, "--", if (newest) theme.highlight else theme.text),
            }
        }
        canvas.fill(.{ .x = 10, .y = chart_bottom + 1, .w = 300, .h = 1 }, theme.text);
    }

    fn renderDetails(self: *const Tailscale, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const device = self.selectedDevice() orelse return;
        const history = &self.extras[self.selected].history;
        var cut: [24]u8 = undefined;
        const name = fitted(device.name(), 20, &cut);
        kit.mono.draw(canvas, 10, 25, name, theme.name);
        const state = if (device.online) "Online" else "Offline";
        kit.mono.drawRightAligned(canvas, 310, 25, state, if (device.online) theme.highlight else theme.text);
        // The address, when it fits between the name and the state.
        const address_x = 10 + kit.mono.measure(name) + 2 * kit.mono.advance;
        if (address_x + kit.mono.measure(device.address()) < 310 - kit.mono.measure(state) - kit.mono.advance)
            kit.mono.draw(canvas, address_x, 25, device.address(), theme.text);
        canvas.fill(.{ .x = 10, .y = 40, .w = 300, .h = 1 }, theme.main);
        const checking = device.online and self.isChecking(device.name());
        const now = if (device.online) history.latest(0) else null;
        const previous = if (device.online) history.latest(1) else null;
        renderReading(canvas, 48, "Now", now, checking, theme.highlight, theme);
        renderReading(canvas, 66, "Previous", previous, false, theme.name, theme);
        renderChart(canvas, theme, history);
    }

    fn renderNetworks(self: *const Tailscale, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        kit.mono.draw(canvas, 10, 25, "saved on this device", theme.text);
        if (!self.profiles_loaded) return renderNote(canvas, theme, "", "Checking saved networks...");
        if (self.profiles.count == 0) return renderNote(canvas, theme, "", "No saved networks.");
        const first = (self.selected_profile + 1) -| visible_rows;
        for (first..@min(first + visible_rows, self.profiles.count), 0..) |index, row| {
            const profile = &self.profiles.profiles[index];
            const rect = rowRect(row);
            const is_selected = index == self.selected_profile;
            var name: [24]u8 = undefined;
            kit.widgets.drawListItem(canvas, theme, rect, .network, fitted(profile.name(), 24, &name), is_selected);
            const filled = is_selected and theme.selected == .fill;
            const text_y = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
            kit.mono.drawRightAligned(canvas, 304, text_y, if (profile.active) "active" else "saved", if (filled) theme.text_on_main else theme.text);
        }
        renderScrollbar(canvas, theme, first, self.profiles.count);
    }

    fn renderConfirm(self: *const Tailscale, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const box: kit.Rect = .{ .x = 14, .y = 36, .w = 292, .h = 100 };
        canvas.fill(box, theme.tile);
        canvas.strokeCorners(box, 4, theme.main);
        const target = &self.profiles.profiles[self.selected_profile];
        var cut: [32]u8 = undefined;
        var line: [64]u8 = undefined;
        if (self.switching) {
            kit.mono.draw(canvas, 26, 50, "Switching to", theme.text);
            kit.mono.draw(canvas, 26, 70, fitted(target.name(), 32, &cut), theme.highlight);
            return;
        }
        kit.mono.draw(canvas, 26, 50, std.fmt.bufPrint(&line, "Switch to {s}?", .{fitted(target.name(), 22, &cut)}) catch "", theme.name);
        kit.mono.draw(canvas, 26, 80, "Switching can interrupt", theme.text);
        kit.mono.draw(canvas, 26, 98, "existing connections.", theme.text);
    }

    fn hints(self: *const Tailscale) []const kit.widgets.Hint {
        const online = if (self.selectedDevice()) |device| device.online else false;
        return switch (self.screen) {
            .devices => if (self.tailnet.count == 0)
                &.{ .{ .key = "t", .action = "nets" }, .{ .key = "esc", .action = "back" } }
            else if (online)
                &.{ .{ .key = "ent", .action = "info" }, .{ .key = "s", .action = "ssh" }, .{ .key = "t", .action = "nets" }, .{ .key = "esc", .action = "back" } }
            else
                &.{ .{ .key = "ent", .action = "info" }, .{ .key = "t", .action = "nets" }, .{ .key = "esc", .action = "back" } },
            .details => if (online)
                &.{ .{ .key = "p", .action = "ping" }, .{ .key = "s", .action = "ssh" }, .{ .key = "esc", .action = "back" } }
            else
                &.{.{ .key = "esc", .action = "back" }},
            .networks => &.{ .{ .key = "ent", .action = "open" }, .{ .key = "f/x", .action = "move" }, .{ .key = "esc", .action = "back" } },
            .confirm => if (self.switching) &.{} else &.{ .{ .key = "ent", .action = "switch" }, .{ .key = "esc", .action = "cancel" } },
        };
    }

    pub fn render(self: *const Tailscale, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        switch (self.screen) {
            .devices => self.renderDevices(canvas, theme),
            .details => self.renderDetails(canvas, theme),
            .networks => self.renderNetworks(canvas, theme),
            .confirm => self.renderConfirm(canvas, theme),
        }
        const title = switch (self.screen) {
            .devices => "tailscale / devices",
            .details => "tailscale",
            .networks, .confirm => "tailscale / networks",
        };
        kit.widgets.drawTitleBar(canvas, theme, title, context.status);
        if (self.message) |message| {
            kit.widgets.drawHintBar(canvas, theme, &.{}, null);
            var cut: [40]u8 = undefined;
            kit.mono.draw(canvas, 8, hint_text_top, fitted(message, 38, &cut), theme.highlight);
            return;
        }
        kit.widgets.drawHintBar(canvas, theme, self.hints(), null);
    }

    /// Puts the app in a state for a documentation picture, with the recorded answers in
    /// "folder": the devices, a device whose path went from relay to direct, or the saved networks.
    pub fn showSample(self: *Tailscale, io: std.Io, folder: []const u8, screen: Screen) void {
        self.init(io, .{ .sample = folder }, null);
        self.refresh();
        switch (screen) {
            .devices => {},
            .details => {
                self.selected = self.tailnet.find("nas") orelse 0;
                self.screen = .details;
                self.ping();
            },
            .networks, .confirm => {
                self.openNetworks();
                if (self.selected_profile + 1 < self.profiles.count) self.selected_profile += 1;
                if (screen == .confirm) self.screen = .confirm;
            },
        }
    }
};

// Too large for the stack.
var test_app: Tailscale = undefined;
var escape_app: Tailscale = undefined;
var test_canvas: kit.Canvas = .{};

fn letterKey(letter: u8) kit.KeyEvent {
    return .{ .key = .{ .character = letter }, .down = true };
}

fn namedKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

/// The recorded answers, from the app's folder or from the repository's.
fn sampleFolder() []const u8 {
    std.Io.Dir.cwd().access(std.testing.io, "sample/switch.txt", .{}) catch return "apps/tailscale/sample";
    return "sample";
}

fn startInSample(terminal_folder: ?[]const u8) *Tailscale {
    test_app.init(std.testing.io, .{ .sample = sampleFolder() }, terminal_folder);
    _ = test_app.start();
    return &test_app;
}

/// A temporary folder with an empty file named as Terminal, and its absolute path.
fn fakeTerminal(directory: *std.testing.TmpDir, buffer: []u8) ![]const u8 {
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = terminal_name, .data = "" });
    return buffer[0..try directory.dir.realPathFile(std.testing.io, ".", buffer)];
}

/// The home network as the sample has it, but with nas offline.
const nas_offline =
    \\{ "BackendState": "Running", "CurrentTailnet": { "Name": "home.example" }, "Peer": {
    \\  "a": { "DNSName": "laptop.home.example.", "TailscaleIPs": ["100.64.0.2"], "Online": true, "CurAddr": "192.0.2.20:41641" },
    \\  "b": { "DNSName": "nas.home.example.", "TailscaleIPs": ["100.64.0.3"], "Online": false },
    \\  "c": { "DNSName": "pi.home.example.", "TailscaleIPs": ["100.64.0.4"], "Online": false },
    \\  "d": { "DNSName": "phone.home.example.", "TailscaleIPs": ["100.64.0.5"], "Online": true, "Relay": "fra" } } }
;

fn select(app: *Tailscale, name: []const u8) void {
    while (app.selected > 0) _ = app.handleKey(letterKey('f'));
    const index = app.tailnet.find(name).?;
    for (0..index) |_| _ = app.handleKey(letterKey('x'));
}

test "it opens on the active network's devices, each online one checked once" {
    const app = startInSample(null);
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqualStrings("home.example", app.tailnet.name());
    try std.testing.expectEqual(4, app.tailnet.count);
    try std.testing.expectEqual(3, app.tailnet.online());
    try std.testing.expectEqualStrings("laptop", app.selectedDevice().?.name());
    for (app.tailnet.all(), 0..) |device, index| {
        try std.testing.expectEqual(@as(usize, @intFromBool(device.online)), app.extras[index].history.count);
    }
    var time: [16]u8 = undefined;
    const path, const ms = app.rowReading(0, &time);
    try std.testing.expectEqualStrings("direct", path);
    try std.testing.expectEqualStrings("8 ms", ms);
}

test "S opens SSH in Terminal for an online device, never for an offline one" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [max_path]u8 = undefined;
    const app = startInSample(try fakeTerminal(&directory, &buffer));
    const action = app.handleKey(letterKey('s'));
    try std.testing.expect(std.mem.endsWith(u8, action.open.path, terminal_name));
    try std.testing.expectEqualStrings("ssh 100.64.0.2", action.open.argument.?);
    select(app, "pi");
    try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('s')));
    try std.testing.expectEqualStrings("pi is offline", app.message.?);
    // In its details too, and P checks nothing.
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('S')));
    _ = app.handleKey(letterKey('p'));
    try std.testing.expectEqual(0, app.extras[app.selected].history.count);
}

test "without Terminal beside the app, S says so" {
    const app = startInSample("/no/such/folder");
    try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('s')));
    try std.testing.expectEqualStrings("Terminal isn't installed", app.message.?);
    _ = app.handleKey(letterKey('x'));
    try std.testing.expectEqual(null, app.message);
}

test "P checks again; a relay that turns direct shows as now and previous" {
    const app = startInSample(null);
    select(app, "nas");
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.details, app.screen);
    const history = &app.extras[app.selected].history;
    try std.testing.expectEqual(status.Path.relay, history.latest(0).?.reply.path);
    _ = app.handleKey(letterKey('p'));
    try std.testing.expectEqual(status.Path.direct, history.latest(0).?.reply.path);
    try std.testing.expectEqual(9_000, history.latest(0).?.reply.us);
    try std.testing.expectEqual(42_000, history.latest(1).?.reply.us);
    // Six checks are kept, separately for each device.
    for (0..8) |_| _ = app.handleKey(letterKey('p'));
    try std.testing.expectEqual(checks.kept, history.count);
    try std.testing.expectEqual(1, app.extras[app.tailnet.find("laptop").?].history.count);
    try std.testing.expectEqual(Screen.devices, blk: {
        _ = app.handleKey(namedKey(.esc));
        break :blk app.screen;
    });
}

test "a device that goes offline loses its readings, keeps its place, and isn't checked" {
    const app = startInSample(null);
    select(app, "nas");
    _ = app.handleKey(namedKey(.enter));
    app.applyStatus(.{ .outcome = .exited, .text = nas_offline });
    try std.testing.expectEqualStrings("nas", app.selectedDevice().?.name());
    try std.testing.expectEqual(Screen.details, app.screen);
    try std.testing.expectEqual(0, app.extras[app.selected].history.count);
    _ = app.handleKey(letterKey('p'));
    try std.testing.expectEqual(0, app.extras[app.selected].history.count);
    try std.testing.expectEqualStrings("nas is offline", app.message.?);
    // The laptop kept its check.
    try std.testing.expectEqual(1, app.extras[app.tailnet.find("laptop").?].history.count);
}

test "T lists the saved networks; Esc cancels a switch and Enter confirms it" {
    const app = startInSample(null);
    _ = app.handleKey(letterKey('t'));
    try std.testing.expectEqual(Screen.networks, app.screen);
    try std.testing.expectEqual(3, app.profiles.count);
    try std.testing.expectEqual(0, app.selected_profile);
    // The active one needs no switch.
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.devices, app.screen);
    _ = app.handleKey(letterKey('t'));
    _ = app.handleKey(letterKey('x'));
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.confirm, app.screen);
    _ = app.handleKey(namedKey(.esc));
    try std.testing.expectEqual(Screen.networks, app.screen);
    try std.testing.expectEqualStrings("home.example", app.tailnet.name());
    _ = app.handleKey(namedKey(.enter));
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqualStrings("lab.example", app.tailnet.name());
    try std.testing.expectEqualStrings("build-box", app.selectedDevice().?.name());
    try std.testing.expectEqual(1, app.profiles.active().?);
    _ = app.handleKey(letterKey('t'));
    try std.testing.expectEqual(1, app.selected_profile);
    // A network that needs a login says so.
    _ = app.handleKey(letterKey('x'));
    _ = app.handleKey(namedKey(.enter));
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(status.State.needs_login, app.tailnet.state);
    try std.testing.expectEqual(kit.Action.quit, app.handleKey(namedKey(.esc)));
}

test "a missing tailscale program, or a status that can't be read, is told" {
    const app = startInSample(null);
    app.applyStatus(.{ .outcome = .missing });
    try std.testing.expectEqual(Problem.missing, app.problem.?);
    app.applyStatus(.{ .outcome = .exited, .code = 1, .text = "", .reason = "failed to connect to local tailscaled" });
    try std.testing.expectEqual(Problem.failed, app.problem.?);
    try std.testing.expectEqualStrings("failed to connect to local tailscaled", app.reason_buffer[0..app.reason_len]);
    app.applyProfiles(.{ .outcome = .missing });
    try std.testing.expectEqualStrings("Tailscale isn't installed", app.message.?);
}

test "every screen renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for (std.enums.values(Screen)) |screen| {
            test_app.showSample(std.testing.io, sampleFolder(), screen);
            test_app.render(&test_canvas, context);
        }
        test_app.switching = true;
        test_app.render(&test_canvas, context);
        for (std.enums.values(Problem)) |problem| {
            test_app.problem = problem;
            test_app.render(&test_canvas, context);
        }
        test_app.problem = null;
        for (std.enums.values(status.State)) |state| {
            test_app.tailnet.state = state;
            test_app.render(&test_canvas, context);
        }
    }
}

/// Esc leads out of every screen within three presses.
fn leadsOut(app: *const Tailscale) !void {
    escape_app = app.*;
    for (0..3) |_| if (escape_app.handleKey(namedKey(.esc)) == .quit) return;
    return error.EscDoesNotLeadOut;
}

test "thousands of random keys keep every rule" {
    const keys = [_]kit.KeyEvent{
        namedKey(.up),    namedKey(.down),  namedKey(.left), namedKey(.right), namedKey(.enter),
        namedKey(.esc),   letterKey('f'),   letterKey('x'),  letterKey('z'),   letterKey('c'),
        letterKey('p'),   letterKey('s'),   letterKey('t'),  letterKey('P'),   letterKey('q'),
        namedKey(.enter), namedKey(.enter), letterKey('p'),
    };
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [max_path]u8 = undefined;
    const terminal = try fakeTerminal(&directory, &buffer);
    var prng: std.Random.DefaultPrng = .init(0x5eed);
    const random = prng.random();
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var app = startInSample(terminal);
    var quits: usize = 0;
    for (0..4000) |step| {
        if (step % 151 == 150 and std.mem.eql(u8, app.tailnet.name(), "home.example"))
            app.applyStatus(.{ .outcome = .exited, .text = nas_offline });
        if (step % 173 == 172) app.tick(status_every_ms);
        const before_online = if (app.selectedDevice()) |device| device.online else false;
        const action = app.handleKey(keys[random.uintLessThan(usize, keys.len)]);
        if (action == .quit) {
            quits += 1;
            app = startInSample(terminal);
        } else if (action == .open) {
            try std.testing.expect(before_online);
            try std.testing.expect(std.mem.startsWith(u8, action.open.argument.?, "ssh 100."));
        }
        // The selection stays on the lists.
        try std.testing.expect(app.selected < @max(app.tailnet.count, 1));
        try std.testing.expect(app.selected_profile < @max(app.profiles.count, 1));
        if (app.screen == .details) try std.testing.expect(app.selectedDevice() != null);
        // Offline devices are never checked and show no readings.
        for (app.tailnet.all(), 0..) |device, index| {
            if (!device.online) try std.testing.expectEqual(0, app.extras[index].history.count);
            try std.testing.expect(app.extras[index].history.count <= checks.kept);
        }
        app.render(&test_canvas, context);
        if (step % 50 == 0) try leadsOut(app);
    }
    try std.testing.expect(quits > 0);
}
