//! The connection to rtl_tcp, the program that runs the receiver. It sends the samples over a connection
//! within the device, and takes commands on it, so another frequency needs no new start.
//!
//! It says first "RTL0" and eight more bytes, then samples without an end, a byte for I and one for Q. A
//! command is a byte and a number of four bytes, the highest first. The source of rtl-sdr is the only
//! document of this: https://gitea.osmocom.org/sdr/rtl-sdr/src/branch/master/src/rtl_tcp.c

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const dsp = @import("dsp.zig");

const net = std.Io.net;

/// Windows has no poll for sockets here, and the device runs Linux.
const is_supported = builtin.os.tag != .windows and builtin.os.tag != .freestanding;
const greeting = 12;
/// rtl_tcp needs about a second to open the receiver. Without a connection after this, it hangs.
const connect_ms = 8000;
/// Without samples for this long the receiver is gone: rtl_tcp goes on without it.
const silent_ms = 2500;
/// After a change of frequency, samples from before are still on their way: one buffer of rtl_tcp, 91 ms
/// of them, and what waits in the connection.
const stale_bytes = dsp.input_rate * 2 * 200 / 1000;
/// Changes that come faster than this, as with a held key, are sent as one.
const tune_ms = 100;

const Command = enum(u8) { frequency = 1, correction = 5 };

fn commandBytes(command: Command, value: u32) [5]u8 {
    var bytes: [5]u8 = undefined;
    bytes[0] = @backingInt(command);
    std.mem.writeInt(u32, bytes[1..5], value, .big);
    return bytes;
}

fn isReadable(handle: net.Socket.Handle) bool {
    if (!is_supported) return false;
    var polled = [_]std.posix.pollfd{.{ .fd = handle, .events = std.posix.POLL.IN, .revents = 0 }};
    return (std.posix.poll(&polled, 0) catch return true) > 0;
}

/// A port that nobody uses now.
fn freePort(io: std.Io) !u16 {
    const address: net.IpAddress = .{ .ip4 = .loopback(0) };
    var server = try address.listen(io, .{});
    defer server.deinit(io);
    return server.socket.address.getPort();
}

pub const Tuner = struct {
    io: std.Io,
    receiver: kit.rtl_sdr.Receiver,
    program: []const u8,
    arguments: [12][]const u8 = undefined,
    port_buffer: [8]u8 = undefined,
    port: u16 = 0,
    stream: ?net.Stream = null,
    /// Counts the connections. Samples of two of them never belong together.
    connections: u32 = 0,
    /// What it says first. It has a place of its own, as the caller may have room for less.
    hello: [greeting]u8 = undefined,
    greeted: usize = 0,
    /// Since the program was started without a connection, or since the last samples.
    waited_ms: u32 = 0,
    since_tuned_ms: u32 = 0,
    /// What the receiver should be tuned to, and what it was told last.
    wanted_hz: u32,
    tuned_hz: u32 = 0,
    correction: i16 = 0,
    stale: usize = 0,
    /// An odd number of bytes was read of this connection, so the next one is a Q.
    is_between: bool = false,

    /// The program is rtl_tcp or a stand-in for it. The tuner must stay where it is.
    pub fn init(self: *Tuner, io: std.Io, program: []const u8, hz: u32) void {
        self.* = .{ .io = io, .program = program, .wanted_hz = hz, .receiver = .init(io, &.{}) };
    }

    pub fn start(self: *Tuner) void {
        if (!is_supported) {
            self.receiver.problem = .missing;
            return;
        }
        // It runs, or tries again by itself.
        if (self.receiver.is_wanted and self.receiver.problem != .taken) return;
        self.port = freePort(self.io) catch 1234;
        // If the app is killed, the program would go on and keep the receiver. setpriv, which every Debian
        // has, makes Linux end it then. A few buffers are enough: by itself it keeps up to 128 MB.
        const all = [_][]const u8{ "setpriv", "--pdeathsig", "KILL", self.program, "-a", "127.0.0.1", "-p", std.fmt.bufPrint(&self.port_buffer, "{d}", .{self.port}) catch unreachable, "-s", std.fmt.comptimePrint("{d}", .{dsp.input_rate}), "-n", "4" };
        self.arguments = all;
        self.receiver.argv = self.arguments[if (builtin.os.tag == .linux) 0 else 3..];
        self.waited_ms = 0;
        self.receiver.start();
    }

    fn disconnect(self: *Tuner) void {
        if (self.stream) |stream| stream.close(self.io);
        self.stream = null;
        self.greeted = 0;
        self.is_between = false;
        self.tuned_hz = 0;
        self.waited_ms = 0;
    }

    pub fn stop(self: *Tuner) void {
        self.disconnect();
        self.receiver.stop();
    }

    /// Samples come, or came a moment ago.
    pub fn isConnected(self: *const Tuner) bool {
        return self.stream != null and self.greeted == greeting;
    }

    fn fail(self: *Tuner, problem: kit.rtl_sdr.Problem) void {
        self.disconnect();
        self.receiver.fail(problem);
    }

    fn send(self: *Tuner, command: Command, value: u32) void {
        const stream = self.stream orelse return;
        var writer = stream.writer(self.io, &.{});
        // A connection that has ended shows when it is read.
        writer.interface.writeAll(&commandBytes(command, value)) catch {};
    }

    /// Connects, and sends a new frequency when it is time.
    pub fn tick(self: *Tuner, elapsed_ms: u32) void {
        if (!is_supported) return;
        var said: [1024]u8 = undefined;
        // It reports each command. Unread, that would fill its pipe and stop it.
        while (self.receiver.read(&said) > 0) {}
        const was_running = self.receiver.command != null;
        self.receiver.tick(elapsed_ms);
        if (self.receiver.command == null or !was_running) {
            // Not started, ended, or started just now.
            self.disconnect();
            return;
        }
        self.waited_ms +|= elapsed_ms;
        self.since_tuned_ms +|= elapsed_ms;
        if (self.stream == null) {
            const address: net.IpAddress = .{ .ip4 = .loopback(self.port) };
            self.stream = address.connect(self.io, .{ .mode = .stream }) catch null;
            if (self.stream == null) {
                if (self.waited_ms > connect_ms) self.fail(.failed);
                return;
            }
            self.connections +%= 1;
            self.waited_ms = 0;
        }
        if (self.waited_ms > silent_ms) return self.fail(.lost);
        if (!self.isConnected() or self.wanted_hz == self.tuned_hz) return;
        if (self.tuned_hz == 0) {
            if (self.correction != 0) self.send(.correction, @bitCast(@as(i32, self.correction)));
        } else if (self.since_tuned_ms < tune_ms) return;
        self.send(.frequency, self.wanted_hz);
        self.tuned_hz = self.wanted_hz;
        self.since_tuned_ms = 0;
        // The first sample that counts begins with its I.
        self.stale = stale_bytes + @as(usize, @intFromBool(self.is_between));
    }

    /// Samples of the frequency in tuned_hz, as many as are there now.
    pub fn read(self: *Tuner, buffer: []u8) usize {
        while (true) {
            const stream = self.stream orelse return 0;
            if (!isReadable(stream.socket.handle)) return 0;
            // Stale samples go into the same buffer, and are dropped.
            const room = if (self.greeted < greeting) self.hello[self.greeted..] else if (self.stale > 0) buffer[0..@min(buffer.len, self.stale)] else buffer;
            var parts = [_][]u8{room};
            const result = stream.readWithControl(self.io, &parts, &.{}) catch null;
            const count = if (result) |read_result| read_result.data_len else 0;
            if (count == 0) {
                self.fail(.lost);
                return 0;
            }
            self.waited_ms = 0;
            if (self.greeted < greeting) {
                self.greeted += count;
                const known = @min(self.greeted, 4);
                if (!std.mem.eql(u8, self.hello[0..known], "RTL0"[0..known])) {
                    self.fail(.failed);
                    return 0;
                }
                if (self.isConnected()) self.receiver.problem = null;
                continue;
            }
            if (count % 2 == 1) self.is_between = !self.is_between;
            if (self.tuned_hz == 0) {
                // Of the frequency that the program starts with.
            } else if (self.stale > 0) self.stale -= count else return count;
        }
    }
};

/// Stands in for rtl_tcp: connects once, says what it is and sends a byte over and over.
const Server = struct {
    server: net.Server,
    stream: ?net.Stream = null,

    fn accept(self: *Server, io: std.Io) !void {
        self.stream = try self.server.accept(io);
    }

    fn send(self: *Server, io: std.Io, bytes: []const u8) !void {
        var writer = self.stream.?.writer(io, &.{});
        try writer.interface.writeAll(bytes);
    }

    fn receive(self: *Server, io: std.Io, bytes: []u8) !void {
        var reader = self.stream.?.reader(io, &.{});
        try reader.interface.readSliceAll(bytes);
    }

    fn close(self: *Server, io: std.Io) void {
        if (self.stream) |stream| stream.close(io);
        self.stream = null;
    }
};

test "it connects, tunes, drops what is stale, and notices the end" {
    if (!is_supported) return error.SkipZigTest;
    const io = std.testing.io;
    var tuner: Tuner = undefined;
    tuner.init(io, "unused", 98_260_000);
    const any: net.IpAddress = .{ .ip4 = .loopback(0) };
    var server: Server = .{ .server = try any.listen(io, .{}) };
    defer server.server.deinit(io);
    defer server.close(io);
    // A program that says nothing, and the port of the stand-in.
    tuner.receiver.argv = &.{ "sleep", "20" };
    tuner.port = server.server.socket.address.getPort();
    tuner.correction = -2;
    tuner.receiver.start();
    defer tuner.stop();
    tuner.tick(50);
    try server.accept(io);
    try server.send(io, "RTL0\x00\x00\x00\x05\x00\x00\x00\x1dxx");
    var buffer: [1 << 16]u8 = undefined;
    // What came before the first frequency isn't samples of it.
    for (0..200) |_| {
        try std.testing.expectEqual(0, tuner.read(&buffer));
        if (tuner.isConnected()) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expect(tuner.isConnected());
    tuner.tick(50);
    var commands: [10]u8 = undefined;
    try server.receive(io, &commands);
    try std.testing.expectEqualSlices(u8, "\x05\xff\xff\xff\xfe" ++ "\x01\x05\xdb\x54\x20", &commands);
    const piece: [4096]u8 = @splat(7);
    var sent: usize = 0;
    var got: usize = 0;
    while (sent < stale_bytes + 2 * piece.len) {
        try server.send(io, &piece);
        sent += piece.len;
        got += tuner.read(&buffer);
    }
    for (0..200) |_| {
        got += tuner.read(&buffer);
        if (sent - got == stale_bytes) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expectEqual(stale_bytes, sent - got);
    // Two quick changes are one command.
    tuner.wanted_hz = 100_000_000;
    tuner.tick(50);
    try std.testing.expectEqual(98_260_000, tuner.tuned_hz);
    tuner.wanted_hz = 101_000_000;
    tuner.tick(50);
    try server.receive(io, commands[0..5]);
    try std.testing.expectEqual(101_000_000, std.mem.readInt(u32, commands[1..5], .big));
    // The connection ends, and the program is started again later.
    server.close(io);
    for (0..200) |_| {
        _ = tuner.read(&buffer);
        if (tuner.receiver.problem != null) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expectEqual(.lost, tuner.receiver.problem.?);
    try std.testing.expect(tuner.receiver.command == null and !tuner.isConnected());
}

test "a greeting in pieces fits beside a block that isn't full, and the first sample is an I" {
    if (!is_supported) return error.SkipZigTest;
    const io = std.testing.io;
    var tuner: Tuner = undefined;
    tuner.init(io, "unused", 98_260_000);
    const any: net.IpAddress = .{ .ip4 = .loopback(0) };
    var server: Server = .{ .server = try any.listen(io, .{}) };
    defer server.server.deinit(io);
    tuner.receiver.argv = &.{ "sleep", "20" };
    tuner.port = server.server.socket.address.getPort();
    defer tuner.stop();
    const hello = "RTL0\x00\x00\x00\x05\x00\x00\x00\x1d";
    for (1..greeting) |size| {
        tuner.receiver.start();
        tuner.receiver.is_wanted = true;
        tuner.tick(50);
        try std.testing.expectEqual(size, tuner.connections);
        try server.accept(io);
        var small: [greeting]u8 = undefined;
        // The caller has room for fewer bytes than the greeting has.
        for ([_][]const u8{ hello[0..size], hello[size..], "x" }) |piece| {
            try server.send(io, piece);
            try io.sleep(.fromMilliseconds(2), .awake);
            try std.testing.expectEqual(0, tuner.read(small[0..size]));
        }
        for (0..200) |_| {
            if (tuner.is_between) break;
            try io.sleep(.fromMilliseconds(5), .awake);
            try std.testing.expectEqual(0, tuner.read(small[0..size]));
        }
        try std.testing.expect(tuner.isConnected());
        tuner.tick(50);
        // After the byte that came first, an odd number is stale.
        try std.testing.expectEqual(stale_bytes + 1, tuner.stale);
        server.close(io);
        tuner.stop();
    }
}

test "a receiver that falls silent is lost, and one that isn't there says so" {
    if (!is_supported) return error.SkipZigTest;
    const io = std.testing.io;
    var tuner: Tuner = undefined;
    tuner.init(io, "unused", 98_260_000);
    const any: net.IpAddress = .{ .ip4 = .loopback(0) };
    var server: Server = .{ .server = try any.listen(io, .{}) };
    defer server.server.deinit(io);
    tuner.receiver.argv = &.{ "sleep", "20" };
    tuner.port = server.server.socket.address.getPort();
    tuner.receiver.start();
    tuner.tick(50);
    try std.testing.expect(tuner.stream != null);
    tuner.tick(silent_ms + 1);
    try std.testing.expectEqual(.lost, tuner.receiver.problem.?);
    tuner.stop();
    try std.testing.expectEqual(null, tuner.receiver.problem);
    // Another program at the port.
    tuner.receiver.start();
    tuner.tick(50);
    try server.accept(io);
    server.close(io);
    try server.accept(io);
    try server.send(io, "HTTP/1.1 400");
    var buffer: [64]u8 = undefined;
    for (0..200) |_| {
        _ = tuner.read(&buffer);
        if (tuner.receiver.problem != null) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expectEqual(.failed, tuner.receiver.problem.?);
    server.close(io);
    tuner.stop();
}
