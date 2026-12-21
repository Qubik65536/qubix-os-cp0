//! Layout: a small flexbox. After the tree is built, one pass from the root down gives each
//! element its place. Rows and columns put their children side by side or one under the other,
//! with gaps, padding, fixed or growing sizes, alignment across and room shared along.

const std = @import("std");
const canvases = @import("../canvas.zig");
const fonts = @import("../font.zig");
const icons = @import("../icon.zig");
const utf8 = @import("../utf8.zig");
const components = @import("components.zig");
const elements = @import("element.zig");

const Rect = canvases.Rect;
const Element = elements.Element;
const Size = elements.Size;

/// The first line of text that fits in a number of cells, and the text after it. A line
/// breaks at its last space that fits; a word longer than the line is cut where it ends.
pub const Line = struct { line: []const u8, rest: []const u8 };

pub fn nextLine(text: []const u8, columns: usize) Line {
    var index: usize = 0;
    var used: usize = 0;
    var space: ?usize = null;
    while (index < text.len) {
        const decoded = utf8.decode(text, index);
        if (decoded.code == ' ' and used <= columns) space = index;
        const cells = fonts.cellsOf(decoded.code);
        if (used + cells > columns) break;
        used += cells;
        index += decoded.length;
    } else return .{ .line = text, .rest = "" };
    const end = if (space) |at| (if (at > 0) at else index) else index;
    // A line always takes at least one character, so a narrow box can't stop the text.
    const cut = if (end == 0) utf8.next(text, 0) else end;
    return .{ .line = text[0..cut], .rest = std.mem.trimStart(u8, text[cut..], " ") };
}

pub fn lineCount(text: []const u8, columns: usize) usize {
    var count: usize = 0;
    var rest = text;
    while (rest.len > 0) : (count += 1) rest = nextLine(rest, columns).rest;
    return count;
}

/// How many cells of a font fit in a width.
pub fn columnsIn(font: fonts.Font, width: i32) usize {
    return @intCast(@max(1, @divTrunc(width, font.advance)));
}

fn isRow(element: *const Element) bool {
    return element.style.direction == .row;
}

fn inFlow(element: *const Element) bool {
    return element.style.anchor == null;
}

/// The size of what an element holds, without its padding. Each line of text is one line
/// box high (see Font.lineHeight). Wrapped text needs the width it may take.
fn contentSize(element: *Element, max_width: i32) [2]i32 {
    const face = element.resolved.font.face();
    switch (element.content) {
        .text => |text| {
            if (!element.style.wrap) return .{ face.measure(text), face.lineHeight() };
            const columns = columnsIn(face, max_width);
            const lines: i32 = @intCast(@max(1, lineCount(text, columns)));
            var widest: i32 = 0;
            var rest = text;
            while (rest.len > 0) {
                const next = nextLine(rest, columns);
                widest = @max(widest, face.measure(next.line));
                rest = next.rest;
            }
            return .{ widest, lines * face.lineHeight() };
        },
        .icon, .bitmap => return .{ icons.size, icons.size },
        .input => return .{ 0, components.field_height },
        .paint => return .{ 0, 0 },
        .none => {},
    }
    var total: [2]i32 = .{ 0, 0 };
    var count: i32 = 0;
    const along: usize = if (isRow(element)) 0 else 1;
    var children = element.iterator();
    while (children.next()) |child| {
        if (!inFlow(child)) continue;
        const measured = measure(child, max_width);
        total[along] += measured[along];
        total[1 - along] = @max(total[1 - along], measured[1 - along]);
        count += 1;
    }
    if (count > 1) total[along] += element.style.gap * (count - 1);
    return total;
}

/// The size an element asks for: fixed sizes as they are, and the size of its content for the
/// others, padding included.
pub fn measure(element: *Element, max_width: i32) [2]i32 {
    const padding = element.style.padding;
    const outer_width = switch (element.style.width) {
        .fixed => |fixed| fixed,
        else => max_width,
    };
    const inner = contentSize(element, outer_width - padding.left - padding.right);
    var result: [2]i32 = .{ inner[0] + padding.left + padding.right, inner[1] + padding.top + padding.bottom };
    if (element.style.width == .fixed) result[0] = element.style.width.fixed;
    if (element.style.height == .fixed) result[1] = element.style.height.fixed;
    return result;
}

fn sizeOn(element: *const Element, axis: usize) Size {
    return if (axis == 0) element.style.width else element.style.height;
}

/// A size that depends on the room inside the parent, or null for one the element decides.
fn resolve(size: Size, room: i32) ?i32 {
    return switch (size) {
        .fixed => |fixed| fixed,
        .fill => room,
        .percent => |percent| @divTrunc(room * percent, 100),
        .fit => null,
    };
}

/// How much of the free room an element takes along its parent's direction. Fill along it
/// is the same as growing.
fn growth(element: *const Element, along: usize) u32 {
    if (element.style.grow > 0) return element.style.grow;
    return if (sizeOn(element, along) == .fill) 1 else 0;
}

fn crossSize(parent: *const Element, child: *Element, along: usize, room: i32, main_room: i32) i32 {
    const across = 1 - along;
    if (resolve(sizeOn(child, across), room)) |size| return size;
    if (parent.style.alignment == .stretch) return room;
    // Text in a row may wrap within the row's width; in a column, within the column's.
    return measure(child, if (along == 1) room else main_room)[across];
}

/// The size an element needs along its parent's direction, whether it grows or not.
fn naturalSize(child: *Element, along: usize, room: i32, cross: i32) i32 {
    if (sizeOn(child, along) == .percent) return resolve(sizeOn(child, along), room).?;
    if (sizeOn(child, along) == .fixed) return sizeOn(child, along).fixed;
    // In a column the width is known, so wrapped text can say how tall it is.
    return measure(child, if (along == 1) cross else room)[along];
}

/// Growing children start from nothing and share the free room.
fn mainSize(child: *Element, along: usize, room: i32, cross: i32) i32 {
    if (growth(child, along) > 0) return 0;
    return naturalSize(child, along, room, cross);
}

fn placeAnchored(parent: *const Element, child: *Element) void {
    const anchor = child.style.anchor.?;
    const room = parent.rect;
    const measured = measure(child, room.w);
    const w = resolve(child.style.width, room.w) orelse measured[0];
    const h = resolve(child.style.height, room.h) orelse measured[1];
    const x = switch (anchor.corner) {
        .top_left, .bottom_left => room.x + anchor.x,
        .top_right, .bottom_right => room.x + room.w - anchor.x - w,
    };
    const y = switch (anchor.corner) {
        .top_left, .top_right => room.y + anchor.y,
        .bottom_left, .bottom_right => room.y + room.h - anchor.y - h,
    };
    place(child, .{ .x = x, .y = y, .w = w, .h = h });
}

/// Gives an element its place, then lays out its children inside it. Growing children share
/// the free room by their weights, rounded down: the pixels left over stay at the end.
pub fn place(element: *Element, rect: Rect) void {
    element.rect = rect;
    const padding = element.style.padding;
    const inner: Rect = .{
        .x = rect.x + padding.left,
        .y = rect.y + padding.top,
        .w = rect.w - padding.left - padding.right,
        .h = rect.h - padding.top - padding.bottom,
    };
    const along: usize = if (isRow(element)) 0 else 1;
    const main_room = if (along == 0) inner.w else inner.h;
    const cross_room = if (along == 0) inner.h else inner.w;

    var used: i32 = 0;
    var weights: u32 = 0;
    var count: i32 = 0;
    var children = element.iterator();
    while (children.next()) |child| {
        if (!inFlow(child)) continue;
        const cross = crossSize(element, child, along, cross_room, main_room);
        used += mainSize(child, along, main_room, cross);
        weights += growth(child, along);
        child.frozen = false;
        count += 1;
    }
    if (count > 1) used += element.style.gap * (count - 1);
    // Growing children share the free room, but none gets less than its content needs: one
    // that would keeps its own size, and the others share what is left.
    var room = main_room - used;
    while (weights > 0) {
        var changed = false;
        children = element.iterator();
        while (children.next()) |child| {
            const weight = growth(child, along);
            if (!inFlow(child) or weight == 0 or child.frozen) continue;
            // Text that shortens itself, or a box that clips, may take less than its content.
            if (child.style.ellipsis or child.style.clip) continue;
            const need = naturalSize(child, along, main_room, crossSize(element, child, along, cross_room, main_room));
            if (@divTrunc(@max(0, room) * @as(i32, @intCast(weight)), @as(i32, @intCast(weights))) >= need) continue;
            child.frozen = true;
            room -= need;
            weights -= weight;
            changed = true;
        }
        if (!changed) break;
    }
    // Parts one under the other that reach past their box: a mistake unless the box clips.
    if (along == 1 and room < 0 and !element.style.clip) element.ui.report(.overflow);
    // Side by side, text that ends in dots gives way: the last such part shrinks by what is
    // missing, so that a value too wide for its row ends in "..." inside it.
    var shrinking: ?*Element = null;
    if (along == 0 and room < 0) {
        children = element.iterator();
        while (children.next()) |child| if (inFlow(child) and child.style.ellipsis and growth(child, along) == 0) {
            shrinking = child;
        };
    }
    // Growing children take the free room. What their rounding leaves is not spread.
    const free = if (weights > 0 or room < 0) 0 else room;
    var offset: i32 = switch (element.style.justify) {
        .start, .between => 0,
        .center => @divTrunc(free, 2),
        .end => free,
    };
    const spread: i32 = if (element.style.justify == .between and count > 1) @divTrunc(free, count - 1) else 0;

    children = element.iterator();
    while (children.next()) |child| {
        if (!inFlow(child)) continue;
        const cross = crossSize(element, child, along, cross_room, main_room);
        var main = mainSize(child, along, main_room, cross);
        if (shrinking == child) main = @max(0, main + room);
        const weight = growth(child, along);
        if (weight > 0) main = if (child.frozen)
            naturalSize(child, along, main_room, cross)
        else
            @divTrunc(@max(0, room) * @as(i32, @intCast(weight)), @as(i32, @intCast(weights)));
        const cross_offset: i32 = switch (element.style.alignment) {
            .stretch, .start => 0,
            .center => @divTrunc(cross_room - cross, 2),
            .end => cross_room - cross,
        };
        const child_rect: Rect = if (along == 0)
            .{ .x = inner.x + offset, .y = inner.y + cross_offset, .w = main, .h = cross }
        else
            .{ .x = inner.x + cross_offset, .y = inner.y + offset, .w = cross, .h = main };
        place(child, child_rect);
        offset += main + element.style.gap + spread;
    }
    children = element.iterator();
    while (children.next()) |child| if (!inFlow(child)) placeAnchored(element, child);
}

/// Passes the font, the colour and muting down to children that don't set their own.
pub fn inherit(element: *Element, font: elements.Font, color: elements.Role, muted: bool) void {
    const resolved: elements.Resolved = .{
        .font = element.style.font orelse font,
        .color = element.style.color orelse color,
        .muted = muted or element.style.disabled,
    };
    element.resolved = resolved;
    var children = element.iterator();
    while (children.next()) |child| inherit(child, resolved.font, resolved.color, resolved.muted);
}

test "lines break at the last space that fits, as the catalogue's paragraphs do" {
    const text = "Z/C compares screens. Each bar is a hint bar with its own keys. Esc goes back.";
    const first = nextLine(text, 37);
    try std.testing.expectEqualStrings("Z/C compares screens. Each bar is a", first.line);
    try std.testing.expectEqualStrings("hint bar with its own keys. Esc goes", nextLine(first.rest, 37).line);
    try std.testing.expectEqualStrings("abcd", nextLine("abcdefgh", 4).line);
    // A space just after a full line still breaks there.
    try std.testing.expectEqualStrings("abcd", nextLine("abcd efg", 4).line);
    try std.testing.expectEqualStrings("efg", nextLine("abcd efg", 4).rest);
    try std.testing.expectEqual(3, lineCount("aa bb cc", 2));
    // Chinese characters take two cells.
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", nextLine("\u{4f60}\u{597d}\u{4e16}", 4).line);
    try std.testing.expectEqualStrings("\u{4f60}", nextLine("\u{4f60}", 1).line);
}
