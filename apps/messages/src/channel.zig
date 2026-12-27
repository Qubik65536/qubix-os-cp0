//! Private channels: who has the name and the password of a channel can read and write in it, and
//! nobody else. This file makes the key of a channel, and locks and opens its packets.
//!
//!     key       Argon2id of the password, with the name as salt: slow, so that guessing is slow too
//!     packet    Q 0x20 start:8 counter:4 locked:n tag:16
//!
//! A packet is locked with ChaCha20-Poly1305 (RFC 8439). The start is a random number that is new
//! whenever Messages starts, and the counter goes up with each packet. Together they are the nonce,
//! the number that must never be used twice with a key. The tag shows a change of a single bit.
//!
//! Someone without the key sees that a packet is sent, when, and how long it is. They see neither the
//! name of the channel, nor who sends, nor what. A recorded packet that is sent again is refused
//! while Messages runs. After a restart only its time tells that it is old: see frame.zig.

const std = @import("std");
const kit = @import("kit");
const frame = @import("frame.zig");

const Aead = std.crypto.aead.chacha_poly.ChaCha20Poly1305;
const Hash = std.crypto.hash.blake2.Blake2s256;
const argon2 = std.crypto.pwhash.argon2;

pub const Key = [Aead.key_length]u8;
const Nonce = [Aead.nonce_length]u8;

const nonce_at = 2;
const locked_at = nonce_at + Aead.nonce_length;
/// What a lock adds to the bytes inside it.
pub const overhead = locked_at + Aead.tag_length;

/// The longest name in bytes. It fits into the title bar and into a notice.
pub const max_name = 16;
/// A password can be tried against a recorded packet without asking anyone, so a short one is no use.
pub const min_password = 8;
pub const max_password = 63;

/// The second choice that RFC 9106 recommends: 64 MiB of memory, three passes, four lanes.
const cost: argon2.Params = .{ .t = 3, .m = 64 * 1024, .p = 4 };

/// Tells channels apart in the app. The open channel, which has no key, is 0.
pub const Id = u32;
pub const open_id: Id = 0;

/// Locks speech in the public channel. Every copy of Messages has it, so it hides nothing: it only gives open speech the same
/// packets as speech in a private channel.
pub const open_voice_key: Key = "Qubix Messages: open to everyone".*;

pub const Channel = struct {
    name: kit.Text(max_name),
    key: Key,

    fn derived(self: *const Channel, purpose: []const u8) [Hash.digest_length]u8 {
        var out: [Hash.digest_length]u8 = undefined;
        Hash.hash(purpose, &out, .{ .key = &self.key });
        return out;
    }

    pub fn id(self: *const Channel) Id {
        const digest = self.derived("qubix messages id");
        return @max(1, std.mem.readInt(u32, digest[0..4], .little));
    }

    /// Four digits that are the same on every device with this name and password. People compare
    /// them, since a wrong password only makes a channel silent.
    pub fn code(self: *const Channel) u16 {
        const digest = self.derived("qubix messages code");
        return @intCast(std.mem.readInt(u32, digest[0..4], .little) % 10_000);
    }
};

/// Capitals and spaces around a name make no difference, since people type it on two devices.
fn plainName(name: []const u8, buffer: *[max_name]u8) []const u8 {
    return std.ascii.lowerString(buffer, std.mem.trim(u8, name, " "));
}

/// Makes the key of a channel. It takes a second or two on the device.
pub fn makeKey(io: std.Io, name: []const u8, password: []const u8) !Key {
    var buffer: [max_name]u8 = undefined;
    // The salt has a fixed length, so that a name can't run into the text before it.
    var salt: [Hash.digest_length]u8 = undefined;
    var hash: Hash = .init(.{});
    hash.update("qubix messages channel 1:");
    hash.update(plainName(name, &buffer));
    hash.final(&salt);
    var key: Key = undefined;
    try argon2.kdf(std.heap.page_allocator, &key, password, &salt, cost, .argon2id, io);
    return key;
}

/// The packet's place in the sender's run, which is also its nonce.
pub const Place = struct {
    start: u64,
    counter: u32,

    fn nonce(self: Place) Nonce {
        var bytes: Nonce = undefined;
        std.mem.writeInt(u64, bytes[0..8], self.start, .little);
        std.mem.writeInt(u32, bytes[8..12], self.counter, .little);
        return bytes;
    }

    /// The place of the next packet. No two are the same.
    pub fn next(self: *Place) Place {
        const place = self.*;
        self.counter +%= 1;
        if (self.counter == 0) self.start +%= 1;
        return place;
    }
};

pub fn isLocked(packet: []const u8) bool {
    return packet.len >= overhead and packet[0] == frame.magic and packet[1] == frame.locked_version << 4;
}

/// Locks the plain bytes of a frame into a packet.
pub fn lock(key: *const Key, place: Place, plain: []const u8, out: *[frame.max_packet]u8) []const u8 {
    out[0] = frame.magic;
    out[1] = frame.locked_version << 4;
    const nonce = place.nonce();
    out[nonce_at..locked_at].* = nonce;
    const locked = out[locked_at..][0..plain.len];
    const tag = out[locked_at + plain.len ..][0..Aead.tag_length];
    Aead.encrypt(locked, tag, plain, out[0..nonce_at], nonce, key.*);
    return out[0 .. overhead + plain.len];
}

pub const Opened = struct { place: Place, plain: []const u8 };

/// Opens a packet, or returns null when it was locked with another key or has been changed.
pub fn open(key: *const Key, packet: []const u8, out: *[frame.max_packet]u8) ?Opened {
    if (!isLocked(packet) or packet.len > frame.max_packet) return null;
    const nonce = packet[nonce_at..locked_at];
    const length = packet.len - overhead;
    const tag = packet[locked_at + length ..][0..Aead.tag_length];
    Aead.decrypt(out[0..length], packet[locked_at..][0..length], tag.*, packet[0..nonce_at], nonce.*, key.*) catch return null;
    return .{ .place = .{ .start = std.mem.readInt(u64, nonce[0..8], .little), .counter = std.mem.readInt(u32, nonce[8..12], .little) }, .plain = out[0..length] };
}

/// Refuses packets that were heard before. For each sender it knows the newest packet and which of
/// the 64 before it have come, so packets may still overtake each other.
pub const Guard = struct {
    const Sender = struct { start: u64, newest: u32, heard: u64 };

    senders: [32]?Sender = @splat(null),
    next: usize = 0,

    /// Remembers a packet that was opened. False if it is a copy, or too old to tell.
    pub fn admit(self: *Guard, place: Place) bool {
        const sender = for (&self.senders) |*slot| {
            if (slot.*) |*sender| if (sender.start == place.start) break sender;
        } else {
            self.senders[self.next] = .{ .start = place.start, .newest = place.counter, .heard = 1 };
            self.next = (self.next + 1) % self.senders.len;
            return true;
        };
        if (place.counter > sender.newest) {
            const ahead = place.counter - sender.newest;
            sender.heard = if (ahead < 64) (sender.heard << @intCast(ahead)) | 1 else 1;
            sender.newest = place.counter;
            return true;
        }
        const behind = sender.newest - place.counter;
        if (behind >= 64) return false;
        const bit = @as(u64, 1) << @intCast(behind);
        if (sender.heard & bit != 0) return false;
        sender.heard |= bit;
        return true;
    }
};

/// Makes the key of a channel beside the app, which goes on drawing. It must stay in place meanwhile.
pub const Maker = struct {
    io: std.Io = undefined,
    name: kit.Text(max_name) = .{},
    password: [max_password]u8 = undefined,
    length: usize = 0,
    result: anyerror!Key = error.NotMade,
    done: std.atomic.Value(bool) = .init(false),
    future: ?std.Io.Future(void) = null,

    fn work(self: *Maker) void {
        defer self.done.store(true, .release);
        self.result = makeKey(self.io, self.name.get(), self.password[0..self.length]);
        std.crypto.secureZero(u8, &self.password);
    }

    /// Without room for a second task there is no key, as `take` says: making it here would stop the whole app for seconds.
    pub fn start(self: *Maker, io: std.Io, name: []const u8, password: []const u8) void {
        std.debug.assert(self.future == null and password.len <= max_password);
        self.* = .{ .io = io, .length = password.len };
        self.name.set(std.mem.trim(u8, name, " "));
        @memcpy(self.password[0..password.len], password);
        self.future = io.concurrent(work, .{self}) catch |err| blk: {
            self.result = err;
            std.crypto.secureZero(u8, &self.password);
            self.done.store(true, .release);
            break :blk .{ .any_future = null, .result = {} };
        };
    }

    pub fn isRunning(self: *const Maker) bool {
        return self.future != null;
    }

    /// The channel, once, when its key is made. The error says why there is none.
    pub fn take(self: *Maker) ?anyerror!Channel {
        var future = self.future orelse return null;
        if (!self.done.load(.acquire)) return null;
        future.await(self.io);
        self.future = null;
        defer std.crypto.secureZero(u8, std.mem.asBytes(&self.result));
        return .{ .name = self.name, .key = self.result catch |err| return err };
    }

    /// Waits for the work and forgets its result, before the app ends.
    pub fn close(self: *Maker) void {
        var future = self.future orelse return;
        future.await(self.io);
        self.future = null;
        self.result = error.NotMade;
    }
};

test "the lock is that of RFC 8439" {
    // The example of section 2.8.2, which has a nonce and additional data of its own.
    var key: Key = undefined;
    for (&key, 0x80..) |*byte, value| byte.* = @intCast(value);
    const nonce: Nonce = .{ 0x07, 0, 0, 0, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47 };
    const more = [_]u8{ 0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7 };
    const text = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
    var locked: [text.len]u8 = undefined;
    var tag: [16]u8 = undefined;
    Aead.encrypt(&locked, &tag, text, &more, nonce, key);
    try std.testing.expectEqualSlices(u8, &.{ 0xd3, 0x1a, 0x8d, 0x34 }, locked[0..4]);
    try std.testing.expectEqualSlices(u8, &.{ 0x1a, 0xe1, 0x0b, 0x59, 0x4f, 0x09, 0xe2, 0x6a, 0x7e, 0x90, 0x2e, 0xcb, 0xd0, 0x60, 0x06, 0x91 }, &tag);
}

test "a packet opens with its key alone, and only unchanged" {
    const key: Key = @splat(1);
    const other: Key = @splat(2);
    var packet_buffer: [frame.max_packet]u8 = undefined;
    var out: [frame.max_packet]u8 = undefined;
    const packet = lock(&key, .{ .start = 9, .counter = 4 }, "Meet me at the gate.", &packet_buffer);
    try std.testing.expectEqual(20 + overhead, packet.len);
    try std.testing.expectEqual(null, std.mem.indexOf(u8, packet, "gate"));
    const opened = open(&key, packet, &out).?;
    try std.testing.expectEqualStrings("Meet me at the gate.", opened.plain);
    try std.testing.expectEqual(Place{ .start = 9, .counter = 4 }, opened.place);
    try std.testing.expectEqual(null, open(&other, packet, &out));
    // Every bit counts, also those of the header and the nonce.
    for (0..packet.len) |at| for (0..8) |bit| {
        packet_buffer[at] ^= @as(u8, 1) << @intCast(bit);
        defer packet_buffer[at] ^= @as(u8, 1) << @intCast(bit);
        try std.testing.expectEqual(null, open(&key, packet, &out));
    };
    for (0..packet.len) |length| try std.testing.expectEqual(null, open(&key, packet[0..length], &out));
    // The same text looks different each time.
    var again: [frame.max_packet]u8 = undefined;
    const second = lock(&key, .{ .start = 9, .counter = 5 }, "Meet me at the gate.", &again);
    try std.testing.expect(!std.mem.eql(u8, packet[locked_at..], second[locked_at..]));
}

test "a place is never used twice" {
    var place: Place = .{ .start = 7, .counter = std.math.maxInt(u32) - 1 };
    const places = [_]Place{ place.next(), place.next(), place.next() };
    try std.testing.expectEqual(Place{ .start = 7, .counter = std.math.maxInt(u32) }, places[1]);
    try std.testing.expectEqual(Place{ .start = 8, .counter = 0 }, places[2]);
}

test "a copy is refused, and packets may overtake each other" {
    var guard: Guard = .{};
    for ([_]u32{ 5, 7, 6, 80 }) |counter| {
        try std.testing.expect(guard.admit(.{ .start = 1, .counter = counter }));
        try std.testing.expect(!guard.admit(.{ .start = 1, .counter = counter }));
    }
    // Within 64 packets the guard knows what came. Before that it can't tell.
    try std.testing.expect(guard.admit(.{ .start = 1, .counter = 17 }));
    try std.testing.expect(!guard.admit(.{ .start = 1, .counter = 17 }));
    try std.testing.expect(!guard.admit(.{ .start = 1, .counter = 16 }));
    // Another sender counts for itself.
    try std.testing.expect(guard.admit(.{ .start = 2, .counter = 5 }));
}

test "name and password make the key, without regard to capitals in the name" {
    const io = std.testing.io;
    var maker: Maker = .{};
    maker.start(io, " Friends ", "correct horse");
    while (!maker.done.load(.acquire)) io.sleep(.fromMilliseconds(5), .awake) catch {};
    const friends = try maker.take().?;
    try std.testing.expectEqual(null, maker.take());
    try std.testing.expectEqualStrings("Friends", friends.name.get());
    try std.testing.expect(std.mem.allEqual(u8, &maker.password, 0));
    try std.testing.expectEqual(friends.key, try makeKey(io, "friends", "correct horse"));
    const wrong: Channel = .{ .name = friends.name, .key = try makeKey(io, "friends", "Correct horse") };
    const elsewhere: Channel = .{ .name = friends.name, .key = try makeKey(io, "family", "correct horse") };
    for ([_]*const Channel{ &wrong, &elsewhere }) |other| {
        try std.testing.expect(!std.mem.eql(u8, &friends.key, &other.key));
        try std.testing.expect(friends.id() != other.id());
        try std.testing.expect(friends.code() != other.code());
    }
    // A later version must make the same key, or a channel would fall apart.
    var hex: [16]u8 = undefined;
    _ = std.fmt.bufPrint(&hex, "{x}", .{friends.key[0..8]}) catch unreachable;
    try std.testing.expectEqualStrings("38954d823d3f9cc7", &hex);
}

test "without room for a second task there is no key, the password goes, and the next try works" {
    const io = std.testing.io;
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    var maker: Maker = .{};
    maker.start(threaded.io(), "Friends", "correct horse");
    try std.testing.expect(maker.isRunning());
    try std.testing.expectError(error.ConcurrencyUnavailable, maker.take().?);
    try std.testing.expect(!maker.isRunning() and std.mem.allEqual(u8, &maker.password, 0));
    maker.start(io, "Friends", "correct horse");
    while (!maker.done.load(.acquire)) io.sleep(.fromMilliseconds(5), .awake) catch {};
    _ = try maker.take().?;
}
