//! What the components share: states along the top, which the guide picks, a line for
//! the result of the last action, and the hint bar. Control is that frame; the functions after
//! it read the keys that change a control. The demo keeps every key but Esc, so F/X can move
//! through a menu and letters can type into a field.

const std = @import("std");
const kit = @import("kit");
const Reply = @import("demo.zig").Reply;
const ui = @import("ui.zig");

/// What a key does in the Disabled state, which every control has.
pub const disabled_result = "It's disabled, so nothing changes.";

/// The names of the states of an enum, as the strip shows them: long_value is "Long Value".
fn stateNames(comptime State: type) [std.meta.fieldNames(State).len][]const u8 {
    return comptime names: {
        var names: [std.meta.fieldNames(State).len][]const u8 = undefined;
        for (std.meta.fieldNames(State), 0..) |field, index| {
            var name: [field.len]u8 = undefined;
            for (field, 0..) |character, at| {
                const starts = at == 0 or field[at - 1] == '_';
                name[at] = if (character == '_') ' ' else if (starts) std.ascii.toUpper(character) else character;
            }
            const final = name;
            names[index] = &final;
        }
        break :names names;
    };
}

/// The frame of a control demo: its states along the top, the control in the middle, the
/// result of the last key under it, and the hints. State lists the states, such as
/// enum { normal, mixed, disabled }; the one called disabled refuses every key. The guide
/// picks the state (see Demo.of).
pub fn Control(comptime State: type) type {
    return struct {
        const Self = @This();
        pub const names = stateNames(State);

        states: kit.TabsState = .{},
        /// What the last key did, or why it did nothing.
        result: []const u8 = "",

        pub fn state(self: *const Self) State {
            return @fromBackingInt(@intCast(self.states.selected));
        }

        pub fn index(self: *const Self) usize {
            return self.states.selected;
        }

        /// Moves to another state, as the guide does, and clears the result.
        pub fn select(self: *Self, to: usize) void {
            self.states.selected = @min(to, names.len - 1);
            self.result = "";
        }

        pub fn disabled(self: *const Self) bool {
            return self.state() == .disabled;
        }

        /// The keys every control shares: Esc leaves. Null when the key is the control's own.
        pub fn handleKey(_: *Self, event: kit.KeyEvent) ?Reply {
            if (!event.down) return .stay;
            // Moving and adjusting repeat while a key is held. Every other key acts once for
            // each press, so a held Enter checks a box once.
            if (event.repeat and ui.direction(event) == null) return .stay;
            if (event.is(.esc)) return .leave;
            return null;
        }

        /// In the Disabled state, says that the key changes nothing. Returns whether it did.
        pub fn refused(self: *Self) bool {
            if (self.disabled()) self.result = disabled_result;
            return self.disabled();
        }

        /// The control's own hints, then Fn+H while it fits, and the parts of the screen: the
        /// states above the control, or at the bottom under a room kept clear at the top.
        fn frame(self: *const Self, screen: *kit.Ui, hints: []const kit.widgets.Hint, control: *kit.ui.Element, states_below: bool) void {
            screen.hints(hints);
            screen.hint("Fn+H", "State");
            const strip = screen.tabs(&self.states, &names, .{ .style = .segmented });
            const body = screen.column().grow().center().child(control);
            const result = screen.text(self.result).color(.highlight).padding(.small);
            if (states_below) {
                screen.add(.{ screen.column().height(kit.ui.compact_height), body, result, strip });
            } else screen.add(.{ strip, body, result });
        }

        /// The screen: the control's own hints, then Fn+H while it fits. A control that fills
        /// the width, such as a list or a table, lines up with the states above it; a
        /// narrower one sits in the middle.
        pub fn view(self: *const Self, screen: *kit.Ui, hints: []const kit.widgets.Hint, control: *kit.ui.Element) void {
            self.frame(screen, hints, control, false);
        }

        /// The same screen for a control whose layer covers the top of the content, as a
        /// notification does: the layer's room stays clear, and the states go to the bottom.
        pub fn viewStatesBelow(self: *const Self, screen: *kit.Ui, hints: []const kit.widgets.Hint, control: *kit.ui.Element) void {
            self.frame(screen, hints, control, true);
        }
    };
}

/// Z/C, or Fn with them, as -1 or +1. Anything else is 0.
pub fn step(event: kit.KeyEvent) i32 {
    const to = ui.direction(event) orelse return 0;
    return switch (to) {
        .left => -1,
        .right => 1,
        else => 0,
    };
}

/// F/X, or Fn with them, as -1 or +1: a move up or down a column of choices. Anything else
/// is 0.
pub fn rowStep(event: kit.KeyEvent) i32 {
    const to = ui.direction(event) orelse return 0;
    return switch (to) {
        .up => -1,
        .down => 1,
        else => 0,
    };
}

/// Whether a key would act on the control: Enter, Z or C.
pub fn acts(event: kit.KeyEvent) bool {
    return event.is(.enter) or step(event) != 0;
}

/// Whether a key would act on a column of choices: Enter, F or X.
pub fn actsOnRows(event: kit.KeyEvent) bool {
    return event.is(.enter) or rowStep(event) != 0;
}

/// An index moved by one within `count`, wrapping at both ends.
fn wrapped(index: usize, count: usize, by: i32) usize {
    return switch (by) {
        -1 => (index + count - 1) % count,
        1 => (index + 1) % count,
        else => index,
    };
}

/// Moves an index by Z/C within `count`, wrapping at both ends.
pub fn cycle(index: usize, count: usize, event: kit.KeyEvent) usize {
    return wrapped(index, count, step(event));
}

/// Moves an index by F/X within `count`, wrapping at both ends, for rows down the screen.
pub fn cycleRows(index: usize, count: usize, event: kit.KeyEvent) usize {
    return wrapped(index, count, rowStep(event));
}

/// Adds Z/C times `amount` to a value and keeps it within `low` and `high`.
pub fn adjust(value: i32, amount: i32, low: i32, high: i32, event: kit.KeyEvent) i32 {
    return std.math.clamp(value + step(event) * amount, low, high);
}

test "Ctrl+C is a shortcut, not a step, and a held Enter acts once" {
    try std.testing.expectEqual(0, step(.{ .key = .{ .character = 'c' }, .down = true, .ctrl = true }));
    try std.testing.expectEqual(1, step(.{ .key = .{ .character = 'c' }, .down = true }));
    var frame: Control(enum { normal, disabled }) = .{};
    // The Enter is the control's own when pressed, and nobody's while it repeats.
    try std.testing.expectEqual(null, frame.handleKey(.{ .key = .{ .named = .enter }, .down = true }));
    try std.testing.expectEqual(Reply.stay, frame.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true }).?);
    // Moving repeats, and F/X are the control's own: the guide picks the state.
    try std.testing.expectEqual(null, frame.handleKey(.{ .key = .{ .character = 'x' }, .down = true, .repeat = true }));
    try std.testing.expectEqual(0, frame.index());
    frame.result = "Saved";
    frame.select(1);
    try std.testing.expect(frame.disabled());
    try std.testing.expectEqualStrings("", frame.result);
}

test "states are named from their enum" {
    const names = stateNames(enum { normal, long_value, disabled });
    try std.testing.expectEqualStrings("Normal", names[0]);
    try std.testing.expectEqualStrings("Long Value", names[1]);
}
