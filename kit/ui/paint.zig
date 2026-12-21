//! Painting: draws laid-out elements on the canvas, parents before children, in theme colours.

const std = @import("std");
const canvases = @import("../canvas.zig");
const fonts = @import("../font.zig");
const themes = @import("../theme.zig");
const utf8 = @import("../utf8.zig");
const elements = @import("element.zig");
const layout = @import("layout.zig");

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Element = elements.Element;
const Role = elements.Role;

/// The text that fits in a number of cells: cut, and ending in "...", when it is too long.
fn shortened(text: []const u8, columns: usize) struct { []const u8, bool } {
    if (fonts.cells(text) <= columns) return .{ text, false };
    const room = columns -| 3;
    var index: usize = 0;
    var used: usize = 0;
    while (index < text.len) {
        const decoded = utf8.decode(text, index);
        if (used + fonts.cellsOf(decoded.code) > room) break;
        used += fonts.cellsOf(decoded.code);
        index += decoded.length;
    }
    return .{ text[0..index], true };
}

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
        const shown, const cut = shortened(text, columns);
        const width = face.measure(shown) + if (cut) face.measure("...") else 0;
        const x = lineStart(element, inner, width);
        face.draw(canvas, x, top, shown, color);
        if (cut) face.draw(canvas, x + face.measure(shown), top, "...", color);
        return;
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

/// Text fields wait until the rest is drawn, so that their candidates cover it.
pub const Deferred = struct {
    items: [8]*const Element = undefined,
    count: usize = 0,
};

fn roleOf(element: *const Element, role: Role) Role {
    return if (element.resolved.muted) Role.muted else role;
}

/// Paints an element and then its children. Children of a clipping element are cut at its edge.
pub fn paint(canvas: *Canvas, theme: *const Theme, element: *const Element, deferred: *Deferred) void {
    const rect = element.rect;
    const style = element.style;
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
            deferred.items[deferred.count] = element;
            deferred.count += 1;
        },
    }
    const saved = if (style.clip) canvas.setClip(rect.intersect(canvas.clip)) else canvas.clip;
    defer _ = canvas.setClip(saved);
    var children = element.iterator();
    while (children.next()) |child| paint(canvas, theme, child, deferred);
}

test "a long line is cut to its columns, ending in dots" {
    try std.testing.expectEqualStrings("abcdefg", shortened("abcdefg", 7)[0]);
    try std.testing.expectEqualStrings("abcd", shortened("abcdefgh", 7)[0]);
    try std.testing.expect(shortened("abcdefgh", 7)[1]);
    // A Chinese character that would cross the cut is left out whole.
    try std.testing.expectEqualStrings("ab", shortened("ab\u{4f60}\u{597d}cd", 5)[0]);
}
