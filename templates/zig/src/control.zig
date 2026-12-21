//! What the proposed controls share: states along the top that F/X steps through, a line for
//! the result of the last action, and the hint bar. Control is that frame; the functions after
//! it read the keys that change a control.

const std = @import("std");
const kit = @import("kit");
const Reply = @import("demo.zig").Reply;
const ui = @import("ui.zig");

/// What a key does in the Disabled state, which every control has.
pub const disabled_result = "Disabled: no change";

/// The names of the states of an enum, as the strip shows them: long_value is "Long value".
fn stateNames(comptime State: type) [std.meta.fieldNames(State).len][]const u8 {
    return comptime names: {
        var names: [std.meta.fieldNames(State).len][]const u8 = undefined;
        for (std.meta.fieldNames(State), 0..) |field, index| {
            var name: [field.len]u8 = undefined;
            for (field, 0..) |character, at| name[at] = if (character == '_') ' ' else character;
            name[0] = std.ascii.toUpper(name[0]);
            const final = name;
            names[index] = &final;
        }
        break :names names;
    };
}

/// The frame of a control demo: its states along the top, the control in the middle, the
/// result of the last key under it, and the hints. State lists the states, such as
/// enum { normal, mixed, disabled }; the one called disabled refuses every key.
pub fn Control(comptime State: type) type {
    return struct {
        const Self = @This();
        const names = stateNames(State);

        states: kit.TabsState = .{ .vertical = true },
        /// What the last key did, or why it did nothing.
        result: []const u8 = "",
        /// The last key moved to another state, so a demo can reset what the state starts with.
        changed: bool = false,

        pub fn state(self: *const Self) State {
            return @fromBackingInt(@intCast(self.states.selected));
        }

        pub fn disabled(self: *const Self) bool {
            return self.state() == .disabled;
        }

        /// The keys every control shares: Esc leaves, and F/X moves to another state and
        /// clears the result. Null when the key is the control's own.
        pub fn handleKey(self: *Self, event: kit.KeyEvent) ?Reply {
            self.changed = false;
            if (!event.down) return .stay;
            // Moving and adjusting repeat while a key is held. Every other key acts once for
            // each press, so a held Enter checks a box once.
            if (event.repeat and ui.direction(event) == null) return .stay;
            if (event.is(.esc)) return .leave;
            if (self.states.handleKey(event, names.len) == null) return null;
            self.result = "";
            self.changed = true;
            return .stay;
        }

        /// In the Disabled state, says that the key changes nothing. Returns whether it did.
        pub fn refused(self: *Self) bool {
            if (self.disabled()) self.result = disabled_result;
            return self.disabled();
        }

        /// The screen: the control's own hints, then F/X and Fn+H while they fit. A control
        /// that fills the width, such as a list or a table, lines up with the states above
        /// it; a narrower one sits in the middle.
        pub fn view(self: *const Self, screen: *kit.Ui, hints: []const kit.widgets.Hint, control: *kit.ui.Element) void {
            screen.hints(hints);
            screen.hint("f/x", "state");
            screen.hint("fn+h", "help");
            screen.add(.{
                screen.tabs(&self.states, &names, .{ .style = .segmented }),
                screen.column().grow().center().child(control),
                screen.text(self.result).color(.highlight).padding(.small),
            });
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

/// Whether a key would act on the control: Enter, Z or C.
pub fn acts(event: kit.KeyEvent) bool {
    return event.is(.enter) or step(event) != 0;
}

/// Moves an index by Z/C within `count`, wrapping at both ends.
pub fn cycle(index: usize, count: usize, event: kit.KeyEvent) usize {
    return switch (step(event)) {
        -1 => (index + count - 1) % count,
        1 => (index + 1) % count,
        else => index,
    };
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
    // Moving repeats.
    try std.testing.expectEqual(Reply.stay, frame.handleKey(.{ .key = .{ .character = 'x' }, .down = true, .repeat = true }).?);
    try std.testing.expect(frame.changed);
}

test "states are named from their enum" {
    const names = stateNames(enum { normal, long_value, disabled });
    try std.testing.expectEqualStrings("Normal", names[0]);
    try std.testing.expectEqualStrings("Long value", names[1]);
}
