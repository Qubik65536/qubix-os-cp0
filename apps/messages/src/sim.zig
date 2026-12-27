//! The simulated radio, for the emulator and the tests: frames between two copies of Messages,
//! with loss, late packets and a busy channel.
//!
//! A frame stays in the air for its time on air. Meanwhile the receiver senses a busy channel,
//! as channel activity detection (CAD) would, and hears the frame only when it ends. Like a real
//! radio it is half-duplex: a frame that arrives while this side sends is lost. And it hears only what was sent
//! with the settings that it has itself.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");

/// Trouble to add to the link: QUBIX_LORA_FAULTS=loss=20,late=500,busy=10.
pub const Faults = struct {
    /// Frames lost, in percent.
    loss_percent: u8 = 0,
    /// Each frame arrives up to this much later than it ends, so frames can overtake each other.
    late_ms: u32 = 0,
    /// The share of time that something else uses the channel, in percent.
    busy_percent: u8 = 0,

    pub fn parse(text: []const u8) !Faults {
        var faults: Faults = .{};
        var parts = std.mem.tokenizeAny(u8, text, ", ");
        while (parts.next()) |part| {
            const equals = std.mem.indexOfScalar(u8, part, '=') orelse return error.InvalidFaults;
            const name = part[0..equals];
            const value = std.fmt.parseInt(u32, part[equals + 1 ..], 10) catch return error.InvalidFaults;
            if (std.mem.eql(u8, name, "loss")) {
                faults.loss_percent = @intCast(@min(value, 100));
            } else if (std.mem.eql(u8, name, "late")) {
                faults.late_ms = value;
            } else if (std.mem.eql(u8, name, "busy")) {
                faults.busy_percent = @intCast(@min(value, 100));
            } else return error.InvalidFaults;
        }
        return faults;
    }
};

pub const Packet = struct {
    bytes: [frame.max_packet]u8 = undefined,
    len: usize = 0,
    /// The settings it was sent with: see Plan.tag.
    tag: u32 = 0,

    fn of(bytes: []const u8, tag: u32) Packet {
        var packet: Packet = .{ .len = bytes.len, .tag = tag };
        @memcpy(packet.bytes[0..bytes.len], bytes);
        return packet;
    }
};

/// Frames that one side has sent and the other hasn't heard yet. When it is full, new frames
/// are lost, as in a radio's full receive buffer.
const Queue = struct {
    packets: [16]Packet = undefined,
    start: usize = 0,
    count: usize = 0,

    fn push(self: *Queue, bytes: []const u8, tag: u32) void {
        if (self.count == self.packets.len) return;
        self.packets[(self.start + self.count) % self.packets.len] = .of(bytes, tag);
        self.count += 1;
    }

    fn pop(self: *Queue) ?Packet {
        if (self.count == 0) return null;
        const packet = self.packets[self.start];
        self.start = (self.start + 1) % self.packets.len;
        self.count -= 1;
        return packet;
    }
};

/// The air between two radios in one process, such as the app and its simulated peer.
pub const Air = struct {
    /// What each side has sent, for the other to hear.
    sent: [2]Queue = .{ .{}, .{} },
};

/// The air between copies of the app on one computer: a shared folder. Each copy appends the
/// frames it sends to a file of its own, each after a length byte and four for the settings, and reads the others.
/// The first byte says nothing: a lock is on it, and Windows keeps the bytes under a lock from everyone else.
/// Then comes a mark of this run, so a copy that starts with the number of an earlier one isn't taken for it.
pub const Folder = struct {
    io: std.Io,
    dir: std.Io.Dir,
    own: std.Io.File,
    own_name: [8]u8,
    written: u64 = first_frame,
    peers: [max_peers]Peer = undefined,
    peer_count: usize = 0,

    const max_peers = 4;
    const before = 5;
    /// How much of a file the lock of the standard library covers on Windows, from its start.
    const locked_size = 1;
    const mark_size = 8;
    const first_frame = locked_size + mark_size;
    const Mark = [mark_size]u8;
    /// A mark of null is that of a copy that has only begun its file.
    const Peer = struct { name: [8]u8, mark: ?Mark, offset: u64 };

    pub fn open(io: std.Io, path: []const u8, id: u16) !Folder {
        const cwd = std.Io.Dir.cwd();
        cwd.createDirPath(io, path) catch {};
        const dir = try cwd.openDir(io, path, .{ .iterate = true });
        errdefer dir.close(io);
        var name: [8]u8 = undefined;
        _ = std.fmt.bufPrint(&name, "{x:0>4}.air", .{id}) catch unreachable;
        var folder: Folder = .{ .io = io, .dir = dir, .own = try dir.createFile(io, &name, .{ .truncate = true }), .own_name = name };
        // While a copy runs it holds its file, so that the others know when it has left.
        _ = folder.own.tryLock(io, .exclusive) catch false;
        errdefer folder.own.close(io);
        var mark: Mark = undefined;
        io.random(&mark);
        try folder.own.writePositionalAll(io, &mark, locked_size);
        // What others sent before this copy started is history, not news.
        folder.scan(true);
        return folder;
    }

    /// Whether the copy that writes a file has ended.
    fn hasLeft(self: *Folder, name: *const [8]u8) bool {
        const file = kit.paths.openFile(self.io, self.dir, name, .{}) catch return true;
        defer file.close(self.io);
        return file.tryLock(self.io, .shared) catch false;
    }

    /// The mark of the run that a file is from, or null while it isn't written yet.
    fn markOf(self: *Folder, file: std.Io.File) ?Mark {
        var mark: Mark = undefined;
        const length = file.readPositionalAll(self.io, &mark, locked_size) catch return null;
        return if (length == mark.len) mark else null;
    }

    fn takeFrom(self: *Folder, peer: *Peer) ?Packet {
        const file = kit.paths.openFile(self.io, self.dir, &peer.name, .{}) catch return null;
        defer file.close(self.io);
        const mark = self.markOf(file) orelse return null;
        // Another copy has started with the same number, and began its file anew.
        if (peer.mark == null or !std.mem.eql(u8, &peer.mark.?, &mark)) {
            peer.mark = mark;
            peer.offset = first_frame;
        }
        var record: [before + frame.max_packet]u8 = undefined;
        const length = file.readPositionalAll(self.io, &record, peer.offset) catch return null;
        // A record still being written waits for the next poll.
        if (length == 0 or record[0] > frame.max_packet or length < before + @as(usize, record[0])) return null;
        peer.offset += before + @as(usize, record[0]);
        return .of(record[before..][0..record[0]], std.mem.readInt(u32, record[1..before], .little));
    }

    /// A place for one more: a new one, or that of a copy that has left and whose last frames were all heard. Null while there
    /// is none.
    fn place(self: *Folder) ?*Peer {
        if (self.peer_count < max_peers) {
            self.peer_count += 1;
            return &self.peers[self.peer_count - 1];
        }
        for (&self.peers) |*peer| {
            var rest = peer.*;
            if (self.hasLeft(&peer.name) and self.takeFrom(&rest) == null) return peer;
        }
        return null;
    }

    fn scan(self: *Folder, skip_existing: bool) void {
        var entries = self.dir.iterate();
        while (entries.next(self.io) catch null) |entry| {
            if (entry.name.len != 8 or !std.mem.endsWith(u8, entry.name, ".air")) continue;
            if (std.mem.eql(u8, entry.name, &self.own_name)) continue;
            const known = for (self.peers[0..self.peer_count]) |peer| {
                if (std.mem.eql(u8, &peer.name, entry.name)) break true;
            } else false;
            if (known) continue;
            const name = entry.name[0..8];
            // One that has left may have given its place away, and must not come back with all that it ever said.
            if (self.peer_count == max_peers and self.hasLeft(name)) continue;
            const found = if (skip_existing) self.present(name) orelse continue else Peer{ .name = name.*, .mark = null, .offset = 0 };
            (self.place() orelse return).* = found;
        }
    }

    /// A file as it is now, with all that was said in it already heard.
    fn present(self: *Folder, name: *const [8]u8) ?Peer {
        const file = kit.paths.openFile(self.io, self.dir, name, .{}) catch return null;
        defer file.close(self.io);
        // The mark comes before the size: if the file begins anew in between, the mark is an old one, and all of it is news.
        const mark = self.markOf(file);
        return .{ .name = name.*, .mark = mark, .offset = (file.stat(self.io) catch return null).size };
    }

    pub fn close(self: *Folder) void {
        self.own.close(self.io);
        self.dir.close(self.io);
    }

    fn put(self: *Folder, bytes: []const u8, tag: u32) void {
        var record: [before + frame.max_packet]u8 = undefined;
        record[0] = @intCast(bytes.len);
        std.mem.writeInt(u32, record[1..before], tag, .little);
        @memcpy(record[before..][0..bytes.len], bytes);
        self.own.writePositionalAll(self.io, record[0 .. before + bytes.len], self.written) catch return;
        self.written += before + bytes.len;
    }

    fn take(self: *Folder) ?Packet {
        self.scan(false);
        for (self.peers[0..self.peer_count]) |*peer| if (self.takeFrom(peer)) |packet| return packet;
        return null;
    }
};

pub const Transport = union(enum) {
    memory: struct { air: *Air, side: u1 },
    folder: *Folder,

    fn put(self: Transport, bytes: []const u8, tag: u32) void {
        switch (self) {
            .memory => |memory| memory.air.sent[memory.side].push(bytes, tag),
            .folder => |folder| folder.put(bytes, tag),
        }
    }

    fn take(self: Transport) ?Packet {
        return switch (self) {
            .memory => |memory| memory.air.sent[1 - memory.side].pop(),
            .folder => |folder| folder.take(),
        };
    }
};

const Delivery = struct { packet: Packet, at_ms: u64 };

/// A slot of the channel's other traffic, in milliseconds.
const noise_slot_ms = 200;

fn mix(value: u64) u64 {
    var z = value +% 0x9E3779B97F4A7C15;
    z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
    z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
    return z ^ (z >> 31);
}

fn milliseconds(microseconds: u64) u64 {
    return (microseconds + 999) / 1000;
}

pub const Sim = struct {
    transport: Transport,
    plan: airtime.Plan = .{},
    faults: Faults = .{},
    seed: u64,
    prng: std.Random.DefaultPrng,
    tx_until_ms: u64 = 0,
    busy_until_ms: u64 = 0,
    deliveries: [16]?Delivery = @splat(null),
    /// For the tests: the radio fails at this, as a real one can.
    broken: Broken = .{},

    pub const Broken = struct { tune: bool = false, restart: bool = false, signal: bool = false, send: bool = false, end: bool = false, receive: bool = false };

    pub fn init(transport: Transport, faults: Faults, seed: u64) Sim {
        return .{ .transport = transport, .faults = faults, .seed = seed, .prng = .init(seed) };
    }

    /// Changes the settings. What is on its way with the old ones is no longer heard.
    pub fn tune(self: *Sim, plan: airtime.Plan) error{RadioFailed}!void {
        // The settings are gone either way.
        self.plan = plan;
        self.tx_until_ms = 0;
        if (self.broken.tune) return error.RadioFailed;
        self.deliveries = @splat(null);
        self.busy_until_ms = 0;
    }

    pub fn restart(self: *Sim, plan: airtime.Plan) error{RadioFailed}!void {
        if (self.broken.restart) return error.RadioFailed;
        const was_broken = self.broken.tune;
        self.broken.tune = false;
        defer self.broken.tune = was_broken;
        try self.tune(plan);
    }

    /// Always the same: it stands for a radio some houses away.
    pub fn lastSignal(_: *const Sim) ?i16 {
        return -87;
    }

    pub fn wasSent(self: *const Sim) bool {
        return !self.broken.end;
    }

    fn percent(self: *Sim, chance: u8) bool {
        return self.prng.random().uintLessThan(u8, 100) < chance;
    }

    /// Takes what has reached the antenna: decides its fate and when it is heard.
    fn pump(self: *Sim, now_ms: u64) void {
        while (self.transport.take()) |packet| {
            if (packet.tag != self.plan.tag()) continue;
            const on_air = milliseconds(self.plan.modem.timeOnAirUs(packet.len));
            self.busy_until_ms = @max(self.busy_until_ms, now_ms + on_air);
            if (now_ms < self.tx_until_ms or self.percent(self.faults.loss_percent)) continue;
            const late = if (self.faults.late_ms > 0) self.prng.random().uintAtMost(u32, self.faults.late_ms) else 0;
            for (&self.deliveries) |*slot| if (slot.* == null) {
                slot.* = .{ .packet = packet, .at_ms = now_ms + on_air + late };
                break;
            };
        }
    }

    fn noise(self: *const Sim, now_ms: u64) bool {
        if (self.faults.busy_percent == 0) return false;
        return mix(self.seed ^ (now_ms / noise_slot_ms)) % 100 < self.faults.busy_percent;
    }

    pub fn transmitting(self: *const Sim, now_ms: u64) bool {
        return now_ms < self.tx_until_ms;
    }

    pub fn channelBusy(self: *Sim, now_ms: u64) error{RadioFailed}!bool {
        if (self.broken.signal) return error.RadioFailed;
        self.pump(now_ms);
        return now_ms < self.busy_until_ms or self.noise(now_ms);
    }

    pub fn send(self: *Sim, bytes: []const u8, now_ms: u64) error{ Transmitting, RadioFailed }!void {
        if (self.transmitting(now_ms)) return error.Transmitting;
        if (self.broken.send) return error.RadioFailed;
        self.tx_until_ms = now_ms + milliseconds(self.plan.modem.timeOnAirUs(bytes.len));
        self.transport.put(bytes, self.plan.tag());
    }

    /// The earliest frame that has been heard by now, if any.
    pub fn receive(self: *Sim, now_ms: u64, buffer: *[frame.max_packet]u8) error{RadioFailed}!?[]const u8 {
        if (self.broken.receive) return error.RadioFailed;
        self.pump(now_ms);
        var earliest: ?*?Delivery = null;
        for (&self.deliveries) |*slot| {
            const delivery = slot.* orelse continue;
            if (delivery.at_ms > now_ms) continue;
            if (earliest == null or delivery.at_ms < earliest.?.*.?.at_ms) earliest = slot;
        }
        const slot = earliest orelse return null;
        const packet = slot.*.?.packet;
        slot.* = null;
        @memcpy(buffer[0..packet.len], packet.bytes[0..packet.len]);
        return buffer[0..packet.len];
    }
};

/// Two radios that hear each other through `air`.
pub fn pair(air: *Air, faults: Faults, seed: u64) [2]Sim {
    return .{
        .init(.{ .memory = .{ .air = air, .side = 0 } }, faults, seed),
        .init(.{ .memory = .{ .air = air, .side = 1 } }, faults, mix(seed)),
    };
}

test "faults are read from the environment's text" {
    const faults = try Faults.parse("loss=20,late=500, busy=150");
    try std.testing.expectEqual(Faults{ .loss_percent = 20, .late_ms = 500, .busy_percent = 100 }, faults);
    try std.testing.expectEqual(Faults{}, try Faults.parse(""));
    try std.testing.expectError(error.InvalidFaults, Faults.parse("loss"));
    try std.testing.expectError(error.InvalidFaults, Faults.parse("noise=3"));
}

test "a frame is heard when its time on air ends, and the channel is busy meanwhile" {
    var air: Air = .{};
    var radios = pair(&air, .{}, 1);
    var buffer: [frame.max_packet]u8 = undefined;
    // 13 bytes at SF7 and 250 kHz take 23.04 ms.
    try radios[0].send("Hello, radio!", 1000);
    try std.testing.expect(radios[0].transmitting(1000));
    try std.testing.expectError(error.Transmitting, radios[0].send("again", 1010));
    try std.testing.expect(try radios[1].channelBusy(1000));
    try std.testing.expectEqual(null, try radios[1].receive(1023, &buffer));
    try std.testing.expectEqualStrings("Hello, radio!", (try radios[1].receive(1024, &buffer)).?);
    try std.testing.expect(!try radios[1].channelBusy(1024));
    try std.testing.expectEqual(null, try radios[1].receive(5000, &buffer));
}

test "a radio hears only what has its own settings" {
    var air: Air = .{};
    var radios = pair(&air, .{}, 1);
    var buffer: [frame.max_packet]u8 = undefined;
    try radios[0].tune(airtime.Region.europe.plan(.lora, .public));
    try radios[0].send("Hello", 0);
    try std.testing.expect(!try radios[1].channelBusy(0));
    try std.testing.expectEqual(null, try radios[1].receive(5000, &buffer));
    try radios[1].tune(airtime.Region.europe.plan(.lora, .public));
    try radios[0].send("Hello", 5000);
    try std.testing.expect(try radios[1].channelBusy(5000));
    try std.testing.expectEqualStrings("Hello", (try radios[1].receive(8000, &buffer)).?);
}

test "loss drops about the share asked for" {
    var air: Air = .{};
    var radios = pair(&air, .{ .loss_percent = 30 }, 7);
    var buffer: [frame.max_packet]u8 = undefined;
    var heard: usize = 0;
    var now: u64 = 0;
    for (0..1000) |_| {
        try radios[0].send("ping", now);
        now += 100;
        if (try radios[1].receive(now, &buffer) != null) heard += 1;
    }
    try std.testing.expect(heard > 640 and heard < 760);
}

test "late frames can overtake earlier ones, and every one still arrives once" {
    var air: Air = .{};
    var radios = pair(&air, .{ .late_ms = 2000 }, 3);
    var buffer: [frame.max_packet]u8 = undefined;
    var now: u64 = 0;
    for (0..10) |index| {
        try radios[0].send(&.{@intCast(index)}, now);
        now += 50;
        _ = try radios[1].channelBusy(now);
    }
    var seen: [10]bool = @splat(false);
    var in_order = true;
    var last: u8 = 0;
    while (now < 5000) : (now += 10) {
        while (try radios[1].receive(now, &buffer)) |bytes| {
            try std.testing.expect(!seen[bytes[0]]);
            seen[bytes[0]] = true;
            if (bytes[0] < last) in_order = false;
            last = bytes[0];
        }
    }
    for (seen) |was_seen| try std.testing.expect(was_seen);
    try std.testing.expect(!in_order);
}

test "a busy channel is busy for about the share asked for, the same at every look" {
    var air: Air = .{};
    var radios = pair(&air, .{ .busy_percent = 25 }, 11);
    var busy: usize = 0;
    for (0..2000) |slot| {
        const now = slot * noise_slot_ms + 50;
        const first = try radios[0].channelBusy(now);
        try std.testing.expectEqual(first, try radios[0].channelBusy(now + 100));
        if (first) busy += 1;
    }
    try std.testing.expect(busy > 400 and busy < 600);
}

test "a frame that arrives while sending is lost" {
    var air: Air = .{};
    var radios = pair(&air, .{}, 5);
    var buffer: [frame.max_packet]u8 = undefined;
    try radios[0].send("one", 0);
    try radios[1].send("two", 0);
    try std.testing.expectEqual(null, try radios[1].receive(1000, &buffer));
    try std.testing.expectEqual(null, try radios[0].receive(1000, &buffer));
}

test "a folder serves any number of copies, one after another, and never brings old frames back" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try tmp.dir.realPath(io, &path_buffer)];
    var buffer: [frame.max_packet]u8 = undefined;
    // One copy stays, as the host of a game does, and its partner comes back again and again.
    var host_folder = try Folder.open(io, path, 1);
    var host: Sim = .init(.{ .folder = &host_folder }, .{}, 1);
    var now: u64 = 0;
    for (0..12) |round| {
        // The last one has the number of one that has left.
        var folder = try Folder.open(io, path, @intCast(2 + round % 11));
        var guest: Sim = .init(.{ .folder = &folder }, .{}, 2);
        for ([_]*Sim{ &guest, &host }, [_]*Sim{ &host, &guest }) |from, to| {
            const text = [_]u8{ 'a' + @as(u8, @intCast(round)), if (from == &host) 'h' else 'g' };
            try from.send(&text, now);
            _ = try to.channelBusy(now);
            now += 1000;
            errdefer std.debug.print("round {d}\n", .{round});
            try std.testing.expectEqualStrings(&text, try to.receive(now, &buffer) orelse "nothing");
            try std.testing.expectEqual(null, try to.receive(now, &buffer));
            try std.testing.expectEqual(null, try from.receive(now, &buffer));
        }
        // What it sends as it leaves still arrives.
        try guest.send("bye", now);
        folder.close();
        _ = try host.channelBusy(now);
        now += 1000;
        try std.testing.expectEqualStrings("bye", (try host.receive(now, &buffer)).?);
    }
}

test "a copy that starts again with the same number is heard from its first frame on" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try tmp.dir.realPath(io, &path_buffer)];
    // One that crashed, and never said goodbye.
    var crashed = try Folder.open(io, path, 2);
    crashed.put("old", 7);
    crashed.close();
    var reader = try Folder.open(io, path, 1);
    defer reader.close();
    try std.testing.expectEqual(null, reader.take());
    // Every first frame is as long as all that was said before it.
    for ([_][]const u8{ "one", "two", "six" }) |text| {
        var writer = try Folder.open(io, path, 2);
        writer.put(text, 7);
        // It may leave before the reader looks.
        writer.close();
        const packet = reader.take() orelse return error.TestUnexpectedResult;
        try std.testing.expectEqualStrings(text, packet.bytes[0..packet.len]);
        try std.testing.expectEqual(null, reader.take());
    }
    // A file that a copy has only begun says nothing yet, and nothing of it is lost.
    try tmp.dir.writeFile(io, .{ .sub_path = "0003.air", .data = "begun" });
    try std.testing.expectEqual(null, reader.take());
    var late = try Folder.open(io, path, 3);
    defer late.close();
    late.put("new", 7);
    const packet = reader.take() orelse return error.TestUnexpectedResult;
    try std.testing.expectEqualStrings("new", packet.bytes[0..packet.len]);
}

test "nothing that a copy says is in the byte that Windows keeps from the others" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try tmp.dir.realPath(io, &path_buffer)];
    var reader = try Folder.open(io, path, 1);
    defer reader.close();
    var writer = try Folder.open(io, path, 2);
    defer writer.close();
    const file = try tmp.dir.openFile(io, "0002.air", .{ .mode = .write_only });
    defer file.close(io);
    for ([_][]const u8{ "one", "two" }) |text| {
        // Windows refuses this. Other systems let anyone write under a lock, so there it shows what the byte is for.
        file.writePositionalAll(io, text[0..1], 0) catch {};
        writer.put(text, 7);
        const packet = reader.take() orelse return error.TestUnexpectedResult;
        try std.testing.expectEqualStrings(text, packet.bytes[0..packet.len]);
        try std.testing.expectEqual(null, reader.take());
        try std.testing.expect(!reader.hasLeft("0002.air"));
    }
}

test "a pipe in the shared folder isn't waited for" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var paths: [2][128]u8 = undefined;
    const path = try std.fmt.bufPrint(&paths[0], ".zig-cache/tmp/{s}", .{tmp.sub_path});
    var pipes: kit.paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&paths[1], "{s}/pipe.air", .{path})});
    var folder = try Folder.open(io, path, 0xA11C);
    defer folder.close();
    folder.scan(false);
    const packet = if (folder.peer_count > 0) folder.takeFrom(&folder.peers[0]) else null;
    const has_left = folder.hasLeft("pipe.air");
    try pipes.expectNoWait();
    try std.testing.expect(packet == null and has_left);
}

test "two copies talk through a folder" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const length = try tmp.dir.realPath(io, &path_buffer);
    const path = path_buffer[0..length];
    var first = try Folder.open(io, path, 0xA11C);
    var second = try Folder.open(io, path, 0x5A44);
    var a: Sim = .init(.{ .folder = &first }, .{}, 1);
    var b: Sim = .init(.{ .folder = &second }, .{}, 2);
    var buffer: [frame.max_packet]u8 = undefined;
    // A frame is heard its time on air after the receiver finds it, so each side polls as the
    // app does with every tick.
    try a.send("over the folder", 0);
    _ = try b.channelBusy(0);
    try std.testing.expectEqualStrings("over the folder", (try b.receive(1000, &buffer)).?);
    try b.send("and back", 2000);
    _ = try a.channelBusy(2000);
    try std.testing.expectEqualStrings("and back", (try a.receive(3000, &buffer)).?);
    try std.testing.expectEqual(null, try a.receive(4000, &buffer));
    // A third copy starts later and hears only what is sent after it.
    var third_folder = try Folder.open(io, path, 0x7777);
    var c: Sim = .init(.{ .folder = &third_folder }, .{}, 3);
    try std.testing.expectEqual(null, try c.receive(5000, &buffer));
    try a.send("all", 6000);
    _ = try c.channelBusy(6000);
    try std.testing.expectEqualStrings("all", (try c.receive(7000, &buffer)).?);
}
