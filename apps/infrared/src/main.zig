//! Infrared: remotes with six buttons a page, which learn commands from the original remotes
//! and send them.
//!
//! The remotes are kept in infrared.conf in the configuration folder of the kit,
//! ~/.config/qubix; QUBIX_HOME stands in for the home folder. On the device the app uses the
//! LIRC devices of the receiver and transmitter, but not in the emulator; see kit/hardware.zig. QUBIX_IR_SIM names a file of recorded timings to
//! learn from instead, such as src/remote.ir, and QUBIX_IR_SENT a file that gets what the
//! simulation sends. `qubix-infrared --check` says line by line what it finds, and waits five
//! seconds for a button of a remote. It sends nothing. `qubix-infrared --relay` sends and hears for a game: see relay.zig.

const std = @import("std");
const kit = @import("kit");
const lirc = @import("lirc.zig");
const relays = @import("relay.zig");
const screen = @import("screen.zig");
const timings = @import("timings.zig");

// Too large for the stack: the remotes with their timings, and the recording.
var infrared: screen.Infrared = undefined;
var simulated: screen.Simulated = .{};
var device: lirc.Device = .{};
/// A recording up to its limit. One byte more tells that there is more.
const longest_recording = 1 << 20;
var recorded: [longest_recording + 1]u8 = undefined;
var samples: [1 << 18]u32 = undefined;
var path_buffer: [1024]u8 = undefined;

fn openSimulation(io: std.Io, path: []const u8, log_path: ?[]const u8) !screen.Port {
    const all = try kit.paths.readFile(io, .cwd(), path, &recorded);
    const is_whole = all.len <= longest_recording;
    // Without a number that isn't whole.
    const text = if (is_whole) all else all[0 .. std.mem.lastIndexOfAny(u8, all[0..longest_recording], " \t\n") orelse 0];
    simulated = .{ .samples = try timings.parse(text, &samples), .log_path = log_path };
    if (!is_whole) infrared.message = .only_start;
    return .{ .simulated = &simulated };
}

fn openPort(io: std.Io, environment: *const std.process.Environ.Map) screen.Port {
    if (environment.get("QUBIX_IR_SIM")) |path| return openSimulation(io, path, environment.get("QUBIX_IR_SENT")) catch |err| {
        std.log.info("can't play {s}: {t}", .{ path, err });
        return .none;
    };
    if (!lirc.supported or !kit.hardware.mayUse(environment)) return .none;
    device = lirc.Device.open() catch return .none;
    return .{ .lirc = &device };
}

/// How long `--check` waits for a remote.
const listen_ms = 5000;

fn check(init: std.process.Init) void {
    const io = init.io;
    const out: kit.caps.Check = .init(io);
    if (!kit.hardware.mayUse(init.environ_map)) return out.line("hardware", "it isn't used here", .{});
    device = lirc.Device.open() catch |err| return out.line("nodes", "{t}", .{err});
    defer device.close();
    var count: usize = 0;
    for (device.found, 0..) |entry, index| if (entry) |found| {
        count += 1;
        if (found.features) |features| {
            out.line("node", "/dev/lirc{d} is there, may be used, features 0x{X:0>8}", .{ index, features });
        } else out.line("node", "/dev/lirc{d}: {s}", .{ index, if (found.is_denied) "no permission, its group is video" else "doesn't answer" });
    };
    if (count == 0) out.line("nodes", "no /dev/lirc*", .{});
    out.line("transmitter", "{s}", .{if (device.transmitter != null) "found, not tried" else device.problem(lirc.transmitter_missing)});
    out.line("receiver", "{s}", .{if (device.receiver != null) "found" else device.problem(lirc.receiver_missing)});
    if (device.receiver == null) return;
    out.line("listening", "press a button of a remote within {d} s", .{listen_ms / 1000});
    var assembler: timings.Assembler = .{};
    device.listen(&assembler);
    var waited: u32 = 0;
    while (waited < listen_ms) : (waited += 10) {
        io.sleep(.fromMilliseconds(10), .awake) catch return;
        if (device.poll(10, &assembler)) return out.line("first data", "a frame of {d} timings, {d} us long", .{ assembler.frame().len, timings.duration(assembler.frame()) });
    }
    out.line("first data", "nothing arrived", .{});
}

/// Passes the packets of a game on. It says a sentence when it can't, for the screen of the game.
fn relay(init: std.process.Init) void {
    const io = init.io;
    var lines: kit.relay.Lines = .init(io);
    if (init.environ_map.get("QUBIX_IR_SIM")) |path| {
        var folder = relays.Folder.open(io, path) catch |err| return lines.say("problem The simulated infrared can't use {s}: {t}.", .{ path, err });
        defer folder.close();
        var simulating: relays.Relay = .{ .light = .{ .folder = &folder } };
        return relays.run(&simulating, &lines);
    }
    if (!lirc.supported or !kit.hardware.mayUse(init.environ_map)) return lines.say("problem An emulator has no infrared.", .{});
    device = lirc.Device.open() catch return lines.say("problem This system has no infrared.", .{});
    defer device.close();
    if (device.transmitter == null) return lines.say("problem No infrared transmitter: {s}", .{device.problem(lirc.transmitter_missing)});
    if (device.receiver == null) return lines.say("problem No infrared receiver: {s}", .{device.problem(lirc.receiver_missing)});
    var passing: relays.Relay = .{ .light = .{ .lirc = &device } };
    device.listen(&passing.assembler);
    relays.run(&passing, &lines);
}

pub fn main(init: std.process.Init) !void {
    if (try kit.caps.Check.isAsked(init)) return check(init);
    if (try kit.relay.isAsked(init)) return relay(init);
    const environment = init.environ_map;
    const path = kit.paths.config(environment, "infrared.conf", &path_buffer);
    infrared = .{ .io = init.io, .path = path };
    infrared.port = openPort(init.io, environment);
    defer if (infrared.port == .lirc) device.close();
    if (infrared.port == .lirc) {
        if (device.transmitter == null) infrared.transmitter_problem = device.problem(lirc.transmitter_missing);
        if (device.receiver == null) infrared.receiver_problem = device.problem(lirc.receiver_missing);
        for ([_]?[]const u8{ infrared.transmitter_problem, infrared.receiver_problem }, [_][]const u8{ "transmitter", "receiver" }) |problem, what| {
            if (problem) |text| std.log.info("no infrared {s}: {s}", .{ what, text });
        }
    }
    infrared.load();
    try kit.run(init, &infrared);
}

test "a recording that is too long is played without its last piece, and the screen says so" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1100]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    var path_text: [1200]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_text, "{s}/long.ir", .{folder});
    for ([_]usize{ longest_recording, longest_recording + 1 }) |length| {
        const text = try std.testing.allocator.alloc(u8, length);
        defer std.testing.allocator.free(text);
        @memset(text, ' ');
        @memcpy(text[0.."+100".len], "+100");
        @memcpy(text[length - "-200".len ..], "-200");
        try directory.dir.writeFile(io, .{ .sub_path = "long.ir", .data = text });
        infrared = .{ .io = io };
        _ = try openSimulation(io, path, null);
        const is_whole = length <= longest_recording;
        try std.testing.expectEqual(@as(usize, if (is_whole) 2 else 1), simulated.samples.len);
        try std.testing.expectEqual(!is_whole, infrared.message == .only_start);
    }
}

test {
    _ = @import("command.zig");
    _ = @import("lirc.zig");
    _ = @import("nec.zig");
    _ = @import("packet.zig");
    _ = @import("port.zig");
    _ = @import("relay.zig");
    _ = @import("remotes.zig");
    _ = @import("screen.zig");
    _ = @import("timings.zig");
}
