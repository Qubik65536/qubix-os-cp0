//! Painting: draws laid-out elements on the canvas, parents before children, in theme colours.

const std = @import("std");
const canvases = @import("../canvas.zig");
const fitting = @import("../fit.zig");
const fonts = @import("../font.zig");
const themes = @import("../theme.zig");
const elements = @import("element.zig");
const layout = @import("layout.zig");

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Element = elements.Element;
const Role = elements.Role;

/// Where a line of this width starts in the element, as its text alignment says.
fn lineStart(element: *const Element, inner: Rect, width: i32) i32 {
    return inner.x + switch (element.style.text_align) {
        .start => 0,
        .center => @divTrunc(inner.w - width, 2),
        .end => inner.w - width,
    };
}

/// Draws text in its line boxes: the capitals start line_room below the top of each.
fn drawText(canvas: *Canvas, element: *const Element, inner: Rect, text: []const u8, color: canvases.Color) void {
    const face = element.resolved.font.face();
    const top = inner.y + fonts.line_room;
    const columns = layout.columnsIn(face, inner.w);
    if (element.style.ellipsis) {
        // A line of the widest screen in the narrowest font, four bytes to a character.
        var buffer: [256]u8 = undefined;
        // An element narrower than one cell has no room at all, not even for the dots.
        const room: usize = if (inner.w < face.advance) 0 else columns;
        const shown = fitting.fit(text, room, .{ .marker = "..." }, &buffer);
        return face.draw(canvas, lineStart(element, inner, face.measure(shown)), top, shown, color);
    }
    if (!element.style.wrap) return face.draw(canvas, lineStart(element, inner, face.measure(text)), top, text, color);
    var y = top;
    var rest = text;
    while (rest.len > 0) : (y += face.lineHeight()) {
        const next = layout.nextLine(rest, columns);
        face.draw(canvas, lineStart(element, inner, face.measure(next.line)), y, next.line, color);
        rest = next.rest;
    }
}

/// The text fields a frame draws.
pub const max_fields = 8;

/// Text fields wait until the rest is drawn, so that their candidates cover it. Each keeps
/// the clip of its parents, which cuts the field but not its candidates.
pub const Deferred = struct {
    items: [max_fields]struct { element: *const Element, clip: Rect } = undefined,
    count: usize = 0,
};

fn roleOf(element: *const Element, role: Role) Role {
    return if (element.resolved.muted) Role.muted else role;
}

/// Paints an element and then its children. A clipping element cuts what it draws itself, a
/// drawing of the app's own too, and all its children at its edge.
pub fn paint(canvas: *Canvas, theme: *const Theme, element: *const Element, deferred: *Deferred) void {
    const rect = element.rect;
    const style = element.style;
    const saved = if (style.clip) canvas.setClip(rect.intersect(canvas.clip)) else canvas.clip;
    defer _ = canvas.setClip(saved);
    if (style.background) |role| canvas.fill(rect, role.of(theme));
    if (style.border) |role| {
        const color = roleOf(element, role).of(theme);
        const widths = style.border_width;
        canvas.fill(.{ .x = rect.x, .y = rect.y, .w = rect.w, .h = widths.top }, color);
        canvas.fill(.{ .x = rect.x, .y = rect.y + rect.h - widths.bottom, .w = rect.w, .h = widths.bottom }, color);
        canvas.fill(.{ .x = rect.x, .y = rect.y, .w = widths.left, .h = rect.h }, color);
        canvas.fill(.{ .x = rect.x + rect.w - widths.right, .y = rect.y, .w = widths.right, .h = rect.h }, color);
    }
    if (style.corners) |role| canvas.strokeCorners(rect, 4, roleOf(element, role).of(theme));

    const color = roleOf(element, element.resolved.color).of(theme);
    const inner: Rect = .{
        .x = rect.x + style.padding.left,
        .y = rect.y + style.padding.top,
        .w = rect.w - style.padding.left - style.padding.right,
        .h = rect.h - style.padding.top - style.padding.bottom,
    };
    switch (element.content) {
        .none => {},
        .text => |text| drawText(canvas, element, inner, text, color),
        .icon => |icon| icon.draw(canvas, inner.x, inner.y, color),
        .bitmap => |bitmap| bitmap.draw(canvas, inner.x, inner.y, color),
        .paint => |custom| custom.function(custom.data, canvas, rect, theme),
        .input => if (deferred.count < deferred.items.len) {
            deferred.items[deferred.count] = .{ .element = element, .clip = canvas.clip };
            deferred.count += 1;
        } else element.ui.reached(.fields),
    }
    var children = element.iterator();
    while (children.next()) |child| paint(canvas, theme, child, deferred);
}

test "a long line is cut to its columns, ending in dots that fit too" {
    const theme = themes.BuiltIn.default.load();
    const canvas = &test_canvas;
    for ([_]i32{ 0, 8, 16, 24, 56 }) |width| {
        canvas.clear(theme.background);
        var ui: @import("ui.zig").Ui = .begin(canvas, .{ .theme = &theme, .status = .{} });
        const label = ui.text("abcdefgh").ellipsis().width(width);
        ui.add(ui.row().child(label));
        ui.end();
        // Nothing is drawn past the element's right edge.
        for (0..canvases.height) |y| for (@intCast(label.rect.x + width)..canvases.width) |x| {
            try std.testing.expectEqual(theme.background, canvas.pixels[y * canvases.width + x]);
        };
    }
}

// Too large for the stack.
var test_canvas: Canvas = .{};
