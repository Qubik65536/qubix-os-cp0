//! Split view: two panes side by side, or one over the other, with a handle on the line
//! between them that shows where the divider is.

const std = @import("std");
const canvases = @import("../canvas.zig");
const themes = @import("../theme.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Element = elements.Element;

/// The handle across the divider: as wide as a thin bar, as long as a short line of text.
const handle_width = 3;
const handle_length = 20;

pub const SplitOptions = struct {
    /// The first pane's part of the room, from 0 to 100.
    share: u8 = 50,
    /// The first pane over the second, instead of beside it. The handle shows only beside.
    stacked: bool = false,
    disabled: bool = false,
};

const Handle = struct { share: u8, disabled: bool };

fn drawHandle(data: Handle, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    const divider = rect.x + @divTrunc(rect.w * data.share, 100);
    const color = if (data.disabled) elements.Role.muted.of(theme) else theme.highlight;
    canvas.fill(.{ .x = divider - 1, .y = rect.y + @divTrunc(rect.h - handle_length, 2), .w = handle_width, .h = handle_length }, color);
}

/// A pane: framed, with its content at the top left.
fn pane(ui: *Ui, content: *Element) *Element {
    return ui.column().border(.main).padding(.medium).clip().child(content);
}

/// Two panes that share the room, such as files and a preview. It is as large as its parent
/// lets it be.
pub fn splitView(ui: *Ui, first: *Element, second: *Element, options: SplitOptions) *Element {
    const share = @min(options.share, 100);
    const leading = pane(ui, first);
    if (options.stacked) leading.style.height = .{ .percent = share } else _ = leading.widthPercent(share);
    const view = if (options.stacked) ui.column() else ui.row();
    return view.fillWidth().fillHeight().disabled(options.disabled).children(.{
        leading,
        pane(ui, second).grow(),
        if (options.stacked) null else ui.paint(Handle{ .share = share, .disabled = options.disabled }, drawHandle).at(.top_left, .none, .none).fillWidth().fillHeight(),
    });
}

// Too large for the stack.
var test_canvas: Canvas = .{};

test "a split view shares the room and puts the handle on the divider" {
    for ([_]themes.BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        const files = ui.text("Files");
        const preview = ui.text("Preview");
        const view = splitView(&ui, files, preview, .{ .share = 30 });
        ui.add(ui.box().size(300, 80).child(view));
        ui.end();
        const first = ui.element(view.first);
        const second = ui.element(first.next);
        try std.testing.expectEqual(90, first.rect.w);
        try std.testing.expectEqual(first.rect.x + 90, second.rect.x);
        try std.testing.expectEqual(210, second.rect.w);
        // The handle straddles the divider, in the middle of its height.
        const y = view.rect.y + 40;
        try std.testing.expectEqual(theme.highlight, test_canvas.pixels[@intCast(y * canvases.width + second.rect.x + 1)]);
        try std.testing.expectEqual(theme.highlight, test_canvas.pixels[@intCast(y * canvases.width + second.rect.x - 1)]);
        try std.testing.expectEqual(theme.main, test_canvas.pixels[@intCast(view.rect.y * canvases.width + second.rect.x)]);
    }
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    test_canvas.clear(theme.background);
    const view = splitView(&ui, ui.text("Files"), ui.text("Preview"), .{ .share = 30, .stacked = true, .disabled = true });
    ui.add(ui.box().size(300, 80).child(view));
    ui.end();
    const first = ui.element(view.first);
    try std.testing.expectEqual(24, first.rect.h);
    try std.testing.expectEqual(56, ui.element(first.next).rect.h);
    // Disabled, the frames are muted.
    try std.testing.expectEqual(theme.wallpaper, test_canvas.pixels[@intCast(view.rect.y * canvases.width + view.rect.x)]);
}
