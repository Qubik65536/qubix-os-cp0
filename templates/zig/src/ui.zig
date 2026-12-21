//! Pieces that the catalogue and the demos share: movement keys and page turning.

const std = @import("std");
const kit = @import("kit");

pub const Direction = enum { up, down, left, right };

/// The device has no arrow keys. They are printed on F, X, Z and C, and Fn gives the arrows.
/// With Ctrl or Alt a key is a shortcut, never a move: Ctrl+C leaves a slider alone.
pub fn direction(event: kit.KeyEvent) ?Direction {
    if (event.ctrl or event.alt) return null;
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
