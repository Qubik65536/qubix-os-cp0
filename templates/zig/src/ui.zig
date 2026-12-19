//! Pieces that the catalogue and the demos share: movement keys, page turning and text layout.

const std = @import("std");
const kit = @import("kit");

pub const Direction = enum { up, down, left, right };

/// The device has no arrow keys. They are printed on F, X, Z and C, and Fn gives the arrows.
pub fn direction(event: kit.KeyEvent) ?Direction {
    return switch (event.key) {
        .named => arrow(event),
        .character => |character| switch (character) {
            'f' => .up,
            'x' => .down,
            'z' => .left,
            'c' => .right,
            else => null,
        },
    };
}

/// Only the arrows, for screens where plain letters type.
pub fn arrow(event: kit.KeyEvent) ?Direction {
    if (event.key != .named) return null;
    return switch (event.key.named) {
        .up => .up,
        .down => .down,
        .left => .left,
        .right => .right,
        else => null,
    };
}

pub const columns = 3;
pub const per_page = 6;

/// Moves on pages of six tiles as Home does: stop at the top and bottom, and turn the page
/// at the side edges. The last page may be partial.
pub fn turnPage(index: usize, to: Direction, count: usize) usize {
    const page = index / per_page * per_page;
    const column = index % columns;
    const row = index % per_page / columns;
    const target = switch (to) {
        .up => page + column,
        .down => page + columns + column,
        .left => if (column > 0) index - 1 else if (page > 0) page - per_page + row * columns + columns - 1 else index,
        .right => if (column < columns - 1) index + 1 else if (page + per_page < count) page + per_page + row * columns else index,
    };
    // A row or page that is shorter than the others ends at its last tile.
    if (target < count) return target;
    return if (target / per_page == index / per_page) index else count - 1;
}

/// Where tile `slot` (0 to 5) of a page sits.
pub fn tileRect(slot: usize) kit.Rect {
    const column: i32 = @intCast(slot % columns);
    const row: i32 = @intCast(slot / columns);
    return .{ .x = 4 + column * 105, .y = 22 + row * 66, .w = 102, .h = 62 };
}

pub const left = 10;
pub const line_height = 13;
const line_length = 37;

/// The screen behind the bars: the background colour and its grid of dots.
pub fn background(canvas: *kit.Canvas, theme: *const kit.Theme) void {
    canvas.clear(theme.background);
    kit.wallpaper.drawDots(canvas, theme);
}

/// Where the first line of `text` ends: at the last space that fits, or at the edge.
fn lineEnd(text: []const u8) usize {
    if (text.len <= line_length) return text.len;
    const space = std.mem.lastIndexOfScalar(u8, text[0 .. line_length + 1], ' ') orelse return line_length;
    return if (space > 0) space else line_length;
}

/// How many lines `paragraph` needs for `text`.
pub fn lineCount(text: []const u8) usize {
    var count: usize = 0;
    var rest = text;
    while (rest.len > 0) : (count += 1) rest = std.mem.trimStart(u8, rest[lineEnd(rest)..], " ");
    return count;
}

/// Draws text in lines of whole words. Returns the y below the last line.
pub fn paragraph(canvas: *kit.Canvas, y: i32, text: []const u8, color: kit.Color) i32 {
    var top = y;
    var rest = text;
    while (rest.len > 0) : (top += line_height) {
        const end = lineEnd(rest);
        kit.mono.draw(canvas, left, top, rest[0..end], color);
        rest = std.mem.trimStart(u8, rest[end..], " ");
    }
    return top;
}

/// A label and its value on one line of a readout, such as "Wi-Fi   3 of 4".
pub fn readout(canvas: *kit.Canvas, theme: *const kit.Theme, index: usize, label: []const u8, value: []const u8) void {
    const y = 50 + @as(i32, @intCast(index)) * 18;
    kit.mono.draw(canvas, left, y, label, theme.text);
    kit.mono.draw(canvas, left + 13 * kit.mono.advance, y, value, theme.name);
}

/// Text for the title bar, which shows names in lowercase.
pub fn lower(buffer: []u8, text: []const u8) []const u8 {
    return std.ascii.lowerString(buffer, text[0..@min(text.len, buffer.len)]);
}

test "pages turn at the side edges and stop at the outer ones" {
    try std.testing.expectEqual(0, turnPage(0, .left, 12));
    try std.testing.expectEqual(0, turnPage(0, .up, 12));
    try std.testing.expectEqual(6, turnPage(2, .right, 12));
    try std.testing.expectEqual(2, turnPage(6, .left, 12));
    try std.testing.expectEqual(9, turnPage(5, .right, 12));
    try std.testing.expectEqual(11, turnPage(11, .right, 12));
    try std.testing.expectEqual(11, turnPage(8, .down, 12));
}

test "a partial page ends at its last tile" {
    // Ten tiles: the second page has four, so its second row has only one.
    try std.testing.expectEqual(9, turnPage(5, .right, 10));
    try std.testing.expectEqual(8, turnPage(8, .down, 10));
    try std.testing.expectEqual(8, turnPage(7, .right, 10));
    // Eight tiles: turning from the second row lands on the last tile of the next page.
    try std.testing.expectEqual(7, turnPage(5, .right, 8));
}
