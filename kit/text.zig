//! Short text kept inside a struct, for a name or a message that must outlive where it came from.

const std = @import("std");
const utf8 = @import("utf8.zig");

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

        /// Keeps a name that came from somewhere else, such as another device: without control
        /// characters, and with a question mark for each byte that is no UTF-8.
        pub fn setForeign(self: *Self, text: []const u8) void {
            self.length = 0;
            var at: usize = 0;
            while (at < text.len) {
                const decoded = utf8.decode(text, at);
                const piece = if (decoded.code == utf8.replacement) "?" else if (decoded.code < ' ' or decoded.code >= 0x7F and decoded.code < 0xA0) " " else text[at..][0..decoded.length];
                if (piece.len > capacity - self.length) return;
                @memcpy(self.bytes[self.length..][0..piece.len], piece);
                self.length += piece.len;
                at += decoded.length;
            }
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

test "a name from somewhere else can't do anything" {
    var name: Text(12) = .{};
    name.setForeign("\x1b[1mP\xffd \u{85}caf\u{e9}\u{e9}");
    try std.testing.expectEqualStrings(" [1mP?d  caf", name.get());
    name.setForeign("Caf\u{e9} 你好你好");
    try std.testing.expectEqualStrings("Caf\u{e9} 你好", name.get());
}
