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
const Listener = @import("screen.zig").Listener;

// Too large for the stack: 30 seconds of samples per channel, and the recording.
var listener: Listener = undefined;
var playback: recording.Playback = undefined;
var radio: cc1101.Radio = undefined;
var recorded: [1 << 20]u8 = undefined;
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
fn problemOf(io: std.Io, err: anyerror) ?[]const u8 {
    std.log.info("no CC1101 radio: {t}, version 0x{X:0>2}", .{ err, version });
    return switch (err) {
        error.Unsupported => null,
        error.InUse => kit.caps.in_use,
        error.NoPower => std.fmt.bufPrint(&problem_buffer, "The cap has no power. {s}", .{power.problem().?}) catch null,
        error.NotFound => std.fmt.bufPrint(&problem_buffer, "The chip answers 0x{X:0>2}, not 0x14. Turn the device off, push the CC1101 cap on and start again.", .{version}) catch null,
        else => kit.caps.deviceProblem(io, cc1101.default_path, kit.caps.spi_missing, &problem_buffer),
    };
}

fn openRecording(io: std.Io, path: []const u8) !void {
    const text = try std.Io.Dir.cwd().readFile(io, path, &recorded);
    playback = .init(try recording.Recording.init(text));
}

/// What the recording named by QUBIX_RADIO has, so that nobody takes it for the radio.
fn checkRecording(out: kit.caps.Check, path: []const u8) void {
    openRecording(out.io, path) catch |err| return out.line("recording", "{s}: {t}", .{ path, err });
    out.line("recording", "{s}, not the radio", .{path});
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
        else => out.line("chip", "{t}, version 0x{X:0>2}, 0x14 is a CC1101", .{ err, version }),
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
    } else if (openRecording(init.io, source)) {
        listener = .init(init.io, .{ .recorded = &playback }, home);
    } else |err| std.log.info("can't play {s}: {t}", .{ source, err });
    const manual = if (environment.get("QUBIX_CLOCK")) |clock| std.mem.eql(u8, clock, "manual") else false;
    listener.real_clock = !manual;
    listener.zone = .load(init.io, environment);
    if (!manual) listener.now_ms = std.Io.Clock.real.now(init.io).toMilliseconds();
    // After the radio is asleep.
    defer power.off();
    defer if (listener.radio == .cc1101) radio.close();
    try kit.run(init, &listener);
}

test {
    _ = @import("bursts.zig");
    _ = @import("cc1101.zig");
    _ = @import("radio.zig");
    _ = @import("readings.zig");
    _ = @import("recording.zig");
    _ = @import("screen.zig");
}
