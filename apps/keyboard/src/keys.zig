//! Key presses as this app reads them: whether Fn, Shift or a repeat came with them.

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
