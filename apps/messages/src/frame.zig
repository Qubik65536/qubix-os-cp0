//! The frames that Messages sends over LoRa: texts, their acknowledgements, and voice.
//!
//! Every frame starts with the byte Q and a kind. Texts and acknowledgements end in a CRC-16,
//! since the simulated link has no radio CRC, and it turns away other LoRa devices' packets
//! that pass the radio's own check. Numbers are little-endian.
//!
//!     text    Q kind sender:2 sequence:2 text:0..120 crc:2
//!     ack     Q kind sender:2 sequence:2 to:2 crc:2
//!     voice   Q kind sender:2 session:1 sequence:2 flags:1 speech:26
//!
//! The flags of a voice frame: 1 is the last one of a turn, and 2 has no speech in it. Others are
//! for later versions, which this one doesn't understand.

const std = @import("std");
const codec = @import("codec.zig");

pub const magic = 'Q';
pub const version = 1;
/// The longest text in bytes of UTF-8. A whole text frame stays within 128 bytes.
pub const max_text = 120;
/// 160 ms of speech.
pub const speech_bytes = codec.packet_bytes;
pub const max_size = 6 + max_text + 2;
pub const ack_size = 10;
pub const voice_size = 8 + speech_bytes;

pub const Kind = enum(u4) { text = 1, ack = 2, voice = 3 };

pub const Text = struct { sender: u16, sequence: u16, text: []const u8 };
/// `to` is the sender of the text being acknowledged.
pub const Ack = struct { sender: u16, sequence: u16, to: u16 };
/// A part of a turn. `session` changes with each turn, and `sequence` counts its packets from 0,
/// also those that were never sent, so that a gap keeps its length.
pub const VoicePacket = struct { session: u8, sequence: u16, last: bool = false, speech: ?[speech_bytes]u8 };
pub const Voice = struct { sender: u16, packet: VoicePacket };
const last_flag = 1;
const no_speech_flag = 2;

pub const Frame = union(Kind) {
    text: Text,
    ack: Ack,
    voice: Voice,
};

pub const DecodeError = error{ TooShort, NotOurs, UnknownKind, UnknownFlags, BadChecksum, TooLong, NotUtf8 };

/// CRC-16/CCITT-FALSE: polynomial 0x1021, starting from 0xFFFF.
pub fn crc16(bytes: []const u8) u16 {
    var crc: u16 = 0xFFFF;
    for (bytes) |byte| {
        crc ^= @as(u16, byte) << 8;
        for (0..8) |_| crc = if (crc & 0x8000 != 0) (crc << 1) ^ 0x1021 else crc << 1;
    }
    return crc;
}

fn put16(buffer: []u8, at: usize, value: u16) void {
    std.mem.writeInt(u16, buffer[at..][0..2], value, .little);
}

fn get16(bytes: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, bytes[at..][0..2], .little);
}

fn sealed(buffer: []u8, length: usize) []const u8 {
    put16(buffer, length, crc16(buffer[0..length]));
    return buffer[0 .. length + 2];
}

/// Writes a frame. A text longer than max_text is the caller's mistake.
pub fn encode(frame: Frame, buffer: *[max_size]u8) []const u8 {
    buffer[0] = magic;
    buffer[1] = (@as(u8, version) << 4) | @backingInt(std.meta.activeTag(frame));
    switch (frame) {
        .text => |text| {
            std.debug.assert(text.text.len <= max_text);
            put16(buffer, 2, text.sender);
            put16(buffer, 4, text.sequence);
            @memcpy(buffer[6..][0..text.text.len], text.text);
            return sealed(buffer, 6 + text.text.len);
        },
        .ack => |ack| {
            put16(buffer, 2, ack.sender);
            put16(buffer, 4, ack.sequence);
            put16(buffer, 6, ack.to);
            return sealed(buffer, 8);
        },
        .voice => |voice| {
            put16(buffer, 2, voice.sender);
            buffer[4] = voice.packet.session;
            put16(buffer, 5, voice.packet.sequence);
            buffer[7] = (if (voice.packet.last) @as(u8, last_flag) else 0) | (if (voice.packet.speech == null) @as(u8, no_speech_flag) else 0);
            buffer[8..voice_size].* = voice.packet.speech orelse @splat(0);
            return buffer[0..voice_size];
        },
    }
}

fn checked(bytes: []const u8) DecodeError![]const u8 {
    if (bytes.len < 4) return error.TooShort;
    const body = bytes[0 .. bytes.len - 2];
    if (crc16(body) != get16(bytes, bytes.len - 2)) return error.BadChecksum;
    return body;
}

/// Reads a frame. The text it returns points into `bytes`.
pub fn decode(bytes: []const u8) DecodeError!Frame {
    if (bytes.len < 2) return error.TooShort;
    if (bytes[0] != magic or bytes[1] >> 4 != version) return error.NotOurs;
    const kind = std.enums.fromInt(Kind, bytes[1] & 0x0F) orelse return error.UnknownKind;
    switch (kind) {
        .text => {
            if (bytes.len < 8) return error.TooShort;
            const body = try checked(bytes);
            const text = body[6..];
            if (text.len > max_text) return error.TooLong;
            if (!std.unicode.utf8ValidateSlice(text)) return error.NotUtf8;
            return .{ .text = .{ .sender = get16(body, 2), .sequence = get16(body, 4), .text = text } };
        },
        .ack => {
            if (bytes.len != ack_size) return error.TooShort;
            const body = try checked(bytes);
            return .{ .ack = .{ .sender = get16(body, 2), .sequence = get16(body, 4), .to = get16(body, 6) } };
        },
        .voice => {
            if (bytes.len != voice_size) return error.TooShort;
            const flags = bytes[7];
            if (flags & ~@as(u8, last_flag | no_speech_flag) != 0) return error.UnknownFlags;
            return .{ .voice = .{ .sender = get16(bytes, 2), .packet = .{
                .session = bytes[4],
                .sequence = get16(bytes, 5),
                .last = flags & last_flag != 0,
                .speech = if (flags & no_speech_flag != 0) null else bytes[8..voice_size].*,
            } } };
        },
    }
}

test "the checksum is CRC-16/CCITT-FALSE" {
    try std.testing.expectEqual(0x29B1, crc16("123456789"));
    try std.testing.expectEqual(0xFFFF, crc16(""));
}

test "every kind of frame reads back as written" {
    var buffer: [max_size]u8 = undefined;
    const text = encode(.{ .text = .{ .sender = 0xA11C, .sequence = 7, .text = "Got it" } }, &buffer);
    try std.testing.expectEqual(6 + 6 + 2, text.len);
    const read = (try decode(text)).text;
    try std.testing.expectEqual(0xA11C, read.sender);
    try std.testing.expectEqual(7, read.sequence);
    try std.testing.expectEqualStrings("Got it", read.text);

    const ack = encode(.{ .ack = .{ .sender = 2, .sequence = 7, .to = 0xA11C } }, &buffer);
    try std.testing.expectEqual(ack_size, ack.len);
    try std.testing.expectEqual(Ack{ .sender = 2, .sequence = 7, .to = 0xA11C }, (try decode(ack)).ack);

    for ([_]VoicePacket{
        .{ .session = 9, .sequence = 300, .speech = @splat(0xA5) },
        .{ .session = 255, .sequence = 37, .last = true, .speech = null },
    }) |packet| {
        const voice = encode(.{ .voice = .{ .sender = 3, .packet = packet } }, &buffer);
        try std.testing.expectEqual(34, voice.len);
        try std.testing.expectEqual(Voice{ .sender = 3, .packet = packet }, (try decode(voice)).voice);
    }
    // A flag of a later version may change what the speech means.
    buffer[7] = 4;
    try std.testing.expectError(error.UnknownFlags, decode(buffer[0..voice_size]));
}

test "a text holds 120 bytes of UTF-8, and the longest frame 128" {
    var buffer: [max_size]u8 = undefined;
    const full: [max_text]u8 = @splat('x');
    const longest = encode(.{ .text = .{ .sender = 1, .sequence = 1, .text = &full } }, &buffer);
    try std.testing.expectEqual(128, longest.len);
    _ = try decode(longest);
    const chinese = encode(.{ .text = .{ .sender = 1, .sequence = 2, .text = "A\u{4f60}\u{597d}B" } }, &buffer);
    try std.testing.expectEqualStrings("A\u{4f60}\u{597d}B", (try decode(chinese)).text.text);
}

test "damaged and foreign frames are refused" {
    var buffer: [max_size]u8 = undefined;
    const text = encode(.{ .text = .{ .sender = 1, .sequence = 1, .text = "Hello" } }, &buffer);
    var damaged: [max_size]u8 = undefined;
    @memcpy(damaged[0..text.len], text);
    damaged[7] ^= 0x20;
    try std.testing.expectError(error.BadChecksum, decode(damaged[0..text.len]));
    try std.testing.expectError(error.NotOurs, decode("Hello from another radio"));
    try std.testing.expectError(error.TooShort, decode(text[0..5]));
    try std.testing.expectError(error.UnknownKind, decode(&.{ magic, 0x1F, 0, 0 }));
    // Valid checksum, but a broken UTF-8 sequence.
    var broken: [max_size]u8 = undefined;
    @memcpy(broken[0..6], text[0..6]);
    broken[6] = 0xE4;
    try std.testing.expectError(error.NotUtf8, decode(sealed(&broken, 7)));
}

test "random bytes are read or refused, never a crash" {
    var prng: std.Random.DefaultPrng = .init(0xf4a3e);
    const random = prng.random();
    var buffer: [max_size + 8]u8 = undefined;
    for (0..20000) |_| {
        const length = random.uintLessThan(usize, buffer.len);
        random.bytes(buffer[0..length]);
        if (random.boolean() and length > 1) {
            buffer[0] = magic;
            buffer[1] = (version << 4) | random.uintLessThan(u8, 4);
        }
        _ = decode(buffer[0..length]) catch continue;
    }
}
