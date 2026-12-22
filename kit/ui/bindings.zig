//! Key bindings: a key, the action it stands for and the hint that names it, in one place. A
//! screen matches events against its bindings and asks them for its hints, so a hint can't
//! name a key that does something else.
//!
//!     const keys = kit.Bindings(enum { reset, back }).init(.{
//!         .reset = .press(.enter, "Reset"),
//!         .back = .press(.esc, "Back"),
//!     });
//!
//!     switch (keys.match(event) orelse return .none) { ... }
//!     return .{ .body = ..., .hints = keys.hints() };
//!
//! A remap changes the key and its hint together. A new label or a group, such as "F/X Select"
//! for two directions, changes only what the hint bar shows.

const std = @import("std");
const events = @import("../event.zig");
const limits = @import("../limits.zig");
const widgets = @import("../widgets.zig");

const KeyEvent = events.KeyEvent;
const NamedKey = events.NamedKey;

/// The most hints a screen gives. When the bar has no room for all, the last stays and as many
/// from the start as fit come before it.
pub const max_hints = 8;

/// A direction on the keyboard of the device: F, X, Z or C, or the arrow that Fn gives with it.
pub const Direction = enum { up, down, left, right };

/// Characters as text of one byte each, letters large as on the keys, so a badge for a letter needs no storage of its own.
const ascii: [128]u8 = blk: {
    var all: [128]u8 = undefined;
    for (&all, 0..) |*character, index| character.* = std.ascii.toUpper(index);
    break :blk all;
};

/// The key of a binding.
pub const Trigger = union(enum) {
    /// The letter or the arrow. Where letters type, as in a text field, use the arrow alone:
    /// .{ .named = .up }.
    direction: Direction,
    named: NamedKey,
    character: u8,

    /// A trigger from a short name: .up, .down, .left and .right are directions, other names
    /// are keys such as .enter, .esc or .space, and a character such as 'r' is that key.
    pub fn of(comptime key: anytype) Trigger {
        const T = @TypeOf(key);
        if (T == Trigger) return key;
        if (T == NamedKey) return .{ .named = key };
        if (T == Direction) return .{ .direction = key };
        switch (@typeInfo(T)) {
            .comptime_int, .int => return .{ .character = key },
            .enum_literal => {
                const name = @tagName(key);
                if (@hasField(Direction, name)) return .{ .direction = @field(Direction, name) };
                if (@hasField(NamedKey, name)) return .{ .named = @field(NamedKey, name) };
                @compileError("no key is called ." ++ @tagName(key));
            },
            .@"struct" => |info| {
                if (info.field_names.len == 1) return @unionInit(Trigger, info.field_names[0], @field(key, info.field_names[0]));
            },
            else => {},
        }
        @compileError("a key is a direction, a named key or a character, not " ++ @typeName(T));
    }

    fn letter(direction: Direction) u8 {
        return switch (direction) {
            .up => 'f',
            .down => 'x',
            .left => 'z',
            .right => 'c',
        };
    }

    fn arrow(direction: Direction) NamedKey {
        return switch (direction) {
            inline else => |each| @field(NamedKey, @tagName(each)),
        };
    }

    pub fn matches(self: Trigger, key: events.Key) bool {
        return switch (self) {
            .direction => |direction| switch (key) {
                .character => |character| character == letter(direction),
                .named => |named| named == arrow(direction),
            },
            .named => |named| key == .named and key.named == named,
            .character => |character| key == .character and key.character == character,
        };
    }

    /// The key as the hint bar names it, such as "ent" or "Fn+L".
    pub fn badge(self: Trigger) []const u8 {
        return switch (self) {
            .direction => |direction| ascii[letter(direction)..][0..1],
            .character => |character| if (character < ascii.len) ascii[character..][0..1] else "?",
            .named => |named| switch (named) {
                .enter => "Ent",
                .space => "Spc",
                .backspace => "Bksp",
                .delete => "Del",
                .insert => "Ins",
                .up => "Fn+F",
                .down => "Fn+X",
                .left => "Fn+Z",
                .right => "Fn+C",
                .pgup => "Fn+L",
                .pgdn => "Fn+M",
                inline else => |other| comptime &[_]u8{std.ascii.toUpper(@tagName(other)[0])} ++ @tagName(other)[1..],
            },
        };
    }
};

/// A key, the hint that names what it does, and whether holding it acts again.
pub const Binding = struct {
    key: Trigger,
    /// What the hint bar says. Empty: the key works, and no hint names it.
    label: []const u8,
    /// Held, it acts again with each repeat, as moving does. Otherwise only a fresh press
    /// acts, so a held Enter opens one thing.
    repeats: bool = false,

    /// A key that acts once for each press, such as Enter to open or Esc to go back.
    pub fn press(comptime key: anytype, label: []const u8) Binding {
        return .{ .key = .of(key), .label = label };
    }

    /// A key that acts again while it is held, such as a direction.
    pub fn repeatable(comptime key: anytype, label: []const u8) Binding {
        return .{ .key = .of(key), .label = label, .repeats = true };
    }

    /// Whether the event acts: the key without Ctrl, Alt, Shift, Sym or Fn, going down, and a
    /// repeat only for a key that repeats. A release never acts.
    pub fn matches(self: Binding, event: KeyEvent) bool {
        if (event.phase() == .release) return false;
        if (event.repeat and !self.repeats) return false;
        if (event.ctrl or event.alt or event.shift or event.sym or event.function) return false;
        return self.key.matches(event.key);
    }
};

/// A hint of the bar: the keys it names, and what they do.
pub const Hint = struct {
    keys: Keys,
    action: []const u8,

    pub const Keys = union(enum) {
        /// Text of the app's own, such as "1-8". It must last until the frame is painted.
        text: []const u8,
        one: Trigger,
        /// Two keys in one badge, such as "F/X".
        two: [2]Trigger,
    };
};

/// The hints of a screen, in the order the bar shows them. A value: it can be kept, combined
/// and returned from a view.
pub const Hints = struct {
    items: [max_hints]Hint = undefined,
    len: usize = 0,

    /// Hints written by hand, as the kit took them before bindings.
    pub fn of(list: []const widgets.Hint) Hints {
        var hints: Hints = .{};
        for (list) |each| hints.push(.{ .keys = .{ .text = each.key }, .action = each.action });
        return hints;
    }

    fn push(self: *Hints, hint: Hint) void {
        if (self.len == max_hints) return limits.reach(.hints, max_hints, hint.action);
        self.items[self.len] = hint;
        self.len += 1;
    }

    /// These hints and one more, written by hand.
    pub fn with(self: Hints, key: []const u8, action: []const u8) Hints {
        var hints = self;
        hints.push(.{ .keys = .{ .text = key }, .action = action });
        return hints;
    }

    /// These hints, then those of another part, such as a control's and then the screen's.
    pub fn concat(self: Hints, other: Hints) Hints {
        var hints = self;
        for (other.slice()) |each| hints.push(each);
        return hints;
    }

    pub fn slice(self: *const Hints) []const Hint {
        return self.items[0..self.len];
    }
};

/// The bindings of a screen: one for each name of an enum, in its order. match gives the first
/// binding the event acts on.
pub fn Bindings(comptime Name: type) type {
    return struct {
        const Self = @This();

        table: std.EnumArray(Name, Binding),
        /// The binding whose key shares this one's hint, as X shares F's in "F/X Select".
        partner: std.EnumArray(Name, ?Name) = .initFill(null),

        pub fn init(table: std.enums.EnumFieldStruct(Name, Binding, null)) Self {
            return .{ .table = .init(table) };
        }

        pub fn get(self: *const Self, name: Name) Binding {
            return self.table.get(name);
        }

        /// The action of the first binding the event acts on.
        pub fn match(self: *const Self, event: KeyEvent) ?Name {
            for (std.enums.values(Name)) |name| if (self.table.get(name).matches(event)) return name;
            return null;
        }

        /// The same bindings, with another key for one action. Its hint names the new key.
        pub fn remap(self: Self, name: Name, comptime key: anytype) Self {
            var copy = self;
            copy.table.getPtr(name).key = .of(key);
            return copy;
        }

        /// The same bindings, with another hint for one action. The key stays; an empty label
        /// hides the hint.
        pub fn relabel(self: Self, name: Name, label: []const u8) Self {
            var copy = self;
            copy.table.getPtr(name).label = label;
            return copy;
        }

        /// The same bindings, each direction on its arrow alone, for where the letters type, as
        /// in a text field. Its hint names the arrow, such as "Fn+F".
        pub fn arrowsOnly(self: Self) Self {
            var copy = self;
            for (std.enums.values(Name)) |name| {
                const binding = copy.table.getPtr(name);
                if (binding.key != .direction) continue;
                const direction = binding.key.direction;
                binding.key = .{ .named = Trigger.arrow(direction) };
            }
            return copy;
        }

        /// The same bindings, with one hint for two actions, such as "F/X Select". The badge
        /// names both keys, so a remap of either shows.
        pub fn group(self: Self, first: Name, second: Name, label: []const u8) Self {
            var copy = self.relabel(first, label);
            copy.partner.set(first, second);
            return copy;
        }

        fn isPartner(self: *const Self, name: Name) bool {
            for (std.enums.values(Name)) |other| if (self.partner.get(other) == name) return true;
            return false;
        }

        /// A hint for each binding with a label, in order. A group gives one hint.
        pub fn hints(self: *const Self) Hints {
            var all: Hints = .{};
            for (std.enums.values(Name)) |name| {
                const binding = self.table.get(name);
                if (binding.label.len == 0 or self.isPartner(name)) continue;
                const keys: Hint.Keys = if (self.partner.get(name)) |other|
                    .{ .two = .{ binding.key, self.table.get(other).key } }
                else
                    .{ .one = binding.key };
                all.push(.{ .keys = keys, .action = binding.label });
            }
            return all;
        }
    };
}

/// The badge of a hint's keys: two keys share what their names start with, so Page Up and
/// Page Down give "Fn+L/M". The text of two keys is written into buffer.
pub fn badge(keys: Hint.Keys, buffer: []u8) []const u8 {
    return switch (keys) {
        .text => |text| text,
        .one => |key| key.badge(),
        .two => |pair| joined: {
            const first = pair[0].badge();
            const second = pair[1].badge();
            const common = std.mem.indexOfDiff(u8, first, second) orelse @min(first.len, second.len);
            const shared = if (std.mem.lastIndexOfScalar(u8, first[0..common], '+')) |plus| plus + 1 else 0;
            break :joined std.fmt.bufPrint(buffer, "{s}/{s}", .{ first, second[shared..] }) catch first;
        },
    };
}

fn press(key: events.Key) KeyEvent {
    return .{ .key = key, .down = true };
}

const Example = Bindings(enum { up, down, reset, back });

const example: Example = .init(.{
    .up = .repeatable(.up, "Up"),
    .down = .repeatable(.down, "Down"),
    .reset = .press(.enter, "Reset"),
    .back = .press(.esc, "Back"),
});

test "a binding matches its key, a direction its letter and its arrow" {
    try std.testing.expectEqual(.up, example.match(press(.{ .character = 'f' })).?);
    try std.testing.expectEqual(.down, example.match(press(.{ .named = .down })).?);
    try std.testing.expectEqual(.reset, example.match(press(.{ .named = .enter })).?);
    try std.testing.expectEqual(null, example.match(press(.{ .character = 'q' })));
}

test "a press acts once while held, a repeatable key again, and a release never" {
    var held = press(.{ .named = .enter });
    held.repeat = true;
    try std.testing.expectEqual(null, example.match(held));
    held.key = .{ .character = 'x' };
    try std.testing.expectEqual(.down, example.match(held).?);
    try std.testing.expectEqual(null, example.match(.{ .key = .{ .character = 'x' }, .down = false }));
}

test "keys with Ctrl, Alt, Shift, Sym or Fn are left to the app" {
    for ([_]KeyEvent{
        .{ .key = .{ .character = 'c' }, .down = true, .ctrl = true },
        .{ .key = .{ .named = .enter }, .down = true, .alt = true },
        .{ .key = .{ .named = .enter }, .down = true, .shift = true },
        .{ .key = .{ .character = 'f' }, .down = true, .sym = true },
        .{ .key = .{ .named = .esc }, .down = true, .function = true },
    }) |event| try std.testing.expectEqual(null, example.match(event));
}

test "a remap moves the key and its hint, a new label only the hint" {
    const remapped = example.remap(.reset, .space);
    try std.testing.expectEqual(.reset, remapped.match(press(.{ .named = .space })).?);
    try std.testing.expectEqual(null, remapped.match(press(.{ .named = .enter })));
    try std.testing.expectEqualStrings("Spc", remapped.hints().slice()[2].keys.one.badge());
    const shorter = example.relabel(.reset, "Zero");
    try std.testing.expectEqual(.reset, shorter.match(press(.{ .named = .enter })).?);
    try std.testing.expectEqualStrings("Zero", shorter.hints().slice()[2].action);
    try std.testing.expectEqual(3, example.relabel(.up, "").hints().len);
}

test "a group shows two keys in one hint, and both still act" {
    const grouped = example.group(.up, .down, "Select");
    const hints = grouped.hints();
    try std.testing.expectEqual(3, hints.len);
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("F/X", badge(hints.slice()[0].keys, &buffer));
    try std.testing.expectEqualStrings("Select", hints.slice()[0].action);
    try std.testing.expectEqual(.down, grouped.match(press(.{ .character = 'x' })).?);
    // A remap of either key shows in the group's badge.
    try std.testing.expectEqualStrings("F/Fn+X", badge(grouped.remap(.down, .{ .named = .down }).hints().slice()[0].keys, &buffer));
    const pages: Hint.Keys = .{ .two = .{ .of(.pgup), .of(.pgdn) } };
    try std.testing.expectEqualStrings("Fn+L/M", badge(pages, &buffer));
}

test "where letters type, directions take their arrows alone, and the hint says so" {
    const typing = example.group(.up, .down, "Select").arrowsOnly();
    try std.testing.expectEqual(null, typing.match(press(.{ .character = 'x' })));
    try std.testing.expectEqual(.down, typing.match(press(.{ .named = .down })).?);
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("Fn+F/X", badge(typing.hints().slice()[0].keys, &buffer));
    try std.testing.expectEqual(.reset, typing.match(press(.{ .named = .enter })).?);
}

test "hints combine in order, and stop at the most a bar takes" {
    const both = Hints.of(&.{.{ .key = "1-8", .action = "Select" }}).concat(example.hints());
    try std.testing.expectEqual(5, both.len);
    try std.testing.expectEqualStrings("1-8", both.slice()[0].keys.text);
    var many: Hints = .{};
    for (0..12) |_| many = many.with("A", "B");
    try std.testing.expectEqual(max_hints, many.len);
}
