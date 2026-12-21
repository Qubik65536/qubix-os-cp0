//! GPS: position, speed and a recorded track, from the receiver on the LoRa cap.
//!
//! QUBIX_GPS names where the sentences come from: the cap's serial port, or a file of NMEA
//! sentences to play back, such as src/walk.nmea in the emulator.

const std = @import("std");
const kit = @import("kit");
const Gps = @import("screen.zig").Gps;

// Too large for the stack: the track keeps thousands of points.
var gps: Gps = undefined;
var recorded: [1 << 20]u8 = undefined;

fn openSource(io: std.Io, path: []const u8) !@import("screen.zig").Source {
    const cwd = std.Io.Dir.cwd();
    const stat = try cwd.statFile(io, path, .{});
    if (stat.kind == .file) return .{ .replay = .{ .text = try cwd.readFile(io, path, &recorded) } };
    return .{ .device = try cwd.openFile(io, path, .{}) };
}

pub fn main(init: std.process.Init) !void {
    gps = .{ .io = init.io, .home = kit.paths.home(init.environ_map) orelse "", .zone = .load(init.io, init.environ_map) };
    if (init.environ_map.get("QUBIX_GPS")) |path| {
        gps.source = openSource(init.io, path) catch |err| blk: {
            std.log.info("can't read {s}: {t}", .{ path, err });
            break :blk .none;
        };
    }
    try kit.run(init, &gps);
}

test {
    _ = @import("gpx.zig");
    _ = @import("nmea.zig");
    _ = @import("screen.zig");
    _ = @import("track.zig");
}
