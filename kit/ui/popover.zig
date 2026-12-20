//! Popover: a short explanation beside what has the focus. The Ui places it once the screen
//! is laid out, next to the element it explains.

const canvases = @import("../canvas.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Rect = canvases.Rect;
const Element = elements.Element;

/// The box of a popover: framed in the highlight colour, like a notification.
pub fn popoverBox(ui: *Ui, content: *Element) *Element {
    return ui.column().padding(.medium).background(.tile).border(.highlight).color(.name).child(content);
}

/// The widest a popover may be beside an element: the room on its wider side.
pub fn room(beside: Rect, area: Rect) i32 {
    const gap = elements.Space.small.pixels();
    const right = area.x + area.w - (beside.x + beside.w) - gap;
    const left = beside.x - area.x - gap;
    return @max(right, left, 0);
}

/// Where a popover of this size goes: right of the element, or left of it when the right has
/// no room, level with its top and inside the area.
pub fn place(beside: Rect, size: [2]i32, area: Rect) Rect {
    const gap = elements.Space.small.pixels();
    const right = beside.x + beside.w + gap;
    const x = if (right + size[0] <= area.x + area.w) right else @max(area.x, beside.x - gap - size[0]);
    const y = @max(area.y, @min(beside.y, area.y + area.h - size[1]));
    return .{ .x = x, .y = y, .w = size[0], .h = size[1] };
}

// Too large for the stack.
var test_canvas: canvases.Canvas = .{};

test "a popover goes beside its element, or to the other side when there is no room" {
    const std = @import("std");
    const area: Rect = .{ .x = 4, .y = 22, .w = 312, .h = 130 };
    try std.testing.expectEqual(Rect{ .x = 188, .y = 48, .w = 100, .h = 28 }, place(.{ .x = 4, .y = 48, .w = 180, .h = 26 }, .{ 100, 28 }, area));
    try std.testing.expectEqual(Rect{ .x = 96, .y = 48, .w = 100, .h = 28 }, place(.{ .x = 200, .y = 48, .w = 116, .h = 26 }, .{ 100, 28 }, area));
    // Near the bottom it moves up to stay inside.
    try std.testing.expectEqual(124, place(.{ .x = 4, .y = 140, .w = 180, .h = 12 }, .{ 100, 28 }, area).y);
    try std.testing.expectEqual(128, room(.{ .x = 4, .y = 48, .w = 180, .h = 26 }, area));
    for ([_]@import("../theme.zig").BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        const row = ui.box().size(180, 26);
        ui.add(.{ ui.box().height(26), row });
        ui.popover(row, ui.text("Dims the screen").font(.small));
        ui.end();
        // Framed in the highlight colour, right of the row and level with it.
        const x = row.rect.x + row.rect.w + 4;
        try std.testing.expectEqual(theme.highlight, test_canvas.pixels[@intCast(row.rect.y * canvases.width + x)]);
        try std.testing.expectEqual(theme.tile, test_canvas.pixels[@intCast((row.rect.y + 1) * canvases.width + x + 1)]);
        try std.testing.expectEqual(theme.background, test_canvas.pixels[@intCast((row.rect.y + 1) * canvases.width + x - 1)]);
    }
}
