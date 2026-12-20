//! Sheet: details that slide over the bottom of a list, leaving a strip of it in view. The
//! Ui places it once the screen is laid out, over the element it belongs to.

const canvases = @import("../canvas.zig");
const components = @import("components.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Rect = canvases.Rect;
const Element = elements.Element;

/// The box of a sheet: a line in the highlight colour along its top, and the content inside.
pub fn sheetBox(ui: *Ui, content: *Element) *Element {
    return ui.column().padding(.medium).background(.tile).borderTop(.highlight).color(.name).clip().child(content);
}

/// Where a sheet of this height goes over an element: along its bottom and as wide as it,
/// but never over the element's first row, so that what the sheet is about stays in view.
pub fn place(over: Rect, height: i32) Rect {
    const shown = @max(0, @min(height, over.h - components.row_height));
    return .{ .x = over.x, .y = over.y + over.h - shown, .w = over.w, .h = shown };
}

// Too large for the stack.
var test_canvas: canvases.Canvas = .{};

test "a sheet covers the bottom of its element and leaves the first row" {
    const std = @import("std");
    try std.testing.expectEqual(Rect{ .x = 4, .y = 92, .w = 312, .h = 30 }, place(.{ .x = 4, .y = 44, .w = 312, .h = 78 }, 30));
    try std.testing.expectEqual(Rect{ .x = 4, .y = 70, .w = 312, .h = 52 }, place(.{ .x = 4, .y = 44, .w = 312, .h = 78 }, 90));
    try std.testing.expectEqual(0, place(.{ .x = 4, .y = 44, .w = 312, .h = 20 }, 30).h);
    for ([_]@import("../theme.zig").BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        const list = ui.column().children(.{ ui.box().height(26), ui.box().height(26), ui.box().height(26) });
        ui.add(list);
        ui.sheet(list, ui.text("Night train"));
        ui.end();
        // One line and its padding, over the last of the three rows, with a line on top.
        const bottom = list.rect.y + list.rect.h;
        try std.testing.expectEqual(theme.highlight, test_canvas.pixels[@intCast((bottom - 29) * canvases.width + 10)]);
        try std.testing.expectEqual(theme.tile, test_canvas.pixels[@intCast((bottom - 28) * canvases.width + 10)]);
        try std.testing.expectEqual(theme.background, test_canvas.pixels[@intCast((bottom - 30) * canvases.width + 10)]);
    }
}
