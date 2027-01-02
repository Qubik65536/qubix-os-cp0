//! Where the sound of an app comes out: from the device's own speaker, or at someone's ears. An app that makes sound louder has to
//! know, as what is right for the small speaker is far too loud in headphones.
//!
//! PipeWire plays on the output that is chosen, but single streams can be on another one. An app can't tell easily which stream is
//! its own. So the speaker counts only when the output that the app plays on and every stream are on the device's own sound chip, and no plug
//! is in it. The plug is a switch of an input device. Nothing here changes a setting. Whatever isn't sure is unknown, and an app takes
//! that like headphones: also a USB sound card, which can be a headset.

const builtin = @import("builtin");
const std = @import("std");
const audio_choice = @import("audio_choice.zig");
const Command = @import("command.zig").Command;
const Dir = std.Io.Dir;

pub const Place = enum {
    unknown,
    speaker,
    /// Headphones with a cable or over Bluetooth, which may also be a speaker.
    ears,
};

/// How often to look whether a plug was put in or pulled out. It takes less than a millisecond.
const jack_ms = 100;
/// How often to ask PipeWire again while something plays. Someone can connect headphones in the middle of it. On the device the
/// answer comes after 110 ms, half of which is work for one of its four cores.
const ask_ms = 500;
/// Without an answer for so long the question is given up.
const answer_ms = 2000;
/// An answer that it is the speaker counts for so long since its question: until the next one, and 400 ms for that. A late answer
/// must not leave headphones loud, and on a busy device a voice that is too quiet for a moment does no harm.
const speaker_ms = ask_ms + 400;

/// How PipeWire names the output of the device's own sound chip, which has the speaker and the plug. HDMI is on another chip.
const own_output = "alsa_output.platform-sound.";
/// The number of an output for a stream that isn't connected to one yet.
const no_output = "4294967295";
/// The chosen output, all outputs, and all streams, with a line between them.
const question = "pactl get-default-sink && echo - && pactl list short sinks && echo - && pactl list short sink-inputs";

/// Whether an output with this name is among those of the answer.
fn isListed(outputs: []const u8, name: []const u8) bool {
    var lines = std.mem.tokenizeScalar(u8, outputs, '\n');
    while (lines.next()) |line| {
        var words = std.mem.splitScalar(u8, line, '\t');
        _ = words.first();
        if (std.mem.eql(u8, words.next() orelse continue, name)) return true;
    }
    return false;
}

const Sink = enum {
    unknown,
    own,
    bluetooth,

    fn parse(name: []const u8) Sink {
        if (std.mem.startsWith(u8, name, "bluez_output.")) return .bluetooth;
        return if (std.mem.startsWith(u8, name, own_output)) .own else .unknown;
    }

    /// Where the sound goes by the answer to the question. `wanted` is the output that the app names to its player. When it is
    /// away, PipeWire takes the default.
    fn of(answer: []const u8, wanted: ?[]const u8) Sink {
        var parts = std.mem.splitSequence(u8, answer, "\n-\n");
        const default = parts.first();
        const listed = parts.next() orelse "";
        const chosen: Sink = .parse(if (wanted) |name| (if (isListed(listed, name)) name else default) else default);
        if (chosen != .own) return chosen;
        // An output has its number, its name and more, with tabs in between.
        var outputs = std.mem.tokenizeScalar(u8, listed, '\n');
        const own = while (outputs.next()) |line| {
            var words = std.mem.splitScalar(u8, line, '\t');
            const number = words.first();
            if (parse(words.next() orelse return .unknown) == .own) break number;
        } else return .unknown;
        // A stream has its number and that of its output.
        var streams = std.mem.tokenizeScalar(u8, parts.next() orelse return .unknown, '\n');
        while (streams.next()) |line| {
            var words = std.mem.splitScalar(u8, line, '\t');
            _ = words.first();
            const output = words.next() orelse return .unknown;
            if (!std.mem.eql(u8, output, own) and !std.mem.eql(u8, output, no_output)) return .unknown;
        }
        return .own;
    }
};

/// The input device of the plug, such as event4, by the name that Linux gives it: "ES8389-Audio Headphones".
fn findJack(io: std.Io, classes: []const u8, buffer: *[32]u8) ?[]const u8 {
    var directory = Dir.cwd().openDir(io, classes, .{ .iterate = true }) catch return null;
    defer directory.close(io);
    var entries = directory.iterate();
    while (entries.next(io) catch null) |entry| {
        if (!std.mem.startsWith(u8, entry.name, "event") or entry.name.len > buffer.len) continue;
        var path: [64]u8 = undefined;
        var name: [80]u8 = undefined;
        const text = directory.readFile(io, std.fmt.bufPrint(&path, "{s}/device/name", .{entry.name}) catch continue, &name) catch continue;
        if (!std.mem.endsWith(u8, std.mem.trimEnd(u8, text, "\n"), " Headphones")) continue;
        @memcpy(buffer[0..entry.name.len], entry.name);
        return buffer[0..entry.name.len];
    }
    return null;
}

/// Whether headphones are in the plug. Null when that can't be read.
pub fn hasHeadphones(io: std.Io) ?bool {
    if (builtin.os.tag != .linux) return null;
    var buffer: [32]u8 = undefined;
    const name = findJack(io, "/sys/class/input", &buffer) orelse return null;
    var path: [48]u8 = undefined;
    const file = Dir.cwd().openFile(io, std.fmt.bufPrint(&path, "/dev/input/{s}", .{name}) catch return null, .{}) catch return null;
    defer file.close(io);
    const linux = std.os.linux;
    // EVIOCGSW and SW_HEADPHONE_INSERT of input.h: the state of the switches, and which one it is.
    var switches: [8]u8 = @splat(0);
    const request = linux.IOCTL.IOR('E', 0x1B, [8]u8);
    if (linux.errno(linux.ioctl(file.handle, request, @intFromPtr(&switches))) != .SUCCESS) return null;
    return switches[0] & (1 << 2) != 0;
}

pub const Route = struct {
    io: std.Io,
    /// False in an emulator, which has another speaker.
    may_look: bool = false,
    /// The question, as the arguments of sh. The tests ask something else.
    question: []const u8 = question,
    /// What the app has chosen for its sound. It stays over `look` and `close`.
    picked: audio_choice.Picked = .{},
    sink: Sink = .unknown,
    has_headphones: ?bool = null,
    asking: ?Command = null,
    /// Since the last question.
    asked_ms: u32 = 0,
    /// Since the question that the last answer was for.
    known_ms: u32 = 0,
    jack_age_ms: u32 = 0,
    answer: [4096]u8 = undefined,
    length: usize = 0,

    pub fn place(self: *const Route) Place {
        return switch (self.sink) {
            .unknown => .unknown,
            .bluetooth => .ears,
            .own => if (self.has_headphones orelse return .unknown) .ears else if (self.known_ms > speaker_ms) .unknown else .speaker,
        };
    }

    fn ask(self: *Route) void {
        self.asked_ms = 0;
        self.length = 0;
        self.asking = Command.start(self.io, &.{ "sh", "-c", self.question }, .{}) catch null;
        if (self.asking == null) self.sink = .unknown;
    }

    fn giveUp(self: *Route) void {
        if (self.asking) |*command| command.stop();
        self.asking = null;
        self.sink = .unknown;
    }

    /// Looks for the place, as before something plays. The answer comes over the next ticks, and until then it is unknown. After
    /// that every tick follows it, until close.
    pub fn look(self: *Route) void {
        self.close();
        if (!self.may_look) return;
        self.has_headphones = hasHeadphones(self.io);
        self.ask();
    }

    /// Takes what the programs have said so far. What was true before stays until they are done, but the speaker not for long.
    fn listen(self: *Route) void {
        const command = if (self.asking) |*running| running else return;
        while (self.length < self.answer.len) {
            const count = command.read(self.answer[self.length..]) catch {
                // The programs may go on after their last word, and then the time for the answer counts.
                const code = command.ended() orelse break;
                self.asking = null;
                self.known_ms = self.asked_ms;
                self.sink = if (code == 0) .of(self.answer[0..self.length], self.picked.target(.output)) else .unknown;
                return;
            };
            if (count == 0) break;
            self.length += count;
        }
        if (self.asked_ms >= answer_ms or self.length == self.answer.len) self.giveUp();
    }

    pub fn tick(self: *Route, elapsed_ms: u32) void {
        if (!self.may_look) return;
        self.asked_ms +|= elapsed_ms;
        self.known_ms +|= elapsed_ms;
        self.listen();
        if (self.asking == null and self.asked_ms >= ask_ms) self.ask();
        self.jack_age_ms +|= elapsed_ms;
        if (self.jack_age_ms < jack_ms) return;
        self.jack_age_ms = 0;
        self.has_headphones = hasHeadphones(self.io);
    }

    /// Forgets the place.
    pub fn close(self: *Route) void {
        if (self.asking) |*command| command.stop();
        self.* = .{ .io = self.io, .may_look = self.may_look, .question = self.question, .picked = self.picked };
    }
};

test "only the device's own output without headphones is the speaker" {
    try std.testing.expectEqual(Sink.own, Sink.parse("alsa_output.platform-sound.stereo-fallback"));
    // Another sound card can be a headset.
    for ([_][]const u8{ "", "alsa_output.platform-3f902000.hdmi.hdmi-stereo", "alsa_output.usb-Generic_USB_Audio-00.analog-stereo", "alsa_output.platform-sound-2.stereo-fallback" }) |name| {
        try std.testing.expectEqual(Sink.unknown, Sink.parse(name));
    }
    try std.testing.expectEqual(Sink.bluetooth, Sink.parse("bluez_output.02_00_00_00_00_01.1"));
    var route: Route = .{ .io = std.testing.io };
    try std.testing.expectEqual(Place.unknown, route.place());
    route.sink = .own;
    try std.testing.expectEqual(Place.unknown, route.place());
    route.has_headphones = false;
    try std.testing.expectEqual(Place.speaker, route.place());
    route.has_headphones = true;
    try std.testing.expectEqual(Place.ears, route.place());
    route = .{ .io = std.testing.io, .sink = .bluetooth };
    try std.testing.expectEqual(Place.ears, route.place());
    // Nothing is asked where it isn't allowed, and nothing old counts.
    route.look();
    try std.testing.expect(route.asking == null and route.place() == .unknown);
}

test "the plug is found by its name" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPathFile(io, ".", &path_buffer)];
    var buffer: [32]u8 = undefined;
    for ([_][2][]const u8{ .{ "event1", "vc4-hdmi HDMI Jack\n" }, .{ "event3", "tca8418c\n" }, .{ "mice", "ES8389-Audio Headphones\n" } }) |device| {
        var name: [40]u8 = undefined;
        const folder = try std.fmt.bufPrint(&name, "{s}/device", .{device[0]});
        try directory.dir.createDirPath(io, folder);
        var file: [48]u8 = undefined;
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&file, "{s}/name", .{folder}), .data = device[1] });
    }
    try std.testing.expectEqual(null, findJack(io, path, &buffer));
    try directory.dir.writeFile(io, .{ .sub_path = "event3/device/name", .data = "ES8389-Audio Headphones\n" });
    try std.testing.expectEqualStrings("event3", findJack(io, path, &buffer).?);
    try std.testing.expectEqual(null, findJack(io, "/no/such/folder", &buffer));
}

test "one stream on another output is enough to be unsure" {
    const outputs = "57\talsa_output.platform-sound.stereo-fallback\tPipeWire\ts32le 2ch 48000Hz\tRUNNING\n80\tbluez_output.02_00_00_00_00_01.1\tPipeWire\ts16le 2ch 48000Hz\tRUNNING\n";
    const own = "alsa_output.platform-sound.stereo-fallback\n-\n" ++ outputs ++ "-\n";
    for ([_]struct { []const u8, Sink }{
        .{ own, .own },
        .{ own ++ "90\t57\t89\tPipeWire\ts16le 1ch 8000Hz\n", .own },
        .{ own ++ "90\t57\t89\tPipeWire\ts16le 1ch 8000Hz\n91\t4294967295\t90\tPipeWire\ts16le 1ch 8000Hz\n", .own },
        .{ own ++ "90\t57\t89\tPipeWire\ts16le 1ch 8000Hz\n91\t80\t90\tPipeWire\ts16le 1ch 8000Hz\n", .unknown },
        .{ own ++ "90\n", .unknown },
        .{ "bluez_output.02_00_00_00_00_01.1\n-\n" ++ outputs ++ "-\n90\t57\t89\n", .bluetooth },
        .{ "alsa_output.usb-Generic_USB_Audio-00.analog-stereo\n-\n" ++ outputs ++ "-\n", .unknown },
        // Cut short, or no such output.
        .{ "alsa_output.platform-sound.stereo-fallback\n", .unknown },
        .{ "alsa_output.platform-sound.stereo-fallback\n-\n" ++ outputs, .unknown },
        .{ "alsa_output.platform-sound.stereo-fallback\n-\n-\n", .unknown },
        .{ "", .unknown },
    }) |case| try std.testing.expectEqual(case[1], Sink.of(case[0], null));
}

test "an app that names its output is where that is, and not at the default" {
    const outputs = "57\talsa_output.platform-sound.stereo-fallback\tPipeWire\n80\tbluez_output.02_00_00_00_00_01.1\tPipeWire\n81\talsa_output.usb-DAC-00.analog-stereo\tPipeWire\n";
    const own = audio_choice.own_output ++ "\n-\n" ++ outputs ++ "-\n";
    const bluetooth = "bluez_output.02_00_00_00_00_01.1\n-\n" ++ outputs ++ "-\n";
    for ([_]struct { []const u8, []const u8, Sink }{
        // Headphones are connected, and the app stays on the speaker.
        .{ bluetooth, audio_choice.own_output, .own },
        .{ bluetooth ++ "90\t57\t89\n", audio_choice.own_output, .own },
        // Something else plays in them. Nobody can tell which stream is ours.
        .{ bluetooth ++ "90\t57\t89\n91\t80\t90\n", audio_choice.own_output, .unknown },
        .{ own, "bluez_output.02_00_00_00_00_01.1", .bluetooth },
        .{ own, "alsa_output.usb-DAC-00.analog-stereo", .unknown },
        // One that is away leaves the sound at the default.
        .{ own, "bluez_output.02_00_00_00_00_02.1", .own },
        .{ bluetooth, "alsa_output.usb-Gone-00.analog-stereo", .bluetooth },
        .{ bluetooth, "bluez_output", .bluetooth },
    }) |case| try std.testing.expectEqual(case[2], Sink.of(case[0], case[1]));
    var route: Route = .{ .io = std.testing.io, .picked = .{ .app = .speaker } };
    route.look();
    route.close();
    try std.testing.expectEqualStrings(audio_choice.own_output, route.picked.target(.output).?);
}

/// Ticks until the output is the expected one.
fn follow(route: *Route, expected: Sink) !void {
    for (0..400) |_| {
        if (route.sink == expected) return;
        route.tick(20);
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.NotFollowed;
}

test "the speaker counts for less than a second when no new answer comes, or a late one" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    // No answer at all. The ticks say how much time has passed.
    var route: Route = .{ .io = std.testing.io, .may_look = true, .question = "exec sleep 9", .sink = .own, .has_headphones = false };
    defer route.close();
    var passed: u32 = 0;
    while (route.place() == .speaker) : (passed += 20) {
        route.tick(20);
        route.has_headphones = false;
        try std.testing.expect(passed < 1000);
    }
    try std.testing.expectEqual(.unknown, route.place());
    try std.testing.expect(route.asking != null and passed > ask_ms and passed <= speaker_ms + 20);
    // A plug still counts for more than what PipeWire said.
    route.has_headphones = true;
    try std.testing.expectEqual(.ears, route.place());
    // An answer is as old as its question.
    for ([_]u32{ 100, speaker_ms + 20 }, [_]Place{ .speaker, .unknown }) |late_ms, expected| {
        route.giveUp();
        route.question = "printf 'alsa_output.platform-sound.x\n-\n57\talsa_output.platform-sound.x\n-\n'";
        route.ask();
        route.asked_ms = late_ms;
        for (0..1000) |_| {
            route.listen();
            if (route.asking == null) break;
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        route.has_headphones = false;
        try std.testing.expectEqual(Sink.own, route.sink);
        try std.testing.expectEqual(expected, route.place());
    }
}

test "an output that changes while something plays is noticed, and so is an answer that fails" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPathFile(io, ".", &path_buffer)];
    var words: [std.fs.max_path_bytes + 20]u8 = undefined;
    var route: Route = .{ .io = io, .may_look = true, .question = try std.fmt.bufPrint(&words, "cat '{s}/answer'", .{path}) };
    defer route.close();
    const own = "alsa_output.platform-sound.stereo-fallback\n-\n57\talsa_output.platform-sound.stereo-fallback\n-\n";
    try directory.dir.writeFile(io, .{ .sub_path = "answer", .data = own });
    route.look();
    try std.testing.expectEqual(Sink.unknown, route.sink);
    try follow(&route, .own);
    // Only the stream moves, and the chosen output stays.
    try directory.dir.writeFile(io, .{ .sub_path = "answer", .data = own ++ "90\t80\t89\n" });
    try follow(&route, .unknown);
    try directory.dir.writeFile(io, .{ .sub_path = "answer", .data = own });
    try follow(&route, .own);
    try directory.dir.writeFile(io, .{ .sub_path = "answer", .data = "bluez_output.02_00_00_00_00_01.1\n-\n-\n" });
    try follow(&route, .bluetooth);
    try directory.dir.writeFile(io, .{ .sub_path = "answer", .data = own });
    try follow(&route, .own);
    try directory.dir.deleteFile(io, "answer");
    try follow(&route, .unknown);
    // One that never answers, and one that closes its output and stays.
    for ([_][]const u8{ "exec sleep 9", "exec >&-; exec sleep 9" }) |stuck| {
        route.giveUp();
        route.question = stuck;
        route.ask();
        route.sink = .own;
        const start = std.Io.Clock.awake.now(io).toMilliseconds();
        try follow(&route, .unknown);
        try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - start < 5000);
    }
}
