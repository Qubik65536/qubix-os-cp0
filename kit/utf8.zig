//! UTF-8 for text fields and fonts: code points, character boundaries and validity.
//!
//! Text in Qubix is UTF-8. A byte that doesn't start a valid sequence counts as one
//! character, U+FFFD, so that broken text still draws and edits safely.

const std = @import("std");

pub const replacement = 0xFFFD;

/// A code point and how many bytes it takes.
pub const Decoded = struct { code: u21, length: u3 };

/// The code point that starts at `index`.
pub fn decode(text: []const u8, index: usize) Decoded {
    const length = std.unicode.utf8ByteSequenceLength(text[index]) catch return .{ .code = replacement, .length = 1 };
    if (index + length > text.len) return .{ .code = replacement, .length = 1 };
    const code = std.unicode.utf8Decode(text[index..][0..length]) catch return .{ .code = replacement, .length = 1 };
    return .{ .code = code, .length = length };
}

/// The start of the character after the one at `index`.
pub fn next(text: []const u8, index: usize) usize {
    if (index >= text.len) return text.len;
    return index + decode(text, index).length;
}

/// The start of the character before `index`.
pub fn previous(text: []const u8, index: usize) usize {
    if (index == 0) return 0;
    // A character is at most four bytes. Walk forward from where it could start, so that a
    // broken sequence splits the same way in both directions.
    var start = index -| 4;
    while (start < index and !isBoundary(text, start)) start += 1;
    var last = start;
    while (start < index) {
        last = start;
        start = next(text, start);
    }
    return last;
}

/// Whether a character starts at `index`, or it is the end. A continuation byte that belongs
/// to no valid sequence is a character of its own.
pub fn isBoundary(text: []const u8, index: usize) bool {
    if (index == 0 or index >= text.len) return index <= text.len;
    if (text[index] & 0xC0 != 0x80) return true;
    // A continuation byte: is it inside a valid sequence that started up to three bytes back?
    var back: usize = 1;
    while (back <= 3 and back <= index) : (back += 1) {
        const start = index - back;
        if (text[start] & 0xC0 == 0x80) continue;
        const decoded = decode(text, start);
        return start + decoded.length <= index;
    }
    return true;
}

/// The longest start of `text` that is at most `limit` bytes and ends on a boundary.
pub fn cut(text: []const u8, limit: usize) []const u8 {
    if (text.len <= limit) return text;
    var end = limit;
    while (end > 0 and !isBoundary(text, end)) end -= 1;
    return text[0..end];
}

test "code points are decoded, and a broken sequence is one replacement" {
    const text = "A\u{4f60}\xff\xe4\xbdB";
    try std.testing.expectEqual(Decoded{ .code = 'A', .length = 1 }, decode(text, 0));
    try std.testing.expectEqual(Decoded{ .code = 0x4f60, .length = 3 }, decode(text, 1));
    try std.testing.expectEqual(Decoded{ .code = replacement, .length = 1 }, decode(text, 4));
    try std.testing.expectEqual(Decoded{ .code = replacement, .length = 1 }, decode(text, 5)); // cut short
}

test "boundaries go forward and back over the same characters" {
    const text = "A\u{4f60}\u{597d}\xbd\xe4B";
    var forward: [16]usize = undefined;
    var count: usize = 0;
    var index: usize = 0;
    while (index < text.len) : (index = next(text, index)) {
        try std.testing.expect(isBoundary(text, index));
        forward[count] = index;
        count += 1;
    }
    try std.testing.expectEqualSlices(usize, &.{ 0, 1, 4, 7, 8, 9 }, forward[0..count]);
    index = text.len;
    while (count > 0) : (count -= 1) {
        index = previous(text, index);
        try std.testing.expectEqual(forward[count - 1], index);
    }
    try std.testing.expect(!isBoundary(text, 2));
}

test "cutting never splits a character" {
    try std.testing.expectEqualStrings("A", cut("A\u{4f60}", 3));
    try std.testing.expectEqualStrings("A\u{4f60}", cut("A\u{4f60}", 4));
}
