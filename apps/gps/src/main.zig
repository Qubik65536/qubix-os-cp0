//! GPS: position, speed and a recorded track, from the receiver on the LoRa cap.
//!
//! QUBIX_GPS names where the sentences come from: the cap's serial port, or a file of NMEA
//! sentences to play back, such as src/walk.nmea in the emulator.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const Gps = @import("screen.zig").Gps;

// Too large for the stack: the track keeps thousands of points.
var gps: Gps = undefined;
var recorded: [1 << 20]u8 = undefined;

const has_termios = builtin.os.tag == .linux or builtin.os.tag == .macos;

/// The settings of a port that only listens. By default a serial port is set up for a person at
/// a terminal: it echoes what arrives, so every sentence would go back to the receiver. The
/// speed stays as the system has set it.
fn listening(settings: std.posix.termios) std.posix.termios {
    var quiet = settings;
    quiet.lflag.ECHO = false;
    quiet.lflag.ECHONL = false;
    quiet.lflag.ICANON = false;
    quiet.lflag.ISIG = false;
    quiet.lflag.IEXTEN = false;
    quiet.iflag.IXON = false;
    quiet.iflag.IXOFF = false;
    return quiet;
}

fn openSource(io: std.Io, path: []const u8) !@import("screen.zig").Source {
    const cwd = std.Io.Dir.cwd();
    const stat = try cwd.statFile(io, path, .{});
    if (stat.kind == .file) return .{ .replay = .{ .text = try cwd.readFile(io, path, &recorded) } };
    const port = try cwd.openFile(io, path, .{});
    if (has_termios) {
        // Not a serial port, such as a named pipe: there is nothing to set.
        if (std.posix.tcgetattr(port.handle)) |settings| try std.posix.tcsetattr(port.handle, .NOW, listening(settings)) else |_| {}
    }
    return .{ .device = port };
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

test "a port that listens echoes nothing and takes no byte as a command" {
    if (!has_termios) return error.SkipZigTest;
    var settings = std.mem.zeroes(std.posix.termios);
    settings.lflag = .{ .ECHO = true, .ECHONL = true, .ICANON = true, .ISIG = true, .IEXTEN = true };
    settings.iflag = .{ .IXON = true, .IXOFF = true, .ICRNL = true };
    const quiet = listening(settings);
    try std.testing.expectEqual(@TypeOf(quiet.lflag){}, quiet.lflag);
    try std.testing.expect(!quiet.iflag.IXON and !quiet.iflag.IXOFF);
    try std.testing.expectEqual(settings.cflag, quiet.cflag);
}

test {
    _ = @import("gpx.zig");
    _ = @import("nmea.zig");
    _ = @import("screen.zig");
    _ = @import("track.zig");
}
