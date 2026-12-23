//! Computer profiles and keystrokes: which usage and modifiers type a character on a US layout,
//! and saved shortcuts, which are exact keys on every computer.

const std = @import("std");
const kit = @import("kit");
const hid = @import("hid.zig");

const Modifiers = hid.Modifiers;

/// The system of the connected computer. It changes labels only: a stored Ctrl+S still sends
/// Ctrl+S to a Mac, and every profile types with the US layout.
pub const Profile = enum {
    linux,
    windows,
    macos,

    pub fn label(self: Profile) []const u8 {
        return switch (self) {
            .linux => "Linux",
            .windows => "Windows",
            .macos => "macOS",
        };
    }

    /// The name of the system key, the fourth modifier.
    pub fn systemKey(self: Profile) []const u8 {
        return switch (self) {
            .linux => "Super",
            .windows => "Win",
            .macos => "Cmd",
        };
    }

    pub fn next(self: Profile) Profile {
        const count = std.enums.values(Profile).len;
        return @fromBackingInt(@intCast((@as(usize, @backingInt(self)) + 1) % count));
    }
};

/// One key with the modifiers it needs.
pub const Stroke = struct {
    usage: u8,
    modifiers: Modifiers = .{},
};

/// Characters on the keys of a US layout, in usage order from 0x2d: without and with Shift.
const punctuation = [_][2]u8{
    .{ '-', '_' }, .{ '=', '+' },  .{ '[', '{' }, .{ ']', '}' }, .{ '\\', '|' }, .{ 0, 0 },
    .{ ';', ':' }, .{ '\'', '"' }, .{ '`', '~' }, .{ ',', '<' }, .{ '.', '>' },  .{ '/', '?' },
};

/// Digits 1 to 0 with Shift, in usage order from 0x1e.
const shifted_digits = "!@#$%^&*()";

/// The keystroke that types a character on a US layout, or none for a character it lacks.
pub fn stroke(character: u8) ?Stroke {
    const shift: Modifiers = .{ .shift = true };
    switch (character) {
        'a'...'z' => return .{ .usage = 0x04 + (character - 'a') },
        'A'...'Z' => return .{ .usage = 0x04 + (character - 'A'), .modifiers = shift },
        '1'...'9' => return .{ .usage = 0x1e + (character - '1') },
        '0' => return .{ .usage = 0x27 },
        ' ' => return .{ .usage = hid.usage.space },
        '\n' => return .{ .usage = hid.usage.enter },
        '\t' => return .{ .usage = hid.usage.tab },
        else => {},
    }
    if (std.mem.indexOfScalar(u8, shifted_digits, character)) |index| return .{ .usage = @intCast(0x1e + index), .modifiers = shift };
    for (punctuation, 0..) |pair, index| {
        if (pair[0] == 0) continue;
        if (pair[0] == character) return .{ .usage = @intCast(0x2d + index) };
        if (pair[1] == character) return .{ .usage = @intCast(0x2d + index), .modifiers = shift };
    }
    return null;
}

/// How many characters of a text a US keyboard can type. The others are longer than a byte, or
/// have no key.
pub fn typedCount(text: []const u8) usize {
    var count: usize = 0;
    for (text) |byte| count += @intFromBool(stroke(byte) != null);
    return count;
}

/// The characters of a text that a US keyboard lacks, each once and in order, or "" when it can
/// type all of them. When they don't all fit, a ~ stands for the rest.
pub fn missingIn(text: []const u8, buffer: []u8) []const u8 {
    var length: usize = 0;
    var at: usize = 0;
    while (at < text.len) {
        const size = @min(std.unicode.utf8ByteSequenceLength(text[at]) catch 1, text.len - at);
        const character = text[at..][0..size];
        at += size;
        if (size == 1 and (stroke(character[0]) != null or character[0] < ' ')) continue;
        if (std.mem.indexOf(u8, buffer[0..length], character) != null) continue;
        if (length + size + 1 > buffer.len) {
            buffer[length] = '~';
            return buffer[0 .. length + 1];
        }
        @memcpy(buffer[length..][0..size], character);
        length += size;
    }
    return buffer[0..length];
}

/// Keys without a character that a shortcut can use, in the order that 5 cycles through them.
pub const Special = enum {
    f1,
    f2,
    f3,
    f4,
    f5,
    f6,
    f7,
    f8,
    f9,
    f10,
    f11,
    f12,
    esc,
    tab,
    enter,
    space,
    backspace,
    delete,
    insert,
    home,
    end,
    pgup,
    pgdn,
    up,
    down,
    left,
    right,

    pub fn usage(self: Special) u8 {
        const index: u8 = @backingInt(self);
        return switch (self) {
            .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12 => hid.usage.f1 + index,
            .esc => hid.usage.esc,
            .tab => hid.usage.tab,
            .enter => hid.usage.enter,
            .space => hid.usage.space,
            .backspace => hid.usage.backspace,
            .delete => hid.usage.delete,
            .insert => hid.usage.insert,
            .home => hid.usage.home,
            .end => hid.usage.end,
            .pgup => hid.usage.pgup,
            .pgdn => hid.usage.pgdn,
            .up => hid.usage.up,
            .down => hid.usage.down,
            .left => hid.usage.left,
            .right => hid.usage.right,
        };
    }

    pub fn label(self: Special) []const u8 {
        return switch (self) {
            .f1 => "F1",
            .f2 => "F2",
            .f3 => "F3",
            .f4 => "F4",
            .f5 => "F5",
            .f6 => "F6",
            .f7 => "F7",
            .f8 => "F8",
            .f9 => "F9",
            .f10 => "F10",
            .f11 => "F11",
            .f12 => "F12",
            .esc => "Esc",
            .tab => "Tab",
            .enter => "Enter",
            .space => "Space",
            .backspace => "Bksp",
            .delete => "Del",
            .insert => "Ins",
            .home => "Home",
            .end => "End",
            .pgup => "PgUp",
            .pgdn => "PgDn",
            .up => "Up",
            .down => "Down",
            .left => "Left",
            .right => "Right",
        };
    }

    /// The special key of a named key of the kit, such as F5 from Fn+5.
    pub fn fromNamed(named: kit.NamedKey) ?Special {
        return std.meta.stringToEnum(Special, @tagName(named));
    }

    pub fn next(self: Special) Special {
        const count = std.enums.values(Special).len;
        return @fromBackingInt(@intCast((@as(usize, @backingInt(self)) + 1) % count));
    }
};

/// The usage of a named key of the kit, for keys that go to the computer as they are.
pub fn namedUsage(named: kit.NamedKey) ?u8 {
    const special = Special.fromNamed(named) orelse return null;
    return special.usage();
}

fn modifierNamed(name: []const u8) ?Modifiers {
    if (std.mem.eql(u8, name, "ctrl")) return .{ .ctrl = true };
    if (std.mem.eql(u8, name, "shift")) return .{ .shift = true };
    if (std.mem.eql(u8, name, "alt")) return .{ .alt = true };
    if (std.mem.eql(u8, name, "system")) return .{ .system = true };
    return null;
}

pub const MainKey = union(enum) {
    none,
    /// A printable character. Letters are kept in lower case: Shift is a modifier of its own.
    character: u8,
    special: Special,
};

/// A saved key combination: exactly these keys, on every computer.
pub const Shortcut = struct {
    modifiers: Modifiers = .{},
    key: MainKey = .none,

    /// The report that presses the combination. A character that needs Shift on a US layout,
    /// such as !, adds Shift.
    pub fn press(self: Shortcut) ?hid.KeyboardReport {
        const key_stroke: Stroke = switch (self.key) {
            .none => return null,
            .character => |character| stroke(character) orelse return null,
            .special => |special| .{ .usage = special.usage() },
        };
        return .{ .modifiers = self.modifiers.with(key_stroke.modifiers), .keys = .{ key_stroke.usage, 0, 0, 0, 0, 0 } };
    }

    /// The combination as people read it, such as "Ctrl+Shift+K" or "Super+L".
    pub fn label(self: Shortcut, profile: Profile, buffer: []u8) []const u8 {
        var length: usize = 0;
        const names = [_]struct { bool, []const u8 }{
            .{ self.modifiers.ctrl, "Ctrl" },
            .{ self.modifiers.shift, "Shift" },
            .{ self.modifiers.alt, "Alt" },
            .{ self.modifiers.system, profile.systemKey() },
        };
        for (names) |name| if (name[0]) {
            length += (std.fmt.bufPrint(buffer[length..], "{s}+", .{name[1]}) catch return buffer[0..length]).len;
        };
        var character: [1]u8 = undefined;
        const key: []const u8 = switch (self.key) {
            .none => {
                // Modifiers alone end in "+", which asks for a key.
                return buffer[0..length];
            },
            .character => |value| blk: {
                character[0] = std.ascii.toUpper(value);
                break :blk &character;
            },
            .special => |special| special.label(),
        };
        length += (std.fmt.bufPrint(buffer[length..], "{s}", .{key}) catch return buffer[0..length]).len;
        return buffer[0..length];
    }

    /// Writes the combination for the macros file, such as "ctrl+shift+k" or "f5".
    pub fn format(self: Shortcut, buffer: []u8) []const u8 {
        var length: usize = 0;
        const names = [_]struct { bool, []const u8 }{
            .{ self.modifiers.ctrl, "ctrl" },
            .{ self.modifiers.shift, "shift" },
            .{ self.modifiers.alt, "alt" },
            .{ self.modifiers.system, "system" },
        };
        for (names) |name| if (name[0]) {
            length += (std.fmt.bufPrint(buffer[length..], "{s}+", .{name[1]}) catch return buffer[0..length]).len;
        };
        const written = switch (self.key) {
            .none => "",
            .character => |value| std.fmt.bufPrint(buffer[length..], "{c}", .{value}) catch "",
            .special => |special| std.fmt.bufPrint(buffer[length..], "{t}", .{special}) catch "",
        };
        return buffer[0 .. length + written.len];
    }

    /// Reads a combination written by format.
    pub fn parse(text: []const u8) ?Shortcut {
        var shortcut: Shortcut = .{};
        var rest = text;
        while (std.mem.indexOfScalar(u8, rest, '+')) |plus| {
            // A lone + at the end is the main key itself.
            if (plus == 0) break;
            shortcut.modifiers = shortcut.modifiers.with(modifierNamed(rest[0..plus]) orelse return null);
            rest = rest[plus + 1 ..];
        }
        if (rest.len == 1 and rest[0] > ' ' and rest[0] <= '~') {
            shortcut.key = .{ .character = std.ascii.toLower(rest[0]) };
        } else if (std.meta.stringToEnum(Special, rest)) |special| {
            shortcut.key = .{ .special = special };
        } else return null;
        if (shortcut.press() == null) return null;
        return shortcut;
    }
};

test "every printable character can be typed on a US layout" {
    for (' '..'~' + 1) |character| try std.testing.expect(stroke(@intCast(character)) != null);
    try std.testing.expectEqual(Stroke{ .usage = 0x04 }, stroke('a').?);
    try std.testing.expectEqual(Stroke{ .usage = 0x04, .modifiers = .{ .shift = true } }, stroke('A').?);
    try std.testing.expectEqual(Stroke{ .usage = 0x27 }, stroke('0').?);
    try std.testing.expectEqual(Stroke{ .usage = 0x1e, .modifiers = .{ .shift = true } }, stroke('!').?);
    try std.testing.expectEqual(Stroke{ .usage = 0x34, .modifiers = .{ .shift = true } }, stroke('"').?);
    try std.testing.expectEqual(Stroke{ .usage = 0x35, .modifiers = .{ .shift = true } }, stroke('~').?);
    try std.testing.expectEqual(Stroke{ .usage = 0x31 }, stroke('\\').?);
    try std.testing.expectEqual(Stroke{ .usage = hid.usage.enter }, stroke('\n').?);
    try std.testing.expectEqual(null, stroke(0xe4));
    try std.testing.expectEqual(null, stroke(0x07));
}

test "what a US keyboard lacks is named once, and isn't counted" {
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("", missingIn("Back at 3\n\t~", &buffer));
    try std.testing.expectEqual(11, typedCount("Back at 3\n\t"));
    // é and 你, each twice.
    const text = "caf\u{e9} \u{4f60} \u{e9}\u{4f60}!";
    try std.testing.expectEqualStrings("\u{e9}\u{4f60}", missingIn(text, &buffer));
    try std.testing.expectEqual(6, typedCount(text));
    // A third one of three bytes doesn't fit.
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}~", missingIn("\u{4f60}\u{597d}\u{5417}", &buffer));
}

test "no two characters share a keystroke" {
    for (' '..'~' + 1) |first| for (first + 1..'~' + 1) |second| {
        try std.testing.expect(!std.meta.eql(stroke(@intCast(first)).?, stroke(@intCast(second)).?));
    };
}

test "named keys go to the computer as the same keys" {
    try std.testing.expectEqual(hid.usage.f1 + 4, namedUsage(.f5).?);
    try std.testing.expectEqual(hid.usage.up, namedUsage(.up).?);
    try std.testing.expectEqual(hid.usage.pgdn, namedUsage(.pgdn).?);
    try std.testing.expectEqual(hid.usage.delete, namedUsage(.delete).?);
    try std.testing.expectEqual(null, namedUsage(.help));
    try std.testing.expectEqual(null, namedUsage(.brighter));
}

test "a shortcut sends the same keys on every computer, and only its label changes" {
    const save = Shortcut.parse("ctrl+s").?;
    const lock = Shortcut.parse("system+l").?;
    var buffer: [32]u8 = undefined;
    for (std.enums.values(Profile)) |profile| {
        try std.testing.expectEqual(hid.KeyboardReport{ .modifiers = .{ .ctrl = true }, .keys = .{ 0x16, 0, 0, 0, 0, 0 } }, save.press().?);
        // Ctrl never turns into Cmd.
        try std.testing.expectEqualStrings("Ctrl+S", save.label(profile, &buffer));
        try std.testing.expectEqual(hid.Modifiers{ .system = true }, lock.press().?.modifiers);
    }
    try std.testing.expectEqualStrings("Super+L", lock.label(.linux, &buffer));
    try std.testing.expectEqualStrings("Win+L", lock.label(.windows, &buffer));
    try std.testing.expectEqualStrings("Cmd+L", lock.label(.macos, &buffer));
}

test "shortcuts are written as they are read" {
    var buffer: [32]u8 = undefined;
    for ([_][]const u8{ "ctrl+shift+k", "f5", "esc", "tab", "alt+tab", "system+l", "ctrl++", "ctrl+alt+delete", "shift+/" }) |text| {
        const shortcut = Shortcut.parse(text) orelse return error.NotParsed;
        try std.testing.expectEqualStrings(text, shortcut.format(&buffer));
    }
    try std.testing.expectEqualStrings("Ctrl+Shift+K", Shortcut.parse("ctrl+shift+K").?.label(.linux, &buffer));
    try std.testing.expectEqualStrings("Ctrl++", Shortcut.parse("ctrl++").?.label(.linux, &buffer));
    for ([_][]const u8{ "", "ctrl+", "hyper+a", "ctrl+f13", "ab", "ctrl+ " }) |text| try std.testing.expectEqual(null, Shortcut.parse(text));
}

test "a character that needs Shift adds it to the shortcut" {
    const question = Shortcut.parse("ctrl+?").?;
    try std.testing.expectEqual(hid.Modifiers{ .ctrl = true, .shift = true }, question.press().?.modifiers);
    try std.testing.expectEqual(null, (Shortcut{ .modifiers = .{ .ctrl = true } }).press());
}

test "profiles and special keys cycle and come back" {
    try std.testing.expectEqual(Profile.linux, Profile.linux.next().next().next());
    var special: Special = .f1;
    for (0..std.enums.values(Special).len) |_| special = special.next();
    try std.testing.expectEqual(Special.f1, special);
    try std.testing.expectEqual(Special.f5, Special.fromNamed(.f5).?);
}
