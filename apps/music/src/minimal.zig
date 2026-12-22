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
/// The room beside the cover, in letters, and in the large ones of the title.
const cells = 20;
const large_cells = 10;

// Large text is drawn here first. Too large for the stack.
var scratch: kit.Canvas = .{};

/// Draws a line at twice the size of the system font, each pixel of it as four. One that is longer than
/// its room scrolls.
fn drawDouble(canvas: *kit.Canvas, scroll: *look.Scroll, y: i32, text: []const u8, color: kit.Color, theme: *const kit.Theme) void {
    const above = 4;
    const room = large_cells * kit.mono.advance;
    const moved = scroll.offset(2 * kit.Marquee.overflow(text, room));
    var buffer: [128]u8 = undefined;
    const shown = if (moved == 0) kit.fit(text, large_cells, .{}, &buffer) else text;
    scratch.setScale(canvas.scale);
    const scale: i32 = @intCast(canvas.scale);
    const w = room + 1;
    const h = kit.mono.cap_height + above + 6;
    fill(&scratch, 0, 0, w, h, theme.background);
    kit.mono.draw(&scratch, -@divTrunc(moved, 2), above, shown, color);
    // Half a pixel of the small text is a whole one here.
    const half = @rem(moved, 2) * scale;
    var row: i32 = 0;
    while (row < 2 * h * scale) : (row += 1) {
        var column: i32 = 0;
        while (column < 2 * room * scale) : (column += 1) {
            const pixel = scratch.pixels[@intCast(@divTrunc(row, 2) * kit.width * scale + @divTrunc(column + half, 2))];
            if (std.meta.eql(pixel, theme.background)) continue;
            canvas.blendPixel(left * scale + column, (y - 2 * above) * scale + row, pixel, 255);
        }
    }
}

pub fn draw(now: *const look.Now, canvas: *kit.Canvas, theme: *const kit.Theme) void {
    now.art.draw(canvas, .{ .x = 0, .y = kit.widgets.content.y, .w = cover_size, .h = cover_size }, theme);
    var lines: look.Lines = .init(now.title, large_cells, 3);
    var count: i32 = 0;
    while (lines.next() != null) count += 1;
    // Three lines start higher, so that what follows stays clear of the line for the time.
    var y: i32 = if (count > 2) 28 else 36;
    lines = .init(now.title, large_cells, 3);
    while (lines.next()) |line| : (y += 22) drawDouble(canvas, now.scroll, y, line, theme.name, theme);
    look.text(canvas, now.scroll, left, y + 4, cells, now.artist, theme.text);
    if (now.device) |device| look.text(canvas, now.scroll, left, y + 19, cells, device, theme.highlight);

    const width = right - left;
    const played: i32 = @trunc(now.part() * width);
    fill(canvas, left, line_y, width, 1, theme.wallpaper);
    fill(canvas, left, line_y, played, 1, theme.name);
    if (now.seconds > 0) look.disc(canvas, .{ .x = left + played, .y = line_y }, 2, theme.highlight);
    var buffer: [16]u8 = undefined;
    kit.mono.draw(canvas, left, 138, look.time(&buffer, now.position_ms / 1000), theme.text);
    if (!now.is_playing) look.mark(canvas, 224, 138, false, theme.highlight);
    if (now.seconds > 0) kit.mono.drawRightAligned(canvas, right, 138, look.time(&buffer, now.seconds), theme.text);
}
