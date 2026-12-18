//! The wallpaper.

const std = @import("std");
const screens = @import("screen.zig");
const Theme = @import("theme.zig").Theme;

const Rect = screens.Rect;
const Screen = screens.Screen;

const file = @embedFile("assets/wallpapers/cube.pgm");
const amounts = file[file.len - screens.width * screens.height ..];

/// Draws the part of the wallpaper inside `area`.
pub fn draw(screen: *Screen, theme: *const Theme, area: Rect) void {
    for (amounts, 0..) |amount, index| {
        const x: i32 = @intCast(index % screens.width);
        const y: i32 = @intCast(index / screens.width);
        if (amount > 0 and area.contains(x, y)) screen.dot(x, y, theme.wallpaper, amount);
    }
}

/// The grid of dots behind every screen.
pub fn dots(screen: *Screen, theme: *const Theme) void {
    const step = 7;
    var y: i32 = step;
    while (y < screens.height) : (y += step) {
        var x: i32 = step;
        while (x < screens.width) : (x += step) screen.dot(x, y, theme.wallpaper, 90);
    }
}

test "the wallpaper file has the size of the screen" {
    try std.testing.expect(std.mem.startsWith(u8, file, "P5\n320 170\n255\n"));
}
