//! The minimal look: the cover, the title in large letters, the artist and a thin line for the time.
//! The volume isn't here: the app shows it for a moment when it changes.

const std = @import("std");
const kit = @import("kit");
const look = @import("look.zig");

const fill = look.fill;

pub const cover_size = 134;

const left = 150;
const right = 304;
const line_y = 128;

// Large text is drawn here first. Too large for the stack.
var scratch: kit.Canvas = .{};

/// Draws text at twice the size of the system font, each pixel of it as four.
fn drawDouble(canvas: *kit.Canvas, x: i32, y: i32, text: []const u8, color: kit.Color, theme: *const kit.Theme) void {
    const above = 4;
    scratch.setScale(canvas.scale);
    const scale: i32 = @intCast(canvas.scale);
    const w = kit.mono.measure(text) + 2;
    const h = kit.mono.cap_height + above + 6;
    fill(&scratch, 0, 0, w, h, theme.background);
    kit.mono.draw(&scratch, 1, above, text, color);
    var row: i32 = 0;
    while (row < 2 * h * scale) : (row += 1) {
        var column: i32 = 0;
        while (column < 2 * w * scale) : (column += 1) {
            const pixel = scratch.pixels[@intCast(@divTrunc(row, 2) * kit.width * scale + @divTrunc(column, 2))];
            if (std.meta.eql(pixel, theme.background)) continue;
            canvas.blendPixel((x - 2) * scale + column, (y - 2 * above) * scale + row, pixel, 255);
        }
    }
}

pub fn draw(now: *const look.Now, canvas: *kit.Canvas, theme: *const kit.Theme) void {
    now.art.draw(canvas, .{ .x = 0, .y = kit.widgets.content.y, .w = cover_size, .h = cover_size }, theme);
    var y: i32 = 36;
    var lines: look.Lines = .init(now.title, 10, 3);
    while (lines.next()) |line| : (y += 22) {
        var buffer: [64]u8 = undefined;
        drawDouble(canvas, left, y, kit.fit(line, 10, .{}, &buffer), theme.name, theme);
    }
    look.text(canvas, left, y + 4, 20, now.artist, theme.text);
    if (now.device) |device| look.text(canvas, left, y + 19, 20, device, theme.highlight);

    const width = right - left;
    const played: i32 = @trunc(now.part() * width);
    fill(canvas, left, line_y, width, 1, theme.wallpaper);
    fill(canvas, left, line_y, played, 1, theme.name);
    look.disc(canvas, .{ .x = left + played, .y = line_y }, 2, theme.highlight);
    var buffer: [16]u8 = undefined;
    kit.mono.draw(canvas, left, 138, look.time(&buffer, now.position_ms / 1000), theme.text);
    if (!now.is_playing) look.mark(canvas, 224, 138, false, theme.highlight);
    if (now.seconds > 0) kit.mono.drawRightAligned(canvas, right, 138, look.time(&buffer, now.seconds), theme.text);
}
