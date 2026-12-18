//! What an app is told from outside: keys, and the state of the device.
//!
//! Messages arrive on standard input, one per line, in plain words. You can type them by
//! hand to try an app:
//!
//!     key down enter        key up enter        key down ctrl+c
//!     battery 82            charging on         wifi 3
//!     cap lora              clock 14:07         theme orange

const std = @import("std");
const BuiltIn = @import("theme.zig").BuiltIn;

/// Keys that don't write a character.
pub const Named = enum {
    enter,
    esc,
    tab,
    space,
    backspace,
    delete,
    insert,
    up,
    down,
    left,
    right,
    home,
    end,
    pgup,
    pgdn,
    help,
    mute,
    quieter,
    louder,
    darker,
    brighter,
    screenshot,
    play,
    previous,
    next,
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
};

pub const Key = union(enum) {
    named: Named,
    letter: u8,
};

pub const KeyPress = struct {
    key: Key,
    down: bool,
    ctrl: bool = false,
    alt: bool = false,

    pub fn is(self: KeyPress, named: Named) bool {
        return self.key == .named and self.key.named == named;
    }
};

pub const Cap = enum { none, lora, cc1101 };

pub const Message = union(enum) {
    key: KeyPress,
    battery: u8,
    charging: bool,
    /// Bars of signal, 0 to 4. 0 means that Wi-Fi is off.
    wifi: u3,
    cap: Cap,
    clock: [2]u8,
    theme: BuiltIn,

    /// Reads one line.
    pub fn parse(line: []const u8) !Message {
        var words = std.mem.tokenizeAny(u8, line, " \t\r\n");
        const kind = words.next() orelse return error.UnknownMessage;
        const value = words.next() orelse return error.UnknownMessage;
        if (std.mem.eql(u8, kind, "key")) {
            const name = words.next() orelse return error.UnknownKey;
            return .{ .key = try parseKey(value, name) };
        }
        if (std.mem.eql(u8, kind, "battery")) {
            const percent = std.fmt.parseInt(u8, value, 10) catch return error.UnknownMessage;
            return .{ .battery = @min(percent, 100) };
        }
        if (std.mem.eql(u8, kind, "charging")) return .{ .charging = std.mem.eql(u8, value, "on") };
        if (std.mem.eql(u8, kind, "wifi")) {
            const bars = std.fmt.parseInt(u3, value, 10) catch return error.UnknownMessage;
            return .{ .wifi = @min(bars, 4) };
        }
        if (std.mem.eql(u8, kind, "cap")) return .{ .cap = std.meta.stringToEnum(Cap, value) orelse return error.UnknownMessage };
        if (std.mem.eql(u8, kind, "theme")) return .{ .theme = std.meta.stringToEnum(BuiltIn, value) orelse return error.UnknownMessage };
        if (std.mem.eql(u8, kind, "clock")) return .{ .clock = try parseClock(value) };
        return error.UnknownMessage;
    }
};

fn parseClock(text: []const u8) ![2]u8 {
    if (text.len != 5 or text[2] != ':') return error.UnknownMessage;
    const hour = std.fmt.parseInt(u8, text[0..2], 10) catch return error.UnknownMessage;
    const minute = std.fmt.parseInt(u8, text[3..5], 10) catch return error.UnknownMessage;
    if (hour > 23 or minute > 59) return error.UnknownMessage;
    return .{ hour, minute };
}

fn parseKey(state: []const u8, written: []const u8) !KeyPress {
    var press: KeyPress = .{ .key = undefined, .down = std.mem.eql(u8, state, "down") };
    if (!press.down and !std.mem.eql(u8, state, "up")) return error.UnknownKey;

    var name = written;
    if (std.mem.startsWith(u8, name, "ctrl+")) {
        press.ctrl = true;
        name = name["ctrl+".len..];
    }
    if (std.mem.startsWith(u8, name, "alt+")) {
        press.alt = true;
        name = name["alt+".len..];
    }
    if (name.len == 1 and name[0] > ' ' and name[0] <= '~') {
        press.key = .{ .letter = name[0] };
    } else {
        press.key = .{ .named = std.meta.stringToEnum(Named, name) orelse return error.UnknownKey };
    }
    return press;
}

test "keys are read" {
    const enter = (try Message.parse("key down enter")).key;
    try std.testing.expect(enter.is(.enter) and enter.down);
    const letter = (try Message.parse("key up A\r\n")).key;
    try std.testing.expectEqual(Key{ .letter = 'A' }, letter.key);
    try std.testing.expect(!letter.down);
    const copy = (try Message.parse("key down ctrl+c")).key;
    try std.testing.expect(copy.ctrl and !copy.alt and copy.key.letter == 'c');
    const plus = (try Message.parse("key down +")).key;
    try std.testing.expectEqual(Key{ .letter = '+' }, plus.key);
}

test "the state of the device is read" {
    try std.testing.expectEqual(Message{ .battery = 82 }, try Message.parse("battery 82"));
    try std.testing.expectEqual(Message{ .battery = 100 }, try Message.parse("battery 250"));
    try std.testing.expectEqual(Message{ .wifi = 4 }, try Message.parse("wifi 7"));
    try std.testing.expectEqual(Message{ .clock = .{ 14, 7 } }, try Message.parse("clock 14:07"));
    try std.testing.expectEqual(Message{ .theme = .orange }, try Message.parse("theme orange"));
    try std.testing.expectEqual(Message{ .cap = .lora }, try Message.parse("cap lora"));
}

test "nonsense is refused" {
    for ([_][]const u8{ "", "key", "key down", "key sideways a", "key down warp", "battery full", "clock 25:00", "hello there" }) |line| {
        if (Message.parse(line)) |_| return error.ShouldHaveFailed else |_| {}
    }
}
