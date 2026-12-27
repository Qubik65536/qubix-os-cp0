//! Controls: the state of a slider, a stepper, a switch, a checkbox and a choice. Each one takes
//! the keys it has bindings for, applies its own rules and says what happened, as a text field
//! does: .changed when its value moved, .used when it took the key and nothing changed, such as
//! at a limit, and .ignored when the key is for someone else, such as Esc or Ctrl+C. Its hints
//! come from the same bindings, so an app that moves a key sees the hint move too.
//!
//!     volume: kit.SliderState = .init(.{ .min = 0, .max = 100, .step = 10, .value = 70 }),
//!
//!     switch (self.volume.handleKey(event)) {
//!         .changed => self.dirty = true,
//!         .used => {},
//!         .ignored => ... the screen's own keys,
//!     }
//!
//! What a change does, such as saving a setting, is the app's to decide.

const std = @import("std");
const events = @import("../event.zig");
const TextField = @import("../text_field.zig").TextField;
const bindings = @import("bindings.zig");

const KeyEvent = events.KeyEvent;
const Hints = bindings.Hints;

/// What a key did to a control: the same three answers as a text field gives.
pub const Outcome = TextField.Outcome;

/// How a number between two limits shows: a track, or the number itself.
pub const RangeLook = enum { slider, stepper };

/// A number between two limits that Z and C move by a step, and that stays at a limit.
fn Range(comptime look: RangeLook) type {
    return struct {
        const Self = @This();

        pub const shown_as = look;
        pub const Keys = bindings.Bindings(enum { less, more });

        /// Z or the left arrow for less, C or the right arrow for more. Both repeat while held.
        pub const default_keys: Keys = .init(.{
            .less = .repeatable(.left, "-"),
            .more = .repeatable(.right, "+"),
        });

        value: i32,
        min: i32 = 0,
        max: i32 = 100,
        step: i32 = 1,
        /// Shown muted. Its keys are taken and change nothing, and no hint offers them.
        disabled: bool = false,
        keys: Keys = default_keys,

        pub const Options = struct {
            min: i32 = 0,
            max: i32 = 100,
            step: i32 = 1,
            value: i32,
            keys: Keys = default_keys,
        };

        /// A value outside the limits starts at the nearest one.
        pub fn init(options: Options) Self {
            return .{
                .value = std.math.clamp(options.value, options.min, options.max),
                .min = options.min,
                .max = options.max,
                .step = @max(1, options.step),
                .keys = options.keys,
            };
        }

        pub fn handleKey(self: *Self, event: KeyEvent) Outcome {
            const action = self.keys.match(event) orelse return .ignored;
            if (self.disabled) return .used;
            const next = switch (action) {
                .less => @max(self.min, self.value -| self.step),
                .more => @min(self.max, self.value +| self.step),
            };
            if (next == self.value) return .used;
            self.value = next;
            return .changed;
        }

        pub fn hints(self: *const Self) Hints {
            return if (self.disabled) .{} else self.keys.hints();
        }

        /// How far the value is from the lower limit to the upper one, from 0 to 100.
        pub fn percent(self: *const Self) u8 {
            if (self.max <= self.min) return 100;
            const span: i64 = @as(i64, self.max) - self.min;
            return @intCast(@divTrunc((@as(i64, self.value) - self.min) * 100, span));
        }
    };
}

/// A value on a track, such as a volume.
pub const SliderState = Range(.slider);
/// A count shown as its number, such as parts in stock.
pub const StepperState = Range(.stepper);

/// How a setting that is on or off shows.
pub const ToggleLook = enum { @"switch", checkbox };

/// A setting that is on or off. Enter turns it over, once for each press.
fn Toggle(comptime look: ToggleLook) type {
    return struct {
        const Self = @This();

        pub const shown_as = look;
        pub const Keys = bindings.Bindings(enum { toggle });

        pub const default_keys: Keys = .init(.{ .toggle = .press(.enter, "Toggle") });

        value: bool = false,
        /// Shown muted. Enter is taken and changes nothing, and no hint offers it.
        disabled: bool = false,
        keys: Keys = default_keys,

        pub fn handleKey(self: *Self, event: KeyEvent) Outcome {
            _ = self.keys.match(event) orelse return .ignored;
            if (self.disabled) return .used;
            self.value = !self.value;
            return .changed;
        }

        pub fn hints(self: *const Self) Hints {
            return if (self.disabled) .{} else self.keys.hints();
        }
    };
}

/// A setting that applies at once, such as Wi-Fi.
pub const SwitchState = Toggle(.@"switch");
/// An item to include, such as a file to copy.
pub const CheckboxState = Toggle(.checkbox);

/// One of a few options side by side, such as a mode. Z and C choose; past the last comes the
/// first again.
pub const ChoiceState = struct {
    pub const Keys = bindings.Bindings(enum { previous, next });

    pub const default_keys: Keys = Keys.init(.{
        .previous = .repeatable(.left, ""),
        .next = .repeatable(.right, ""),
    }).group(.previous, .next, "Choose");

    /// The names of the options. They must last as long as the state.
    labels: []const []const u8,
    /// The chosen option.
    value: usize = 0,
    wrap: bool = true,
    disabled: bool = false,
    keys: Keys = default_keys,

    pub fn handleKey(self: *ChoiceState, event: KeyEvent) Outcome {
        const action = self.keys.match(event) orelse return .ignored;
        const count = self.labels.len;
        if (self.disabled or count < 2) return .used;
        // The options may be fewer since the last key. It goes on from the one that shows.
        const before = @min(self.value, count - 1);
        self.value = switch (action) {
            .previous => if (before > 0) before - 1 else if (self.wrap) count - 1 else 0,
            .next => if (before + 1 < count) before + 1 else if (self.wrap) 0 else before,
        };
        return if (self.value == before) .used else .changed;
    }

    pub fn hints(self: *const ChoiceState) Hints {
        return if (self.disabled or self.labels.len < 2) .{} else self.keys.hints();
    }

    /// The name of the chosen option: the last one when there are fewer now, and "" when there are none.
    pub fn label(self: *const ChoiceState) []const u8 {
        if (self.labels.len == 0) return "";
        return self.labels[@min(self.value, self.labels.len - 1)];
    }
};

fn press(key: events.Key) KeyEvent {
    return .{ .key = key, .down = true };
}

const c = press(.{ .character = 'c' });
const z = press(.{ .character = 'z' });

test "a slider moves by its step, stays at its limits, and says when nothing changed" {
    var volume: SliderState = .init(.{ .min = 0, .max = 100, .step = 10, .value = 70 });
    try std.testing.expectEqual(Outcome.changed, volume.handleKey(c));
    try std.testing.expectEqual(80, volume.value);
    var held = c;
    held.repeat = true;
    try std.testing.expectEqual(Outcome.changed, volume.handleKey(held));
    try std.testing.expectEqual(Outcome.changed, volume.handleKey(held));
    try std.testing.expectEqual(Outcome.used, volume.handleKey(c));
    try std.testing.expectEqual(100, volume.value);
    try std.testing.expectEqual(100, volume.percent());
    var shortcut = z;
    shortcut.ctrl = true;
    try std.testing.expectEqual(Outcome.ignored, volume.handleKey(shortcut));
    try std.testing.expectEqual(Outcome.ignored, volume.handleKey(press(.{ .named = .esc })));
    try std.testing.expectEqual(100, volume.value);
    try std.testing.expectEqual(Outcome.changed, volume.handleKey(press(.{ .named = .left })));
    try std.testing.expectEqual(90, volume.value);
}

test "a value that isn't a step from the limit still reaches it" {
    var brightness: SliderState = .init(.{ .step = 10, .value = 95 });
    try std.testing.expectEqual(Outcome.changed, brightness.handleKey(c));
    try std.testing.expectEqual(100, brightness.value);
    const outside: StepperState = .init(.{ .min = 1, .max = 9, .value = 40 });
    try std.testing.expectEqual(9, outside.value);
}

test "other keys move a slider, and the hints follow them" {
    var level: SliderState = .init(.{ .value = 50, .keys = SliderState.default_keys.remap(.less, .up).remap(.more, .down) });
    try std.testing.expectEqual(Outcome.ignored, level.handleKey(c));
    try std.testing.expectEqual(Outcome.changed, level.handleKey(press(.{ .character = 'x' })));
    try std.testing.expectEqual(51, level.value);
    try std.testing.expectEqualStrings("X", level.hints().slice()[1].keys.one.badge());
}

test "a disabled control takes its keys, changes nothing and offers no hint" {
    var level: StepperState = .init(.{ .value = 3 });
    level.disabled = true;
    try std.testing.expectEqual(Outcome.used, level.handleKey(c));
    try std.testing.expectEqual(3, level.value);
    try std.testing.expectEqual(0, level.hints().len);
    var wifi: SwitchState = .{ .disabled = true };
    try std.testing.expectEqual(Outcome.used, wifi.handleKey(press(.{ .named = .enter })));
    try std.testing.expect(!wifi.value);
    try std.testing.expectEqual(0, wifi.hints().len);
}

test "a switch turns over once for each press of Enter" {
    var wifi: SwitchState = .{};
    const enter = press(.{ .named = .enter });
    try std.testing.expectEqual(Outcome.changed, wifi.handleKey(enter));
    var held = enter;
    held.repeat = true;
    try std.testing.expectEqual(Outcome.ignored, wifi.handleKey(held));
    try std.testing.expect(wifi.value);
    var copy: CheckboxState = .{ .value = true };
    try std.testing.expectEqual(Outcome.changed, copy.handleKey(enter));
    try std.testing.expect(!copy.value);
}

test "a choice goes round, or stops at its ends" {
    var mode: ChoiceState = .{ .labels = &.{ "Type", "Mouse", "Media" } };
    try std.testing.expectEqual(Outcome.changed, mode.handleKey(z));
    try std.testing.expectEqualStrings("Media", mode.label());
    mode.wrap = false;
    try std.testing.expectEqual(Outcome.used, mode.handleKey(c));
    try std.testing.expectEqual(2, mode.value);
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("Z/C", bindings.badge(mode.hints().slice()[0].keys, &buffer));
}

test "a choice whose options get fewer goes on from the one that shows" {
    const all: []const []const u8 = &.{ "A", "B", "C", "D", "E" };
    for ([_]bool{ true, false }) |wrap| {
        var mode: ChoiceState = .{ .labels = all, .value = 4, .wrap = wrap };
        mode.labels = all[0..2];
        try std.testing.expectEqualStrings("B", mode.label());
        try std.testing.expectEqual(Outcome.changed, mode.handleKey(z));
        try std.testing.expectEqualStrings("A", mode.label());
        mode.value = 4;
        try std.testing.expectEqual(if (wrap) Outcome.changed else Outcome.used, mode.handleKey(c));
        try std.testing.expectEqual(@as(usize, if (wrap) 0 else 1), mode.value);
        // One option or none: there is nothing to choose, and the old choice comes back with its options.
        for ([_]usize{ 1, 0 }) |count| {
            mode.value = 4;
            mode.labels = all[0..count];
            try std.testing.expectEqualStrings(if (count > 0) "A" else "", mode.label());
            try std.testing.expectEqual(Outcome.used, mode.handleKey(c));
            try std.testing.expectEqual(0, mode.hints().len);
        }
        mode.labels = all;
        try std.testing.expectEqualStrings("E", mode.label());
        mode.labels = all[0..2];
        mode.disabled = true;
        try std.testing.expectEqual(Outcome.used, mode.handleKey(z));
        try std.testing.expectEqualStrings("B", mode.label());
    }
}
