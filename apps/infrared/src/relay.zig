//! Sends and hears packets for a game for two, as light: `qubix-infrared --relay`. kit/relay.zig has the lines that it and
//! the game say, and packet.zig the light.
//!
//!     ready infrared <packet us>    how long the longest packet takes
//!     failed busy                   the other side is sending right now, or the last packet has just gone out
//!     failed light                  this device can't send light, and won't the next time either
//!
//! Nobody answers here: the game sends again until it hears the other side. A device hears its own light too when a wall
//! throws it back, so what comes in while it sends is dropped.
//!
//! For two copies on one computer QUBIX_IR_SIM names a folder. Each copy writes what it sends into a file there, and reads
//! those of the others.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const lirc = @import("lirc.zig");
const packet = @import("packet.zig");
const timings = @import("timings.zig");

/// The receiver needs this much silence to know that a packet has ended.
const silence_ms = 2 * timings.gap_us / 1000;
const poll_ms = 10;
/// How long a goodbye may wait for the light of others after the game has gone.
const farewell_ms = 1_000;

/// The light between copies on one computer: a line of timings for each packet. The first byte of a file says nothing: a
/// lock is on it, and Windows keeps the bytes under a lock from everyone else.
pub const Folder = struct {
    io: std.Io,
    dir: std.Io.Dir,
    /// It is locked while this copy runs. The lock ends with the process, also after a crash, so a file without one is of
    /// a game that is over.
    own: std.Io.File,
    own_name: [name_len]u8,
    written: u64 = locked_size,
    others: [4]?Other = @splat(null),

    /// Another copy, and how much of its file was read. The file stays open, so a goodbye is still there when the copy has
    /// deleted it, and a new one with the same name is another file.
    const Other = struct { inode: std.Io.File.INode, file: std.Io.File, offset: u64 };

    /// How much of a file the lock of the standard library covers on Windows, from its start.
    const locked_size = 1;
    const name_len = "12345678.ir".len;
    const max_line = packet.max_len * 6;

    fn openAs(io: std.Io, path: []const u8, name: [name_len]u8) !Folder {
        const dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
        errdefer dir.close(io);
        // Somebody may still read an old one of this name, so it isn't written over.
        dir.deleteFile(io, &name) catch |err| if (err != error.FileNotFound) return err;
        var self: Folder = .{ .io = io, .dir = dir, .own = try dir.createFile(io, &name, .{ .exclusive = true, .lock = .exclusive }), .own_name = name };
        // What was sent before this copy looked is gone, as with light.
        self.findOthers(true);
        return self;
    }

    pub fn open(io: std.Io, path: []const u8) !Folder {
        var random: [4]u8 = undefined;
        io.random(&random);
        var name: [name_len]u8 = undefined;
        _ = std.fmt.bufPrint(&name, "{x:0>8}.ir", .{std.mem.readInt(u32, &random, .little)}) catch unreachable;
        return openAs(io, path, name);
    }

    pub fn close(self: *Folder) void {
        for (&self.others) |*place| if (place.*) |other| other.file.close(self.io);
        // First the name, so that nobody finds a file whose copy has ended.
        self.dir.deleteFile(self.io, &self.own_name) catch {};
        self.own.close(self.io);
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

    /// Whether the copy that writes this file still runs.
    fn isAlive(self: *const Folder, other: std.Io.File) bool {
        const is_free = other.tryLock(self.io, .shared) catch return true;
        if (is_free) other.unlock(self.io);
        return !is_free;
    }

    fn isKnown(self: *const Folder, inode: std.Io.File.INode) bool {
        for (&self.others) |*place| if (place.*) |*other| if (other.inode == inode) return true;
        return false;
    }

    /// Adds the copies that started since, from the start of their files, or from their end.
    fn findOthers(self: *Folder, from_end: bool) void {
        var entries = self.dir.iterate();
        while (entries.next(self.io) catch null) |entry| {
            if (entry.name.len != name_len or !std.mem.endsWith(u8, entry.name, ".ir") or std.mem.eql(u8, entry.name, &self.own_name)) continue;
            const place = for (&self.others) |*place| {
                if (place.* == null) break place;
            } else return;
            const found = kit.paths.openFile(self.io, self.dir, entry.name, .{}) catch continue;
            const stat = found.stat(self.io) catch null;
            if (stat == null or self.isKnown(stat.?.inode) or !self.isAlive(found)) {
                found.close(self.io);
                continue;
            }
            place.* = .{ .inode = stat.?.inode, .file = found, .offset = if (from_end) @max(stat.?.size, locked_size) else locked_size };
        }
    }

    /// The next packet of the copies that are known. One that has ended gives its place away after its last packet.
    fn hear(self: *Folder, out: *[packet.max_len]u32) ?[]const u32 {
        for (&self.others) |*place| while (place.*) |*other| {
            // Asked before reading, as its last packet may come in between.
            const is_alive = self.isAlive(other.file);
            var buffer: [max_line]u8 = undefined;
            const length = other.file.readPositionalAll(self.io, &buffer, other.offset) catch 0;
            const end = std.mem.indexOfScalar(u8, buffer[0..length], '\n') orelse {
                if (!is_alive) {
                    other.file.close(self.io);
                    place.* = null;
                }
                break;
            };
            other.offset += end + 1;
            var count: usize = 0;
            var words = std.mem.tokenizeScalar(u8, buffer[0..end], ' ');
            const is_packet = while (words.next()) |word| : (count += 1) {
                if (count == out.len) break false;
                out[count] = std.fmt.parseInt(u32, word, 10) catch break false;
            } else true;
            if (is_packet) return out[0..count];
        };
        return null;
    }

    fn receive(self: *Folder, out: *[packet.max_len]u32) ?[]const u32 {
        if (self.hear(out)) |frame| return frame;
        // Now the places of those that have ended are free for new ones.
        self.findOthers(false);
        return self.hear(out);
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

/// Sends the goodbye that was refused as somebody was sending, and waits until the light of the last packet has ended.
const Farewell = struct {
    relay: *Relay,
    word: ?[]const u8,
    until_ms: u64,

    /// False when the program can end.
    fn goesOn(self: *Farewell, now_ms: u64) bool {
        // What still comes in is for nobody, but it shows when the other side is done.
        while (self.relay.next(poll_ms)) |_| {}
        if (self.word) |word| {
            const why = if (now_ms < self.until_ms) self.relay.send(word, now_ms) orelse "" else "late";
            if (!std.mem.eql(u8, why, "busy")) self.word = null;
        }
        return self.word != null or now_ms < self.relay.quiet_until_ms;
    }
};

/// Passes packets on until the game has gone, or sends nothing for a while.
pub fn run(relay: *Relay, lines: *kit.relay.Lines) void {
    const all_ones: [packet.max_payload]u8 = @splat(0xFF);
    lines.say("ready infrared {d}", .{timings.duration(packet.encode(&all_ones, &relay.timings))});
    var last = nowMs(lines.io);
    var asked_ms = last;
    // The last packet, if it was refused only for now.
    var refused_buffer: [32]u8 = undefined;
    var refused: ?[]const u8 = null;
    while (true) {
        const now = nowMs(lines.io);
        var elapsed: u32 = @intCast(@min(now - last, 1000));
        last = now;
        while (relay.next(elapsed)) |payload| : (elapsed = 0) {
            var word: [32]u8 = undefined;
            lines.say("heard {s}", .{kit.relay.encode(payload, &word)});
        }
        if (now > asked_ms + kit.relay.idle_ms) return lines.say("problem Nobody played for 3 minutes, so infrared is off.", .{});
        const line = lines.next(poll_ms) catch {
            var farewell: Farewell = .{ .relay = relay, .word = refused, .until_ms = nowMs(lines.io) + farewell_ms };
            while (farewell.goesOn(nowMs(lines.io))) lines.io.sleep(.fromMilliseconds(poll_ms), .awake) catch return;
            return;
        } orelse continue;
        const word = std.mem.cutPrefix(u8, line, "send ") orelse continue;
        asked_ms = now;
        refused = null;
        if (relay.send(word, now)) |why| {
            lines.say("failed {s}", .{why});
            if (std.mem.eql(u8, why, "busy")) {
                @memcpy(refused_buffer[0..word.len], word);
                refused = refused_buffer[0..word.len];
            }
        } else lines.say("sent", .{});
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

test "a pipe in the shared folder isn't waited for" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var paths: [2][128]u8 = undefined;
    const path = try std.fmt.bufPrint(&paths[0], ".zig-cache/tmp/{s}", .{directory.sub_path});
    const name: [Folder.name_len]u8 = @splat('0');
    var pipes: kit.paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&paths[1], "{s}/{s}.ir", .{ path, name[0 .. Folder.name_len - ".ir".len] })});
    var folder: Folder = try .open(io, path);
    defer folder.close();
    folder.findOthers(false);
    try pipes.expectNoWait();
    for (folder.others) |other| try std.testing.expect(other == null);
}

test "a game that is over isn't heard again, and a new one is heard from its first packet to its last" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPath(io, &path_buffer)];
    var out: [packet.max_len]u32 = undefined;
    try directory.dir.writeFile(io, .{ .sub_path = "00000001.ir", .data = "100 200 300 \n" });
    var reader: Folder = try .open(io, path);
    defer reader.close();
    // The file of a copy that crashed.
    try std.testing.expectEqual(null, reader.receive(&out));
    for (0..3) |game| {
        // The same name each time, also that of the file that was left.
        var writer: Folder = try .openAs(io, path, "00000001.ir".*);
        // A copy looks every few milliseconds, so it finds the other one before that has ended.
        if (game != 1) try std.testing.expectEqual(null, reader.receive(&out));
        try writer.send(&.{ 100, 200, 301 });
        if (game == 1) try std.testing.expectEqualSlices(u32, &.{ 100, 200, 301 }, reader.receive(&out).?);
        // Whoever comes later hears only what is sent from then on.
        var late: Folder = try .open(io, path);
        defer late.close();
        try std.testing.expectEqual(null, late.receive(&out));
        try writer.send(&.{ 100, 200, 302 });
        try std.testing.expectEqualSlices(u32, &.{ 100, 200, 302 }, late.receive(&out).?);
        // The goodbye is heard after the copy has gone.
        writer.close();
        if (game != 1) try std.testing.expectEqualSlices(u32, &.{ 100, 200, 301 }, reader.receive(&out).?);
        try std.testing.expectEqualSlices(u32, &.{ 100, 200, 302 }, reader.receive(&out).?);
        try std.testing.expectEqual(null, reader.receive(&out));
    }
    // A copy that ends and starts again at once, with a packet of the same size.
    var first: Folder = try .openAs(io, path, "00000002.ir".*);
    try first.send(&.{ 100, 200, 303 });
    try std.testing.expectEqualSlices(u32, &.{ 100, 200, 303 }, reader.receive(&out).?);
    first.close();
    var second: Folder = try .openAs(io, path, "00000002.ir".*);
    defer second.close();
    try second.send(&.{ 100, 200, 304 });
    try std.testing.expectEqualSlices(u32, &.{ 100, 200, 304 }, reader.receive(&out).?);
}

test "nothing that a copy says is in the byte that Windows keeps from the others" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPath(io, &path_buffer)];
    var out: [packet.max_len]u32 = undefined;
    var reader: Folder = try .open(io, path);
    defer reader.close();
    var writer: Folder = try .openAs(io, path, "00000001.ir".*);
    defer writer.close();
    try writer.send(&.{ 100, 200, 301 });
    const file = try directory.dir.openFile(io, "00000001.ir", .{ .mode = .write_only });
    defer file.close(io);
    // Windows refuses this. Other systems let anyone write under a lock, so there it shows what the byte is for.
    file.writePositionalAll(io, "x", 0) catch {};
    try std.testing.expectEqualSlices(u32, &.{ 100, 200, 301 }, (reader.receive(&out) orelse return error.TestUnexpectedResult));
    try std.testing.expect(reader.isAlive(reader.others[0].?.file));
}

test "a new copy is heard at once where all places belong to ones that have ended" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPath(io, &path_buffer)];
    var out: [packet.max_len]u32 = undefined;
    var reader: Folder = try .open(io, path);
    defer reader.close();
    for (0..3) |_| {
        // As many as there are places, all with the names of ones before.
        var writers: [reader.others.len]Folder = undefined;
        for (&writers, 1..) |*writer, number| {
            var name = "00000000.ir".*;
            name[7] = '0' + @as(u8, @intCast(number));
            writer.* = try .openAs(io, path, name);
        }
        try std.testing.expectEqual(null, reader.receive(&out));
        for (&writers) |*writer| writer.close();
        var next: Folder = try .openAs(io, path, "00000001.ir".*);
        defer next.close();
        try next.send(&.{ 100, 200, 300 });
        try std.testing.expectEqualSlices(u32, &.{ 100, 200, 300 }, (reader.receive(&out) orelse return error.TestUnexpectedResult));
    }
    try std.testing.expectEqual(null, reader.receive(&out));
    for (&reader.others) |other| try std.testing.expect(other == null);
}

test "a goodbye goes out after the light before it, and its own light may end" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPath(io, &path_buffer)];
    var folder: Folder = try .open(io, path);
    defer folder.close();
    var relay: Relay = .{ .light = .{ .folder = &folder } };
    try std.testing.expectEqual(null, relay.send("AAEC", 0));
    const before = folder.written;
    var farewell: Farewell = .{ .relay = &relay, .word = "BwAA", .until_ms = 10 + farewell_ms };
    var now: u64 = 10;
    var sent_ms: ?u64 = null;
    while (farewell.goesOn(now)) : (now += poll_ms) {
        if (sent_ms == null and folder.written > before) sent_ms = now;
    }
    try std.testing.expect(sent_ms.? > 50 and now >= sent_ms.? + 50 and now < 500);
    // Without a packet before it there is nothing to wait for.
    farewell = .{ .relay = &relay, .word = null, .until_ms = now + farewell_ms };
    try std.testing.expect(!farewell.goesOn(now));
}

test "nothing is sent while the other side is sending" {
    var device: lirc.Device = .{};
    var relay: Relay = .{ .light = .{ .lirc = &device } };
    _ = relay.assembler.feed(timings.sample(.pulse, 3600));
    try std.testing.expectEqualStrings("busy", relay.send("AAEC", 0).?);
    // A goodbye doesn't wait for it without an end.
    var farewell: Farewell = .{ .relay = &relay, .word = "AAEC", .until_ms = farewell_ms };
    try std.testing.expect(farewell.goesOn(0) and !farewell.goesOn(farewell_ms));
    // Nor is a device without a transmitter only busy.
    relay = .{ .light = .{ .lirc = &device } };
    try std.testing.expectEqualStrings("light", relay.send("AAEC", 0).?);
}
