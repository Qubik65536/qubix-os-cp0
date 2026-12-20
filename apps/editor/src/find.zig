//! Find: where a query occurs in the text. A query in lower case ignores case; one with a
//! capital letter matches it exactly.

const std = @import("std");

pub const Query = struct {
    text: []const u8,
    ignore_case: bool,

    pub fn init(query: []const u8) Query {
        for (query) |character| if (std.ascii.isUpper(character)) return .{ .text = query, .ignore_case = false };
        return .{ .text = query, .ignore_case = true };
    }

    pub fn matchesAt(self: Query, bytes: []const u8, offset: usize) bool {
        if (self.text.len == 0 or offset + self.text.len > bytes.len) return false;
        const candidate = bytes[offset..][0..self.text.len];
        return if (self.ignore_case) std.ascii.eqlIgnoreCase(candidate, self.text) else std.mem.eql(u8, candidate, self.text);
    }

    /// The first match at or after an offset, going round to the start of the text.
    pub fn next(self: Query, bytes: []const u8, from: usize) ?usize {
        const start = @min(from, bytes.len);
        for (start..bytes.len) |offset| if (self.matchesAt(bytes, offset)) return offset;
        for (0..start) |offset| if (self.matchesAt(bytes, offset)) return offset;
        return null;
    }

    /// The first match at or after an offset, without going round.
    pub fn after(self: Query, bytes: []const u8, from: usize) ?usize {
        for (@min(from, bytes.len)..bytes.len) |offset| if (self.matchesAt(bytes, offset)) return offset;
        return null;
    }

    pub fn count(self: Query, bytes: []const u8) usize {
        var result: usize = 0;
        for (0..bytes.len) |offset| result += @intFromBool(self.matchesAt(bytes, offset));
        return result;
    }

    /// Which match starts at an offset, counted from 1.
    pub fn ordinal(self: Query, bytes: []const u8, at: usize) usize {
        var result: usize = 0;
        for (0..@min(at + 1, bytes.len)) |offset| result += @intFromBool(self.matchesAt(bytes, offset));
        return result;
    }
};

const sample = "fn square(x: i32) i32 {\n    return x * x;\n}\nconst area = Square(12);\n";

test "lower case finds every case, a capital only itself" {
    const any = Query.init("square");
    try std.testing.expectEqual(2, any.count(sample));
    const exact = Query.init("Square");
    try std.testing.expectEqual(1, exact.count(sample));
    try std.testing.expectEqual(0, Query.init("").count(sample));
}

test "the next match goes round to the start" {
    const query = Query.init("square");
    const first = query.next(sample, 0).?;
    try std.testing.expectEqual(3, first);
    const second = query.next(sample, first + 1).?;
    try std.testing.expectEqual(2, query.ordinal(sample, second));
    try std.testing.expectEqual(first, query.next(sample, second + 1).?);
    try std.testing.expectEqual(null, Query.init("cube").next(sample, 0));
    try std.testing.expectEqual(first, query.next(sample, sample.len + 1).?);
    try std.testing.expectEqual(null, query.after(sample, second + 1));
    try std.testing.expectEqual(second, query.after(sample, first + 1).?);
}
