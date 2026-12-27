//! The canvas an app draws on, and its conversion to the pixel format of the display.
//!
//! Coordinates are always logical pixels: 320 by 170, as on the device. The render scale says
//! how many real pixels one logical pixel covers in each direction. It is 1 on the device.
//! The emulator asks for more, so that text is rendered at the resolution of the monitor.

const std = @import("std");
const config = @import("config");

pub const width = 320;
pub const height = 170;
pub const max_scale: usize = config.max_scale;
const max_pixels = width * height * max_scale * max_scale;

pub const Color = struct {
    r: u8,
    g: u8,
    b: u8,

    /// Parses #RRGGBB.
    pub fn parse(text: []const u8) !Color {
        if (text.len != 7 or text[0] != '#') return error.InvalidColor;
        const value = std.fmt.parseInt(u24, text[1..], 16) catch return error.InvalidColor;
        return .{ .r = @intCast(value >> 16), .g = @intCast((value >> 8) & 0xFF), .b = @intCast(value & 0xFF) };
    }
};

pub const Rect = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,

    pub fn contains(self: Rect, x: i32, y: i32) bool {
        return x >= self.x and y >= self.y and x < self.x + self.w and y < self.y + self.h;
    }

    /// The part that both rectangles cover: empty, with no width or height, when they don't meet.
    pub fn intersect(self: Rect, other: Rect) Rect {
        const left = @max(self.x, other.x);
        const top = @max(self.y, other.y);
        const right = @min(self.x +| self.w, other.x +| other.w);
        const bottom = @min(self.y +| self.h, other.y +| other.h);
        return .{ .x = left, .y = top, .w = @max(0, right -| left), .h = @max(0, bottom -| top) };
    }

    fn scaled(self: Rect, scale: i32) Rect {
        return .{ .x = self.x * scale, .y = self.y * scale, .w = self.w * scale, .h = self.h * scale };
    }
};

/// The bytes of an image of RGB triples, one for each logical pixel. Null when it has none, or more than
/// this computer can address. A product of two sides can be far beyond their own type.
pub fn imageSize(rect: Rect) ?usize {
    if (rect.w <= 0 or rect.h <= 0) return null;
    return std.math.cast(usize, @as(u64, @intCast(rect.w)) * @as(u64, @intCast(rect.h)) * 3);
}

/// Linear light for each of the 256 values of an sRGB channel (gamma 2.2). Blending must
/// happen in linear light: blending the stored values makes thin glyphs look too dark.
const linear: [256]u32 = table: {
    @setEvalBranchQuota(100_000);
    var values: [256]u32 = undefined;
    for (&values, 0..) |*value, channel| {
        value.* = @intFromFloat(std.math.pow(f64, @as(f64, @floatFromInt(channel)) / 255.0, 2.2) * 16_000_000.0);
    }
    break :table values;
};

/// The sRGB channel value closest to an amount of linear light.
fn toSrgb(light: u32) u8 {
    var low: usize = 0;
    var high: usize = 255;
    while (low < high) {
        const middle = (low + high) / 2;
        if (linear[middle] < light) low = middle + 1 else high = middle;
    }
    if (low > 0 and light - linear[low - 1] < linear[low] -| light) return @intCast(low - 1);
    return @intCast(low);
}

fn blendChannel(under: u8, over: u8, alpha: u8) u8 {
    if (under == over) return under;
    const sum = @as(u64, linear[under]) * (255 - alpha) + @as(u64, linear[over]) * alpha;
    return toSrgb(@intCast(sum / 255));
}

/// Gamma-correct alpha blending. Alpha 0 gives `under`, 255 gives `over`.
pub fn blend(under: Color, over: Color, alpha: u8) Color {
    if (alpha == 0) return under;
    if (alpha == 255) return over;
    return .{
        .r = blendChannel(under.r, over.r, alpha),
        .g = blendChannel(under.g, over.g, alpha),
        .b = blendChannel(under.b, over.b, alpha),
    };
}

/// Quantises a channel to `levels` steps by rounding. Truncating instead would shift dark
/// grays towards green, which has one bit more than red and blue.
fn quantise(value: u8, highest: u16) u16 {
    return (@as(u16, value) * highest + 127) / 255;
}

pub const Canvas = struct {
    scale: usize = 1,
    /// Drawing outside this rectangle, in logical pixels, changes nothing. See setClip.
    clip: Rect = bounds,
    pixels: [max_pixels]Color = undefined,

    const bounds: Rect = .{ .x = 0, .y = 0, .w = width, .h = height };

    /// Limits drawing to a rectangle and returns the limit it had, to put back the same way.
    /// The Ui uses it for a box whose children must not draw past its edges.
    pub fn setClip(self: *Canvas, rect: Rect) Rect {
        const before = self.clip;
        self.clip = rect.intersect(bounds);
        return before;
    }

    /// Sets the render scale. A larger one than this build supports becomes the largest.
    pub fn setScale(self: *Canvas, scale: usize) void {
        self.scale = std.math.clamp(scale, 1, max_scale);
    }

    /// Size of one frame in RGB565, in bytes.
    pub fn frameSize(self: *const Canvas) usize {
        return width * height * self.scale * self.scale * 2;
    }

    /// Blends one real pixel, in real coordinates. Pixels outside the canvas or the clip are
    /// left alone.
    pub fn blendPixel(self: *Canvas, x: i32, y: i32, color: Color, alpha: u8) void {
        const scale: i32 = @intCast(self.scale);
        if (!self.clip.scaled(scale).contains(x, y)) return;
        const index: usize = @intCast(y * width * scale + x);
        self.pixels[index] = blend(self.pixels[index], color, alpha);
    }

    /// Fills a rectangle, in logical coordinates.
    pub fn fill(self: *Canvas, rect: Rect, color: Color) void {
        const scale: i32 = @intCast(self.scale);
        const area = rect.intersect(self.clip).scaled(scale);
        if (area.w == 0 or area.h == 0) return;
        const stride = width * scale;
        var y = area.y;
        while (y < area.y + area.h) : (y += 1) {
            @memset(self.pixels[@intCast(y * stride + area.x)..@intCast(y * stride + area.x + area.w)], color);
        }
    }

    pub fn clear(self: *Canvas, color: Color) void {
        self.fill(bounds, color);
    }

    /// Strokes the inside edge of a rectangle.
    pub fn stroke(self: *Canvas, rect: Rect, thickness: i32, color: Color) void {
        self.fill(.{ .x = rect.x, .y = rect.y, .w = rect.w, .h = thickness }, color);
        self.fill(.{ .x = rect.x, .y = rect.y + rect.h - thickness, .w = rect.w, .h = thickness }, color);
        self.fill(.{ .x = rect.x, .y = rect.y, .w = thickness, .h = rect.h }, color);
        self.fill(.{ .x = rect.x + rect.w - thickness, .y = rect.y, .w = thickness, .h = rect.h }, color);
    }

    /// Strokes only the four corners of a rectangle.
    pub fn strokeCorners(self: *Canvas, rect: Rect, length: i32, color: Color) void {
        const right = rect.x + rect.w;
        const bottom = rect.y + rect.h;
        for ([_]i32{ rect.y, bottom - 1 }) |y| {
            self.fill(.{ .x = rect.x, .y = y, .w = length, .h = 1 }, color);
            self.fill(.{ .x = right - length, .y = y, .w = length, .h = 1 }, color);
        }
        for ([_]i32{ rect.x, right - 1 }) |x| {
            self.fill(.{ .x = x, .y = rect.y, .w = 1, .h = length }, color);
            self.fill(.{ .x = x, .y = bottom - length, .w = 1, .h = length }, color);
        }
    }

    /// Draws an image of RGB triples, one for each logical pixel, row by row. Parts outside the
    /// canvas are clipped, and too few triples draw nothing.
    pub fn image(self: *Canvas, rect: Rect, rgb: []const u8) void {
        if (rgb.len < imageSize(rect) orelse return) return;
        const visible = rect.intersect(self.clip);
        for (0..@intCast(visible.h)) |row| {
            const y = visible.y + @as(i32, @intCast(row));
            const line = @as(usize, @intCast(@as(i64, y) - rect.y)) * @as(usize, @intCast(rect.w));
            for (0..@intCast(visible.w)) |column| {
                const x = visible.x + @as(i32, @intCast(column));
                const at = (line + @as(usize, @intCast(@as(i64, x) - rect.x))) * 3;
                self.fill(.{ .x = x, .y = y, .w = 1, .h = 1 }, .{ .r = rgb[at], .g = rgb[at + 1], .b = rgb[at + 2] });
            }
        }
    }

    /// Fills a convex polygon with anti-aliased edges. Corners are in logical coordinates, in
    /// clockwise or counter-clockwise order.
    pub fn fillPolygon(self: *Canvas, corners: []const [2]f32, color: Color) void {
        const scale: f32 = @floatFromInt(self.scale);
        var left: f32 = width;
        var top: f32 = height;
        var right: f32 = 0;
        var bottom: f32 = 0;
        var area: f32 = 0;
        for (corners, 0..) |corner, index| {
            const next = corners[(index + 1) % corners.len];
            area += corner[0] * next[1] - next[0] * corner[1];
            left = @min(left, corner[0]);
            right = @max(right, corner[0]);
            top = @min(top, corner[1]);
            bottom = @max(bottom, corner[1]);
        }
        if (@abs(area) < 0.01) return; // seen from the side
        const side: f32 = if (area > 0) 1 else -1;

        var y: i32 = @intFromFloat(@floor(@max(top, 0) * scale));
        while (y < @as(i32, @intFromFloat(@ceil(@min(bottom, height) * scale)))) : (y += 1) {
            var x: i32 = @intFromFloat(@floor(@max(left, 0) * scale));
            while (x < @as(i32, @intFromFloat(@ceil(@min(right, width) * scale)))) : (x += 1) {
                // The distance from the centre of the pixel to the nearest edge tells how much of
                // the pixel is covered.
                const px = @as(f32, @floatFromInt(x)) + 0.5;
                const py = @as(f32, @floatFromInt(y)) + 0.5;
                var inside: f32 = 1;
                for (corners, 0..) |corner, index| {
                    const next = corners[(index + 1) % corners.len];
                    const dx = (next[0] - corner[0]) * scale;
                    const dy = (next[1] - corner[1]) * scale;
                    const length = @sqrt(dx * dx + dy * dy);
                    if (length == 0) continue;
                    const distance = (dx * (py - corner[1] * scale) - dy * (px - corner[0] * scale)) / length * side;
                    inside = @min(inside, distance + 0.5);
                }
                if (inside > 0) self.blendPixel(x, y, color, @intFromFloat(@round(inside * 255)));
            }
        }
    }

    /// Encodes the canvas as RGB565, little-endian: the format of the device's framebuffer.
    pub fn encodeRgb565(self: *const Canvas, frame: []u8) void {
        std.debug.assert(frame.len == self.frameSize());
        for (self.pixels[0 .. frame.len / 2], 0..) |pixel, index| {
            const value = (quantise(pixel.r, 31) << 11) | (quantise(pixel.g, 63) << 5) | quantise(pixel.b, 31);
            std.mem.writeInt(u16, frame[index * 2 ..][0..2], value, .little);
        }
    }
};

/// Room for the largest frame.
pub const max_frame_size = max_pixels * 2;

test "colours are parsed" {
    try std.testing.expectEqual(Color{ .r = 0x56, .g = 0x72, .b = 0x8B }, try Color.parse("#56728B"));
    try std.testing.expectError(error.InvalidColor, Color.parse("56728B"));
    try std.testing.expectError(error.InvalidColor, Color.parse("#56728"));
}

test "blending is exact at both ends and gamma-correct in between" {
    const black: Color = .{ .r = 0, .g = 0, .b = 0 };
    const white: Color = .{ .r = 255, .g = 255, .b = 255 };
    try std.testing.expectEqual(black, blend(black, white, 0));
    try std.testing.expectEqual(white, blend(black, white, 255));
    const half = blend(black, white, 128);
    try std.testing.expect(half.r > 180 and half.r < 192); // half the light is about 186, not 128
}

var test_canvas: Canvas = .{};

test "drawing is clipped at every scale" {
    const color: Color = .{ .r = 1, .g = 2, .b = 3 };
    for (1..max_scale + 1) |scale| {
        test_canvas.setScale(scale);
        test_canvas.clear(color);
        test_canvas.fill(.{ .x = -10, .y = -10, .w = 500, .h = 500 }, color);
        test_canvas.fill(.{ .x = 400, .y = 0, .w = 5, .h = 5 }, color);
        test_canvas.blendPixel(-1, 4000, color, 255);
        test_canvas.strokeCorners(.{ .x = 310, .y = 160, .w = 50, .h = 50 }, 6, color);
    }
}

test "an image fills one logical pixel per triple, clipped at the edge" {
    test_canvas.setScale(2);
    test_canvas.clear(.{ .r = 0, .g = 0, .b = 0 });
    const rgb = [_]u8{ 10, 20, 30, 40, 50, 60 };
    test_canvas.image(.{ .x = 319, .y = 0, .w = 2, .h = 1 }, &rgb);
    // Logical pixel 319 is real pixels 638 and 639 at scale 2; the second triple is off screen.
    try std.testing.expectEqual(Color{ .r = 10, .g = 20, .b = 30 }, test_canvas.pixels[639]);
    try std.testing.expectEqual(Color{ .r = 10, .g = 20, .b = 30 }, test_canvas.pixels[640 + 638]);
    test_canvas.image(.{ .x = 0, .y = 0, .w = 2, .h = 2 }, &rgb); // too few triples: nothing drawn
    // As many bytes as no i32 counts, and sides at the end of their type.
    for ([_][2]i32{ .{ 32_000, 24_000 }, .{ std.math.maxInt(i32), std.math.maxInt(i32) }, .{ -32_000, -24_000 }, .{ 0, 4 } }) |sides| {
        test_canvas.image(.{ .x = 0, .y = 0, .w = sides[0], .h = sides[1] }, &.{});
        test_canvas.image(.{ .x = 0, .y = 0, .w = sides[0], .h = sides[1] }, &rgb);
    }
    // Off both ends of the canvas.
    const end = std.math.maxInt(i32);
    test_canvas.image(.{ .x = end, .y = end, .w = 2, .h = 1 }, &rgb);
    test_canvas.image(.{ .x = -end - 1, .y = -end - 1, .w = 2, .h = 1 }, &rgb);
    try std.testing.expectEqual(Color{ .r = 0, .g = 0, .b = 0 }, test_canvas.pixels[0]);
}

test "a polygon is filled inside and smooth at its edge" {
    const black: Color = .{ .r = 0, .g = 0, .b = 0 };
    const white: Color = .{ .r = 255, .g = 255, .b = 255 };
    test_canvas.setScale(1);
    for ([_][4][2]f32{
        .{ .{ 10, 10 }, .{ 20.5, 10 }, .{ 20.5, 20 }, .{ 10, 20 } },
        .{ .{ 10, 20 }, .{ 20.5, 20 }, .{ 20.5, 10 }, .{ 10, 10 } }, // the other direction
    }) |corners| {
        test_canvas.clear(black);
        test_canvas.fillPolygon(&corners, white);
        try std.testing.expectEqual(white, test_canvas.pixels[15 * width + 15]);
        try std.testing.expectEqual(black, test_canvas.pixels[15 * width + 22]);
        const edge = test_canvas.pixels[15 * width + 20];
        try std.testing.expect(edge.r > 0 and edge.r < 255);
    }
    test_canvas.fillPolygon(&.{ .{ -50, -50 }, .{ 900, -50 }, .{ 900, 900 } }, white); // clipped
}

test "drawing outside the clip changes nothing, and the clip can be put back" {
    const black: Color = .{ .r = 0, .g = 0, .b = 0 };
    const white: Color = .{ .r = 255, .g = 255, .b = 255 };
    test_canvas.setScale(2);
    test_canvas.clear(black);
    const before = test_canvas.setClip(.{ .x = 10, .y = 10, .w = 5, .h = 5 });
    test_canvas.fill(.{ .x = 0, .y = 0, .w = 320, .h = 170 }, white);
    test_canvas.fillPolygon(&.{ .{ 0, 0 }, .{ 320, 0 }, .{ 320, 170 }, .{ 0, 170 } }, white);
    _ = test_canvas.setClip(before);
    var inked: usize = 0;
    for (test_canvas.pixels[0 .. width * height * 4]) |pixel| {
        if (pixel.r == 255) inked += 1;
    }
    // Five by five logical pixels, each two by two real ones.
    try std.testing.expectEqual(5 * 5 * 4, inked);
    try std.testing.expectEqual(Rect{ .x = 0, .y = 0, .w = width, .h = height }, test_canvas.clip);
    // A clip past the edge is cut at it.
    _ = test_canvas.setClip(.{ .x = 300, .y = -5, .w = 100, .h = 10 });
    try std.testing.expectEqual(Rect{ .x = 300, .y = 0, .w = 20, .h = 5 }, test_canvas.clip);
    _ = test_canvas.setClip(before);
}

test "the scale stays within what this build supports" {
    test_canvas.setScale(0);
    try std.testing.expectEqual(1, test_canvas.scale);
    test_canvas.setScale(99);
    try std.testing.expectEqual(max_scale, test_canvas.scale);
}
