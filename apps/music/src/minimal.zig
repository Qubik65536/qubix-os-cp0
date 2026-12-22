//! The minimal look: the cover, the title and the artist in the middle of the room beside it, and a thin
//! line for the time. The volume isn't here: the app shows it for a moment when it changes.

const std = @import("std");
const kit = @import("kit");
const look = @import("look.zig");

const fill = look.fill;

pub const cover_size = 134;

const left = 148;
/// The room beside the cover, in letters.
const cells = 20;
const right = left + cells * 8;
const line_y = 128;
const time_top = 138;
/// The texts stand in the middle between these two.
const top = kit.widgets.content.y;
const bottom = line_y - 6;
const max_title_lines = 3;
/// The short line over the title, and the room below it.
const accent_width = 16;
const accent_height = 2;
const accent_gap = 8;
/// The room between the title and the artist.
const gap: i32 = 4;

pub fn draw(now: *const look.Now, canvas: *kit.Canvas, theme: *const kit.Theme) void {
    now.art.draw(canvas, .{ .x = 0, .y = kit.widgets.content.y, .w = cover_size, .h = cover_size }, theme);
    const line_height = kit.mono.lineHeight();
    var lines: look.Lines = .init(now.title, cells, max_title_lines);
    var count: i32 = 0;
    while (lines.next() != null) count += 1;
    const below: i32 = @as(i32, @intFromBool(now.artist.len > 0)) + @intFromBool(now.device != null);
    const height = accent_height + accent_gap + (count + below) * line_height + (if (below > 0) gap else 0);
    var y = top + @divTrunc(bottom - top - height, 2);
    fill(canvas, left, y, accent_width, accent_height, theme.highlight);
    y += accent_height + accent_gap + @divTrunc(line_height - kit.mono.cap_height, 2);
    // The letters keep the size that they were drawn for. Larger ones would be blocks of four pixels, as the
    // large font has no Chinese characters.
    lines = .init(now.title, cells, max_title_lines);
    while (lines.next()) |line| : (y += line_height) look.text(canvas, now.scroll, left, y, cells, line, theme.name);
    y += gap;
    if (now.artist.len > 0) {
        look.text(canvas, now.scroll, left, y, cells, now.artist, theme.text);
        y += line_height;
    }
    if (now.device) |device| look.text(canvas, now.scroll, left, y, cells, device, theme.highlight);

    const width = right - left;
    const played: i32 = @trunc(now.part() * width);
    fill(canvas, left, line_y, width, 1, theme.wallpaper);
    fill(canvas, left, line_y, played, 1, theme.name);
    if (now.seconds > 0) look.disc(canvas, .{ .x = left + played, .y = line_y }, 2, theme.highlight);
    var buffer: [16]u8 = undefined;
    kit.mono.draw(canvas, left, time_top, look.time(&buffer, now.position_ms / 1000), theme.text);
    if (!now.is_playing) look.mark(canvas, left + @divTrunc(width, 2) - 3, time_top + 1, false, theme.highlight);
    if (now.seconds > 0) kit.mono.drawRightAligned(canvas, right, time_top, look.time(&buffer, now.seconds), theme.text);
}
