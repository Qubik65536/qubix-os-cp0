//! The Sub-GHz listener: signal strength on six channels of the CC1101 cap, a 30-second scope
//! and a log of bursts. It only receives.
//!
//! QUBIX_RADIO names a recording to play instead of the radio, such as src/sample.rec, or
//! "cc1101" for the radio. Without it the app looks for the radio. An emulator has none, unless
//! QUBIX_HARDWARE is "real": see hardware.zig of the kit. Readings are saved in
//! ~/sub-ghz, or in sub-ghz of QUBIX_HOME. Bursts show, and readings are named by, the local
//! time: TZ, else /etc/localtime.
//!
//! `qubix-listener --check` says line by line what it finds of the radio, without a screen.

const std = @import("std");
const kit = @import("kit");
const cc1101 = @import("cc1101.zig");
const recording = @import("recording.zig");
const screen = @import("screen.zig");
const Listener = screen.Listener;

// Too large for the stack: 30 seconds of samples per channel, and the recording.
var listener: Listener = undefined;
var playback: recording.Playback = undefined;
var radio: cc1101.Radio = undefined;
/// A recording up to its limit. One byte more tells that there is more.
const longest_recording = 1 << 20;
var recorded: [longest_recording + 1]u8 = undefined;
var power: kit.caps.Power = .{};
var problem_buffer: [200]u8 = undefined;
/// What answered in place of the chip's version.
var version: u8 = 0;

fn keepPower(keeper: *kit.helper.Keeper) void {
    kit.caps.hold(keeper, cc1101.need);
}

/// Turns the cap on and opens its radio. Nothing changes while another app has it.
fn openRadio(io: std.Io, environment: *const std.process.Environ.Map) anyerror!cc1101.Radio {
    if (!kit.hardware.mayUse(environment)) return error.Unsupported;
    const spi = try cc1101.claim(cc1101.default_path);
    errdefer spi.close();
    power.on(io, cc1101.need);
    if (power.problem() != null) return error.NoPower;
    const opened: cc1101.Radio = try .start(spi, &version);
    kit.cap_record.note(io, environment, .cc1101);
    return opened;
}

/// Why the radio didn't open, and what to do.
fn problemOf(io: std.Io, err: anyerror) screen.Problem {
    std.log.info("no CC1101 radio: {t}, version 0x{X:0>2}", .{ err, version });
    return switch (err) {
        error.Unsupported => .{ .title = "There is no radio here.", .advice = "The emulator uses no cap. QUBIX_RADIO names a recording to play." },
        error.InUse => .{ .title = "The cap is in use.", .advice = kit.caps.in_use },
        error.NoPower => .{ .title = "The cap has no power.", .advice = power.problem().? },
        error.NotFound => .{
            // Without a chip the wire stays low or high.
            .title = if (version == 0x00 or version == 0xFF) "The CC1101 Cap isn't there." else "This isn't the CC1101 Cap.",
            .detail = std.fmt.bufPrint(&problem_buffer, "The chip answers 0x{X:0>2}, not " ++ cc1101.known_versions ++ ".", .{version}) catch unreachable,
        },
        else => .{ .title = "The cap can't be reached.", .advice = kit.caps.deviceProblem(io, cc1101.default_path, kit.caps.spi_missing, &problem_buffer) },
    };
}

/// Opens a recording for playing, and says whether it was read to its end.
fn openRecording(io: std.Io, path: []const u8) !bool {
    const text = try kit.paths.readFile(io, .cwd(), path, &recorded);
    const is_whole = text.len <= longest_recording;
    // Without a line that isn't whole, as its last number could be a wrong one.
    playback = .init(try recording.Recording.init(if (is_whole) text else text[0 .. std.mem.lastIndexOfScalar(u8, text[0..longest_recording], '\n') orelse 0]));
    return is_whole;
}

/// What the recording named by QUBIX_RADIO has, so that nobody takes it for the radio.
fn checkRecording(out: kit.caps.Check, path: []const u8) void {
    const is_whole = openRecording(out.io, path) catch |err| return out.line("recording", "{s}: {t}", .{ path, err });
    out.line("recording", "{s}, not the radio", .{path});
    if (!is_whole) out.line("left out", "everything after the first 1 MiB", .{});
    if (playback.recording.cut_bursts > 0) out.line("left out", "what comes after {d} pulses in {d} of the bursts", .{ recording.max_pulses, playback.recording.cut_bursts });
    var frame: recording.Frame = .{};
    playback.advance(1000, &frame);
    for (playback.channels(), 0..) |khz, channel| {
        if (frame.dbm[channel]) |dbm| out.line("signal", "{d} dBm at {d}.{d:0>2} MHz", .{ dbm, khz / 1000, khz % 1000 / 10 });
    }
}

fn check(io: std.Io, environment: *const std.process.Environ.Map) void {
    const out: kit.caps.Check = .init(io);
    if (environment.get("QUBIX_RADIO")) |source| if (!std.mem.eql(u8, source, "cc1101")) return checkRecording(out, source);
    if (!kit.hardware.mayUse(environment)) return out.line("hardware", "not used in an emulator, or with QUBIX_HARDWARE=none", .{});
    out.node("node", cc1101.default_path);
    const opened = openRadio(io, environment);
    defer power.off();
    out.powered(&power);
    if (opened) |found| {
        defer found.close();
        out.line("chip", "CC1101, version 0x{X:0>2}", .{version});
        for (0..5) |_| {
            if (found.measure(433_920)) |dbm| out.line("signal", "{d} dBm at 433.92 MHz", .{dbm}) else |err| out.line("signal", "{t}", .{err});
        }
        if (found.state()) |state| out.line("state", "0x{X:0>2}, 0x0D is receiving", .{state}) else |err| out.line("state", "{t}", .{err});
    } else |err| switch (err) {
        error.InUse => out.line("chip", "{s}", .{kit.caps.in_use}),
        else => out.line("chip", "{t}, version 0x{X:0>2}, " ++ cc1101.known_versions ++ " is a CC1101", .{ err, version }),
    }
}

pub fn main(init: std.process.Init) !void {
    if (try kit.helper.serve(init, &.{.{ .name = kit.caps.step_name, .run = keepPower }})) return;
    if (try kit.caps.Check.isAsked(init)) return check(init.io, init.environ_map);
    const environment = init.environ_map;
    const home = kit.paths.home(environment) orelse "";
    listener = .init(init.io, .none, home);
    const source = environment.get("QUBIX_RADIO") orelse "cc1101";
    if (std.mem.eql(u8, source, "cc1101")) {
        if (openRadio(init.io, environment)) |opened| {
            radio = opened;
            listener = .init(init.io, .{ .cc1101 = &radio }, home);
        } else |err| listener.problem = problemOf(init.io, err);
    } else if (openRecording(init.io, source)) |is_whole| {
        listener = .init(init.io, .{ .recorded = &playback }, home);
        if (!is_whole) listener.sayPart("Only the first 1 MiB is played.") else if (playback.recording.cut_bursts > 0)
            listener.sayPart("Long bursts are played in part.");
    } else |err| {
        std.log.info("can't play {s}: {t}", .{ source, err });
        listener.problem = .{ .title = "The recording can't be played.", .advice = std.fmt.bufPrint(&problem_buffer, "QUBIX_RADIO names {s}.", .{source}) catch "QUBIX_RADIO names it.", .detail = @errorName(err) };
    }
    const manual = if (environment.get("QUBIX_CLOCK")) |clock| std.mem.eql(u8, clock, "manual") else false;
    listener.real_clock = !manual;
    listener.zone = .load(init.io, environment);
    if (!manual) listener.now_ms = std.Io.Clock.real.now(init.io).toMilliseconds();
    // After the radio is asleep.
    defer power.off();
    defer if (listener.radio == .cc1101) radio.close();
    try kit.run(init, &listener);
}

test "what answers in place of a CC1101 is told apart from no cap, with both versions that it could be" {
    defer version = 0;
    for ([_]struct { u8, []const u8, []const u8 }{
        .{ 0xAA, "This isn't the CC1101 Cap.", "The chip answers 0xAA, not 0x14 or 0x04." },
        .{ 0xFF, "The CC1101 Cap isn't there.", "The chip answers 0xFF, not 0x14 or 0x04." },
    }) |case| {
        version, const title, const detail = case;
        const problem = problemOf(std.testing.io, error.NotFound);
        try std.testing.expectEqualStrings(title, problem.title);
        try std.testing.expectEqualStrings(detail, problem.detail);
        try std.testing.expect(std.mem.indexOf(u8, problem.advice, "Turn the device off, then put on the CC1101 Cap (Cap-CC1101)") != null);
    }
}

test "a check says what it left out of a recording" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = path_buffer[0..try directory.dir.realPathFile(io, ".", &path_buffer)];
    var name_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&name_buffer, "{s}/long.rec", .{folder});
    // Two pulses more than are kept.
    const many: [recording.max_pulses + 2][4]u8 = @splat(" 300".*);
    const pulses = "\npulses 1 433.92" ++ @as(*const [many.len * 4]u8, @ptrCast(&many));
    const start = "channels 433.92\nrssi 0 -90\n";
    const end = "\nrssi 500 -40\n";
    // One that ends at the limit is whole, and one that is longer isn't. Then a burst that is too long.
    for ([_]struct { usize, []const u8, []const u8 }{
        .{ longest_recording - start.len - end.len, end, "-40 dBm" },
        .{ longest_recording - start.len - end.len + 1, end, "the first 1 MiB" },
        .{ 10, pulses, "after 128 pulses in 1 of the bursts" },
        .{ 10, pulses[0 .. pulses.len - 8], "-90 dBm" },
    }, 0..) |case, index| {
        const file = try directory.dir.createFile(io, "long.rec", .{});
        try file.writeStreamingAll(io, start);
        @memset(recorded[0..case[0]], '#');
        try file.writeStreamingAll(io, recorded[0..case[0]]);
        try file.writeStreamingAll(io, case[1]);
        file.close(io);
        const said_file = try directory.dir.createFile(io, "said", .{});
        checkRecording(.{ .io = io, .out = said_file }, path);
        said_file.close(io);
        var buffer: [1024]u8 = undefined;
        const said = try directory.dir.readFile(io, "said", &buffer);
        try std.testing.expect(std.mem.indexOf(u8, said, case[2]) != null);
        try std.testing.expectEqual(index == 1 or index == 2, std.mem.indexOf(u8, said, "left out") != null);
    }
}

test {
    _ = @import("bursts.zig");
    _ = @import("cc1101.zig");
    _ = @import("radio.zig");
    _ = @import("readings.zig");
    _ = @import("recording.zig");
    _ = @import("screen.zig");
}
