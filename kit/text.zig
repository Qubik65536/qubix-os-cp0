//! Short text kept inside a struct, for a name or a message that must outlive where it came from.

const std = @import("std");

pub fn Text(comptime capacity: usize) type {
    return struct {
        bytes: [capacity]u8 = undefined,
        length: usize = 0,

        const Self = @This();

        /// Keeps as much of the text as fits.
        pub fn init(text: []const u8) Self {
            var self: Self = .{};
            self.set(text);
            return self;
        }

        pub fn set(self: *Self, text: []const u8) void {
            const kept: usize = @min(text.len, capacity);
            @memcpy(self.bytes[0..kept], text[0..kept]);
            self.length = kept;
        }

        /// Formats into the text. What doesn't fit is cut.
        pub fn print(self: *Self, comptime format: []const u8, arguments: anytype) void {
            self.length = if (std.fmt.bufPrint(&self.bytes, format, arguments)) |printed| printed.len else |_| capacity;
        }

        pub fn get(self: *const Self) []const u8 {
            return self.bytes[0..self.length];
        }
    };
}

test "text keeps what fits" {
    var name: Text(4) = .init("pocket");
    try std.testing.expectEqualStrings("pock", name.get());
    name.print("{d}", .{12});
    try std.testing.expectEqualStrings("12", name.get());
    name.print("{s}", .{"too long"});
    try std.testing.expectEqual(4, name.get().len);
}
