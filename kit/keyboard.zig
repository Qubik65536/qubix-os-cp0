//! Translates the key codes of Linux into key events.
//!
//! The keyboard driver of the device handles the Fn and Sym layers itself. Fn with F arrives as
//! "up". The Sym characters arrive with codes that mean something else on a PC keyboard, so
//! they need a table of their own.

const std = @import("std");
const events = @import("event.zig");

const Key = events.Key;
const KeyEvent = events.KeyEvent;
const Modifiers = events.Modifiers;

pub const Layout = enum {
    /// The keyboard of the CardputerZero.
    device,
    /// A PC keyboard with the US layout. The emulator of the stock system sends this one.
    us,
};

const left_shift = 42;
const right_shift = 54;
const left_ctrl = 29;
const right_ctrl = 97;
const left_alt = 56;
const right_alt = 100;
/// What the Fn key of the device sends, and the code Linux has for Fn on other keyboards.
pub const function_code = 389;
const function_codes = [_]u16{ function_code, 464 };
/// What the Sym key of the device sends.
const sym_code = 383;

/// The keys that are down, a bit for each code, as Linux gives them.
pub const KeysDown = [96]u8;

fn isDown(keys: *const KeysDown, codes: []const u16) bool {
    return for (codes) |code| {
        if (keys[code / 8] >> @intCast(code % 8) & 1 != 0) break true;
    } else false;
}

/// The first code of each row of letters, see input-event-codes.h of Linux.
const letter_rows = [_]struct { first: u16, letters: []const u8 }{
    .{ .first = 16, .letters = "qwertyuiop" },
    .{ .first = 30, .letters = "asdfghjkl" },
    .{ .first = 44, .letters = "zxcvbnm" },
};

/// Codes of the Sym layer, from the device reference of the stock system.
const sym_codes = [_]struct { u16, u8 }{
    .{ 26, '!' }, .{ 27, '@' },  .{ 39, '#' }, .{ 40, '$' }, .{ 41, '%' }, .{ 43, '^' },  .{ 51, '&' },
    .{ 52, '*' }, .{ 53, '(' },  .{ 94, ')' }, .{ 55, '~' }, .{ 69, '`' }, .{ 70, '_' },  .{ 71, '-' },
    .{ 72, '+' }, .{ 73, '=' },  .{ 74, '[' }, .{ 75, ']' }, .{ 76, '{' }, .{ 77, '}' },  .{ 79, ';' },
    .{ 80, ':' }, .{ 81, '\'' }, .{ 82, '"' }, .{ 83, '<' }, .{ 85, '>' }, .{ 86, '\\' }, .{ 89, '|' },
    .{ 90, ',' }, .{ 91, '.' },  .{ 92, '/' }, .{ 93, '?' },
};

/// The keys of the device that have more than one name, in the order of the rows, and what Sym and Fn make of
/// each. A space means that Sym has nothing there. The emulator has the same layers in emulator/src/keyboard.rs.
const layer_keys = "1234567890" ++ "qwertyuiop" ++ "asdfghjkl" ++ "zxcvbnm";
const layer_symbols = "!@#$%^&*()" ++ "~`_-+=[]{}" ++ ";:' \"<>\\|" ++ "   ,./?";
const layer_names = [layer_keys.len]?events.NamedKey{
    .f1,   .f2,       .f3,     .f4,     .f5,  .f6,   .f7,         .f8,       .f9,   .f10,
    .play, .previous, .next,   null,    null, null,  .darker,     .brighter, .f11,  .f12,
    .mute, .quieter,  .louder, .up,     null, .help, .screenshot, .home,     .pgup, .left,
    .down, .right,    null,    .insert, .end, .pgdn,
};

/// The key of the device that gives this name on one of its layers, as an index of the lists above.
fn layerIndex(key: Key) ?usize {
    switch (key) {
        .character => |typed| {
            if (typed == ' ') return null;
            return std.mem.indexOfScalar(u8, layer_keys, std.ascii.toLower(typed)) orelse std.mem.indexOfScalar(u8, layer_symbols, typed);
        },
        // Fn makes Delete of Backspace, the one key with a layer that has no character of its own.
        .named => |named| return if (named == .backspace or named == .delete) layer_keys.len else for (layer_names, 0..) |name, index| {
            if (name == named) break index;
        } else null,
    }
}

/// Whether two names are layers of one key of the device, such as F, and Up of Fn+F.
pub fn isSamePlace(a: Key, b: Key) bool {
    return (layerIndex(a) orelse return false) == (layerIndex(b) orelse return false);
}

/// The number row, and what Shift types with it, as on a PC keyboard. The driver has nothing for Shift with
/// a number.
const digits = "1234567890";
const digit_symbols = "!@#$%^&*()";

/// Codes of a US keyboard: the character, and the one with Shift.
const us_codes = [_]struct { u16, u8, u8 }{
    .{ 2, '1', '!' },   .{ 3, '2', '@' },  .{ 4, '3', '#' },   .{ 5, '4', '$' },  .{ 6, '5', '%' },
    .{ 7, '6', '^' },   .{ 8, '7', '&' },  .{ 9, '8', '*' },   .{ 10, '9', '(' }, .{ 11, '0', ')' },
    .{ 12, '-', '_' },  .{ 13, '=', '+' }, .{ 26, '[', '{' },  .{ 27, ']', '}' }, .{ 39, ';', ':' },
    .{ 40, '\'', '"' }, .{ 41, '`', '~' }, .{ 43, '\\', '|' }, .{ 51, ',', '<' }, .{ 52, '.', '>' },
    .{ 53, '/', '?' },
};

fn namedKey(code: u16) ?events.NamedKey {
    return switch (code) {
        1 => .esc,
        14 => .backspace,
        15 => .tab,
        28 => .enter,
        57 => .space,
        59 => .f1,
        60 => .f2,
        61 => .f3,
        62 => .f4,
        63 => .f5,
        64 => .f6,
        65 => .f7,
        66 => .f8,
        67 => .f9,
        68 => .f10,
        87 => .f11,
        88 => .f12,
        99 => .screenshot,
        102 => .home,
        103 => .up,
        104 => .pgup,
        105 => .left,
        106 => .right,
        107 => .end,
        108 => .down,
        109 => .pgdn,
        110 => .insert,
        111 => .delete,
        113 => .mute,
        114 => .quieter,
        115 => .louder,
        138 => .help,
        163 => .next,
        164 => .play,
        165 => .previous,
        224 => .darker,
        225 => .brighter,
        else => null,
    };
}

/// Whether a code is one that only the Sym layer of the device sends, such as that of !.
fn isSymCode(layout: Layout, code: u16) bool {
    if (layout != .device) return false;
    for (sym_codes) |entry| if (entry[0] == code) return true;
    return false;
}

/// What a key types, or null for one that types nothing.
pub fn character(layout: Layout, code: u16, shift: bool) ?u8 {
    for (letter_rows) |row| {
        if (code < row.first or code >= row.first + row.letters.len) continue;
        const letter = row.letters[code - row.first];
        return if (shift) std.ascii.toUpper(letter) else letter;
    }
    switch (layout) {
        .device => {
            for (sym_codes) |entry| if (entry[0] == code) return entry[1];
            if (code >= 2 and code <= 11) return (if (shift) digit_symbols else digits)[code - 2];
        },
        .us => for (us_codes) |entry| {
            if (entry[0] == code) return if (shift) entry[2] else entry[1];
        },
    }
    return null;
}

/// The code that the keyboard of the device sends for a character that isn't a letter.
pub fn deviceCode(typed: u8) ?u16 {
    if (std.mem.indexOfScalar(u8, digits, typed)) |index| return @intCast(index + 2);
    for (sym_codes) |entry| if (entry[1] == typed) return entry[0];
    return null;
}

/// The event file of the keyboard. The variable is the one that the stock system has for it.
pub fn devicePath(environment: *const std.process.Environ.Map) []const u8 {
    return environment.get("LV_LINUX_KEYBOARD_DEVICE") orelse "/dev/input/by-path/platform-3f804000.i2c-event";
}

/// Whether Fn is worth telling with a key. Fn+F already arrives as Up, with Fn still down: the
/// key says it all, and a screen that leaves keys with Fn alone must take it as Up.
fn keepsFunction(key: Key) bool {
    return switch (key) {
        .character => true,
        .named => |named| switch (named) {
            .enter, .esc, .tab, .space, .backspace => true,
            else => false,
        },
    };
}

pub const Decoder = struct {
    layout: Layout,
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    /// Fn, for the keys whose Fn layer the driver leaves alone, such as Fn+Tab.
    function: bool = false,
    /// Sym held down. A tapped Sym may not be down any more when its key arrives, so a code of
    /// the Sym layer says Sym by itself.
    sym: bool = false,
    /// What each key was when it went down. A modifier may come up before the key does, and the
    /// release must still name the same key.
    pressed: [256]?KeyEvent = @splat(null),

    /// The modifiers that are down.
    pub fn modifiers(self: *const Decoder) Modifiers {
        return .{ .ctrl = self.ctrl, .alt = self.alt, .shift = self.shift, .sym = self.sym, .function = self.function };
    }

    /// Takes the modifiers as they are now. While the system has the keyboard for itself, such as in the
    /// app switcher, nobody else hears that Fn came up, and every letter after it would count as Fn's.
    pub fn follow(self: *Decoder, keys: *const KeysDown) void {
        self.shift = isDown(keys, &.{ left_shift, right_shift });
        self.ctrl = isDown(keys, &.{ left_ctrl, right_ctrl });
        self.alt = isDown(keys, &.{ left_alt, right_alt });
        self.function = isDown(keys, &function_codes);
        self.sym = isDown(keys, &.{sym_code});
    }

    /// Returns nothing for modifiers and unknown keys. Linux sends value 0 for a release, 1 for
    /// a press and 2 for a repeat, which comes as a press with `repeat` set. The keyboard of the
    /// device sends no repeats: linux.zig makes them.
    pub fn decode(self: *Decoder, code: u16, value: i32) ?KeyEvent {
        const is_down = value != 0;
        switch (code) {
            left_shift, right_shift => self.shift = is_down,
            left_ctrl, right_ctrl => self.ctrl = is_down,
            left_alt, right_alt => self.alt = is_down,
            function_codes[0], function_codes[1] => self.function = is_down,
            sym_code => self.sym = is_down,
            else => {
                if (code >= self.pressed.len) return null;
                if (!is_down) {
                    var event = self.pressed[code] orelse return null;
                    self.pressed[code] = null;
                    event.down = false;
                    return event;
                }
                const key: Key = if (namedKey(code)) |named|
                    .{ .named = named }
                else
                    .{ .character = character(self.layout, code, self.shift) orelse return null };
                const is_repeat = value == 2;
                // A repeat names the key as it went down, even if a modifier changed since.
                if (is_repeat) if (self.pressed[code]) |held| {
                    var event = held;
                    event.repeat = true;
                    return event;
                };
                self.pressed[code] = .{
                    .key = key,
                    .down = true,
                    .ctrl = self.ctrl,
                    .alt = self.alt,
                    .function = self.function and keepsFunction(key),
                    .shift = self.shift,
                    .sym = self.sym or isSymCode(self.layout, code),
                };
                var event = self.pressed[code].?;
                event.repeat = is_repeat;
                return event;
            },
        }
        return null;
    }
};

test "the modifiers follow what Linux says is down" {
    var decoder: Decoder = .{ .layout = .device };
    _ = decoder.decode(function_code, 1);
    _ = decoder.decode(sym_code, 1);
    var down: KeysDown = @splat(0);
    down[right_shift / 8] |= 1 << right_shift % 8;
    decoder.follow(&down);
    try std.testing.expectEqual(Modifiers{ .shift = true }, decoder.modifiers());
    try std.testing.expect(!decoder.decode(33, 1).?.function);
    down[function_code / 8] |= 1 << function_code % 8;
    decoder.follow(&down);
    try std.testing.expectEqual(Modifiers{ .shift = true, .function = true }, decoder.modifiers());
}

test "letters, digits and shift" {
    var decoder: Decoder = .{ .layout = .device };
    try std.testing.expectEqual('f', decoder.decode(33, 1).?.key.character);
    try std.testing.expectEqual('0', decoder.decode(11, 1).?.key.character);
    try std.testing.expect(decoder.decode(left_shift, 1) == null);
    try std.testing.expectEqual('M', decoder.decode(50, 1).?.key.character);
}

test "Shift with a number types the symbol of a PC keyboard, and says Shift, not Sym" {
    var decoder: Decoder = .{ .layout = .device };
    _ = decoder.decode(left_shift, 1);
    for ("!@#$%^&*()", 2..) |wanted, code| {
        const event = decoder.decode(@intCast(code), 1).?;
        try std.testing.expect(event.key.character == wanted and event.shift and !event.sym);
    }
    // Sym with Shift gives the same symbol.
    try std.testing.expectEqual('!', decoder.decode(26, 1).?.key.character);
    _ = decoder.decode(left_shift, 0);
    // The release still names the symbol that went down.
    try std.testing.expectEqual('!', decoder.decode(2, 0).?.key.character);
    try std.testing.expectEqual('1', decoder.decode(2, 1).?.key.character);
}

test "a release names the key that was pressed, even without its modifier" {
    var decoder: Decoder = .{ .layout = .device };
    _ = decoder.decode(left_shift, 1);
    _ = decoder.decode(35, 1);
    _ = decoder.decode(left_shift, 0);
    const release = decoder.decode(35, 0).?;
    try std.testing.expectEqual('H', release.key.character);
    try std.testing.expect(!release.down);
    try std.testing.expect(decoder.decode(35, 0) == null); // it isn't down any more
}

test "the layers of the device" {
    var decoder: Decoder = .{ .layout = .device };
    try std.testing.expect(decoder.decode(103, 1).?.is(.up)); // Fn with F
    try std.testing.expectEqual('!', decoder.decode(26, 1).?.key.character); // Sym with 1
    try std.testing.expect(decoder.decode(389, 1) == null); // Fn itself
}

test "the layers of a key are one place, and other keys are not" {
    const same = [_][2]Key{
        .{ .{ .character = 'f' }, .{ .named = .up } },     .{ .{ .character = 'Z' }, .{ .named = .left } },
        .{ .{ .character = 'x' }, .{ .named = .down } },   .{ .{ .character = 'c' }, .{ .named = .right } },
        .{ .{ .character = 'l' }, .{ .named = .pgup } },   .{ .{ .character = 'k' }, .{ .character = '\\' } },
        .{ .{ .character = ';' }, .{ .named = .mute } },   .{ .{ .character = '1' }, .{ .character = '!' } },
        .{ .{ .character = 'm' }, .{ .character = '?' } }, .{ .{ .character = 'g' }, .{ .character = '"' } },
        .{ .{ .character = 'm' }, .{ .named = .pgdn } },   .{ .{ .character = 'j' }, .{ .named = .screenshot } },
        .{ .{ .character = 'b' }, .{ .named = .insert } }, .{ .{ .named = .backspace }, .{ .named = .delete } },
    };
    for (same) |pair| try std.testing.expect(isSamePlace(pair[0], pair[1]) and isSamePlace(pair[1], pair[0]));
    try std.testing.expect(!isSamePlace(.{ .character = 'f' }, .{ .named = .down }));
    // Space and Enter have one name on every layer, which needs no table.
    for ([_]events.NamedKey{ .space, .enter, .esc, .tab }) |named| {
        for (layer_keys) |own| try std.testing.expect(!isSamePlace(.{ .named = named }, .{ .character = own }));
    }
    // Every character of the Sym layer has a key.
    for (sym_codes) |entry| try std.testing.expect(layerIndex(.{ .character = entry[1] }) != null);
}

test "every printable character can be typed in both layouts" {
    for ([_]Layout{ .device, .us }) |layout| {
        for ('!'..'~' + 1) |wanted| {
            const found = for (0..256) |code| {
                if (namedKey(@intCast(code)) != null) continue;
                if (character(layout, @intCast(code), false) == @as(u8, @intCast(wanted))) break true;
                if (character(layout, @intCast(code), true) == @as(u8, @intCast(wanted))) break true;
            } else false;
            try std.testing.expect(found);
        }
    }
}

test "fn with tab is the switch key" {
    var decoder: Decoder = .{ .layout = .device };
    try std.testing.expect(decoder.decode(389, 1) == null);
    const switch_key = decoder.decode(15, 1).?;
    try std.testing.expect(switch_key.function and switch_key.is(.tab));
    _ = decoder.decode(389, 0);
    try std.testing.expect(!decoder.decode(15, 1).?.function);
}

test "Fn+F is Up, although Fn is still down, and Fn+Space is a key of its own" {
    var decoder: Decoder = .{ .layout = .device };
    _ = decoder.decode(389, 1);
    for ([_]struct { u16, events.NamedKey }{ .{ 103, .up }, .{ 108, .down }, .{ 104, .pgup }, .{ 111, .delete }, .{ 62, .f4 }, .{ 138, .help } }) |sent| {
        const event = decoder.decode(sent[0], 1).?;
        try std.testing.expect(event.is(sent[1]) and !event.function);
        try std.testing.expect(!decoder.decode(sent[0], 0).?.function);
    }
    for ([_]u16{ 57, 1, 19 }) |code| try std.testing.expect(decoder.decode(code, 1).?.function);
}

test "shift is reported with the key, and its letter is a capital" {
    var decoder: Decoder = .{ .layout = .device };
    _ = decoder.decode(right_shift, 1);
    const capital = decoder.decode(30, 1).?;
    try std.testing.expect(capital.shift and capital.key.character == 'A');
    const enter = decoder.decode(28, 1).?;
    try std.testing.expect(enter.shift and enter.is(.enter));
    _ = decoder.decode(right_shift, 0);
    try std.testing.expect(!decoder.decode(31, 1).?.shift);
}

test "the modifiers that are down" {
    var decoder: Decoder = .{ .layout = .device };
    _ = decoder.decode(left_shift, 1);
    _ = decoder.decode(function_code, 1);
    try std.testing.expectEqual(Modifiers{ .shift = true, .function = true }, decoder.modifiers());
    _ = decoder.decode(left_shift, 0);
    try std.testing.expectEqual(Modifiers{ .function = true }, decoder.modifiers());
}

test "sym is reported with its key, held or not" {
    var decoder: Decoder = .{ .layout = .device };
    // A tapped Sym: the driver applies the layer, and the code says Sym on its own.
    const bang = decoder.decode(26, 1).?;
    try std.testing.expect(bang.sym and bang.key.character == '!');
    try std.testing.expect(decoder.decode(26, 0).?.sym);
    try std.testing.expect(!decoder.decode(2, 1).?.sym);
    // A held Sym marks a key that has nothing on its layer too.
    try std.testing.expect(decoder.decode(sym_code, 1) == null);
    const letter = decoder.decode(33, 1).?;
    try std.testing.expect(letter.sym and letter.key.character == 'f');
    _ = decoder.decode(sym_code, 0);
    try std.testing.expect(!decoder.decode(34, 1).?.sym);
    // A PC keyboard has no Sym layer: its codes are plain keys.
    var pc: Decoder = .{ .layout = .us };
    try std.testing.expect(!pc.decode(26, 1).?.sym);
}

test "a held key repeats as it went down, and says that it is a repeat" {
    var decoder: Decoder = .{ .layout = .device };
    _ = decoder.decode(left_shift, 1);
    try std.testing.expect(!decoder.decode(30, 1).?.repeat);
    _ = decoder.decode(left_shift, 0);
    const repeat = decoder.decode(30, 2).?;
    try std.testing.expect(repeat.repeat and repeat.down and repeat.shift and repeat.key.character == 'A');
    const release = decoder.decode(30, 0).?;
    try std.testing.expect(!release.down and !release.repeat);
    // A key whose press went to another app still repeats, and its release is named.
    try std.testing.expect(decoder.decode(31, 2).?.repeat);
    try std.testing.expectEqual('s', decoder.decode(31, 0).?.key.character);
}

test "ctrl belongs to the key" {
    var decoder: Decoder = .{ .layout = .us };
    _ = decoder.decode(left_ctrl, 1);
    const copy = decoder.decode(46, 1).?;
    try std.testing.expect(copy.ctrl and copy.key.character == 'c');
}
