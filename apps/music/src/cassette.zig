//! The cassette: the title is on its label, the reels turn, and the tape winds from one to the
//! other as the song plays. The cover is beside it.

const std = @import("std");
const kit = @import("kit");
const look = @import("look.zig");

const Point = look.Point;
const fill = look.fill;

pub const cover_size = 96;

const body: kit.Rect = .{ .x = 8, .y = 24, .w = 200, .h = 112 };
/// The window, through which the tape shows.
const window: kit.Rect = .{ .x = body.x + 34, .y = body.y + 44, .w = body.w - 68, .h = 28 };
const right = 312;

fn drawTape(canvas: *kit.Canvas, centre: Point, radius: f32, theme: *const kit.Theme) void {
    const reach: i32 = @intFromFloat(@ceil(radius));
    var y = -reach;
    while (y <= reach) : (y += 1) {
        var x = -reach;
        while (x <= reach) : (x += 1) {
            const inside: kit.Rect = .{ .x = window.x + 1, .y = window.y + 1, .w = window.w - 2, .h = window.h - 2 };
            const distance = @sqrt(@as(f32, @floatFromInt(x * x + y * y)));
            if (distance > radius or !inside.contains(centre.x + x, centre.y + y)) continue;
            fill(canvas, centre.x + x, centre.y + y, 1, 1, if (distance > radius - 1) theme.icon else theme.wallpaper);
        }
    }
}

/// The hub of a reel, with the six teeth that turn.
fn drawHub(canvas: *kit.Canvas, centre: Point, turn: f32, theme: *const kit.Theme) void {
    var y: i32 = -10;
    while (y <= 10) : (y += 1) {
        var x: i32 = -10;
        while (x <= 10) : (x += 1) {
            const distance = @sqrt(@as(f32, @floatFromInt(x * x + y * y)));
            if (distance > 10.3) continue;
            const angle = std.math.atan2(@as(f32, @floatFromInt(y)), @as(f32, @floatFromInt(x)));
            const is_light = distance > 8 or (distance < 8 and @cos(6 * (angle + turn)) > 0.35);
            fill(canvas, centre.x + x, centre.y + y, 1, 1, if (is_light) theme.name else theme.background);
        }
    }
}

pub fn draw(now: *const look.Now, canvas: *kit.Canvas, theme: *const kit.Theme) void {
    canvas.fill(body, theme.tile);
    canvas.stroke(body, 1, theme.main);
    for ([_]i32{ body.x + 4, body.x + body.w - 7 }) |x| for ([_]i32{ body.y + 4, body.y + body.h - 7 }) |y| fill(canvas, x, y, 3, 3, theme.wallpaper);
    // The label.
    fill(canvas, body.x + 12, body.y + 8, body.w - 24, 70, theme.main);
    fill(canvas, body.x + 12, body.y + 8, body.w - 24, 28, theme.name);
    look.text(canvas, now.scroll, body.x + 18, body.y + 13, 20, now.title, theme.background);
    look.text(canvas, now.scroll, body.x + 18, body.y + 25, 20, now.artist, theme.main);
    fill(canvas, body.x + 12, body.y + 36, body.w - 24, 3, theme.highlight);
    canvas.fill(window, theme.background);
    canvas.stroke(window, 1, theme.wallpaper);
    const part = now.part();
    for ([_]i32{ body.x + 58, body.x + body.w - 58 }, [_]f32{ 1 - part, part }) |x, wound| {
        const centre: Point = .{ .x = x, .y = body.y + 58 };
        drawTape(canvas, centre, 12 + wound * 15, theme);
        drawHub(canvas, centre, now.turn, theme);
    }
    // The thick edge at the bottom, with its holes.
    fill(canvas, body.x + 42, body.y + body.h - 24, body.w - 84, 23, theme.wallpaper);
    for ([_]i32{ 52, 72, body.w - 75, body.w - 55 }) |x| fill(canvas, body.x + x, body.y + body.h - 14, 5, 5, theme.background);
    kit.mono.draw(canvas, body.x + 18, body.y + 84, "A", theme.highlight);
    kit.mono.drawRightAligned(canvas, body.x + body.w - 14, body.y + 84, "60", theme.text);

    const cover: kit.Rect = .{ .x = 216, .y = 24, .w = cover_size, .h = cover_size };
    now.art.draw(canvas, cover, theme);
    canvas.stroke(cover, 1, theme.main);
    look.mark(canvas, cover.x, 127, now.is_playing, theme.highlight);
    var buffers: [3][16]u8 = undefined;
    var line_buffer: [40]u8 = undefined;
    const position = look.time(&buffers[0], now.position_ms / 1000);
    const length = look.time(&buffers[1], now.seconds);
    // Without its length when both don't fit, as for a long recording.
    const has_length = now.seconds > 0 and position.len + length.len < 11;
    const line = if (has_length) std.fmt.bufPrint(&line_buffer, "{s}/{s}", .{ position, length }) catch position else position;
    kit.mono.drawRightAligned(canvas, right, 127, line, theme.text);
    const volume = look.volume(&buffers[2], now);
    var text_buffer: [200]u8 = undefined;
    const below = if (now.device) |device|
        std.fmt.bufPrint(&text_buffer, "From {s}", .{device}) catch device
    else if (now.next.len > 0)
        std.fmt.bufPrint(&text_buffer, "Next: {s}", .{now.next}) catch now.next
    else
        "";
    look.text(canvas, now.scroll, 8, 141, 30, below, if (now.device != null) theme.highlight else theme.text);
    kit.mono.drawRightAligned(canvas, right, 141, volume, theme.text);
}
