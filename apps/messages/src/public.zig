//! The messages of the public channel, in the format of the official chat apps of the two caps, so that people
//! who use those read ours, and we read theirs. "Where This Comes From" in the README of Messages
//! has the files and lines of their source, Cap-LoRa-1262 and Cap-CC1101-SubG-Chat by M5Stack.
//!
//!     name      0x80 + its length, then 1 to 10 printable ASCII characters
//!     LoRa      [name] text, 127 bytes at most
//!     Sub-GHz   C3 D1 token:3 [name] text, with 56 bytes at most after the token
//!     answer    C3 A1 token:3, only over Sub-GHz
//!
//! A text over LoRa has no number and gets no answer, so nobody knows whether it arrived. After the name, the
//! official app can put 0x1D and 8 hexadecimal digits, which say what a text replies to. They are left out here.
//!
//! No text of UTF-8 starts with a byte from 0x80 to 0x8A, so a name can't be mistaken for a text. Private
//! channels write their names in the same way.

const std = @import("std");
const kit = @import("kit");
const Kind = @import("airtime.zig").Kind;

pub const max_name = 10;
/// The longest text in bytes that any device may send.
pub const max_text = 127;
/// The longest packet of either kind.
pub const max_packet = 127;

const name_mark = 0x80;
const reply_mark = 0x1D;
const reply_size = 9;
const data_mark = [2]u8{ 0xC3, 0xD1 };
const answer_mark = [2]u8{ 0xC3, 0xA1 };
const header = 5;
/// What the official app over Sub-GHz takes after the header.
const max_sub_ghz = 56;
/// The official app over LoRa keeps room for the longest name, also when there is none.
const max_lora_text = max_text - max_name - 1;

/// Tells a text over Sub-GHz from every other. Zero isn't one.
pub const Token = u24;

pub const Named = struct { name: []const u8 = "", text: []const u8 };
pub const Heard = union(enum) {
    text: struct { token: Token = 0, name: []const u8, text: []const u8 },
    answer: Token,
};

pub fn isName(name: []const u8) bool {
    if (name.len == 0 or name.len > max_name) return false;
    return for (name) |byte| {
        if (byte < ' ' or byte > '~') break false;
    } else true;
}

/// What a name takes in front of a text.
pub fn nameSize(name: []const u8) usize {
    return if (name.len == 0) 0 else 1 + name.len;
}

/// The longest text that still leaves room for the name.
pub fn textLimit(kind: Kind, name: []const u8) usize {
    return switch (kind) {
        .lora => max_lora_text,
        .sub_ghz => max_sub_ghz - nameSize(name),
    };
}

/// Writes the name, if there is one, and the text. Returns how many bytes they take.
pub fn putNamed(named: Named, buffer: []u8) usize {
    const start = nameSize(named.name);
    if (start > 0) {
        buffer[0] = name_mark | @as(u8, @intCast(named.name.len));
        @memcpy(buffer[1..start], named.name);
    }
    @memcpy(buffer[start..][0..named.text.len], named.text);
    return start + named.text.len;
}

fn isReply(text: []const u8) bool {
    if (text.len <= reply_size or text[0] != reply_mark) return false;
    return for (text[1..reply_size]) |byte| {
        if (!std.ascii.isDigit(byte) and !(byte >= 'A' and byte <= 'F')) break false;
    } else true;
}

/// Takes the name off a text. Both point into `bytes`.
pub fn splitNamed(bytes: []const u8) Named {
    if (bytes.len == 0) return .{ .text = bytes };
    const length = bytes[0] & ~@as(u8, name_mark);
    if (bytes[0] & name_mark == 0 or bytes.len <= 1 + @as(usize, length) or !isName(bytes[1..][0..length])) return .{ .text = bytes };
    const rest = bytes[1 + @as(usize, length) ..];
    return .{ .name = bytes[1..][0..length], .text = if (isReply(rest)) rest[reply_size..] else rest };
}

/// A name that was set after the text was written, and doesn't fit any more, stays out.
pub fn encodeText(kind: Kind, token: Token, named: Named, buffer: *[max_packet]u8) []const u8 {
    if (kind == .lora) return buffer[0..putNamed(named, buffer)];
    std.debug.assert(token != 0);
    if (named.text.len > textLimit(kind, named.name)) return encodeText(kind, token, .{ .text = named.text }, buffer);
    buffer[0..2].* = data_mark;
    std.mem.writeInt(u24, buffer[2..header], token, .big);
    return buffer[0 .. header + putNamed(named, buffer[header..])];
}

/// The bytes on the air of a text with this many bytes.
pub fn textSize(kind: Kind, name: []const u8, length: usize) usize {
    return nameSize(name) + length + @as(usize, if (kind == .sub_ghz) header else 0);
}

pub const answer_size = header;

pub fn encodeAnswer(token: Token, buffer: *[max_packet]u8) []const u8 {
    buffer[0..2].* = answer_mark;
    std.mem.writeInt(u24, buffer[2..header], token, .big);
    return buffer[0..header];
}

/// Reads a packet, or gives null for what isn't a text or an answer: other devices send on these frequencies too.
/// The text points into `bytes`.
pub fn decode(kind: Kind, bytes: []const u8) ?Heard {
    var token: Token = 0;
    var body = bytes;
    if (kind == .sub_ghz) {
        // Without the marks it is a packet from a much older app or another device.
        if (bytes.len < header) return null;
        token = std.mem.readInt(u24, bytes[2..header], .big);
        if (token == 0) return null;
        if (std.mem.eql(u8, bytes[0..2], &answer_mark)) return if (bytes.len == header) .{ .answer = token } else null;
        if (!std.mem.eql(u8, bytes[0..2], &data_mark)) return null;
        body = bytes[header..];
    }
    const named = splitNamed(body);
    if (named.text.len == 0 or named.text.len > max_text or !std.unicode.utf8ValidateSlice(named.text)) return null;
    return .{ .text = .{ .token = token, .name = named.name, .text = named.text } };
}

test "a text over LoRa is read by the official app, and one of it here" {
    var buffer: [max_packet]u8 = undefined;
    // The bytes that the app's own encoder makes.
    try std.testing.expectEqualStrings("\x83AdaHello", encodeText(.lora, 0, .{ .name = "Ada", .text = "Hello" }, &buffer));
    try std.testing.expectEqualStrings("Hello", encodeText(.lora, 0, .{ .text = "Hello" }, &buffer));
    const heard = decode(.lora, "\x83AdaHello").?.text;
    try std.testing.expectEqualStrings("Ada", heard.name);
    try std.testing.expectEqualStrings("Hello", heard.text);
    // A reply says to what, and this app shows only the text.
    try std.testing.expectEqualStrings("Yes", decode(.lora, "\x83Ada\x1D0A1B2C3DYes").?.text.text);
    try std.testing.expectEqualStrings("\x1D0A1B2C3dYes", decode(.lora, "\x83Ada\x1D0A1B2C3dYes").?.text.text);
    try std.testing.expectEqualStrings("Hello", decode(.lora, "Hello").?.text.text);
}

test "a text over Sub-GHz has a number, and is answered" {
    var buffer: [max_packet]u8 = undefined;
    const sent = encodeText(.sub_ghz, 0x123456, .{ .name = "Ada", .text = "Hello" }, &buffer);
    try std.testing.expectEqualStrings("\xC3\xD1\x12\x34\x56\x83AdaHello", sent);
    const heard = decode(.sub_ghz, sent).?.text;
    try std.testing.expectEqual(0x123456, heard.token);
    try std.testing.expectEqualStrings("Ada", heard.name);
    try std.testing.expectEqualStrings("\xC3\xA1\x12\x34\x56", encodeAnswer(0x123456, &buffer));
    try std.testing.expectEqual(0x123456, decode(.sub_ghz, buffer[0..answer_size]).?.answer);
}

test "the longest text leaves room for the name" {
    var buffer: [max_packet]u8 = undefined;
    const full: [max_packet]u8 = @splat('x');
    for ([_]Kind{ .lora, .sub_ghz }) |kind| for ([_][]const u8{ "", "Ada", "Ada_Lovela" }) |name| {
        const sent = encodeText(kind, 1, .{ .name = name, .text = full[0..textLimit(kind, name)] }, &buffer);
        try std.testing.expect(sent.len <= @as(usize, if (kind == .lora) 127 else 61));
        try std.testing.expectEqual(textSize(kind, name, textLimit(kind, name)), sent.len);
        const heard = decode(kind, sent).?.text;
        try std.testing.expectEqualStrings(name, heard.name);
        try std.testing.expectEqual(textLimit(kind, name), heard.text.len);
    };
}

test "what isn't a text is left alone" {
    for ([_][]const u8{ "", "\xC3\xD1", "\xC3\xD1\x00\x00\x00Hello", "\xC3\xD1\x00\x00\x01", "\xC3\xA1\x00\x00\x01x", "Hello there" }) |bytes| {
        try std.testing.expectEqual(null, decode(.sub_ghz, bytes));
    }
    for ([_][]const u8{ "", "\xE4\xF0", "\x83\x01\x02\x03Hello" }) |bytes| try std.testing.expectEqual(null, decode(.lora, bytes));
    var prng: std.Random.DefaultPrng = .init(0xf4a3e);
    var buffer: [max_packet + 20]u8 = undefined;
    for (0..20000) |_| {
        const length = prng.random().uintLessThan(usize, buffer.len);
        prng.random().bytes(buffer[0..length]);
        if (length > 2 and prng.random().boolean()) buffer[0..2].* = data_mark;
        for ([_]Kind{ .lora, .sub_ghz }) |kind| if (decode(kind, buffer[0..length])) |heard| {
            if (heard == .text) try std.testing.expect(heard.text.text.len <= max_text and heard.text.name.len <= max_name);
        };
    }
    try std.testing.expect(isName("Ada 2") and !isName("") and !isName("Zo\u{eb}") and !isName("12345678901"));
}
