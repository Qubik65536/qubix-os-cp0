//! A drawn test scene for the simulated camera: a lighthouse on an island at sunset, with a
//! boat and birds. Each edge has a band of its own colour, so that a test can tell whether a
//! photo kept every edge of the frame. The colours are the picture's own, not the theme's.

const std = @import("std");
const image = @import("image.zig");

pub const top_band = [3]u8{ 230, 40, 40 };
pub const right_band = [3]u8{ 40, 190, 80 };
pub const bottom_band = [3]u8{ 40, 90, 230 };
pub const left_band = [3]u8{ 245, 205, 40 };

/// How wide each band is, in pixels: a fortieth of the height, at least two.
pub fn bandWidth(height: usize) usize {
    return @max(2, height / 40);
}

fn mix(from: [3]f32, to: [3]f32, amount: f32) [3]u8 {
    var out: [3]u8 = undefined;
    for (&out, from, to) |*channel, a, b| channel.* = @intFromFloat(std.math.clamp(a + (b - a) * amount, 0, 255));
    return out;
}

/// The colour of the scene at a point: `u` across from 0 to 4/3, `v` down from 0 to 1.
fn colourAt(u: f32, v: f32, x: usize, y: usize) [3]u8 {
    const horizon = 0.62;
    // The lighthouse, left of the middle: roof, lamp, then red and white stripes.
    const tower_x = 0.56;
    if (v > 0.22 and v < 0.64) {
        const half: f32 = if (v < 0.30) 0.03 else 0.025 + (v - 0.30) * 0.04;
        if (@abs(u - tower_x) < half) {
            if (v < 0.26) return .{ 190, 55, 45 };
            if (v < 0.30) return .{ 255, 220, 120 };
            return if (@mod(v - 0.30, 0.12) < 0.06) .{ 205, 60, 50 } else .{ 240, 235, 220 };
        }
    }
    // The boat, low on the left: a sail above a hull.
    if (v > 0.80 and v < 0.84 and @abs(u - 0.30) < 0.08 - (v - 0.80)) return .{ 200, 90, 60 };
    if (v > 0.66 and v <= 0.80 and u > 0.30 and u < 0.30 + (v - 0.66) * 0.5) return .{ 245, 225, 180 };
    // The island under the lighthouse.
    const island = std.math.pow(f32, (u - tower_x) / 0.2, 2) + std.math.pow(f32, (v - 0.655) / 0.035, 2);
    if (island < 1) return .{ 70, 72, 80 };
    if (v >= horizon) {
        const depth = (v - horizon) / (1 - horizon);
        // Short streaks of light on the water.
        if ((x * 7 + y * 13) % 97 < 3) return mix(.{ 120, 190, 200 }, .{ 70, 130, 150 }, depth);
        return mix(.{ 70, 140, 160 }, .{ 20, 55, 85 }, depth);
    }
    // The sun, high on the right.
    if (std.math.hypot(u - 1.05, v - 0.24) < 0.09) return .{ 255, 236, 170 };
    // Birds: three small V shapes, top left.
    for ([_][2]f32{ .{ 0.32, 0.10 }, .{ 0.40, 0.07 }, .{ 0.45, 0.12 } }) |bird| {
        const across = @abs(u - bird[0]);
        if (across < 0.025 and @abs(v - (bird[1] + across * 0.5)) < 0.004) return .{ 40, 50, 70 };
    }
    // A high range of hills on the left, a low one on the right.
    const left_ridge = horizon - 0.16 * @max(0, 1 - @abs(u - 0.15) / 0.4);
    const right_ridge = horizon - 0.06 * @max(0, 1 - @abs(u - 1.15) / 0.25);
    if (v > left_ridge or v > right_ridge) return .{ 118, 108, 140 };
    return mix(.{ 75, 125, 175 }, .{ 245, 195, 150 }, v / horizon);
}

/// Draws the scene at any size into `out`, in the proportions 4:3 whatever the size.
pub fn draw(out: []u8, width: usize, height: usize) image.Image {
    std.debug.assert(out.len >= width * height * 3);
    const band = bandWidth(height);
    const across: f32 = 4.0 / 3.0 / @as(f32, @floatFromInt(width));
    const down: f32 = 1 / @as(f32, @floatFromInt(height));
    for (0..height) |y| for (0..width) |x| {
        const colour = if (y < band)
            top_band
        else if (y >= height - band)
            bottom_band
        else if (x < band)
            left_band
        else if (x >= width - band)
            right_band
        else
            colourAt((@as(f32, @floatFromInt(x)) + 0.5) * across, (@as(f32, @floatFromInt(y)) + 0.5) * down, x, y);
        out[(y * width + x) * 3 ..][0..3].* = colour;
    };
    return .{ .width = width, .height = height, .rgb = out[0 .. width * height * 3] };
}

var test_pixels: [160 * 120 * 3]u8 = undefined;

test "each edge has its own band, and the scene is not the same mirrored" {
    const scene = draw(&test_pixels, 160, 120);
    try std.testing.expectEqual(top_band, scene.at(80, 0));
    try std.testing.expectEqual(bottom_band, scene.at(80, 119));
    try std.testing.expectEqual(left_band, scene.at(0, 60));
    try std.testing.expectEqual(right_band, scene.at(159, 60));
    var differences: usize = 0;
    for (3..117) |y| for (3..157) |x| {
        if (!std.mem.eql(u8, &scene.at(x, y), &scene.at(159 - x, y))) differences += 1;
    };
    try std.testing.expect(differences > 1000);
}
