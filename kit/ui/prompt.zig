//! Prompt: a large shell line that shows what to type. After "$ ", the typed part is in the
//! name role, the next part sits under a block cursor, cut out of it in the background role,
//! and the rest is dimmed, as a shell suggests what comes next. Corner marks frame it. It only draws: the caller keeps what was
//! typed. The text is ASCII, one cell a byte, in the large font.

const std = @import("std");
const canvases = @import("../canvas.zig");
const fonts = @import("../font.zig");
const themes = @import("../theme.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Canvas = canvases.Canvas;
const Element = elements.Element;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const large = fonts.large;

const sign = "$ ";
/// The arms of the corner marks.
const arm = 6;
/// Room between the corner marks and the line.
const room_x = 10;
const room_y = 5;
/// How far the block cursor reaches above the capitals and below the baseline.
const cursor_room = 3;
const height = large.cap_height + 2 * (cursor_room + room_y);
/// How much of the text colour the letters still to come have, over the background.
const suggestion_alpha = 97;

pub const Prompt = struct {
    text: []const u8,
    /// Bytes typed, from the start.
    typed: usize,
    /// Bytes under the block cursor, right after the typed ones. With none, the cursor takes a
    /// cell of its own after them, as at the end of a field.
    cursor: usize = 0,

    /// The cells of the line after the sign, with the cursor's own cell when it has one.
    fn cells(self: Prompt) usize {
        return @max(self.text.len, self.typed + @max(self.cursor, 1));
    }

    /// The first cell shown in `columns`: scrolled, as a field is, so that the cursor and what it
    /// covers show.
    fn firstShown(self: Prompt, columns: usize) usize {
        return (self.typed + @max(self.cursor, 1)) -| columns;
    }
};

fn drawPrompt(line: Prompt, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    canvas.strokeCorners(rect, arm, theme.main);
    const top = rect.y + room_y + cursor_room;
    const left = rect.x + room_x + large.measure(sign);
    large.draw(canvas, rect.x + room_x, top, sign, theme.highlight);
    const columns: usize = @intCast(@max(0, @divTrunc(rect.x + rect.w - room_x - left, large.advance)));
    const first = line.firstShown(columns);
    const cursor_end = line.typed + @max(line.cursor, 1);
    const suggestion = canvases.blend(theme.background, theme.text, suggestion_alpha);
    for (first..@min(line.cells(), first + columns)) |index| {
        const x = left + @as(i32, @intCast(index - first)) * large.advance;
        const is_under_cursor = index >= line.typed and index < cursor_end;
        if (is_under_cursor) {
            canvas.fill(.{ .x = x + 1, .y = top - cursor_room, .w = large.advance - 1, .h = large.cap_height + 2 * cursor_room }, theme.highlight);
        }
        if (index >= line.text.len) continue;
        const color = if (is_under_cursor) theme.background else if (index < line.typed) theme.name else suggestion;
        large.draw(canvas, x, top, line.text[index..][0..1], color);
    }
}

/// The prompt, as wide as its line or `max_width`, whichever is less; a longer line scrolls.
pub fn prompt(ui: *Ui, value: Prompt, max_width: i32) *Element {
    const natural = 2 * room_x + large.measure(sign) + large.advance * @as(i32, @intCast(value.cells()));
    return ui.paint(Prompt{ .text = ui.keepBytes(value.text), .typed = value.typed, .cursor = value.cursor }, drawPrompt)
        .size(@min(natural, max_width), height);
}

test "the cursor stays in view of a line too long for its columns" {
    const line: Prompt = .{ .text = "Back Home Tab Lock", .typed = 15, .cursor = 3 };
    try std.testing.expectEqual(0, line.firstShown(18));
    try std.testing.expectEqual(2, line.firstShown(16));
    // At the end, the cursor takes a cell of its own.
    const done: Prompt = .{ .text = "abc", .typed = 3 };
    try std.testing.expectEqual(4, done.cells());
    try std.testing.expectEqual(1, done.firstShown(3));
}

var test_canvas: Canvas = .{};

test "typed letters, the next under the cursor, and the rest dimmed" {
    const theme = themes.BuiltIn.default.load();
    test_canvas.setScale(1);
    test_canvas.clear(theme.background);
    const rect: Rect = .{ .x = 0, .y = 0, .w = 200, .h = height };
    drawPrompt(.{ .text = "abc", .typed = 1, .cursor = 1 }, &test_canvas, rect, &theme);
    const left = room_x + large.measure(sign);
    const top = room_y + cursor_room;
    const pixel = struct {
        fn at(x: i32, y: i32) canvases.Color {
            return test_canvas.pixels[@intCast(y * canvases.width + x)];
        }
    }.at;
    // The corner marks, and the block cursor over b.
    try std.testing.expectEqual(theme.main, pixel(0, 0));
    try std.testing.expectEqual(theme.highlight, pixel(left + large.advance + 1, top - cursor_room));
    // No more than the dimmed colour in the cell of c.
    const suggestion = canvases.blend(theme.background, theme.text, suggestion_alpha);
    for (0..@intCast(large.cap_height)) |dy| for (0..@intCast(large.advance)) |dx| {
        const color = pixel(left + 2 * large.advance + @as(i32, @intCast(dx)), top + @as(i32, @intCast(dy)));
        try std.testing.expect(color.r <= @max(suggestion.r, theme.background.r) and color.b <= @max(suggestion.b, theme.background.b));
    };
}
