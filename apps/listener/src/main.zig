//! The Sub-GHz listener: signal strength on six channels of the CC1101 cap, a 30-second scope
//! and a log of bursts. It only receives.
//!
//! QUBIX_RADIO names a recording to play instead of the radio, such as src/sample.rec, or
//! "cc1101" for the radio. Without it the app looks for the radio. Readings are saved in
//! ~/sub-ghz, or in sub-ghz of QUBIX_HOME. Bursts show, and readings are named by, the local
//! time: TZ, else /etc/localtime.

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

fn openRecording(io: std.Io, path: []const u8) !void {
    const text = try std.Io.Dir.cwd().readFile(io, path, &recorded);
    playback = .init(try recording.Recording.init(text));
}

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const home = kit.paths.home(environment) orelse "";
    listener = .init(init.io, .none, home);
    const source = environment.get("QUBIX_RADIO") orelse "cc1101";
    if (std.mem.eql(u8, source, "cc1101")) {
        if (cc1101.Radio.open(cc1101.default_path)) |opened| {
            radio = opened;
            listener = .init(init.io, .{ .cc1101 = &radio }, home);
        } else |err| std.log.info("no CC1101 radio: {t}", .{err});
    } else if (openRecording(init.io, source)) {
        listener = .init(init.io, .{ .recorded = &playback }, home);
    } else |err| std.log.info("can't play {s}: {t}", .{ source, err });
    const manual = if (environment.get("QUBIX_CLOCK")) |clock| std.mem.eql(u8, clock, "manual") else false;
    listener.real_clock = !manual;
    listener.zone = .load(init.io, environment);
    if (!manual) listener.now_ms = std.Io.Clock.real.now(init.io).toMilliseconds();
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
