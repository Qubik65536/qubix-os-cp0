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

    fn scaled(self: Rect, scale: i32) Rect {
        return .{ .x = self.x * scale, .y = self.y * scale, .w = self.w * scale, .h = self.h * scale };
    }
};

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
    pixels: [max_pixels]Color = undefined,

    const bounds: Rect = .{ .x = 0, .y = 0, .w = width, .h = height };

    /// Sets the render scale. A larger one than this build supports becomes the largest.
    pub fn setScale(self: *Canvas, scale: usize) void {
        self.scale = std.math.clamp(scale, 1, max_scale);
    }

    /// Size of one frame in RGB565, in bytes.
    pub fn frameSize(self: *const Canvas) usize {
        return width * height * self.scale * self.scale * 2;
    }

    /// Blends one real pixel, in real coordinates. Pixels outside the canvas are clipped.
    pub fn blendPixel(self: *Canvas, x: i32, y: i32, color: Color, alpha: u8) void {
        const scale: i32 = @intCast(self.scale);
        if (!bounds.scaled(scale).contains(x, y)) return;
        const index: usize = @intCast(y * width * scale + x);
        self.pixels[index] = blend(self.pixels[index], color, alpha);
    }

    /// Fills a rectangle, in logical coordinates.
    pub fn fill(self: *Canvas, rect: Rect, color: Color) void {
        const scale: i32 = @intCast(self.scale);
        const area = rect.scaled(scale);
        const stride = width * scale;
        const left = @max(area.x, 0);
        const right = @min(area.x + area.w, stride);
        if (left >= right) return;
        var y = @max(area.y, 0);
        while (y < @min(area.y + area.h, height * scale)) : (y += 1) {
            @memset(self.pixels[@intCast(y * stride + left)..@intCast(y * stride + right)], color);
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

test "the scale stays within what this build supports" {
    test_canvas.setScale(0);
    try std.testing.expectEqual(1, test_canvas.scale);
    test_canvas.setScale(99);
    try std.testing.expectEqual(max_scale, test_canvas.scale);
}
