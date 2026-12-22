//! The record: the cover is a sleeve with a record half out of it. The record turns, and the arm
//! moves inwards as the song plays.

const std = @import("std");
const kit = @import("kit");
const look = @import("look.zig");

const Point = look.Point;
const fill = look.fill;

pub const cover_size = 116;

const sleeve: kit.Rect = .{ .x = 8, .y = 28, .w = cover_size, .h = cover_size };
const centre: Point = .{ .x = 136, .y = 86 };
const radius = 58;
const label_radius = 19;
const left = 222;
/// The room beside the record, in letters.
const cells = 11;

/// Even powers of a value from -1 to 1, which make a narrow band of light around 1.
fn power(value: f32, comptime exponent: comptime_int) f32 {
    var result: f32 = 1;
    var square = value;
    comptime var rest = exponent;
    inline while (rest > 0) : (rest /= 2) {
        if (rest % 2 == 1) result *= square;
        square *= square;
    }
    return result;
}

fn drawDisc(canvas: *kit.Canvas, turn: f32, theme: *const kit.Theme) void {
    const dark = look.mix(theme.background, theme.tile, 0.9);
    // Light falls on the disc from one side, and trembles a little as it turns.
    const light = 0.7;
    const moving = light + @sin(turn) * 0.05;
    var y: i32 = -radius;
    while (y <= radius) : (y += 1) {
        // What the sleeve covers isn't drawn.
        var x: i32 = sleeve.x + sleeve.w - centre.x;
        while (x <= radius) : (x += 1) {
            const fx: f32 = @floatFromInt(x);
            const fy: f32 = @floatFromInt(y);
            const distance = @sqrt(fx * fx + fy * fy);
            if (distance > radius + 0.3) continue;
            const safe = @max(distance, 0.5);
            const color = if (distance > label_radius + 0.3) edge: {
                const groove: f32 = if (@mod(@floor(distance), 4) == 0) 0.10 else 0;
                const shine = @abs((fx * @cos(light) + fy * @sin(light)) / safe);
                const narrow = @abs((fx * @cos(moving) + fy * @sin(moving)) / safe);
                const share = if (distance > radius - 2) 0.35 else power(shine, 14) * 0.55 + power(narrow, 40) * 0.2 + groove;
                break :edge look.mix(dark, theme.icon, @min(0.8, share));
            } else label: {
                if (distance < 2) break :label theme.background;
                // A mark on the label shows that it turns.
                if (distance > 7 and (fx * @cos(turn) + fy * @sin(turn)) / safe > 0.92) break :label theme.name;
                break :label if (distance > label_radius - 2) theme.main else theme.highlight;
            };
            fill(canvas, centre.x + x, centre.y + y, 1, 1, color);
        }
    }
}

fn drawLine(canvas: *kit.Canvas, from: [2]f32, to: [2]f32, color: kit.Color) void {
    const steps: usize = @intFromFloat(@ceil(std.math.hypot(to[0] - from[0], to[1] - from[1]) * 2));
    for (0..steps + 1) |step| {
        const share = @as(f32, @floatFromInt(step)) / @as(f32, @floatFromInt(steps));
        fill(canvas, @intFromFloat(@round(from[0] + (to[0] - from[0]) * share)), @intFromFloat(@round(from[1] + (to[1] - from[1]) * share)), 2, 2, color);
    }
}

fn drawArm(canvas: *kit.Canvas, part: f32, theme: *const kit.Theme) void {
    const reach = 55 - part * 30;
    const needle: [2]f32 = .{ centre.x + @cos(@as(f32, -0.12)) * reach, centre.y + @sin(@as(f32, -0.12)) * reach };
    look.disc(canvas, .{ .x = 206, .y = 34 }, 6, theme.main);
    look.disc(canvas, .{ .x = 206, .y = 34 }, 3, theme.name);
    drawLine(canvas, .{ 206, 38 }, .{ 204, 64 }, theme.name);
    drawLine(canvas, .{ 204, 64 }, needle, theme.name);
    fill(canvas, @as(i32, @trunc(needle[0] - 3)), @as(i32, @trunc(needle[1] - 1)), 7, 6, theme.highlight);
}

/// The shadow of the sleeve on the disc.
fn drawShadow(canvas: *kit.Canvas, theme: *const kit.Theme) void {
    const scale: i32 = @intCast(canvas.scale);
    var y = sleeve.y * scale;
    while (y < (sleeve.y + sleeve.h) * scale) : (y += 1) {
        const start = (sleeve.x + sleeve.w) * scale;
        var x: i32 = 0;
        while (x < 5 * scale) : (x += 1) canvas.blendPixel(start + x, y, theme.background, @intCast(140 - 25 * @divTrunc(x, scale)));
    }
}

pub fn draw(now: *const look.Now, canvas: *kit.Canvas, theme: *const kit.Theme) void {
    drawDisc(canvas, now.turn, theme);
    now.art.draw(canvas, sleeve, theme);
    canvas.stroke(sleeve, 1, theme.main);
    drawShadow(canvas, theme);
    drawArm(canvas, now.part(), theme);

    var y: i32 = 28;
    var lines: look.Lines = .init(now.title, cells, 2);
    while (lines.next()) |line| : (y += 13) look.text(canvas, now.scroll, left, y, cells, line, theme.name);
    y += 4;
    lines = .init(now.artist, cells, 2);
    while (lines.next()) |line| : (y += 13) look.text(canvas, now.scroll, left, y, cells, line, theme.text);
    if (now.device) |device| look.text(canvas, now.scroll, left, y + 6, cells, device, theme.highlight);
    look.mark(canvas, left, 112, now.is_playing, theme.highlight);
    var buffer: [16]u8 = undefined;
    kit.mono.draw(canvas, 236, 112, look.time(&buffer, now.position_ms / 1000), theme.name);
    if (now.seconds > 0) {
        kit.mono.draw(canvas, left, 125, "of", theme.text);
        kit.mono.draw(canvas, left + 24, 125, look.time(&buffer, now.seconds), theme.text);
    }
    kit.mono.draw(canvas, left, 138, look.volume(&buffer, now), theme.text);
}

test "powers" {
    try std.testing.expectApproxEqAbs(std.math.pow(f32, 0.9, 14), power(0.9, 14), 1e-5);
    try std.testing.expectApproxEqAbs(std.math.pow(f32, -0.97, 40), power(-0.97, 40), 1e-5);
}
