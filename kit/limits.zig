//! The limits of the kit's fixed buffers. When one is reached the kit goes on with what fits,
//! and one line in the log says which limit, how large it is, where and what to do, once for
//! each limit, in a build with safety checks. Tests read what was reached.

const builtin = @import("builtin");
const std = @import("std");

pub const Limit = enum {
    /// The elements of a frame.
    elements,
    /// The bytes of text and drawing data a frame keeps.
    frame_text,
    /// The hints of a screen or of a set of bindings.
    hints,
    /// The room of the hint bar: a hint that doesn't fit is left out.
    hint_room,
    /// The keys that the help shows after the hints, or the room for the text of all.
    help_keys,
    /// The layers of a frame: sheets, popovers, menus, a dialog and a notification.
    layers,
    /// The text fields a frame draws.
    fields,
    /// The keys HeldKeys follows at once.
    held_keys,
    /// The labels a component of the C interface takes, such as tabs or answers.
    labels,
    /// The rows of a list that the C interface takes at once.
    list_rows,
    /// The columns, rows and cells of a table that the C interface takes.
    table,
    /// The room a language binding formats text in before the frame copies it.
    formatted_text,
    /// The room a language binding keeps the data of its drawings in for a frame.
    paint_data,

    /// What was full, and what to do about it.
    pub fn advice(self: Limit) []const u8 {
        return switch (self) {
            .elements => "elements in a frame are used up; build only the rows in view, such as with listWindow",
            .frame_text => "bytes of frame text are used up; borrow text that stays put (b.borrowText) or show less",
            .hints => "hints are the most a screen shows; give the others to its help (ui.help)",
            .hint_room => "pixels of the hint bar can't hold every hint, so the last stays and others are left out; shorten them",
            .help_keys => "keys, or their text, are the most a help shows beside the hints; the others are left out",
            .layers => "layers are the most a frame draws; the dialog keeps its room and others are left out",
            .fields => "text fields are the most a frame draws; the others are left out",
            .held_keys => "keys can be followed at once; the oldest is dropped, as a release must have gone missing",
            .labels => "labels are the most a component takes; the others are left out",
            .list_rows => "rows are the most a list takes at once; give only the rows in view, with a list window",
            .table => "columns, rows or cells are the most a table takes; the others are left out",
            .formatted_text => "bytes are the most a binding formats at once; the text is cut, so format less or in parts",
            .paint_data => "bytes are the most a binding keeps for the drawings of a frame; that drawing is left empty",
        };
    }
};

/// The limits reached so far, logged once each.
var logged: std.EnumSet(Limit) = .{};
/// The limits reached since the last call to take, for tests.
var recent: std.EnumSet(Limit) = .{};

/// Notes that a limit of this capacity was reached, and where, such as the title of the screen.
pub fn reach(limit: Limit, capacity: usize, where: []const u8) void {
    recent.insert(limit);
    if (!std.debug.runtime_safety or builtin.is_test or logged.contains(limit)) return;
    logged.insert(limit);
    std.log.warn("kit: {d} {s} (in {s})", .{ capacity, limit.advice(), if (where.len > 0) where else "a screen without a title" });
}

/// The limits reached since the last call, and forgets them: for tests.
pub fn take() std.EnumSet(Limit) {
    defer recent = .{};
    return recent;
}

test "a limit reached is noted for tests and forgotten once taken" {
    _ = take();
    reach(.held_keys, 8, "a test");
    reach(.held_keys, 8, "a test");
    try std.testing.expect(take().contains(.held_keys));
    try std.testing.expectEqual(0, take().count());
}
