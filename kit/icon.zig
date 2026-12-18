//! Icons: 24 by 24 pixels, kept as text files in assets/icons, where # is a pixel.

const std = @import("std");
const screens = @import("screen.zig");

pub const size = 24;

pub const Icon = enum {
    settings,
    files,
    terminal,
    network,
    ssh,
    keyboard,
    gps,
    messages,
    listener,
    nfc,

    fn rows(self: Icon) []const u8 {
        return switch (self) {
            inline else => |icon| @embedFile("assets/icons/" ++ @tagName(icon) ++ ".txt"),
        };
    }

    pub fn draw(self: Icon, screen: *screens.Screen, x: i32, y: i32, color: screens.Color) void {
        var lines = std.mem.tokenizeAny(u8, self.rows(), "\r\n");
        var row: i32 = 0;
        while (lines.next()) |line| : (row += 1) {
            for (line, 0..) |mark, column| {
                if (mark == '#') screen.dot(x + @as(i32, @intCast(column)), y + row, color, 255);
            }
        }
    }
};

test "every icon is 24 by 24" {
    for (std.enums.values(Icon)) |icon| {
        var lines = std.mem.tokenizeAny(u8, icon.rows(), "\r\n");
        var count: usize = 0;
        while (lines.next()) |line| : (count += 1) try std.testing.expectEqual(size, line.len);
        try std.testing.expectEqual(size, count);
    }
}
