//! Sends and hears packets for a game for two, as light: `qubix-infrared --relay`. kit/relay.zig has the lines that it and
//! the game say, and packet.zig the light.
//!
//!     ready infrared <packet us>    how long the longest packet takes
//!     failed busy                   the other side is sending right now
//!
//! Nobody answers here: the game sends again until it hears the other side. A device hears its own light too when a wall
//! throws it back, so what comes in while it sends is dropped.
//!
//! For two copies on one computer QUBIX_IR_SIM names a folder. Each copy writes what it sends into a file there, and reads
//! those of the others.

const std = @import("std");
const kit = @import("kit");
const lirc = @import("lirc.zig");
const packet = @import("packet.zig");
const timings = @import("timings.zig");

/// The receiver needs this much silence to know that a packet has ended.
const silence_ms = 2 * timings.gap_us / 1000;
const poll_ms = 10;

/// The light between copies on one computer: a line of timings for each packet.
pub const Folder = struct {
    io: std.Io,
    dir: std.Io.Dir,
    own: std.Io.File,
    own_name: [name_len]u8,
    written: u64 = 0,
    /// The other copy, and how much of its file was read.
    other: ?struct { name: [name_len]u8, offset: u64 } = null,

    const name_len = "12345678.ir".len;
    const max_line = packet.max_len * 6;

    pub fn open(io: std.Io, path: []const u8) !Folder {
        var random: [4]u8 = undefined;
        io.random(&random);
        var name: [name_len]u8 = undefined;
        _ = std.fmt.bufPrint(&name, "{x:0>8}.ir", .{std.mem.readInt(u32, &random, .little)}) catch unreachable;
        const dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
        return .{ .io = io, .dir = dir, .own = try dir.createFile(io, &name, .{}), .own_name = name };
    }

    pub fn close(self: *Folder) void {
        self.own.close(self.io);
        self.dir.deleteFile(self.io, &self.own_name) catch {};
        self.dir.close(self.io);
    }

    fn send(self: *Folder, frame: []const u32) !void {
        var buffer: [max_line]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        for (frame) |value| try writer.print("{d} ", .{value});
        try writer.writeByte('\n');
        try self.own.writePositionalAll(self.io, writer.buffered(), self.written);
        self.written += writer.end;
    }

    fn findOther(self: *Folder) void {
        var entries = self.dir.iterate();
        while (entries.next(self.io) catch null) |entry| {
            if (entry.name.len != name_len or !std.mem.endsWith(u8, entry.name, ".ir") or std.mem.eql(u8, entry.name, &self.own_name)) continue;
            self.other = .{ .name = entry.name[0..name_len].*, .offset = 0 };
        }
    }

    fn receive(self: *Folder, out: *[packet.max_len]u32) ?[]const u32 {
        if (self.other == null) self.findOther();
        const other = if (self.other) |*known| known else return null;
        const file = self.dir.openFile(self.io, &other.name, .{}) catch {
            self.other = null;
            return null;
        };
        defer file.close(self.io);
        var buffer: [max_line]u8 = undefined;
        const length = file.readPositionalAll(self.io, &buffer, other.offset) catch return null;
        const end = std.mem.indexOfScalar(u8, buffer[0..length], '\n') orelse return null;
        other.offset += end + 1;
        var count: usize = 0;
        var words = std.mem.tokenizeScalar(u8, buffer[0..end], ' ');
        while (words.next()) |word| : (count += 1) {
            if (count == out.len) return null;
            out[count] = std.fmt.parseInt(u32, word, 10) catch return null;
        }
        return out[0..count];
    }
};

pub const Light = union(enum) {
    lirc: *lirc.Device,
    folder: *Folder,
};

pub const Relay = struct {
    light: Light,
    assembler: timings.Assembler = .{},
    /// Nothing is sent before, so that the receiver sees the end of the last packet.
    quiet_until_ms: u64 = 0,
    timings: [packet.max_len]u32 = undefined,
    payload: [packet.max_payload]u8 = undefined,

    /// Sends a packet. Otherwise it says in a word why not.
    pub fn send(self: *Relay, word: []const u8, now_ms: u64) ?[]const u8 {
        var bytes: [packet.max_payload]u8 = undefined;
        const payload = kit.relay.decode(word, &bytes) orelse return "packet";
        if (now_ms < self.quiet_until_ms or self.assembler.busy()) return "busy";
        const frame = packet.encode(payload, &self.timings);
        switch (self.light) {
            .lirc => |device| {
                device.send(frame, packet.carrier_hz) catch return "light";
                // Its own light, thrown back.
                device.listen(&self.assembler);
            },
            .folder => |folder| folder.send(frame) catch return "light",
        }
        self.quiet_until_ms = now_ms + timings.duration(frame) / 1000 + silence_ms;
        return null;
    }

    /// The next packet that came in, or null.
    pub fn next(self: *Relay, elapsed_ms: u32) ?[]const u8 {
        switch (self.light) {
            .lirc => |device| {
                var elapsed = elapsed_ms;
                while (device.poll(elapsed, &self.assembler)) : (elapsed = 0)
                    if (packet.decode(self.assembler.frame(), &self.payload)) |payload| return payload;
            },
            .folder => |folder| while (folder.receive(&self.timings)) |frame|
                if (packet.decode(frame, &self.payload)) |payload| return payload,
        }
        return null;
    }
};

fn nowMs(io: std.Io) u64 {
    return @intCast(@max(0, std.Io.Clock.awake.now(io).toMilliseconds()));
}

/// Passes packets on until the game has gone, or sends nothing for a while.
pub fn run(relay: *Relay, lines: *kit.relay.Lines) void {
    const all_ones: [packet.max_payload]u8 = @splat(0xFF);
    lines.say("ready infrared {d}", .{timings.duration(packet.encode(&all_ones, &relay.timings))});
    var last = nowMs(lines.io);
    var asked_ms = last;
    while (true) {
        const now = nowMs(lines.io);
        var elapsed: u32 = @intCast(@min(now - last, 1000));
        last = now;
        while (relay.next(elapsed)) |payload| : (elapsed = 0) {
            var word: [32]u8 = undefined;
            lines.say("heard {s}", .{kit.relay.encode(payload, &word)});
        }
        if (now > asked_ms + kit.relay.idle_ms) return lines.say("problem Nobody played for 3 minutes, so infrared is off.", .{});
        const line = lines.next(poll_ms) catch return orelse continue;
        const word = std.mem.cutPrefix(u8, line, "send ") orelse continue;
        asked_ms = now;
        if (relay.send(word, now)) |why| lines.say("failed {s}", .{why}) else lines.say("sent", .{});
    }
}

test "two copies in a folder see each other's packets, and not their own" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPath(io, &path_buffer)];
    var folders: [2]Folder = undefined;
    for (&folders) |*folder| folder.* = try .open(io, path);
    defer for (&folders) |*folder| folder.close();
    var relays: [2]Relay = .{ .{ .light = .{ .folder = &folders[0] } }, .{ .light = .{ .folder = &folders[1] } } };
    try std.testing.expectEqual(null, relays[0].send("AAEC", 0));
    try std.testing.expectEqual(null, relays[0].next(0));
    try std.testing.expectEqualSlices(u8, &.{ 0, 1, 2 }, relays[1].next(0).?);
    try std.testing.expectEqual(null, relays[1].next(0));
    // The next one has to wait until the first has ended and some silence has passed.
    try std.testing.expectEqualStrings("busy", relays[0].send("AAEC", 60).?);
    try std.testing.expectEqual(null, relays[0].send("AQ", 200));
    try std.testing.expectEqualSlices(u8, &.{1}, relays[1].next(0).?);
    try std.testing.expectEqualStrings("packet", relays[1].send("not a packet", 0).?);
}

test "nothing is sent while the other side is sending" {
    var device: lirc.Device = .{};
    var relay: Relay = .{ .light = .{ .lirc = &device } };
    _ = relay.assembler.feed(timings.sample(.pulse, 3600));
    try std.testing.expectEqualStrings("busy", relay.send("AAEC", 0).?);
}
