//! Key presses as this app reads them: whether Fn came with them, and whether they belong to a
//! screen that has gone.

const std = @import("std");
const kit = @import("kit");

/// A named key or a character, as the kit sends them.
pub const Key = @FieldType(kit.KeyEvent, "key");

pub const Press = struct {
    key: Key,
    down: bool,
    ctrl: bool = false,
    alt: bool = false,
    /// The key came with Fn, as Fn+Space or Fn+Esc.
    function: bool = false,
    /// Shift was down. A letter still comes as its capital.
    shift: bool = false,
    /// The key is held and the keyboard sends it again.
    repeat: bool = false,

    pub fn is(self: Press, named: kit.NamedKey) bool {
        return self.key == .named and self.key.named == named;
    }

    /// Without Ctrl, Alt or Fn. Shift doesn't count: Shift+Tab is still a tap of Tab.
    pub fn isPlain(self: Press) bool {
        return !self.ctrl and !self.alt and !self.function;
    }

    /// A first press, not a repeat or a release.
    pub fn isNew(self: Press) bool {
        return self.down and !self.repeat;
    }

    pub fn character(self: Press) ?u8 {
        return if (self.key == .character) self.key.character else null;
    }

    /// A letter in lower case, so that Shift doesn't change what a mode key does.
    pub fn letter(self: Press) ?u8 {
        const value = self.character() orelse return null;
        return if (std.ascii.isAlphabetic(value)) std.ascii.toLower(value) else null;
    }

    pub fn isLetter(self: Press, wanted: u8) bool {
        return self.letter() == wanted;
    }
};

/// Whether the kit's key events say that Fn was down. Kits without it send Fn+Space and Fn+Esc
/// as plain Space and Esc.
pub const kit_has_function = @hasField(kit.KeyEvent, "function");

/// Ctrl+Alt+Space and Ctrl+Alt+Esc also stand for Fn+Space and Fn+Esc, so that Modes opens with
/// any kit. Drop them once every kit reports Fn.
pub fn fromKit(event: kit.KeyEvent) Press {
    var press: Press = .{
        .key = event.key,
        .down = event.down,
        .ctrl = event.ctrl,
        .alt = event.alt,
        .function = if (kit_has_function) event.function else false,
        .shift = event.shift,
        .repeat = event.repeat,
    };
    if (event.ctrl and event.alt and (event.is(.space) or event.is(.esc))) {
        press.ctrl = false;
        press.alt = false;
        press.function = true;
    }
    return press;
}

/// The named keys first, then the characters of the protocol.
const key_count = 64 + 128;

fn index(key: Key) usize {
    return switch (key) {
        .named => |named| @backingInt(named),
        .character => |value| 64 + @as(usize, value & 0x7f),
    };
}

/// Which keys are down. After a screen changes, the keys still down belong to the old screen:
/// their repeats and their release are dropped, so that nothing reaches the computer by accident.
pub const Tracker = struct {
    down: std.StaticBitSet(key_count) = .empty,
    stale: std.StaticBitSet(key_count) = .empty,

    /// The press, or nothing when it belongs to an old screen, or repeats or comes up without
    /// having gone down here.
    pub fn filter(self: *Tracker, press: Press) ?Press {
        const at = index(press.key);
        if (self.stale.isSet(at)) {
            if (!press.down) {
                self.stale.unset(at);
                self.down.unset(at);
            }
            return null;
        }
        if (press.down and !press.repeat) {
            self.down.set(at);
            return press;
        }
        if (!self.down.isSet(at)) return null;
        if (!press.down) self.down.unset(at);
        return press;
    }

    /// Hands every key that is down to the old screen.
    pub fn forgetHeld(self: *Tracker) void {
        self.stale.setUnion(self.down);
    }

    pub fn isDown(self: *const Tracker, key: Key) bool {
        return self.down.isSet(index(key)) and !self.stale.isSet(index(key));
    }
};

fn characterPress(value: u8, down: bool) Press {
    return .{ .key = .{ .character = value }, .down = down };
}

test "repeats and releases without a press here are dropped" {
    var tracker: Tracker = .{};
    const repeat: Press = .{ .key = .{ .character = 'a' }, .down = true, .repeat = true };
    try std.testing.expectEqual(null, tracker.filter(repeat));
    try std.testing.expect(tracker.filter(characterPress('a', true)).?.isNew());
    try std.testing.expect(!tracker.filter(repeat).?.isNew());
    try std.testing.expect(tracker.isDown(.{ .character = 'a' }));
    try std.testing.expect(tracker.filter(characterPress('a', false)) != null);
    try std.testing.expectEqual(null, tracker.filter(characterPress('a', false)));
    try std.testing.expectEqual(null, tracker.filter(characterPress('b', false)));
    try std.testing.expectEqual(null, tracker.filter(repeat));
}

test "keys held through a change of screen stay with the old screen" {
    var tracker: Tracker = .{};
    _ = tracker.filter(.{ .key = .{ .named = .enter }, .down = true });
    tracker.forgetHeld();
    try std.testing.expectEqual(null, tracker.filter(.{ .key = .{ .named = .enter }, .down = true }));
    try std.testing.expectEqual(null, tracker.filter(.{ .key = .{ .named = .enter }, .down = false }));
    // Pressed again, it belongs to the new screen.
    try std.testing.expect(tracker.filter(.{ .key = .{ .named = .enter }, .down = true }).?.isNew());
}

test "Ctrl+Alt+Space and Ctrl+Alt+Esc stand in for Fn" {
    const modes = fromKit(.{ .key = .{ .named = .space }, .down = true, .ctrl = true, .alt = true });
    try std.testing.expect(modes.function and !modes.ctrl and !modes.alt and modes.is(.space));
    const escape = fromKit(.{ .key = .{ .named = .esc }, .down = true, .ctrl = true, .alt = true });
    try std.testing.expect(escape.function and escape.is(.esc));
    // Ctrl+Esc passes through as it is.
    const start = fromKit(.{ .key = .{ .named = .esc }, .down = true, .ctrl = true });
    try std.testing.expect(!start.function and start.ctrl);
    try std.testing.expectEqual('f', fromKit(.{ .key = .{ .character = 'F' }, .down = true }).letter().?);
    // Shift and the repeat flag come from the kit.
    const held = fromKit(.{ .key = .{ .named = .enter }, .down = true, .shift = true, .repeat = true });
    try std.testing.expect(held.shift and held.repeat and !held.isNew());
}
