//! What Messages sends in a private channel: texts, their acknowledgements, and voice. Numbers are little-endian.
//!
//!     text    kind time:4 sender:2 sequence:2 [name] text:0..120
//!     ack     kind time:4 sender:2 sequence:2 to:2
//!     voice   kind time:4 sender:2 session:1 sequence:2 flags:1 speech:26
//!
//! It has no checksum, since the lock around it notices every change: channel.zig describes it. The name is
//! written as in the public channel, whose format public.zig has.
//!
//! The time is that of the sender's clock, in seconds since 1970, or 0 when it isn't set. It
//! tells a new text from one that someone recorded and sends again another day.
//!
//! The flags of a voice frame: 1 is the last one of a turn, and 2 has no speech in it. Others are
//! for later versions, which this one doesn't understand.

const std = @import("std");
const codec = @import("codec.zig");
const public = @import("public.zig");

pub const magic = 'Q';
/// The version of a packet from a private channel. 1 was a public one, before those had the format of the official apps.
pub const locked_version: u8 = 2;
/// The longest text in bytes of UTF-8.
pub const max_text = 120;
/// 160 ms of speech.
pub const speech_bytes = codec.packet_bytes;
/// What stands in front of the fields: the kind and the time.
const header = 5;
/// The longest frame, before the lock is added.
pub const max_locked = header + 4 + 1 + public.max_name + max_text;
pub const ack_size = header + 6;
pub const voice_size = header + 6 + speech_bytes;
/// The longest packet of any channel: a locked text, with the 30 bytes of its lock.
pub const max_packet = max_locked + 30;

pub const Kind = enum(u4) { text = 1, ack = 2, voice = 3 };

pub const Text = struct { sender: u16, sequence: u16, name: []const u8 = "", text: []const u8 };
/// `to` is the sender of the text being acknowledged.
pub const Ack = struct { sender: u16, sequence: u16, to: u16 };
/// A part of a turn. `session` changes with each turn, and `sequence` counts its packets from 0,
/// also those that were never sent, so that a gap keeps its length.
pub const VoicePacket = struct { session: u8, sequence: u16, last: bool = false, speech: ?[speech_bytes]u8 };
pub const Voice = struct { sender: u16, packet: VoicePacket };

/// What a text takes, before the lock is added.
pub fn textSize(name: []const u8, length: usize) usize {
    return header + 4 + public.nameSize(name) + length;
}

const last_flag = 1;
const no_speech_flag = 2;

pub const Frame = union(Kind) {
    text: Text,
    ack: Ack,
    voice: Voice,
};

pub const DecodeError = error{ TooShort, UnknownKind, UnknownFlags, TooLong, NotUtf8 };

fn put16(buffer: []u8, at: usize, value: u16) void {
    std.mem.writeInt(u16, buffer[at..][0..2], value, .little);
}

fn get16(bytes: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, bytes[at..][0..2], .little);
}

/// Writes the fields of a frame, and returns how many bytes they take.
fn writeFields(frame: Frame, buffer: []u8) usize {
    switch (frame) {
        .text => |text| {
            std.debug.assert(text.text.len <= max_text);
            put16(buffer, 0, text.sender);
            put16(buffer, 2, text.sequence);
            return 4 + public.putNamed(.{ .name = text.name, .text = text.text }, buffer[4..]);
        },
        .ack => |ack| {
            put16(buffer, 0, ack.sender);
            put16(buffer, 2, ack.sequence);
            put16(buffer, 4, ack.to);
            return 6;
        },
        .voice => |voice| {
            put16(buffer, 0, voice.sender);
            buffer[2] = voice.packet.session;
            put16(buffer, 3, voice.packet.sequence);
            buffer[5] = (if (voice.packet.last) @as(u8, last_flag) else 0) | (if (voice.packet.speech == null) @as(u8, no_speech_flag) else 0);
            buffer[6..][0..speech_bytes].* = voice.packet.speech orelse @splat(0);
            return 6 + speech_bytes;
        },
    }
}

/// Reads the fields of a frame. The text it returns points into `fields`.
fn readFields(kind: Kind, fields: []const u8) DecodeError!Frame {
    switch (kind) {
        .text => {
            if (fields.len < 4) return error.TooShort;
            const named = public.splitNamed(fields[4..]);
            const text = named.text;
            if (text.len > max_text) return error.TooLong;
            if (!std.unicode.utf8ValidateSlice(text)) return error.NotUtf8;
            return .{ .text = .{ .sender = get16(fields, 0), .sequence = get16(fields, 2), .name = named.name, .text = text } };
        },
        .ack => {
            if (fields.len != 6) return error.TooShort;
            return .{ .ack = .{ .sender = get16(fields, 0), .sequence = get16(fields, 2), .to = get16(fields, 4) } };
        },
        .voice => {
            if (fields.len != 6 + speech_bytes) return error.TooShort;
            const flags = fields[5];
            if (flags & ~@as(u8, last_flag | no_speech_flag) != 0) return error.UnknownFlags;
            return .{ .voice = .{ .sender = get16(fields, 0), .packet = .{
                .session = fields[2],
                .sequence = get16(fields, 3),
                .last = flags & last_flag != 0,
                .speech = if (flags & no_speech_flag != 0) null else fields[6..][0..speech_bytes].*,
            } } };
        },
    }
}

/// Writes what a private channel locks. `time` is the sender's clock.
pub fn encodeLocked(frame: Frame, time: u32, buffer: *[max_locked]u8) []const u8 {
    buffer[0] = @backingInt(std.meta.activeTag(frame));
    std.mem.writeInt(u32, buffer[1..header], time, .little);
    return buffer[0 .. header + writeFields(frame, buffer[header..])];
}

pub const Unlocked = struct { time: u32, frame: Frame };

/// Reads what was locked. The text it returns points into `bytes`.
pub fn decodeLocked(bytes: []const u8) DecodeError!Unlocked {
    if (bytes.len < header) return error.TooShort;
    const kind = std.enums.fromInt(Kind, std.math.cast(u4, bytes[0]) orelse return error.UnknownKind) orelse return error.UnknownKind;
    return .{ .time = std.mem.readInt(u32, bytes[1..header], .little), .frame = try readFields(kind, bytes[header..]) };
}

test "a locked frame has the time, and reads back as written" {
    var buffer: [max_locked]u8 = undefined;
    const full: [max_text]u8 = @splat('x');
    const text = encodeLocked(.{ .text = .{ .sender = 3, .sequence = 8, .name = "Ada_Lovela", .text = &full } }, 1_766_361_600, &buffer);
    try std.testing.expectEqual(max_locked, text.len);
    const read = try decodeLocked(text);
    try std.testing.expectEqual(1_766_361_600, read.time);
    try std.testing.expectEqualStrings("Ada_Lovela", read.frame.text.name);
    try std.testing.expectEqualStrings(&full, read.frame.text.text);
    try std.testing.expectEqual(textSize("Ada_Lovela", max_text), text.len);
    const ack: Ack = .{ .sender = 2, .sequence = 7, .to = 0xA11C };
    try std.testing.expectEqual(ack, (try decodeLocked(encodeLocked(.{ .ack = ack }, 0, &buffer))).frame.ack);
    const voice: Voice = .{ .sender = 3, .packet = .{ .session = 9, .sequence = 300, .speech = @splat(0xA5) } };
    try std.testing.expectEqual(voice, (try decodeLocked(encodeLocked(.{ .voice = voice }, 1, &buffer))).frame.voice);
    try std.testing.expectError(error.TooShort, decodeLocked(buffer[0..4]));
    try std.testing.expectError(error.UnknownKind, decodeLocked(&.{ 9, 0, 0, 0, 0 }));
    try std.testing.expectError(error.UnknownKind, decodeLocked(&.{ 200, 0, 0, 0, 0 }));
}

test "random bytes are read or refused, never a crash" {
    var prng: std.Random.DefaultPrng = .init(0xf4a3e);
    const random = prng.random();
    var buffer: [max_locked + 8]u8 = undefined;
    for (0..20000) |_| {
        const length = random.uintLessThan(usize, buffer.len);
        random.bytes(buffer[0..length]);
        if (random.boolean() and length > 0) buffer[0] = random.uintLessThan(u8, 5);
        _ = decodeLocked(buffer[0..length]) catch continue;
    }
    // A flag of a later version may change what the speech means.
    const voice = encodeLocked(.{ .voice = .{ .sender = 3, .packet = .{ .session = 9, .sequence = 1, .speech = null } } }, 0, buffer[0..max_locked]);
    buffer[10] = 4;
    try std.testing.expectError(error.UnknownFlags, decodeLocked(voice));
}
