//! The Tailscale app: the active tailnet's devices, a device's connection checks, and the saved
//! tailnets to switch between. Answers come from the tailscale program, run in the background,
//! or from a folder of recorded answers in the emulator.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const checks = @import("checks.zig");
const Job = kit.Job;
const saved = @import("profiles.zig");
const status = @import("status.zig");

const Device = status.Device;
const History = checks.History;

/// How often the device list is read again.
const status_every_ms = 15_000;
/// How often a running command is looked at.
const busy_poll_ms = 100;
/// List rows in view below the line above the list.
const visible_rows = 4;
/// Characters of a device's name in its row, before its path and time.
const name_room = 12;
/// The chart of the last six checks: each bar's place and width, and the tallest bar.
const chart_pitch = 50;
const chart_bar_width = 44;
const chart_height = 60;
const terminal_name = "qubix-terminal" ++ (if (builtin.os.tag == .windows) ".exe" else "");
/// Characters of a device's name in a message, so that the rest of it fits on the line.
const max_shown_name = 17;
const max_path = 512;
const max_queue = 40;
/// Places in the queue that no check takes: for the status, the list of networks and a switch. The
/// checks that start by themselves leave one more, for one that the user asks for.
const kept_places = 3;

pub const Screen = enum { devices, details, networks, confirm };

/// Where Tailscale's answers come from.
pub const Source = union(enum) {
    /// The tailscale program, as on the device.
    command,
    /// Nowhere: the emulator leaves the account of the computer alone, since a switch would act on it.
    none,
    /// A folder of recorded answers: switch.txt, status/<id>.json and ping/<address>.txt.
    sample: []const u8,
};

const Request = struct {
    kind: enum { status, profiles, ping, switch_to },
    /// The ID of the device to ping, or of the saved tailnet to switch to.
    text_buffer: [status.max_id]u8 = undefined,
    text_len: usize = 0,

    fn with(kind: @FieldType(Request, "kind"), value: []const u8) Request {
        var made: Request = .{ .kind = kind, .text_len = @min(value.len, status.max_id) };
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
    outcome: Job.Outcome,
    code: u8 = 0,
    text: []const u8 = "",
    reason: []const u8 = "",

    /// Why it failed: the first line of the command, or a sentence of ours when it gave none.
    fn why(self: Answer) []const u8 {
        if (self.outcome == .timed_out) return "Time ran out.";
        return if (self.reason.len > 0) self.reason else "No answer came.";
    }

    fn ok(self: Answer) bool {
        return self.outcome == .exited and self.code == 0;
    }
};

/// Why there is no device list.
const Problem = enum { checking, not_used, missing, failed };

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

/// Whether a key moves a selection or a focus, so that holding it may repeat.
fn moves(event: kit.KeyEvent) bool {
    return isUp(event) or isDown(event) or event.is(.left) or event.is(.right) or isLetter(event, 'z') or isLetter(event, 'c');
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
    /// The program that is asked. Tests name another one.
    program: []const u8 = "tailscale",
    screen: Screen = .devices,
    tailnet: status.Tailnet = .{},
    extras: [status.max_devices]Extra = @splat(.{}),
    problem: ?Problem = .checking,
    reason_buffer: [160]u8 = undefined,
    reason_len: usize = 0,
    selected: usize = 0,
    profiles: saved.Profiles = .{},
    profiles_loaded: bool = false,
    selected_profile: usize = 0,
    /// A switch to another saved tailnet runs.
    switching: bool = false,
    /// Each online device is checked once when a tailnet's devices first appear.
    checked_round: bool = false,
    since_status_ms: u32 = 0,
    job: Job,
    current: ?Request = null,
    queue: [max_queue]Request = undefined,
    queued: usize = 0,
    /// The question before switching, on the confirm screen. Switch starts selected.
    question: kit.Confirmation = undefined,
    /// The question's text, with the network's name: the question shows it from here.
    question_text: [128]u8 = undefined,
    /// Shown over the top of the screen until the next key.
    message: ?[]const u8 = null,
    /// The device on the screen has gone. The next key only takes the message about that away, as it
    /// was meant for that device.
    is_lost: bool = false,
    message_buffer: [192]u8 = undefined,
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
        if (source == .none) self.problem = .not_used;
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
        // A reason from the command can be long: what doesn't fit is cut.
        var writer: std.Io.Writer = .fixed(&self.message_buffer);
        writer.print(format, arguments) catch {};
        self.message = writer.buffered();
    }

    /// A recorded answer: a file in the sample folder, named from "format" and "arguments".
    fn readSample(self: *Tailscale, comptime format: []const u8, arguments: anytype) []const u8 {
        var name: [max_path]u8 = undefined;
        var path: [max_path]u8 = undefined;
        const relative = std.fmt.bufPrint(&name, format, arguments) catch return "";
        const full = std.fmt.bufPrint(&path, "{s}/{s}", .{ self.source.sample, relative }) catch return "";
        return kit.paths.readFile(self.io, .cwd(), full, &sample_buffer) catch "";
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
    pub fn isChecking(self: *const Tailscale, device: *const Device) bool {
        return self.isPending(.with(.ping, device.id()));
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
                .status => {
                    argv[0..3].* = .{ self.program, "status", "--json" };
                    words = argv[0..3];
                },
                .profiles => {
                    argv[0..3].* = .{ self.program, "switch", "--list" };
                    words = argv[0..3];
                },
                .ping => {
                    const index = self.tailnet.find(next.text()) orelse continue;
                    const device = &self.tailnet.devices[index];
                    // A device that went offline while it waited is not checked.
                    if (!device.online or device.address_len == 0) continue;
                    argv = .{ self.program, "ping", "--c", "1", device.address() };
                    words = &argv;
                },
                .switch_to => {
                    argv[0..3].* = .{ self.program, "switch", next.text() };
                    words = argv[0..3];
                    timeout_ms = 20_000;
                },
            }
            if (!self.job.start(words, timeout_ms)) continue;
            self.current = next;
        }
    }

    /// Adds a request while fewer than `room` wait. False when it isn't added.
    fn askWithin(self: *Tailscale, wanted: Request, room: usize) bool {
        if (self.source == .none) return true;
        if (self.source == .sample) {
            self.answer(wanted, self.sampleAnswer(wanted));
            return true;
        }
        if (self.isPending(wanted)) return true;
        if (self.queued >= room) return false;
        self.queue[self.queued] = wanted;
        self.queued += 1;
        self.pump();
        return true;
    }

    fn ask(self: *Tailscale, wanted: Request) void {
        _ = self.askWithin(wanted, max_queue);
    }

    fn setReason(self: *Tailscale, reason: []const u8) void {
        self.reason_len = @min(reason.len, self.reason_buffer.len);
        @memcpy(self.reason_buffer[0..self.reason_len], reason[0..self.reason_len]);
    }

    fn checkRound(self: *Tailscale) void {
        if (self.checked_round or self.tailnet.state != .running) return;
        self.checked_round = true;
        for (self.tailnet.all()) |*device| if (device.online) {
            // Checks of many devices leave room for what the user asks for.
            _ = self.askWithin(.with(.ping, device.id()), max_queue - kept_places - 1);
        };
    }

    fn applyStatus(self: *Tailscale, got: Answer) void {
        if (got.outcome == .missing) {
            self.problem = .missing;
            return;
        }
        var next: status.Tailnet = .{};
        status.parse(got.text, &parse_scratch, &next) catch {
            self.problem = .failed;
            self.setReason(if (got.ok()) "The status is unreadable." else got.why());
            return;
        };
        // Keep each device's checks and the selection, found again by its ID.
        const chosen: ?Device = if (self.selectedDevice()) |device| device.* else null;
        var extras: [status.max_devices]Extra = @splat(.{});
        for (next.all(), 0..) |*device, index| {
            const before = self.tailnet.find(device.id()) orelse continue;
            // An offline device keeps no live readings.
            if (device.online) extras[index] = self.extras[before] else extras[index].sent = self.extras[before].sent;
        }
        self.tailnet = next;
        self.extras = extras;
        self.problem = null;
        const kept = if (chosen) |*device| self.tailnet.find(device.id()) else null;
        self.selected = kept orelse @min(self.selected, self.tailnet.count -| 1);
        if (kept == null and self.screen == .details) {
            // Another device has its place now.
            self.screen = .devices;
            if (self.tailnet.state == .running) {
                var name: [max_shown_name + 1]u8 = undefined;
                self.say("{s} isn't here anymore.", .{kit.fit(chosen.?.name(), max_shown_name, .{}, &name)});
                self.is_lost = true;
            }
        }
        self.checkRound();
    }

    fn applyProfiles(self: *Tailscale, got: Answer) void {
        if (got.outcome == .missing) {
            self.screen = .devices;
            return self.say("Tailscale isn't installed.", .{});
        }
        // The list may have been read before, and the selection moved while it was read again: a
        // question that is open must keep its network.
        const chosen: ?saved.Profile = if (self.selected_profile < self.profiles.count) self.profiles.profiles[self.selected_profile] else null;
        saved.parse(got.text, &self.profiles);
        if (self.source == .sample) if (self.profiles.find(self.sample_active[0..self.sample_active_len])) |index| self.profiles.activate(index);
        self.profiles_loaded = true;
        if (!got.ok() and self.profiles.count == 0) self.say("Can't list networks: {s}", .{got.why()});
        const kept = if (chosen) |*profile| self.profiles.find(profile.id()) else null;
        self.selected_profile = kept orelse self.profiles.active() orelse 0;
        if (kept == null and self.screen == .confirm and !self.switching) self.screen = .networks;
    }

    fn applyPing(self: *Tailscale, id: []const u8, got: Answer) void {
        if (got.outcome == .missing) return self.say("Tailscale isn't installed.", .{});
        const index = self.tailnet.find(id) orelse return;
        if (!self.tailnet.devices[index].online) return;
        const check = checks.parsePing(got.text);
        self.extras[index].history.add(check);
        self.extras[index].sent +%= 1;
    }

    fn applySwitch(self: *Tailscale, id: []const u8, got: Answer) void {
        self.switching = false;
        if (!got.ok()) {
            self.screen = .networks;
            if (got.outcome == .missing) return self.say("Tailscale isn't installed.", .{});
            return self.say("Can't switch: {s}", .{got.why()});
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

    /// Ends the program that runs, as nobody would stop it after the app. A switch that the user has confirmed goes on alone, and one that
    /// still waits starts: stopped half way, it would leave the device without its network.
    pub fn close(self: *Tailscale) void {
        if (self.current) |*current| if (current.kind == .switch_to) return;
        self.job.cancel();
        self.current = null;
        for (self.queue[0..self.queued]) |waiting| {
            if (waiting.kind != .switch_to) continue;
            self.queue[0] = waiting;
            self.queued = 1;
            return self.pump();
        }
        self.queued = 0;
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

    /// The device on the screen, when it can be reached now. Otherwise the message says why not.
    fn reachable(self: *Tailscale) ?*const Device {
        if (!self.listShows()) return null;
        const device = self.selectedDevice() orelse return null;
        if (device.online and device.address_len > 0) return device;
        if (device.online) self.say("{s} has no address.", .{device.name()}) else self.say("{s} is offline.", .{device.name()});
        return null;
    }

    fn openSsh(self: *Tailscale) kit.Action {
        const device = self.reachable() orelse return .none;
        // SSH is a program of the computer, and somebody else may have the address of the sample there.
        if (self.source == .sample) {
            self.say("SSH doesn't open for a sample.", .{});
            return .none;
        }
        if (self.terminal_len == 0) {
            self.say("Terminal isn't installed.", .{});
            return .none;
        }
        std.Io.Dir.cwd().access(self.io, self.terminal[0..self.terminal_len], .{}) catch {
            self.say("Terminal isn't installed.", .{});
            return .none;
        };
        // Terminal runs its one argument as a shell command.
        const command = std.fmt.bufPrint(&self.ssh_command, "ssh {s}", .{device.address()}) catch return .none;
        return .{ .open = .{ .path = self.terminal[0..self.terminal_len], .argument = command } };
    }

    fn ping(self: *Tailscale) void {
        const device = self.reachable() orelse return;
        if (!self.askWithin(.with(.ping, device.id()), max_queue - kept_places)) self.say("Other checks still run. Try later.", .{});
    }

    fn openNetworks(self: *Tailscale) void {
        self.screen = .networks;
        self.selected_profile = self.profiles.active() orelse 0;
        self.ask(.with(.profiles, ""));
    }

    /// Whether there may be saved networks to list.
    fn hasNetworks(self: *const Tailscale) bool {
        const problem = self.problem orelse return true;
        return problem != .missing and problem != .not_used;
    }

    /// Whether the devices show, and not a note about why there are none.
    fn listShows(self: *const Tailscale) bool {
        return self.problem == null and self.tailnet.state == .running and self.tailnet.count > 0;
    }

    fn handleDevices(self: *Tailscale, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc)) return .quit;
        if (isLetter(event, 't') and self.hasNetworks()) self.openNetworks();
        if (!self.listShows()) return .none;
        if (isUp(event)) self.selected -|= 1;
        if (isDown(event) and self.selected + 1 < self.tailnet.count) self.selected += 1;
        if (event.is(.enter) and self.selectedDevice() != null) self.screen = .details;
        if (isLetter(event, 's')) return self.openSsh();
        return .none;
    }

    fn handleDetails(self: *Tailscale, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc)) self.screen = .devices;
        if (isLetter(event, 'p')) self.ping();
        if (isLetter(event, 's')) return self.openSsh();
        return .none;
    }

    /// Asks before switching to the selected network.
    fn confirmSwitch(self: *Tailscale) void {
        const name = self.profiles.profiles[self.selected_profile].name();
        // The text has room for the longest name.
        const message = std.fmt.bufPrint(&self.question_text, "Switch to {s}? Switching can interrupt existing connections.", .{name}) catch unreachable;
        self.question = .init(.{ .message = message, .confirm_label = "Switch", .cancel_label = "Cancel", .default_choice = .confirm });
        self.screen = .confirm;
    }

    fn handleNetworks(self: *Tailscale, event: kit.KeyEvent) void {
        if (event.is(.esc)) self.screen = .devices;
        if (isUp(event)) self.selected_profile -|= 1;
        if (isDown(event) and self.selected_profile + 1 < self.profiles.count) self.selected_profile += 1;
        if (!event.is(.enter) or self.selected_profile >= self.profiles.count) return;
        // The active one needs no switch.
        if (self.profiles.profiles[self.selected_profile].active) {
            self.screen = .devices;
        } else self.confirmSwitch();
    }

    /// Enter gives the selected answer, Switch unless Z/C moved it, and Esc cancels. While the
    /// switch runs, keys do nothing.
    fn handleConfirm(self: *Tailscale, event: kit.KeyEvent) void {
        if (self.switching) return;
        switch (self.question.handleKey(event)) {
            .pending => {},
            .cancelled => self.screen = .networks,
            .confirmed => {
                self.switching = true;
                self.ask(.with(.switch_to, self.profiles.profiles[self.selected_profile].id()));
            },
        }
    }

    pub fn handleKey(self: *Tailscale, event: kit.KeyEvent) kit.Action {
        // The question has every key, its repeats and releases too.
        if (self.screen == .confirm) {
            if (event.phase() == .press) self.message = null;
            self.handleConfirm(event);
            return .none;
        }
        // A held key moves, but opens, checks and leaves only once.
        switch (event.phase()) {
            .release => return .none,
            .repeat => if (!moves(event)) return .none,
            .press => {},
        }
        self.message = null;
        if (self.is_lost) {
            self.is_lost = false;
            return .none;
        }
        switch (self.screen) {
            .devices => return self.handleDevices(event),
            .details => return self.handleDetails(event),
            .networks => self.handleNetworks(event),
            .confirm => unreachable,
        }
        return .none;
    }

    // The view.

    /// Why there are no devices, or null when there are.
    fn problemNote(self: *const Tailscale, ui: *kit.Ui) ?*kit.ui.Element {
        if (self.problem) |problem| return switch (problem) {
            .checking => ui.emptyState("Checking Tailscale...", .{}),
            .not_used => ui.emptyState("The emulator doesn't use Tailscale.", .{ .detail = "QUBIX_TAILSCALE_SAMPLE shows an example." }),
            .missing => ui.emptyState("Tailscale isn't installed.", .{ .detail = "Install it to see your devices." }),
            .failed => ui.emptyState("Can't read Tailscale's status.", .{ .detail = ui.keepBytes(self.reason_buffer[0..self.reason_len]) }),
        };
        return switch (self.tailnet.state) {
            .running => if (self.tailnet.count == 0) ui.emptyState("This network has no other devices.", .{}) else null,
            .stopped => ui.emptyState("Tailscale is off.", .{ .detail = "Type tailscale up in Terminal to turn it on." }),
            .needs_login => ui.emptyState("This network needs a login.", .{ .detail = "Type tailscale login in Terminal to log in." }),
            .starting => ui.emptyState("Tailscale is starting.", .{}),
            .other => ui.emptyState("Tailscale isn't running.", .{}),
        };
    }

    /// The path and time a device's row shows: its newest check, or what Tailscale reports.
    fn rowReading(self: *const Tailscale, index: usize, buffer: []u8) struct { []const u8, []const u8 } {
        const device = &self.tailnet.devices[index];
        if (!device.online) return .{ "Offline", "--" };
        const newest = self.extras[index].history.latest(0) orelse return .{ device.path.label(), "--" };
        return switch (newest) {
            .reply => |reply| .{ reply.path.label(), checks.writeTime(reply.us, buffer) },
            .no_reply => .{ "No Reply", "--" },
        };
    }

    /// A device's row: its name, then its path and time. A direct path stands out; a relay, no
    /// reply or an offline device is quieter.
    fn deviceItem(self: *const Tailscale, ui: *kit.Ui, index: usize) kit.ui.ListItem {
        const device = &self.tailnet.devices[index];
        var time: [16]u8 = undefined;
        const path, const ms = self.rowReading(index, &time);
        const strong = device.online and !std.mem.eql(u8, path, "Relay") and !std.mem.eql(u8, path, "No Reply");
        var name: [name_room + 1]u8 = undefined;
        return .{
            .label = ui.keepBytes(kit.fit(device.name(), name_room, .{}, &name)),
            .value = ui.print("{s:<9}{s:>7}", .{ path, ms }),
            .icon = .network,
            .value_color = if (strong and index != self.selected) .name else null,
        };
    }

    /// The rows in view of a list of `total`, made by `itemAt`.
    fn window(self: *const Tailscale, ui: *kit.Ui, selected: usize, total: usize, comptime itemAt: fn (*const Tailscale, *kit.Ui, usize) kit.ui.ListItem) *kit.ui.Element {
        const rows: kit.ListState = .{ .selected = selected, .rows = visible_rows };
        const first = rows.first(total);
        var items: [visible_rows]kit.ui.ListItem = undefined;
        const shown = @min(visible_rows, total - first);
        for (0..shown) |offset| items[offset] = itemAt(self, ui, first + offset);
        return ui.listWindow(&rows, items[0..shown], total, .{ .scroll_bar = true });
    }

    fn devicesView(self: *const Tailscale, ui: *kit.Ui) void {
        if (self.problemNote(ui)) |note| return ui.add(note);
        var cut: [32]u8 = undefined;
        ui.add(.{
            ui.textf("{s} / {d} Online", .{ kit.fit(self.tailnet.name(), 26, .{}, &cut), self.tailnet.online() }).paddingX(.small),
            self.window(ui, self.selected, self.tailnet.count, deviceItem),
        });
    }

    /// A check as its line shows it: the path and the time, "No Reply", or a dash.
    fn readingText(ui: *kit.Ui, check: ?checks.Check, checking: bool) []const u8 {
        if (checking) return "Checking...";
        const shown = check orelse return "--";
        return switch (shown) {
            .reply => |reply| blk: {
                var time: [16]u8 = undefined;
                break :blk ui.print("{s:<9}{s:>7}", .{ reply.path.label(), checks.writeTime(reply.us, &time) });
            },
            .no_reply => "No Reply",
        };
    }

    /// The last six checks, the newest on the right. Taller bars mean longer times.
    fn drawChart(history: *const History, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        const scale = history.scale();
        const bottom = rect.y + rect.h - 2;
        const left = rect.x + @divTrunc(rect.w - checks.kept * chart_pitch + (chart_pitch - chart_bar_width), 2);
        const empty = checks.kept - history.count;
        for (history.all(), 0..) |check, index| {
            const x = left + @as(i32, @intCast(empty + index)) * chart_pitch;
            const newest = index + 1 == history.count;
            switch (check) {
                .reply => |reply| {
                    const height = checks.barHeight(reply.us, scale, @min(chart_height, rect.h - 2));
                    canvas.fill(.{ .x = x, .y = bottom - height, .w = chart_bar_width, .h = height }, if (newest) theme.highlight else theme.main);
                },
                .no_reply => kit.mono.draw(canvas, x + @divTrunc(chart_bar_width - kit.mono.measure("--"), 2), bottom - kit.mono.cap_height - 2, "--", if (newest) theme.highlight else theme.text),
            }
        }
        canvas.fill(.{ .x = rect.x + 2, .y = bottom + 1, .w = rect.w - 4, .h = 1 }, theme.text);
    }

    fn detailsView(self: *const Tailscale, ui: *kit.Ui) void {
        // What was read before may be about a device that can't be reached anymore.
        if (self.problemNote(ui)) |note| return ui.add(note);
        const device = self.selectedDevice() orelse return;
        const history = &self.extras[self.selected].history;
        var cut: [24]u8 = undefined;
        const name = kit.fit(device.name(), 20, .{}, &cut);
        const checking = device.online and self.isChecking(device);
        // An offline device keeps no live readings.
        const now = if (device.online) history.latest(0) else null;
        const previous = if (device.online) history.latest(1) else null;
        const values = [_][]const u8{ readingText(ui, now, checking), readingText(ui, previous, false) };
        ui.add(.{
            ui.row().paddingX(.small).gap(.medium).children(.{
                ui.text(ui.keepBytes(name)).color(.name),
                ui.text(ui.keepBytes(device.address())).grow().ellipsis(),
                ui.text(if (device.online) "Online" else "Offline").color(if (device.online) .highlight else .text),
            }),
            ui.box().height(1).background(.main),
            ui.descriptionList(&.{ "Now", "Previous" }, ui.keep(values).?, .{ .selected = 0 }).paddingX(.small),
            ui.paint(history, drawChart).grow(),
        });
    }

    fn profileItem(self: *const Tailscale, ui: *kit.Ui, index: usize) kit.ui.ListItem {
        const profile = &self.profiles.profiles[index];
        var name: [24]u8 = undefined;
        return .{ .label = ui.keepBytes(kit.fit(profile.name(), 24, .{}, &name)), .value = if (profile.active) "Active" else "Saved", .icon = .network };
    }

    fn networksView(self: *const Tailscale, ui: *kit.Ui) void {
        const heading = ui.text("Saved on This Device").paddingX(.small);
        if (!self.profiles_loaded) return ui.add(.{ heading, ui.emptyState("Checking Saved Networks...", .{}) });
        if (self.profiles.count == 0) return ui.add(.{ heading, ui.emptyState("There are no saved networks.", .{}) });
        ui.add(.{ heading, self.window(ui, self.selected_profile, self.profiles.count, profileItem) });
    }

    fn hints(self: *const Tailscale) []const kit.widgets.Hint {
        const online = if (self.selectedDevice()) |device| device.online and self.listShows() else false;
        return switch (self.screen) {
            .devices => if (!self.hasNetworks())
                &.{.{ .key = "Esc", .action = "Back" }}
            else if (!self.listShows())
                &.{ .{ .key = "T", .action = "Nets" }, .{ .key = "Esc", .action = "Back" } }
            else if (online)
                &.{ .{ .key = "Ent", .action = "Info" }, .{ .key = "S", .action = "SSH" }, .{ .key = "T", .action = "Nets" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{ .{ .key = "Ent", .action = "Info" }, .{ .key = "T", .action = "Nets" }, .{ .key = "Esc", .action = "Back" } },
            .details => if (online)
                &.{ .{ .key = "P", .action = "Ping" }, .{ .key = "S", .action = "SSH" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{.{ .key = "Esc", .action = "Back" }},
            .networks => if (self.profiles.count == 0)
                &.{.{ .key = "Esc", .action = "Back" }}
            else
                &.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "F/X", .action = "Move" }, .{ .key = "Esc", .action = "Back" } },
            // The question gives its own.
            .confirm => &.{},
        };
    }

    pub fn view(self: *const Tailscale, ui: *kit.Ui) void {
        ui.title(switch (self.screen) {
            .devices => "Tailscale / Devices",
            .details => "Tailscale",
            .networks, .confirm => "Tailscale / Networks",
        });
        ui.hints(self.hints());
        if (self.screen == .devices and self.listShows() and self.tailnet.count > 1) ui.help(&.{.{ .key = "F/X", .action = "Select" }});
        if (self.message) |message| ui.notification(message);
        switch (self.screen) {
            .devices => self.devicesView(ui),
            .details => self.detailsView(ui),
            .networks => self.networksView(ui),
            .confirm => {
                // The question stands over the list it came from.
                self.networksView(ui);
                const target = self.profiles.profiles[self.selected_profile].name();
                if (self.switching) return ui.dialog(ui.print("Switching to {s}...", .{target}), &.{}, &.{});
                ui.confirmation(&self.question);
            },
        }
    }

    /// The whole frame, for the snapshots, which draw Tailscale outside the runtime.
    pub fn render(self: *const Tailscale, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// Puts the app in a state for a documentation picture, with the recorded answers in
    /// "folder": the devices, a device whose path went from relay to direct, or the saved networks.
    pub fn showSample(self: *Tailscale, io: std.Io, folder: []const u8, screen: Screen) void {
        self.init(io, .{ .sample = folder }, null);
        self.refresh();
        switch (screen) {
            .devices => {},
            .details => {
                self.selected = self.tailnet.findName("nas") orelse 0;
                self.screen = .details;
                self.ping();
            },
            .networks, .confirm => {
                self.openNetworks();
                if (self.selected_profile + 1 < self.profiles.count) self.selected_profile += 1;
                if (screen == .confirm) self.confirmSwitch();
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

/// A key held long enough that the keyboard sends it again.
fn repeatedKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true, .repeat = true };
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

/// Real devices, as far as the app knows. No program runs, since nothing answers its requests.
fn startWithDevices(terminal_folder: ?[]const u8) *Tailscale {
    test_app.init(std.testing.io, .none, terminal_folder);
    test_app.applyStatus(.{ .outcome = .exited, .text = nas_offline });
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
    \\  "nodekey:0001": { "DNSName": "laptop.home.example.", "TailscaleIPs": ["100.64.0.2"], "Online": true, "CurAddr": "192.0.2.20:41641" },
    \\  "nodekey:0002": { "DNSName": "nas.home.example.", "TailscaleIPs": ["100.64.0.3"], "Online": false },
    \\  "nodekey:0003": { "DNSName": "pi.home.example.", "TailscaleIPs": ["100.64.0.4"], "Online": false },
    \\  "nodekey:0004": { "DNSName": "phone.home.example.", "TailscaleIPs": ["100.64.0.5"], "Online": true, "Relay": "fra" } } }
;

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
}

fn select(app: *Tailscale, name: []const u8) void {
    while (app.selected > 0) _ = app.handleKey(letterKey('f'));
    const index = app.tailnet.findName(name).?;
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
    try std.testing.expectEqualStrings("Direct", path);
    try std.testing.expectEqualStrings("8 ms", ms);
}

test "the help on Fn+H has the keys that select a device, which the hints leave out" {
    try expectHelp(startInSample(null), "F/X");
}

test "S opens SSH in Terminal for an online device, never for an offline one" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [max_path]u8 = undefined;
    const app = startWithDevices(try fakeTerminal(&directory, &buffer));
    const action = app.handleKey(letterKey('s'));
    try std.testing.expect(std.mem.endsWith(u8, action.open.path, terminal_name));
    try std.testing.expectEqualStrings("ssh 100.64.0.2", action.open.argument.?);
    select(app, "pi");
    try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('s')));
    try std.testing.expectEqualStrings("pi is offline.", app.message.?);
    // In its details too, and P checks nothing.
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('S')));
    _ = app.handleKey(letterKey('p'));
    try std.testing.expectEqual(0, app.extras[app.selected].history.count);
}

test "S opens nothing for a device of the sample, in the list and in its details" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [max_path]u8 = undefined;
    const app = startInSample(try fakeTerminal(&directory, &buffer));
    for ([_]Screen{ .devices, .details }) |screen| {
        try std.testing.expectEqual(screen, app.screen);
        try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('s')));
        try std.testing.expectEqualStrings("SSH doesn't open for a sample.", app.message.?);
        _ = app.handleKey(namedKey(.enter));
    }
}

test "without Terminal beside the app, S says so" {
    const app = startWithDevices("/no/such/folder");
    try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('s')));
    try std.testing.expectEqualStrings("Terminal isn't installed.", app.message.?);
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
    try std.testing.expectEqual(1, app.extras[app.tailnet.findName("laptop").?].history.count);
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
    try std.testing.expectEqualStrings("nas is offline.", app.message.?);
    // The laptop kept its check.
    try std.testing.expectEqual(1, app.extras[app.tailnet.findName("laptop").?].history.count);
}

test "details act on their own device only, and on none while the status is unknown" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [max_path]u8 = undefined;
    const app = startWithDevices(try fakeTerminal(&directory, &buffer));
    _ = app.handleKey(namedKey(.enter));
    // Without a status nobody knows whether the device is still there.
    app.applyStatus(.{ .outcome = .timed_out });
    try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('s')));
    _ = app.handleKey(letterKey('p'));
    try std.testing.expectEqualStrings("Esc", app.hints()[0].key);
    // The details are there again with the next one, also after another name and address.
    app.applyStatus(.{ .outcome = .exited, .text =
        \\{ "BackendState": "Running", "Peer": {
        \\  "nodekey:0001": { "DNSName": "desk.home.example.", "TailscaleIPs": ["100.64.0.9"], "Online": true },
        \\  "nodekey:0004": { "DNSName": "another.home.example.", "TailscaleIPs": ["100.64.0.5"], "Online": true } } }
    });
    try std.testing.expectEqual(Screen.details, app.screen);
    try std.testing.expectEqualStrings("ssh 100.64.0.9", app.handleKey(letterKey('s')).open.argument.?);
    // Another device that took the name is another device.
    app.applyStatus(.{ .outcome = .exited, .text =
        \\{ "BackendState": "Running", "Peer": {
        \\  "nodekey:0007": { "DNSName": "desk.home.example.", "TailscaleIPs": ["100.64.0.7"], "Online": true } } }
    });
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqualStrings("desk isn't here anymore.", app.message.?);
    // The key that was meant for the device that has gone does nothing to the other one.
    try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey('s')));
    try std.testing.expectEqual(null, app.message);
    try std.testing.expectEqualStrings("ssh 100.64.0.7", app.handleKey(letterKey('s')).open.argument.?);
}

/// A program that stands in for tailscale. It writes what it is asked to "calls", and "ended" when nobody stops it.
fn fakeTailscale(directory: *std.testing.TmpDir, buffer: []u8, seconds: []const u8) ![]const u8 {
    const io = std.testing.io;
    var folder_buffer: [max_path]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    var text: [2 * max_path]u8 = undefined;
    try directory.dir.writeFile(io, .{
        .sub_path = "tailscale",
        .data = try std.fmt.bufPrint(&text, "#!/bin/sh\ncd '{s}'\necho \"$*\" >> calls\nsleep {s}\necho \"$*\" >> ended\n", .{ folder, seconds }),
        .flags = .{ .permissions = .executable_file },
    });
    return std.fmt.bufPrint(buffer, "{s}/tailscale", .{folder});
}

/// Waits until the file has the text.
fn expectWritten(directory: *std.testing.TmpDir, name: []const u8, expected: []const u8) !void {
    var buffer: [256]u8 = undefined;
    for (0..2000) |_| {
        const text = directory.dir.readFile(std.testing.io, name, &buffer) catch "";
        if (std.mem.eql(u8, text, expected)) return;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expectEqualStrings(expected, directory.dir.readFile(std.testing.io, name, &buffer) catch "");
}

test "a reading ends with the app, and a switch that was confirmed doesn't" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [max_path]u8 = undefined;
    const app = &test_app;
    app.init(std.testing.io, .command, null);
    app.program = try fakeTailscale(&directory, &path, "1");
    _ = app.start();
    try expectWritten(&directory, "calls", "status --json\n");
    app.close();
    try std.testing.expect(!app.job.isRunning() and app.queued == 0);
    // This one waits behind a reading, and starts as the app ends.
    _ = app.start();
    try expectWritten(&directory, "calls", "status --json\nstatus --json\n");
    app.ask(.with(.switch_to, "c3d4"));
    app.close();
    try expectWritten(&directory, "ended", "switch c3d4\n");
    // Closing again leaves it alone, too.
    app.close();
}

test "P has a place in a full queue, and says when it has none" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [max_path]u8 = undefined;
    const app = &test_app;
    app.init(std.testing.io, .command, null);
    app.program = try fakeTailscale(&directory, &path, "5");
    defer app.close();
    var text: [8192]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&text);
    try writer.writeAll("{\"BackendState\": \"Running\", \"Peer\": {");
    for (10..52) |number| try writer.print("{s}\"key{d}\": {{\"DNSName\": \"d{d}.\", \"TailscaleIPs\": [\"100.64.0.{d}\"], \"Online\": true}}", .{ if (number > 10) "," else "", number, number, number });
    try writer.writeAll("}}");
    app.applyStatus(.{ .outcome = .exited, .text = writer.buffered() });
    // One runs and 36 wait, so the last five aren't checked by themselves.
    try std.testing.expect(app.isChecking(&app.tailnet.devices[36]) and !app.isChecking(&app.tailnet.devices[37]));
    app.selected = 41;
    app.screen = .details;
    _ = app.handleKey(letterKey('p'));
    try std.testing.expect(app.isChecking(app.selectedDevice().?));
    try std.testing.expectEqual(null, app.message);
    app.selected = 40;
    _ = app.handleKey(letterKey('p'));
    try std.testing.expect(!app.isChecking(app.selectedDevice().?));
    try std.testing.expectEqualStrings("Other checks still run. Try later.", app.message.?);
    try std.testing.expect(kit.mono.measure(app.message.?) <= kit.width - 2 * kit.ui.Space.medium.pixels() - 2);
    // The status, the list of networks and a switch still have their places.
    app.ask(.with(.status, ""));
    app.ask(.with(.profiles, ""));
    app.ask(.with(.switch_to, "c3d4"));
    try std.testing.expectEqual(max_queue, app.queued);
    // Nothing is confirmed here, so nothing starts at the end.
    app.queued = 0;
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

test "a held Enter asks before switching but never answers, and a held Esc leaves once" {
    const app = startInSample(null);
    _ = app.handleKey(letterKey('t'));
    _ = app.handleKey(repeatedKey(.down));
    try std.testing.expectEqual(1, app.selected_profile);
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.confirm, app.screen);
    for (0..3) |_| _ = app.handleKey(repeatedKey(.enter));
    try std.testing.expectEqual(Screen.confirm, app.screen);
    try std.testing.expect(!app.switching);
    try std.testing.expectEqualStrings("home.example", app.tailnet.name());
    // A fresh press answers.
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("lab.example", app.tailnet.name());
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.details, app.screen);
    _ = app.handleKey(namedKey(.esc));
    try std.testing.expectEqual(kit.Action.none, app.handleKey(repeatedKey(.esc)));
    try std.testing.expectEqual(Screen.devices, app.screen);
}

test "the question before switching: Z/C move to Cancel, and Enter then switches nothing" {
    const app = startInSample(null);
    _ = app.handleKey(letterKey('t'));
    _ = app.handleKey(letterKey('x'));
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.confirm, app.screen);
    try std.testing.expectEqual(.confirm, app.question.selected);
    _ = app.handleKey(letterKey('z'));
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.networks, app.screen);
    try std.testing.expectEqualStrings("home.example", app.tailnet.name());
    // Asked again, the focus is back on Switch.
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(.confirm, app.question.selected);
}

test "keys held from before the question answer nothing, and keys that leave stay with it" {
    const app = startInSample(null);
    _ = app.handleKey(letterKey('t'));
    _ = app.handleKey(letterKey('x'));
    _ = app.handleKey(namedKey(.enter));
    // The Enter that asked, held and let go, and a held Esc from before.
    _ = app.handleKey(repeatedKey(.enter));
    _ = app.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    _ = app.handleKey(repeatedKey(.esc));
    _ = app.handleKey(letterKey('t'));
    _ = app.handleKey(letterKey('p'));
    try std.testing.expectEqual(Screen.confirm, app.screen);
    try std.testing.expectEqualStrings("home.example", app.tailnet.name());
    // A fresh Esc cancels, with Switch selected.
    try std.testing.expectEqual(.confirm, app.question.selected);
    _ = app.handleKey(namedKey(.esc));
    try std.testing.expectEqual(Screen.networks, app.screen);
    try std.testing.expectEqualStrings("home.example", app.tailnet.name());
}

test "a missing tailscale program, or a status that can't be read, is told" {
    const app = startInSample(null);
    app.applyStatus(.{ .outcome = .missing });
    try std.testing.expectEqual(Problem.missing, app.problem.?);
    app.applyStatus(.{ .outcome = .exited, .code = 1, .text = "", .reason = "failed to connect to local tailscaled" });
    try std.testing.expectEqual(Problem.failed, app.problem.?);
    try std.testing.expectEqualStrings("failed to connect to local tailscaled", app.reason_buffer[0..app.reason_len]);
    app.applyProfiles(.{ .outcome = .missing });
    try std.testing.expectEqualStrings("Tailscale isn't installed.", app.message.?);
    // Without the program, T would have nothing to list.
    app.applyStatus(.{ .outcome = .missing });
    try std.testing.expectEqual(1, app.hints().len);
    try std.testing.expectEqualStrings("Esc", app.hints()[0].key);
    _ = app.handleKey(letterKey('t'));
    try std.testing.expectEqual(Screen.devices, app.screen);
}

test "in the emulator nothing is asked, pinged or switched" {
    const app = &test_app;
    app.init(std.testing.io, .none, "/no/such/folder");
    _ = app.start();
    for ("tspx") |letter| try std.testing.expectEqual(kit.Action.none, app.handleKey(letterKey(letter)));
    _ = app.handleKey(namedKey(.enter));
    app.tick(status_every_ms);
    try std.testing.expectEqual(Screen.devices, app.screen);
    try std.testing.expectEqual(Problem.not_used, app.problem.?);
    try std.testing.expect(!app.job.isRunning() and app.queued == 0);
    try std.testing.expectEqualStrings("Esc", app.hints()[0].key);
    try std.testing.expectEqual(kit.Action.quit, app.handleKey(namedKey(.esc)));
}

test "while a note stands in for the devices, no key acts on them" {
    const app = startInSample("/no/such/folder");
    app.applyStatus(.{ .outcome = .timed_out });
    try std.testing.expectEqualStrings("Time ran out.", app.reason_buffer[0..app.reason_len]);
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.devices, app.screen);
    _ = app.handleKey(letterKey('s'));
    try std.testing.expectEqual(null, app.message);
    try std.testing.expectEqualStrings("T", app.hints()[0].key);
    // T still lists the networks, and offers to open one only when there is one.
    _ = app.handleKey(letterKey('t'));
    try std.testing.expectEqualStrings("Ent", app.hints()[0].key);
    app.applyProfiles(.{ .outcome = .exited, .code = 1 });
    try std.testing.expectEqualStrings("Esc", app.hints()[0].key);
}

test "a long reason is cut, not replaced" {
    const app = startInSample(null);
    const reason = "failed to connect to local tailscaled; it doesn't appear to be running (sudo systemctl start tailscaled ?)";
    app.applyProfiles(.{ .outcome = .exited, .code = 1, .reason = reason });
    try std.testing.expectEqualStrings("Can't list networks: " ++ reason, app.message.?);
    app.say("{s}", .{&@as([300]u8, @splat('x'))});
    try std.testing.expectEqual(app.message_buffer.len, app.message.?.len);
}

test "a list of networks that is read again leaves an open question on its network" {
    const app = startInSample(null);
    _ = app.handleKey(letterKey('t'));
    _ = app.handleKey(letterKey('x'));
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.confirm, app.screen);
    // The answer to T arrives only now, as it can on the device.
    const list = "ID Tailnet Account\ne5f6 club.example c@example.net\na1b2 home.example a@example.com*\nc3d4 lab.example b@example.org\n";
    app.applyProfiles(.{ .outcome = .exited, .text = list });
    try std.testing.expectEqualStrings("lab.example", app.profiles.profiles[app.selected_profile].name());
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("lab.example", app.tailnet.name());
    // A network that is gone takes its question with it.
    _ = app.handleKey(letterKey('t'));
    _ = app.handleKey(letterKey('f'));
    _ = app.handleKey(namedKey(.enter));
    try std.testing.expectEqual(Screen.confirm, app.screen);
    app.applyProfiles(.{ .outcome = .exited, .text = "ID Tailnet Account\nc3d4 lab.example b@example.org*\n" });
    try std.testing.expectEqual(Screen.networks, app.screen);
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
