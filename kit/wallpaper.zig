//! The wallpaper.

const std = @import("std");
const canvases = @import("canvas.zig");
const Theme = @import("theme.zig").Theme;

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;

/// One bitmap for each render scale, in PBM format.
const bitmaps: [canvases.max_scale][]const u8 = load: {
    var files: [canvases.max_scale][]const u8 = undefined;
    for (&files, 1..) |*bitmap, scale| {
        const data = @embedFile(std.fmt.comptimePrint("assets/wallpapers/cube@{d}x.pbm", .{scale}));
        bitmap.* = data[data.len - canvases.width * canvases.height * scale * scale / 8 ..];
    }
    break :load files;
};

/// Draws the part of the wallpaper inside `area`, in logical coordinates.
pub fn draw(canvas: *Canvas, theme: *const Theme, area: Rect) void {
    const scale: i32 = @intCast(canvas.scale);
    const bitmap = bitmaps[canvas.scale - 1];
    const stride = canvases.width * scale;
    var y = @max(area.y, 0) * scale;
    while (y < @min(area.y + area.h, canvases.height) * scale) : (y += 1) {
        var x = @max(area.x, 0) * scale;
        while (x < @min(area.x + area.w, canvases.width) * scale) : (x += 1) {
            const index: usize = @intCast(y * stride + x);
            const bit = bitmap[index / 8] >> @intCast(7 - index % 8) & 1;
            if (bit == 0) canvas.blendPixel(x, y, theme.wallpaper, 255);
        }
    }
}

/// The dot grid behind every screen.
pub fn drawDots(canvas: *Canvas, theme: *const Theme) void {
    const spacing = 7;
    const color = canvases.blend(theme.background, theme.wallpaper, 90);
    var y: i32 = spacing;
    while (y < canvases.height) : (y += spacing) {
        var x: i32 = spacing;
        while (x < canvases.width) : (x += spacing) canvas.fill(.{ .x = x, .y = y, .w = 1, .h = 1 }, color);
    }
}

test "there is a bitmap for every scale" {
    for (bitmaps, 1..) |bitmap, scale| {
        try std.testing.expectEqual(canvases.width * canvases.height * scale * scale / 8, bitmap.len);
    }
}
