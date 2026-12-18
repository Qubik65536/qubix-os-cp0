//! Events: key presses, and changes of the device state.
//!
//! The host, such as the emulator, writes them to standard input of the app. The protocol is
//! line-based text, so you can also type it by hand:
//!
//!     key down enter        key up enter        key down ctrl+c
//!     battery 82            charging on         wifi 3
//!     cap lora              clock 14:07         theme orange
//!     date 2026-12-18       uptime 192          scale 2

const std = @import("std");
const BuiltIn = @import("theme.zig").BuiltIn;
const Date = @import("date.zig").Date;

/// Keys that don't produce a character.
pub const NamedKey = enum {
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
    named: NamedKey,
    character: u8,
};

pub const KeyEvent = struct {
    key: Key,
    down: bool,
    ctrl: bool = false,
    alt: bool = false,

    pub fn is(self: KeyEvent, named: NamedKey) bool {
        return self.key == .named and self.key.named == named;
    }
};

pub const Cap = enum { none, lora, cc1101 };

pub const Event = union(enum) {
    key: KeyEvent,
    battery: u8,
    charging: bool,
    /// Signal strength in bars, 0 to 4. 0 means that Wi-Fi is off.
    wifi: u3,
    cap: Cap,
    clock: [2]u8,
    date: Date,
    /// Minutes since the device was started.
    uptime: u32,
    theme: BuiltIn,
    /// The render scale: real pixels per logical pixel. See canvas.zig.
    scale: u8,

    /// Parses one line of the protocol.
    pub fn parse(line: []const u8) !Event {
        var words = std.mem.tokenizeAny(u8, line, " \t\r\n");
        const kind = words.next() orelse return error.UnknownEvent;
        const value = words.next() orelse return error.UnknownEvent;
        if (std.mem.eql(u8, kind, "key")) {
            const name = words.next() orelse return error.UnknownKey;
            return .{ .key = try parseKey(value, name) };
        }
        if (std.mem.eql(u8, kind, "battery")) {
            const percent = std.fmt.parseInt(u8, value, 10) catch return error.UnknownEvent;
            return .{ .battery = @min(percent, 100) };
        }
        if (std.mem.eql(u8, kind, "charging")) return .{ .charging = std.mem.eql(u8, value, "on") };
        if (std.mem.eql(u8, kind, "wifi")) {
            const bars = std.fmt.parseInt(u3, value, 10) catch return error.UnknownEvent;
            return .{ .wifi = @min(bars, 4) };
        }
        if (std.mem.eql(u8, kind, "cap")) return .{ .cap = std.meta.stringToEnum(Cap, value) orelse return error.UnknownEvent };
        if (std.mem.eql(u8, kind, "theme")) return .{ .theme = std.meta.stringToEnum(BuiltIn, value) orelse return error.UnknownEvent };
        if (std.mem.eql(u8, kind, "clock")) return .{ .clock = try parseClock(value) };
        if (std.mem.eql(u8, kind, "date")) return .{ .date = Date.parse(value) catch return error.UnknownEvent };
        if (std.mem.eql(u8, kind, "uptime")) return .{ .uptime = std.fmt.parseInt(u32, value, 10) catch return error.UnknownEvent };
        if (std.mem.eql(u8, kind, "scale")) return .{ .scale = std.fmt.parseInt(u8, value, 10) catch return error.UnknownEvent };
        return error.UnknownEvent;
    }
};

fn parseClock(text: []const u8) ![2]u8 {
    if (text.len != 5 or text[2] != ':') return error.UnknownEvent;
    const hour = std.fmt.parseInt(u8, text[0..2], 10) catch return error.UnknownEvent;
    const minute = std.fmt.parseInt(u8, text[3..5], 10) catch return error.UnknownEvent;
    if (hour > 23 or minute > 59) return error.UnknownEvent;
    return .{ hour, minute };
}

fn parseKey(state: []const u8, written: []const u8) !KeyEvent {
    var press: KeyEvent = .{ .key = undefined, .down = std.mem.eql(u8, state, "down") };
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
        press.key = .{ .character = name[0] };
    } else {
        press.key = .{ .named = std.meta.stringToEnum(NamedKey, name) orelse return error.UnknownKey };
    }
    return press;
}

test "key events are parsed" {
    const enter = (try Event.parse("key down enter")).key;
    try std.testing.expect(enter.is(.enter) and enter.down);
    const character = (try Event.parse("key up A\r\n")).key;
    try std.testing.expectEqual(Key{ .character = 'A' }, character.key);
    try std.testing.expect(!character.down);
    const copy = (try Event.parse("key down ctrl+c")).key;
    try std.testing.expect(copy.ctrl and !copy.alt and copy.key.character == 'c');
    const plus = (try Event.parse("key down +")).key;
    try std.testing.expectEqual(Key{ .character = '+' }, plus.key);
}

test "device state is parsed" {
    try std.testing.expectEqual(Event{ .battery = 82 }, try Event.parse("battery 82"));
    try std.testing.expectEqual(Event{ .battery = 100 }, try Event.parse("battery 250"));
    try std.testing.expectEqual(Event{ .wifi = 4 }, try Event.parse("wifi 7"));
    try std.testing.expectEqual(Event{ .clock = .{ 14, 7 } }, try Event.parse("clock 14:07"));
    try std.testing.expectEqual(Event{ .date = .{ .year = 2026, .month = 12, .day = 18 } }, try Event.parse("date 2026-12-18"));
    try std.testing.expectEqual(Event{ .uptime = 192 }, try Event.parse("uptime 192"));
    try std.testing.expectEqual(Event{ .theme = .orange }, try Event.parse("theme orange"));
    try std.testing.expectEqual(Event{ .cap = .lora }, try Event.parse("cap lora"));
    try std.testing.expectEqual(Event{ .scale = 3 }, try Event.parse("scale 3"));
}

test "unknown events are refused" {
    for ([_][]const u8{ "", "key", "key down", "key sideways a", "key down warp", "battery full", "clock 25:00", "date tomorrow", "uptime -1", "hello there" }) |line| {
        if (Event.parse(line)) |_| return error.ShouldHaveFailed else |_| {}
    }
}
