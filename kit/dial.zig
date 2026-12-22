//! A round dial with north at the top and east on the right, as on a map: the sky in Satellites and
//! the radar in Aircraft. It has rings, a cross and the letters of the compass, and gives the place of
//! a direction on it. Edges are smooth at every render scale.

const std = @import("std");
const canvases = @import("canvas.zig");
const small = @import("font.zig").small;
const Theme = @import("theme.zig").Theme;

const Canvas = canvases.Canvas;
const Color = canvases.Color;
const Rect = canvases.Rect;
const tau = std.math.tau;

pub const Point = [2]f32;

pub fn line(canvas: *Canvas, from: Point, to: Point, width: f32, color: Color) void {
    const dx = to[0] - from[0];
    const dy = to[1] - from[1];
    const length = @sqrt(dx * dx + dy * dy);
    if (length < 0.01) return;
    const x = dy / length * width / 2;
    const y = -dx / length * width / 2;
    canvas.fillPolygon(&.{ .{ from[0] + x, from[1] + y }, .{ to[0] + x, to[1] + y }, .{ to[0] - x, to[1] - y }, .{ from[0] - x, from[1] - y } }, color);
}

/// How far a pixel is in a disc, from 0 to 255, at a distance from its edge in real pixels.
fn coverage(inside: f32) u8 {
    return @intFromFloat(@round(std.math.clamp(inside + 0.5, 0, 1) * 255));
}

/// A circle, or a ring where width isn't null.
fn round(canvas: *Canvas, centre: Point, radius: f32, width: ?f32, color: Color) void {
    const scale: f32 = @floatFromInt(canvas.scale);
    const x = centre[0] * scale;
    const y = centre[1] * scale;
    const outer = radius * scale;
    const reach: i32 = @intFromFloat(@ceil(outer + 1));
    const cx: i32 = @intFromFloat(@floor(x));
    const cy: i32 = @intFromFloat(@floor(y));
    var row = -reach;
    while (row <= reach) : (row += 1) {
        var column = -reach;
        while (column <= reach) : (column += 1) {
            const px = @as(f32, @floatFromInt(cx + column)) + 0.5 - x;
            const py = @as(f32, @floatFromInt(cy + row)) + 0.5 - y;
            const distance = @sqrt(px * px + py * py);
            var inside = outer - distance;
            if (width) |thick| inside = @min(inside, distance - (outer - thick * scale));
            const alpha = coverage(inside);
            if (alpha > 0) canvas.blendPixel(cx + column, cy + row, color, alpha);
        }
    }
}

pub fn disc(canvas: *Canvas, centre: Point, radius: f32, color: Color) void {
    round(canvas, centre, radius, null, color);
}

pub fn ring(canvas: *Canvas, centre: Point, radius: f32, width: f32, color: Color) void {
    round(canvas, centre, radius, width, color);
}

/// A mark that points somewhere, such as an aircraft in the direction it flies.
pub fn arrow(canvas: *Canvas, at: Point, degrees: f64, size: f32, color: Color) void {
    const angle: f32 = @floatCast(degrees * tau / 360);
    const s = @sin(angle);
    const c = @cos(angle);
    // Two halves, as a polygon has to be convex: the tail has a notch.
    const nose: Point = .{ at[0] + s * size, at[1] - c * size };
    const notch: Point = .{ at[0] - s * size * 0.45, at[1] + c * size * 0.45 };
    for ([_]f32{ -1, 1 }) |side| {
        const wing: Point = .{ at[0] - s * size * 0.8 + side * c * size * 0.75, at[1] + c * size * 0.8 + side * s * size * 0.75 };
        canvas.fillPolygon(&.{ nose, wing, notch }, color);
    }
}

pub const Dial = struct {
    centre: Point,
    radius: f32,

    /// The largest dial in the middle of a rect, with a pixel around it.
    pub fn in(rect: Rect) Dial {
        return .{
            .centre = .{ @as(f32, @floatFromInt(rect.x)) + @as(f32, @floatFromInt(rect.w)) / 2, @as(f32, @floatFromInt(rect.y)) + @as(f32, @floatFromInt(rect.h)) / 2 },
            .radius = @as(f32, @floatFromInt(@min(rect.w, rect.h))) / 2 - 1,
        };
    }

    /// The point in a direction from north, at a share of the way from the centre to the rim.
    pub fn at(self: Dial, degrees: f64, share: f64) Point {
        const angle = degrees * tau / 360;
        const far = share * self.radius;
        return .{ self.centre[0] + @as(f32, @floatCast(@sin(angle) * far)), self.centre[1] - @as(f32, @floatCast(@cos(angle) * far)) };
    }

    /// The disc with rings at these shares of its radius, the rim, a cross and four letters. The
    /// letters are left out on a dial too small for them.
    pub fn draw(self: Dial, canvas: *Canvas, theme: *const Theme, rings: []const f32) void {
        disc(canvas, self.centre, self.radius, theme.tile);
        const has_letters = self.radius > 30;
        for (rings) |share| ring(canvas, self.centre, self.radius * share + 0.5, 1, theme.wallpaper);
        if (has_letters) for ([_]f64{ 0, 90 }) |degrees| line(canvas, self.at(degrees, 0.98), self.at(degrees + 180, 0.98), 1, theme.wallpaper);
        ring(canvas, self.centre, self.radius, 1, theme.main);
        if (!has_letters) return;
        for ([_][]const u8{ "N", "E", "S", "W" }, 0..) |letter, index| {
            const point = self.at(@as(f64, @floatFromInt(index)) * 90, 1 - 8 / self.radius);
            const w = small.measure(letter);
            const x = @as(i32, @intFromFloat(@round(point[0]))) - @divTrunc(w, 2);
            const y = @as(i32, @intFromFloat(@round(point[1]))) - @divTrunc(small.cap_height, 2);
            // The cross doesn't go through a letter.
            canvas.fill(.{ .x = x - 2, .y = y - 1, .w = w + 4, .h = small.cap_height + 2 }, theme.tile);
            small.draw(canvas, x, y, letter, theme.text);
        }
    }
};

// Too large for the stack.
var test_canvas: Canvas = .{};

test "north is at the top and east on the right" {
    const dial: Dial = .in(.{ .x = 0, .y = 20, .w = 130, .h = 130 });
    try std.testing.expectEqual(64, dial.radius);
    const north = dial.at(0, 1);
    try std.testing.expectApproxEqAbs(65, north[0], 1e-3);
    try std.testing.expectApproxEqAbs(21, north[1], 1e-3);
    const east = dial.at(90, 0.5);
    try std.testing.expectApproxEqAbs(97, east[0], 1e-3);
    try std.testing.expectApproxEqAbs(85, east[1], 1e-3);
}

test "a disc fills its middle and leaves its corners, at every scale" {
    const theme = @import("theme.zig").BuiltIn.default.load();
    for (1..canvases.max_scale + 1) |scale| {
        test_canvas.setScale(scale);
        test_canvas.clear(theme.background);
        const dial: Dial = .in(.{ .x = 0, .y = 20, .w = 130, .h = 130 });
        dial.draw(&test_canvas, &theme, &.{0.5});
        const stride = canvases.width * scale;
        // Off the cross and the rings.
        try std.testing.expectEqual(theme.tile, test_canvas.pixels[(85 - 10) * scale * stride + (65 + 10) * scale]);
        try std.testing.expectEqual(theme.background, test_canvas.pixels[22 * scale * stride + 3 * scale]);
        arrow(&test_canvas, dial.centre, 45, 5, theme.highlight);
    }
    test_canvas.setScale(1);
}
