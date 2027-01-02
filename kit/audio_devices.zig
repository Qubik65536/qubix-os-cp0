//! The outputs and microphones that are there now, and the change to another one: the work behind audio_choice.zig.
//!
//! PipeWire's pactl lists the devices and sets the default, which the sound of every app follows that names no other. wpctl takes a
//! default back, and then PipeWire chooses by itself. It keeps a default over a restart, and while the device is away.
//!
//! The speaker and the jack are one output for PipeWire, and both microphones are one input. Which of them is on is a matter of the
//! sound chip. When a plug goes in, the driver of the CardputerZero turns the speaker off and **changes to the microphone of the
//! plug**, whether it has one or not (docs/3-changing-qubix-os/5-hardware.md). So Qubix OS puts the microphone back: see
//! `LineKeeper`, which audio.zig uses for each recording.

const std = @import("std");
const audio_choice = @import("audio_choice.zig");
const audio_route = @import("audio_route.zig");
const command = @import("command.zig");

const Choice = audio_choice.Choice;
const Present = audio_choice.Present;
const Side = audio_choice.Side;

/// How often to look for a plug. It takes less than a millisecond.
const jack_ms = 100;
/// How often to ask PipeWire again while a page shows what is there. On the device the answer takes 0.1 to 0.5 seconds.
const list_ms = 3000;
/// How often to look whether a program has ended.
const poll_ms = 50;
const answer_ms = 5000;

/// The defaults, and the names and descriptions of all outputs and inputs, as `Present.parse` reads them. Without the rest it stays short.
const list_script = "export LC_ALL=C.UTF-8; { pactl info && pactl list sinks && echo - && pactl list sources && echo -; } | grep -E '^(-|Default (Sink|Source):|[[:space:]](Name|Description):)'";

/// The sound chip's control for each half of the input. The driver sets the same ones when a plug goes in or out. The card has a
/// number that can change, and this name.
const mixer = "amixer -q -c ES8389Audio cset \"name='PGAL Select'\" \"Line $1P\" && amixer -q -c ES8389Audio cset \"name='PGAR Select'\" \"Line $1N\"";

fn lineNumber(line: audio_choice.Line) []const u8 {
    return if (line == .built_in) "1" else "2";
}

/// Keeps the wanted microphone of the sound chip on while something records. Where there is no such chip it does nothing, and where
/// the change fails the recording goes on with what the driver chose.
pub const LineKeeper = struct {
    io: std.Io,
    picked: audio_choice.Picked,
    /// Whether a plug is in, or null where there is no jack. The tests have one of their own.
    jack: *const fn (std.Io) ?bool = audio_route.hasHeadphones,
    plug: ?bool = null,
    /// The plug has moved, and amixer hasn't been started since.
    is_due: bool = false,
    running: ?command.Command = null,
    age_ms: u32 = 0,

    fn set(self: *LineKeeper) void {
        self.is_due = false;
        self.running = command.Command.start(self.io, &.{ "sh", "-c", mixer, "sh", lineNumber(self.picked.line(self.plug)) }, .{ .output = false }) catch |err| {
            std.log.info("can't choose the microphone: {t}", .{err});
            return;
        };
    }

    /// Before the recording. Also without a plug, as the chip can still have the microphone of a plug that was in when the device
    /// was turned off.
    pub fn begin(self: *LineKeeper) void {
        self.plug = self.jack(self.io);
        if (self.plug != null) self.set();
    }

    /// The driver has changed the microphone by the time that Linux reports the plug, so what is set after that stays.
    pub fn tick(self: *LineKeeper, elapsed_ms: u32) void {
        if (self.plug == null) return;
        if (self.running) |*running| if (running.ended()) |code| {
            if (code != 0) std.log.info("amixer ended with {d}: the microphone stays as the driver set it", .{code});
            self.running = null;
        };
        self.age_ms +|= elapsed_ms;
        if (self.age_ms >= jack_ms) {
            self.age_ms = 0;
            const now = self.jack(self.io) orelse return;
            if (now != self.plug.?) {
                self.plug = now;
                self.is_due = true;
            }
        }
        if (self.is_due and self.running == null) self.set();
    }

    /// The last change is still carried out, as it takes only a moment.
    pub fn end(self: *LineKeeper) void {
        if (self.running) |*running| running.leave();
        self.running = null;
    }
};

/// The devices that are there, kept up to date while a page shows them.
pub const Devices = struct {
    /// Null where nothing may be asked, as in the emulator. Then `present` is what the page made up.
    io: ?std.Io = null,
    present: Present = .{},
    /// An answer has come, or none will.
    has_looked: bool = false,
    /// Why nothing is known, or why the last change didn't work, for the screen.
    problem: ?[]const u8 = null,
    jack: *const fn (std.Io) ?bool = audio_route.hasHeadphones,
    /// The programs. The tests name scripts of their own.
    pactl_list: []const u8 = list_script,
    listing: ?command.Job = null,
    setting: ?command.Job = null,
    output: [8192]u8 = undefined,
    said: [256]u8 = undefined,
    list_age_ms: u32 = list_ms,
    jack_age_ms: u32 = jack_ms,

    const no_answer = "PipeWire doesn't answer.";
    const refused = "PipeWire didn't take the change.";

    /// Asks now, as when a page opens. The answer comes with a later tick.
    pub fn look(self: *Devices) void {
        self.list_age_ms = list_ms;
        self.jack_age_ms = jack_ms;
    }

    fn takeList(self: *Devices, job: *const command.Job) void {
        self.has_looked = true;
        const plug = self.present.plug;
        if (if (job.outcome == .exited) Present.parse(job.output()) else null) |present| {
            self.present = present;
            self.present.plug = plug;
            if (self.problem) |problem| if (problem.ptr == no_answer.ptr) {
                self.problem = null;
            };
        } else if (self.problem == null) self.problem = no_answer;
    }

    pub fn tickInterval(self: *const Devices) ?u32 {
        if (self.io == null) return null;
        return if (self.listing != null or self.setting != null) poll_ms else jack_ms;
    }

    /// Whether a change is on its way. A page that closes goes on until it has ended.
    pub fn isSetting(self: *const Devices) bool {
        return self.setting != null;
    }

    /// Takes what the programs have said. `is_shown` says that somebody looks at it, so that it has to be new.
    pub fn tick(self: *Devices, elapsed_ms: u32, is_shown: bool) void {
        const io = self.io orelse return;
        if (self.setting) |*job| if (job.finished()) {
            if (job.outcome != .exited or job.code != 0) {
                std.log.info("the default of the sound wasn't set: {t} {d}, {s}", .{ job.outcome, job.code, job.reason() });
                self.problem = refused;
            }
            self.setting = null;
            // What PipeWire uses now.
            self.list_age_ms = list_ms;
        };
        if (self.listing) |*job| if (job.finished()) {
            self.takeList(job);
            self.listing = null;
        };
        if (!is_shown) return;
        self.jack_age_ms +|= elapsed_ms;
        if (self.jack_age_ms >= jack_ms) {
            self.jack_age_ms = 0;
            self.present.plug = self.jack(io);
        }
        self.list_age_ms +|= elapsed_ms;
        if (self.list_age_ms < list_ms or self.listing != null) return;
        self.list_age_ms = 0;
        self.listing = .init(io, &self.output);
        _ = self.listing.?.start(&.{ "sh", "-c", self.pactl_list }, answer_ms);
    }

    /// Makes a choice the default of PipeWire. For the sound chip it also turns on the right microphone now, for the apps that
    /// don't belong to Qubix OS, until the plug moves. PipeWire remembers every default that it ever got, and goes back to the last
    /// one when one is away. So the old ones are cleared first, and then Automatic decides. A newer change takes the place of one that is on its way.
    pub fn setDefault(self: *Devices, side: Side, choice: *const Choice) void {
        const io = self.io orelse return;
        self.problem = null;
        if (self.setting) |*job| job.cancel();
        // What it says is from before the change.
        const present = if (side == .output) &self.present.outputs else &self.present.inputs;
        present.default = null;
        const name = switch (choice.*) {
            .automatic, .system => "",
            .device => |*device| device.name(),
            else => if (present.own) |*own| own.name() else if (side == .output) audio_choice.own_output else audio_choice.own_input,
        };
        // The numbers of wpctl for the default output and input.
        const script = switch (side) {
            .output => "wpctl clear-default 0 && { [ -z \"$2\" ] || pactl set-default-sink \"$2\"; }",
            .input => "wpctl clear-default 1 && { [ -z \"$2\" ] || pactl set-default-source \"$2\"; }; code=$?; [ -n \"$1\" ] && { " ++ mixer ++ "; }; exit $code",
        };
        const picked: audio_choice.Picked = .{ .system = choice.* };
        const line = if (self.present.plug) |plug| lineNumber(picked.line(plug)) else "";
        self.setting = .init(io, &self.said);
        _ = self.setting.?.start(&.{ "sh", "-c", script, "sh", line, name }, answer_ms);
    }

    /// Stops asking. A change that is on its way is carried out.
    pub fn close(self: *Devices) void {
        if (self.listing) |*job| job.cancel();
        self.listing = null;
        if (self.setting) |*job| if (job.command) |*running| running.leave();
        self.setting = null;
    }
};

/// A folder with stand-ins for the programs, which write down their words. Nothing else on the way reaches a sound card.
pub const TestPrograms = struct {
    directory: std.testing.TmpDir,
    path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined,
    variable: [std.Io.Dir.max_path_bytes + 40]u8 = undefined,
    variables: [1:null]?[*:0]const u8 = .{null},
    threaded: std.Io.Threaded = undefined,
    /// How much of what they said was looked at.
    taken: usize = 0,

    /// Sets up in place, as its folder and its environment point into it. `pactl` is what that program does after it has written
    /// down its words, and `amixer` the same.
    pub fn init(self: *TestPrograms, pactl: []const u8, amixer: []const u8) !void {
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        for ([_][]const u8{ "pactl", "amixer", "wpctl", "parec", "pacat", "paplay" }) |name| {
            var text: [1024]u8 = undefined;
            const script = try std.fmt.bufPrint(&text, "#!/bin/sh\nprintf '%s;' \"${{0##*/}}\" \"$@\" >> \"${{0%/*}}/said\"\necho >> \"${{0%/*}}/said\"\n{s}\n", .{
                if (std.mem.eql(u8, name, "pactl")) pactl else if (std.mem.eql(u8, name, "amixer")) amixer else if (name[0] == 'p') "exec sleep 9" else "",
            });
            try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = script, .flags = .{ .permissions = .executable_file } });
        }
        const folder = self.path_buffer[0..try self.directory.dir.realPathFile(std.testing.io, ".", &self.path_buffer)];
        self.variables[0] = try std.fmt.bufPrintSentinel(&self.variable, "PATH={s}:/usr/bin:/bin", .{folder}, 0);
        self.threaded = .init(std.testing.allocator, .{ .environ = .{ .block = .{ .slice = &self.variables } } });
    }

    pub fn deinit(self: *TestPrograms) void {
        self.threaded.deinit();
        self.directory.cleanup();
    }

    pub fn io(self: *TestPrograms) std.Io {
        return self.threaded.io();
    }

    fn readSaid(self: *TestPrograms, buffer: []u8) []const u8 {
        const all = self.directory.dir.readFile(std.testing.io, "said", buffer) catch "";
        // A line that is still being written doesn't count.
        return all[self.taken..@max(self.taken, if (std.mem.lastIndexOfScalar(u8, all, '\n')) |end| end + 1 else 0)];
    }

    /// Waits until the programs have said a line, and takes all up to it.
    pub fn expectSaid(self: *TestPrograms, line: []const u8) !void {
        var buffer: [8192]u8 = undefined;
        for (0..1000) |_| {
            const said = self.readSaid(&buffer);
            var lines = std.mem.splitScalar(u8, said, '\n');
            while (lines.next()) |each| if (std.mem.eql(u8, each, line)) {
                self.taken += lines.index orelse said.len;
                return;
            };
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        std.debug.print("expected {s}, and it was {s}\n", .{ line, self.readSaid(&buffer) });
        return error.NotSaid;
    }

    /// Takes all that was said until now.
    fn forget(self: *TestPrograms) void {
        var buffer: [8192]u8 = undefined;
        self.taken += self.readSaid(&buffer).len;
    }

    fn expectSilence(self: *TestPrograms) !void {
        var buffer: [8192]u8 = undefined;
        try std.testing.io.sleep(.fromMilliseconds(60), .awake);
        try std.testing.expectEqualStrings("", self.readSaid(&buffer));
    }
};

/// The jack of the tests.
pub var test_plug: ?bool = null;
pub fn testJack(_: std.Io) ?bool {
    return test_plug;
}

const test_right = "amixer;-q;-c;ES8389Audio;cset;name='PGAR Select';Line 1N;";
const test_right_headset = "amixer;-q;-c;ES8389Audio;cset;name='PGAR Select';Line 2N;";

/// Ticks until amixer has ended.
fn settle(keeper: *LineKeeper) !void {
    for (0..1000) |_| {
        keeper.tick(20);
        if (keeper.running == null and !keeper.is_due) return;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.NotEnded;
}

test "earphones that are plugged in during a recording leave the built-in microphone on" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var programs: TestPrograms = undefined;
    try programs.init("", "");
    defer programs.deinit();
    test_plug = false;
    var keeper: LineKeeper = .{ .io = programs.io(), .picked = .{}, .jack = testJack };
    defer keeper.end();
    keeper.begin();
    try programs.expectSaid("amixer;-q;-c;ES8389Audio;cset;name='PGAL Select';Line 1P;");
    try settle(&keeper);
    programs.forget();
    // While nothing moves, nothing is set.
    for (0..20) |_| keeper.tick(100);
    try programs.expectSilence();
    // The driver has changed to the microphone of the plug, and it is changed back.
    test_plug = true;
    keeper.tick(100);
    try programs.expectSaid(test_right);
    try settle(&keeper);
    // Who wants the microphone of the headset gets it only while a plug is in.
    keeper.picked = .{ .system = .headset };
    test_plug = false;
    keeper.tick(100);
    try programs.expectSaid(test_right);
    try settle(&keeper);
    test_plug = true;
    keeper.tick(100);
    try programs.expectSaid(test_right_headset);
}

test "a plug that moves while amixer runs is set after it, and without a jack nothing is" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var programs: TestPrograms = undefined;
    // It is refused, which is no reason to stop.
    try programs.init("", "sleep 0.1; exit 1");
    defer programs.deinit();
    test_plug = true;
    var keeper: LineKeeper = .{ .io = programs.io(), .picked = .{}, .jack = testJack };
    defer keeper.end();
    keeper.begin();
    test_plug = false;
    keeper.tick(100);
    try std.testing.expect(keeper.is_due and keeper.running != null);
    try settle(&keeper);
    try std.testing.expect(!keeper.is_due);
    programs.forget();
    test_plug = null;
    var none: LineKeeper = .{ .io = programs.io(), .picked = .{ .app = .headset }, .jack = testJack };
    none.begin();
    for (0..5) |_| none.tick(100);
    none.end();
    try programs.expectSilence();
}

const test_list =
    \\case "$*" in
    \\info) printf 'Server Name: PulseAudio (on PipeWire)\nDefault Sink: alsa_output.platform-sound.analog\nDefault Source: alsa_input.usb-Headset-00.mono\n' ;;
    \\'list sinks') printf 'Sink #57\n\tState: IDLE\n\tName: alsa_output.platform-sound.analog\n\tDescription: Built-in\n\tProperties:\n\t\tdevice.name = "x"\n' ;;
    \\'list sources') printf 'Source #58\n\tName: alsa_input.usb-Headset-00.mono\n\tDescription: USB Headset\n' ;;
    \\esac
;

/// Ticks until nothing is on its way.
fn finish(devices: *Devices) !void {
    for (0..1000) |_| {
        devices.tick(10, true);
        if (devices.listing == null and devices.setting == null) return;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.NotEnded;
}

test "what is there is asked for, and a choice becomes the default" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var programs: TestPrograms = undefined;
    try programs.init(test_list, "");
    defer programs.deinit();
    test_plug = true;
    var devices: Devices = .{ .io = programs.io(), .jack = testJack };
    defer devices.close();
    try std.testing.expect(!devices.has_looked);
    try finish(&devices);
    try std.testing.expect(devices.has_looked and devices.problem == null and devices.present.plug.?);
    try std.testing.expectEqualStrings("USB Headset", devices.present.inputs.devices[0].label());
    try std.testing.expect(devices.present.inputs.default.?.kind() == .usb and devices.present.outputs.default.?.kind() == .own);
    const headset: Choice = .{ .device = devices.present.inputs.devices[0] };
    devices.setDefault(.input, &headset);
    try programs.expectSaid("pactl;set-default-source;alsa_input.usb-Headset-00.mono;");
    try finish(&devices);
    // The sound chip has the name that PipeWire gave it here, and the one that is usual where it gave none.
    devices.setDefault(.output, &.speaker);
    try programs.expectSaid("pactl;set-default-sink;alsa_output.platform-sound.analog;");
    try finish(&devices);
    devices.setDefault(.input, &.built_in);
    try programs.expectSaid("pactl;set-default-source;" ++ audio_choice.own_input ++ ";");
    try programs.expectSaid(test_right);
    devices.setDefault(.input, &.headset);
    try programs.expectSaid(test_right_headset);
    try finish(&devices);
    devices.setDefault(.input, &.automatic);
    try programs.expectSaid("wpctl;clear-default;1;");
    try programs.expectSaid(test_right);
    try finish(&devices);
    devices.setDefault(.output, &.automatic);
    try programs.expectSaid("wpctl;clear-default;0;");
    try finish(&devices);
    try std.testing.expectEqual(null, devices.problem);
}

test "a PipeWire that refuses or doesn't answer is said, and nothing is taken for away" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var programs: TestPrograms = undefined;
    try programs.init("exit 1", "");
    defer programs.deinit();
    test_plug = null;
    var devices: Devices = .{ .io = programs.io(), .jack = testJack };
    defer devices.close();
    devices.present.outputs.add("bluez_output.02_00_00_00_00_01.1", "Studio Headphones");
    try finish(&devices);
    try std.testing.expectEqualStrings("PipeWire doesn't answer.", devices.problem.?);
    try std.testing.expectEqual(1, devices.present.outputs.count);
    devices.setDefault(.output, &.speaker);
    try finish(&devices);
    try std.testing.expectEqualStrings("PipeWire didn't take the change.", devices.problem.?);
    // The emulator asks nobody.
    var sample: Devices = .{};
    sample.look();
    sample.tick(5000, true);
    sample.setDefault(.output, &.speaker);
    try std.testing.expect(sample.tickInterval() == null and sample.listing == null and sample.setting == null);
}
