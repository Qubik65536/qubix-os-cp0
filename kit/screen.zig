//! The picture an app draws: 320 by 170 pixels, kept in memory until it is shown.

const std = @import("std");

pub const width = 320;
pub const height = 170;

/// Bytes of one picture as the device's screen takes it, two for each pixel.
pub const size_in_bytes = width * height * 2;

pub const Color = struct {
    r: u8,
    g: u8,
    b: u8,

    /// Reads a colour written as #RRGGBB.
    pub fn parse(text: []const u8) !Color {
        if (text.len != 7 or text[0] != '#') return error.NotAColor;
        const value = std.fmt.parseInt(u24, text[1..], 16) catch return error.NotAColor;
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
};

/// How much light each of the 256 steps of a colour gives off. The steps are even to the
/// eye, not in light, so colours must be mixed as light or thin letters look uneven.
const light: [256]u32 = table: {
    @setEvalBranchQuota(100_000);
    var values: [256]u32 = undefined;
    for (&values, 0..) |*value, step| {
        value.* = @intFromFloat(std.math.pow(f64, @as(f64, @floatFromInt(step)) / 255.0, 2.2) * 16_000_000.0);
    }
    break :table values;
};

fn stepFor(amount: u32) u8 {
    var low: usize = 0;
    var high: usize = 255;
    while (low < high) {
        const middle = (low + high) / 2;
        if (light[middle] < amount) low = middle + 1 else high = middle;
    }
    // Pick the nearer of the two steps around the amount.
    if (low > 0 and amount - light[low - 1] < light[low] -| amount) return @intCast(low - 1);
    return @intCast(low);
}

fn mixPart(under: u8, over: u8, amount: u8) u8 {
    if (under == over) return under;
    const share: u64 = amount;
    const sum = @as(u64, light[under]) * (255 - share) + @as(u64, light[over]) * share;
    return stepFor(@intCast(sum / 255));
}

/// Mixes two colours. An amount of 0 gives `under`, 255 gives `over`.
pub fn mix(under: Color, over: Color, amount: u8) Color {
    if (amount == 0) return under;
    if (amount == 255) return over;
    return .{
        .r = mixPart(under.r, over.r, amount),
        .g = mixPart(under.g, over.g, amount),
        .b = mixPart(under.b, over.b, amount),
    };
}

/// The step from 0 to `last` that is closest to a colour value. Cutting off bits instead
/// of rounding would turn dark grays green.
fn nearest(value: u8, last: u16) u16 {
    return (@as(u16, value) * last + 127) / 255;
}

pub const Screen = struct {
    pixels: [width * height]Color,

    const everything: Rect = .{ .x = 0, .y = 0, .w = width, .h = height };

    /// Puts a colour on one pixel. Anything outside the screen is left out, so callers
    /// may draw over the edge.
    pub fn dot(self: *Screen, x: i32, y: i32, color: Color, amount: u8) void {
        if (!everything.contains(x, y)) return;
        const index: usize = @intCast(y * width + x);
        self.pixels[index] = mix(self.pixels[index], color, amount);
    }

    pub fn fill(self: *Screen, area: Rect, color: Color) void {
        var y = @max(area.y, 0);
        while (y < @min(area.y + area.h, height)) : (y += 1) {
            var x = @max(area.x, 0);
            while (x < @min(area.x + area.w, width)) : (x += 1) {
                self.pixels[@intCast(y * width + x)] = color;
            }
        }
    }

    pub fn clear(self: *Screen, color: Color) void {
        self.fill(everything, color);
    }

    /// The edge of a rectangle, `thick` pixels wide, drawn inside it.
    pub fn frame(self: *Screen, area: Rect, thick: i32, color: Color) void {
        self.fill(.{ .x = area.x, .y = area.y, .w = area.w, .h = thick }, color);
        self.fill(.{ .x = area.x, .y = area.y + area.h - thick, .w = area.w, .h = thick }, color);
        self.fill(.{ .x = area.x, .y = area.y, .w = thick, .h = area.h }, color);
        self.fill(.{ .x = area.x + area.w - thick, .y = area.y, .w = thick, .h = area.h }, color);
    }

    /// Only the four corners of that edge.
    pub fn corners(self: *Screen, area: Rect, length: i32, color: Color) void {
        const right = area.x + area.w;
        const bottom = area.y + area.h;
        for ([_]i32{ area.y, bottom - 1 }) |y| {
            self.fill(.{ .x = area.x, .y = y, .w = length, .h = 1 }, color);
            self.fill(.{ .x = right - length, .y = y, .w = length, .h = 1 }, color);
        }
        for ([_]i32{ area.x, right - 1 }) |x| {
            self.fill(.{ .x = x, .y = area.y, .w = 1, .h = length }, color);
            self.fill(.{ .x = x, .y = bottom - length, .w = 1, .h = length }, color);
        }
    }

    /// The picture as the device's screen takes it: 5 bits red, 6 green and 5 blue in two
    /// bytes, the low byte first.
    pub fn toBytes(self: *const Screen, bytes: *[size_in_bytes]u8) void {
        for (self.pixels, 0..) |pixel, index| {
            const value = (nearest(pixel.r, 31) << 11) | (nearest(pixel.g, 63) << 5) | nearest(pixel.b, 31);
            std.mem.writeInt(u16, bytes[index * 2 ..][0..2], value, .little);
        }
    }
};

test "a colour is read from its written form" {
    try std.testing.expectEqual(Color{ .r = 0x56, .g = 0x72, .b = 0x8B }, try Color.parse("#56728B"));
    try std.testing.expectError(error.NotAColor, Color.parse("56728B"));
    try std.testing.expectError(error.NotAColor, Color.parse("#56728"));
}

test "mixing keeps both ends exact and the middle between them" {
    const black: Color = .{ .r = 0, .g = 0, .b = 0 };
    const white: Color = .{ .r = 255, .g = 255, .b = 255 };
    try std.testing.expectEqual(black, mix(black, white, 0));
    try std.testing.expectEqual(white, mix(black, white, 255));
    const half = mix(black, white, 128);
    try std.testing.expect(half.r > 180 and half.r < 192); // half the light, not half the number
    for (0..256) |step| {
        const same: Color = .{ .r = @intCast(step), .g = @intCast(step), .b = @intCast(step) };
        try std.testing.expectEqual(same, mix(same, same, 100));
    }
}

test "drawing over the edge is safe" {
    var screen: Screen = undefined;
    const color: Color = .{ .r = 1, .g = 2, .b = 3 };
    screen.clear(color);
    screen.fill(.{ .x = -10, .y = -10, .w = 500, .h = 500 }, color);
    screen.dot(-1, 400, color, 255);
    screen.corners(.{ .x = 310, .y = 160, .w = 50, .h = 50 }, 6, color);
}
