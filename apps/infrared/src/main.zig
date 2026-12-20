//! Infrared: remotes with six buttons a page, which learn commands from the original remotes
//! and send them.
//!
//! The remotes are kept in ~/.config/qubix/infrared.conf; QUBIX_HOME stands in for the home
//! folder. On Linux the app uses the LIRC devices of the receiver and transmitter.
//! QUBIX_IR_SIM names a file of recorded timings to learn from instead, such as
//! src/remote.ir, and QUBIX_IR_SENT a file that gets what the simulation sends.

const std = @import("std");
const kit = @import("kit");
const lirc = @import("lirc.zig");
const screen = @import("screen.zig");
const timings = @import("timings.zig");

// Too large for the stack: the remotes with their timings, and the recording.
var infrared: screen.Infrared = undefined;
var simulated: screen.Simulated = .{};
var device: lirc.Device = .{};
var recorded: [1 << 20]u8 = undefined;
var samples: [1 << 18]u32 = undefined;
var path_buffer: [1024]u8 = undefined;

fn openSimulation(io: std.Io, path: []const u8, log_path: ?[]const u8) !screen.Port {
    const text = try std.Io.Dir.cwd().readFile(io, path, &recorded);
    simulated = .{ .samples = try timings.parse(text, &samples), .log_path = log_path };
    return .{ .simulated = &simulated };
}

fn openPort(io: std.Io, environment: *const std.process.Environ.Map) screen.Port {
    if (environment.get("QUBIX_IR_SIM")) |path| return openSimulation(io, path, environment.get("QUBIX_IR_SENT")) catch |err| {
        std.log.info("can't play {s}: {t}", .{ path, err });
        return .none;
    };
    if (!lirc.supported) return .none;
    device = lirc.Device.open() catch |err| {
        std.log.info("no infrared device: {t}", .{err});
        return .none;
    };
    return .{ .lirc = &device };
}

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const home = environment.get("QUBIX_HOME") orelse environment.get("HOME");
    const path = if (home) |folder| std.fmt.bufPrint(&path_buffer, "{s}/.config/qubix/infrared.conf", .{folder}) catch null else null;
    infrared = .{ .io = init.io, .port = openPort(init.io, environment), .path = path };
    defer if (infrared.port == .lirc) device.close();
    infrared.load();
    try kit.run(init, &infrared);
}

test {
    _ = @import("command.zig");
    _ = @import("lirc.zig");
    _ = @import("nec.zig");
    _ = @import("port.zig");
    _ = @import("remotes.zig");
    _ = @import("screen.zig");
    _ = @import("timings.zig");
}
