//! Version numbers, and which of two is newer: how the Store tells an update.

const std = @import("std");

/// The longest version the Store keeps.
pub const max_length = 24;

/// Digits, letters, dots, hyphens and plus signs, starting with a digit, as 1.2.0 or 2.0-beta.
pub fn isValid(version: []const u8) bool {
    if (version.len == 0 or version.len > max_length or !std.ascii.isDigit(version[0])) return false;
    for (version) |character| switch (character) {
        '0'...'9', 'a'...'z', 'A'...'Z', '.', '-', '+' => {},
        else => return false,
    };
    return true;
}

/// One part between dots: its number, and what follows the number, as "-beta" in "2-beta".
const Part = struct { number: u64, rest: []const u8 };

fn parsePart(text: []const u8) Part {
    var end: usize = 0;
    while (end < text.len and std.ascii.isDigit(text[end])) end += 1;
    // Only a number too long for 64 bits fails, and it is larger than any other.
    const number = if (end == 0) 0 else std.fmt.parseInt(u64, text[0..end], 10) catch std.math.maxInt(u64);
    return .{ .number = number, .rest = text[end..] };
}

fn comparePart(a: Part, b: Part) std.math.Order {
    const by_number = std.math.order(a.number, b.number);
    if (by_number != .eq) return by_number;
    // Something after the number marks a version before it: 2-beta comes before 2.
    if (a.rest.len == 0 or b.rest.len == 0) return std.math.order(b.rest.len, a.rest.len);
    return std.mem.order(u8, a.rest, b.rest);
}

/// Compares part by part, as numbers: 1.10 is newer than 1.9, and 1.2 is the same as 1.2.0.
pub fn order(a: []const u8, b: []const u8) std.math.Order {
    var a_parts = std.mem.splitScalar(u8, a, '.');
    var b_parts = std.mem.splitScalar(u8, b, '.');
    while (true) {
        const a_part = a_parts.next();
        const b_part = b_parts.next();
        if (a_part == null and b_part == null) return .eq;
        const result = comparePart(parsePart(a_part orelse "0"), parsePart(b_part orelse "0"));
        if (result != .eq) return result;
    }
}

pub fn isNewer(candidate: []const u8, current: []const u8) bool {
    return order(candidate, current) == .gt;
}

test "versions compare as numbers, part by part" {
    try std.testing.expect(isNewer("1.10", "1.9"));
    try std.testing.expect(isNewer("1.1.0", "1.0.0"));
    try std.testing.expect(isNewer("2.0", "1.99.99"));
    try std.testing.expect(!isNewer("1.0.0", "1.1.0"));
    try std.testing.expectEqual(.eq, order("1.2", "1.2.0"));
    try std.testing.expectEqual(.eq, order("1.2.0", "1.2.0"));
    try std.testing.expect(!isNewer("1.2.0", "1.2"));
}

test "a pre-release comes before its version" {
    try std.testing.expect(isNewer("2.0", "2.0-beta"));
    try std.testing.expect(isNewer("2.0-rc1", "2.0-beta"));
    try std.testing.expect(isNewer("2.0-beta", "1.9"));
}

test "a version starts with a digit and has no spaces" {
    try std.testing.expect(isValid("1.0.3"));
    try std.testing.expect(isValid("2.0-beta+7"));
    try std.testing.expect(!isValid(""));
    try std.testing.expect(!isValid("v1"));
    try std.testing.expect(!isValid("1 0"));
    try std.testing.expect(!isValid("1.0.0.0.0.0.0.0.0.0.0.0.0"));
}
