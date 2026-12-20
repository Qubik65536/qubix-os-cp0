//! What the proposed controls share: states along the top that F/X steps through, a line for
//! the result of the last action, and the hint bar. Control is the frame for demos written as
//! a struct with a view; the functions after it are for those that draw by hand.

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

        pub fn state(self: *const Self) State {
            return @fromBackingInt(@intCast(self.states.selected));
        }

        pub fn disabled(self: *const Self) bool {
            return self.state() == .disabled;
        }

        /// The keys every control shares: Esc leaves, and F/X moves to another state and
        /// clears the result. Null when the key is the control's own.
        pub fn handleKey(self: *Self, event: kit.KeyEvent) ?Reply {
            if (!event.down) return .stay;
            if (event.is(.esc)) return .leave;
            if (self.states.handleKey(event, names.len) == null) return null;
            self.result = "";
            return .stay;
        }

        /// In the Disabled state, says that the key changes nothing. Returns whether it did.
        pub fn refused(self: *Self) bool {
            if (self.disabled()) self.result = disabled_result;
            return self.disabled();
        }

        /// The screen: the control's own hints, then F/X and Fn+H while they fit.
        pub fn view(self: *const Self, screen: *kit.Ui, hints: []const kit.widgets.Hint, control: *kit.ui.Element) void {
            screen.hints(hints);
            screen.hint("f/x", "state");
            screen.hint("fn+h", "help");
            screen.add(.{
                screen.tabs(&self.states, &names, .{ .style = .segmented }),
                screen.column().grow().center().paddingX(.large).child(control),
                screen.text(self.result).color(.highlight).padding(.small),
            });
        }
    };
}

/// F/X, or Fn with them, moves to the previous or next state. Returns whether it did.
pub fn changeState(state: *usize, count: usize, event: kit.KeyEvent) bool {
    const to = ui.direction(event) orelse return false;
    switch (to) {
        .up => state.* = (state.* + count - 1) % count,
        .down => state.* = (state.* + 1) % count,
        else => return false,
    }
    return true;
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

pub const Screen = struct {
    title: []const u8,
    states: []const []const u8,
    state: usize,
    result: []const u8 = "",
    /// The control's own keys. F/X for the state and Fn+H for the guide are added.
    hints: []const kit.widgets.Hint,
};

/// The width that drawHintBar uses for some hints.
pub fn hintWidth(hints: []const kit.widgets.Hint) i32 {
    var width: i32 = 4;
    for (hints) |hint| width += kit.mono.measure(hint.key) + 8 + 5 + kit.mono.measure(hint.action) + 10;
    return width;
}

/// The control's own hints, then F/X and Fn+H while they fit on the bar.
pub fn hintsFor(buffer: *[5]kit.widgets.Hint, own: []const kit.widgets.Hint) []const kit.widgets.Hint {
    const count: usize = @min(own.len, 3);
    @memcpy(buffer[0..count], own[0..count]);
    var length: usize = count;
    for ([_]kit.widgets.Hint{ .{ .key = "f/x", .action = "state" }, .{ .key = "fn+h", .action = "help" } }) |extra| {
        buffer[length] = extra;
        if (hintWidth(buffer[0 .. length + 1]) > kit.width) break;
        length += 1;
    }
    return buffer[0..length];
}

/// The top of the control area, below the states.
pub const top = 46;

/// Draws everything around the control: its title, states, result and hints.
pub fn frame(canvas: *kit.Canvas, context: kit.Context, screen: Screen) void {
    const theme = context.theme;
    const width: i32 = @divTrunc(312, @as(i32, @intCast(screen.states.len)));
    for (screen.states, 0..) |name, index| {
        const rect: kit.Rect = .{ .x = 4 + @as(i32, @intCast(index)) * width, .y = 22, .w = width - 3, .h = 18 };
        const chosen = index == screen.state;
        if (chosen) canvas.fill(rect, theme.main) else canvas.strokeCorners(rect, 4, theme.main);
        kit.mono.draw(canvas, rect.x + @divTrunc(rect.w - kit.mono.measure(name), 2), rect.y + 5, name, if (chosen) theme.text_on_main else theme.text);
    }
    kit.mono.draw(canvas, ui.left, 136, screen.result, theme.highlight);
    var title: [24]u8 = undefined;
    kit.widgets.drawTitleBar(canvas, theme, ui.lower(&title, screen.title), context.status);
    var hints: [5]kit.widgets.Hint = undefined;
    kit.widgets.drawHintBar(canvas, theme, hintsFor(&hints, screen.hints), null);
}

test "states are named from their enum" {
    const names = stateNames(enum { normal, long_value, disabled });
    try std.testing.expectEqualStrings("Normal", names[0]);
    try std.testing.expectEqualStrings("Long value", names[1]);
}

test "extra hints give way when the bar is full" {
    var buffer: [5]kit.widgets.Hint = undefined;
    const roomy = hintsFor(&buffer, &.{.{ .key = "ent", .action = "act" }});
    try std.testing.expectEqual(3, roomy.len);
    const full = hintsFor(&buffer, &.{ .{ .key = "z/c", .action = "move" }, .{ .key = "ent", .action = "save" }, .{ .key = "esc", .action = "cancel" } });
    try std.testing.expect(hintWidth(full) <= kit.width);
}

/// A labelled box for buttons and fields, centred across the screen.
pub fn box(canvas: *kit.Canvas, theme: *const kit.Theme, y: i32, width: i32, label: []const u8, filled: bool, muted: bool) void {
    const rect: kit.Rect = .{ .x = 160 - @divTrunc(width, 2), .y = y, .w = width, .h = 24 };
    if (filled and !muted) canvas.fill(rect, theme.main) else canvas.fill(rect, theme.tile);
    canvas.strokeCorners(rect, 4, if (muted) theme.wallpaper else theme.highlight);
    const color = if (muted) theme.wallpaper else if (filled) theme.text_on_main else theme.name;
    kit.mono.draw(canvas, rect.x + @divTrunc(width - kit.mono.measure(label), 2), y + 8, label, color);
}
