//! Events: key presses, and changes of the device state.
//!
//! The host, such as the emulator, writes them to standard input of the app. The protocol is
//! line-based text, so you can also type it by hand:
//!
//!     key down enter        key up enter        key down ctrl+c     key down fn+tab
//!     key down shift+a      key repeat enter    key down sym+!
//!     battery 82            charging on         wifi 3
//!     plugged on            battery unknown
//!     cap lora              clock 14:07         theme orange
//!     date 2026-12-18       uptime 192          scale 2
//!     tick 100              sync                focus off
//!     hold esc 900          hold off              level volume 60
//!     screenshot saved      screenshot failed      modifiers shift sym    modifiers none
//!     media play            media next             media previous
//!     low_battery reminder 15                      low_battery count 12
//!     low_battery low       low_battery none
//!
//! "tick" says that time has passed, in milliseconds. Tests use it with QUBIX_CLOCK=manual, so
//! that animations move only when they say so. After "sync" the app writes a line to standard
//! output once its frame shows every event before it: "sync" and the tick interval it asks
//! for, such as "sync 16", or "sync none".
//!
//! "focus off" says that the app has left the front: the system shows something else. The app
//! must not draw then, and it gets no keys. An app that works in the background, such as GPS
//! while it records, keeps running and gets its ticks. Others are paused soon after. "focus on"
//! brings it back to the front, and it draws again.
//!
//! "hold esc 900" says that Esc has been down for 900 ms and soon goes Home, as Tab soon locks:
//! the runtime draws a notice over the app. "hold off" takes it away, when the key came up.
//!
//! "level volume 60" says that an orange key has set the volume to 60%, as "level muted 60" and
//! "level brightness 60" do for the others: the runtime shows it over the app for a moment. The
//! keys themselves are the system's, and no app gets them. See device_controls.zig.
//!
//! "modifiers shift sym" says which of Ctrl, Alt, Shift, Sym and Fn are down now. It is only for a
//! screen that shows them, such as the keyboard lessons: the keys carry their modifiers themselves.
//!
//! "media play" says that an orange key for the music was pressed while this app is in the background.
//! In front an app gets the key itself.
//!
//! "low_battery reminder 15" says that 15% is left. The runtime shows it over the app, and Enter closes it. "low" is the warning that
//! stays, and "count 12" says that the device turns off in 12 seconds. "none" takes them away. See low_battery.zig.
//!
//! "screenshot saved" says that Fn+J has saved a picture of the screen, and the runtime shows that
//! too. See screenshot.zig.

const std = @import("std");
const BuiltIn = @import("theme.zig").BuiltIn;
const dates = @import("date.zig");
const Date = dates.Date;

/// Esc or Tab down for less than this is a tap. Held longer it does nothing, and a notice says
/// what it will do.
pub const tap_ms = 600;
/// How long Esc or Tab must be down to go Home or to lock.
pub const hold_ms = 3000;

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
    /// Fn with a key that has nothing of its own on the Fn layer, such as Fn+Tab. Keys that do,
    /// such as Fn+F, arrive as that key: "Up".
    function: bool = false,
    /// Shift was down. A letter still arrives as its capital, so that text fields type it, and
    /// an app that sends keys on, such as Keyboard, can tell Shift+Enter from Enter.
    shift: bool = false,
    /// Sym was down, or the key is one that only the Sym layer of the device has, such as !.
    /// The character arrives as the layer gives it, so text fields type it, and the keyboard
    /// lessons can tell Sym then 1 from a ! typed another way.
    sym: bool = false,
    /// The key is held and Linux sends it again. `down` stays true, so an app that wants
    /// repeats does nothing more, and one that doesn't checks this.
    repeat: bool = false,

    pub fn is(self: KeyEvent, named: NamedKey) bool {
        return self.key == .named and self.key.named == named;
    }

    /// What happened to the key: it went down, it is held and comes again, or it came up.
    pub const Phase = enum { press, repeat, release };

    pub fn phase(self: KeyEvent) Phase {
        if (!self.down) return .release;
        return if (self.repeat) .repeat else .press;
    }

    /// The key as a line of the protocol. The longest has all modifiers and "screenshot".
    pub fn print(self: KeyEvent, buffer: *[64]u8) []const u8 {
        var writer: std.Io.Writer = .fixed(buffer);
        writer.print("key {s} ", .{switch (self.phase()) {
            .press => "down",
            .repeat => "repeat",
            .release => "up",
        }}) catch unreachable;
        const modifiers = [_]struct { bool, []const u8 }{ .{ self.ctrl, "ctrl+" }, .{ self.alt, "alt+" }, .{ self.shift, "shift+" }, .{ self.sym, "sym+" }, .{ self.function, "fn+" } };
        for (modifiers) |modifier| if (modifier[0]) writer.writeAll(modifier[1]) catch unreachable;
        switch (self.key) {
            .named => |named| writer.print("{t}\n", .{named}) catch unreachable,
            .character => |character| writer.print("{c}\n", .{character}) catch unreachable,
        }
        return writer.buffered();
    }
};

/// The modifier keys that are down.
pub const Modifiers = struct {
    ctrl: bool = false,
    alt: bool = false,
    shift: bool = false,
    sym: bool = false,
    function: bool = false,
};

/// What the protocol calls each of them, in the order of the fields.
const modifier_names = [_][]const u8{ "ctrl", "alt", "shift", "sym", "fn" };

pub const Cap = enum { none, lora, cc1101 };

/// Esc or Tab while it is held, longer than a tap, and for how long in milliseconds.
pub const Hold = struct { key: enum { esc, tab }, ms: u32 };

/// A volume or brightness that a key has just set. The percent of a muted volume is the one that
/// comes back with the sound.
pub const Level = struct { kind: enum { volume, muted, brightness }, percent: u8 };

/// What the system says about a low battery, and the app in front shows.
pub const LowBattery = union(enum) {
    none,
    /// The charge that is left, in percent. It takes the keys until Enter closes it.
    reminder: u8,
    /// It stays until the charger comes.
    low,
    /// The seconds until the device turns off.
    count: u8,
};

/// The orange keys for the music, for an app that plays in the background.
pub const Media = enum {
    play,
    next,
    previous,

    /// What a press of a key asks for, or null for other keys, repeats and releases.
    pub fn of(event: KeyEvent) ?Media {
        if (event.key != .named or event.phase() != .press) return null;
        return switch (event.key.named) {
            .play => .play,
            .next => .next,
            .previous => .previous,
            else => null,
        };
    }
};

pub const Event = union(enum) {
    key: KeyEvent,
    /// The charge in percent, or null while the battery doesn't answer.
    battery: ?u8,
    /// Current flows into the battery.
    charging: bool,
    /// On the charger, also when a full battery takes no current.
    plugged: bool,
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
    /// Milliseconds that have passed.
    tick: u32,
    /// Asks for "sync" on standard output after the next frame.
    sync,
    /// Whether the app is in front. Out of the front it must not draw. See the top of this file.
    focus: bool,
    /// Esc or Tab is held, or null when it came up before it did anything.
    hold: ?Hold,
    /// The system has changed the volume or the brightness, and the app in front shows it.
    level: Level,
    /// The system has saved a screenshot, or couldn't, and the app in front shows it.
    screenshot: bool,
    /// The battery is low, or no longer.
    low_battery: LowBattery,
    /// A modifier went down or came up.
    modifiers: Modifiers,
    /// A key for the music was pressed while another app is in front. See child.zig.
    media: Media,

    /// The state of the battery as events, for one that takes them one by one and acts in between. No step has a battery that is charging
    /// without a charger, and none looks like an empty battery: the charger comes before the current and goes after it, and a new charge
    /// is told while the charger is still there.
    pub fn ofBattery(charge: ?u8, charging: bool, plugged: bool) [3]Event {
        const level: Event = .{ .battery = charge };
        const current: Event = .{ .charging = charging };
        const charger: Event = .{ .plugged = plugged };
        if (charging) return .{ charger, current, level };
        return if (plugged) .{ current, charger, level } else .{ level, current, charger };
    }

    /// Parses one line of the protocol.
    pub fn parse(line: []const u8) !Event {
        var words = std.mem.tokenizeAny(u8, line, " \t\r\n");
        const kind = words.next() orelse return error.UnknownEvent;
        if (std.mem.eql(u8, kind, "sync")) return .sync;
        const value = words.next() orelse return error.UnknownEvent;
        if (std.mem.eql(u8, kind, "key")) {
            const name = words.next() orelse return error.UnknownKey;
            return .{ .key = try parseKey(value, name) };
        }
        if (std.mem.eql(u8, kind, "battery")) {
            if (std.mem.eql(u8, value, "unknown")) return .{ .battery = null };
            const percent = std.fmt.parseInt(u8, value, 10) catch return error.UnknownEvent;
            return .{ .battery = @min(percent, 100) };
        }
        if (std.mem.eql(u8, kind, "charging")) return .{ .charging = std.mem.eql(u8, value, "on") };
        if (std.mem.eql(u8, kind, "plugged")) return .{ .plugged = std.mem.eql(u8, value, "on") };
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
        if (std.mem.eql(u8, kind, "tick")) return .{ .tick = std.fmt.parseInt(u32, value, 10) catch return error.UnknownEvent };
        if (std.mem.eql(u8, kind, "focus")) {
            if (std.mem.eql(u8, value, "on")) return .{ .focus = true };
            if (std.mem.eql(u8, value, "off")) return .{ .focus = false };
        }
        if (std.mem.eql(u8, kind, "hold")) {
            if (std.mem.eql(u8, value, "off")) return .{ .hold = null };
            const key = std.meta.stringToEnum(@FieldType(Hold, "key"), value) orelse return error.UnknownEvent;
            return .{ .hold = .{ .key = key, .ms = std.fmt.parseInt(u32, words.next() orelse "", 10) catch return error.UnknownEvent } };
        }
        if (std.mem.eql(u8, kind, "level")) {
            const level = std.meta.stringToEnum(@FieldType(Level, "kind"), value) orelse return error.UnknownEvent;
            const percent = std.fmt.parseInt(u8, words.next() orelse "", 10) catch return error.UnknownEvent;
            return .{ .level = .{ .kind = level, .percent = @min(percent, 100) } };
        }
        if (std.mem.eql(u8, kind, "low_battery")) return .{ .low_battery = try parseLowBattery(value, words.next()) };
        if (std.mem.eql(u8, kind, "modifiers")) return .{ .modifiers = try parseModifiers(value, &words) };
        if (std.mem.eql(u8, kind, "media")) return .{ .media = std.meta.stringToEnum(Media, value) orelse return error.UnknownEvent };
        if (std.mem.eql(u8, kind, "screenshot")) {
            if (std.mem.eql(u8, value, "saved")) return .{ .screenshot = true };
            if (std.mem.eql(u8, value, "failed")) return .{ .screenshot = false };
        }
        return error.UnknownEvent;
    }

    /// Writes a change of the device state, of the focus, of a hold or of a level as a line of the
    /// protocol. Key events, modifiers and ticks aren't state, and write nothing.
    pub fn print(self: Event, buffer: []u8) []const u8 {
        return switch (self) {
            .key, .tick, .sync, .modifiers => "",
            .battery => |charge| if (charge) |percent| std.fmt.bufPrint(buffer, "battery {d}\n", .{percent}) else std.fmt.bufPrint(buffer, "battery unknown\n", .{}),
            .charging => |on| std.fmt.bufPrint(buffer, "charging {s}\n", .{if (on) "on" else "off"}),
            .plugged => |on| std.fmt.bufPrint(buffer, "plugged {s}\n", .{if (on) "on" else "off"}),
            .wifi => |bars| std.fmt.bufPrint(buffer, "wifi {d}\n", .{bars}),
            .cap => |cap| std.fmt.bufPrint(buffer, "cap {t}\n", .{cap}),
            .clock => |time| std.fmt.bufPrint(buffer, "clock {d:0>2}:{d:0>2}\n", .{ time[0], time[1] }),
            .date => |date| std.fmt.bufPrint(buffer, "date {d:0>4}-{d:0>2}-{d:0>2}\n", .{ date.year, date.month, date.day }),
            .uptime => |minutes| std.fmt.bufPrint(buffer, "uptime {d}\n", .{minutes}),
            .theme => |name| std.fmt.bufPrint(buffer, "theme {t}\n", .{name}),
            .scale => |scale| std.fmt.bufPrint(buffer, "scale {d}\n", .{scale}),
            .focus => |on| std.fmt.bufPrint(buffer, "focus {s}\n", .{if (on) "on" else "off"}),
            .hold => |held| if (held) |hold| std.fmt.bufPrint(buffer, "hold {t} {d}\n", .{ hold.key, hold.ms }) else std.fmt.bufPrint(buffer, "hold off\n", .{}),
            .level => |level| std.fmt.bufPrint(buffer, "level {t} {d}\n", .{ level.kind, level.percent }),
            .low_battery => |warning| switch (warning) {
                .none, .low => std.fmt.bufPrint(buffer, "low_battery {t}\n", .{warning}),
                .reminder, .count => |number| std.fmt.bufPrint(buffer, "low_battery {t} {d}\n", .{ warning, number }),
            },
            .media => |key| std.fmt.bufPrint(buffer, "media {t}\n", .{key}),
            .screenshot => |saved| std.fmt.bufPrint(buffer, "screenshot {s}\n", .{if (saved) "saved" else "failed"}),
        } catch "";
    }
};

fn parseClock(text: []const u8) ![2]u8 {
    if (text.len != 5 or text[2] != ':') return error.UnknownEvent;
    const hour = dates.parseDigits(u8, text[0..2]) catch return error.UnknownEvent;
    const minute = dates.parseDigits(u8, text[3..5]) catch return error.UnknownEvent;
    if (hour > 23 or minute > 59) return error.UnknownEvent;
    return .{ hour, minute };
}

/// Reads "none", "low", "reminder" with the charge, or "count" with the seconds.
fn parseLowBattery(kind: []const u8, number: ?[]const u8) !LowBattery {
    if (std.mem.eql(u8, kind, "none")) return .none;
    if (std.mem.eql(u8, kind, "low")) return .low;
    const value = @min(std.fmt.parseInt(u8, number orelse "", 10) catch return error.UnknownEvent, 100);
    if (std.mem.eql(u8, kind, "reminder")) return .{ .reminder = value };
    if (std.mem.eql(u8, kind, "count")) return .{ .count = value };
    return error.UnknownEvent;
}

/// Reads "shift fn", or "none".
fn parseModifiers(first: []const u8, rest: anytype) !Modifiers {
    var modifiers: Modifiers = .{};
    if (std.mem.eql(u8, first, "none")) return modifiers;
    var next: ?[]const u8 = first;
    while (next) |name| : (next = rest.next()) {
        inline for (comptime std.meta.fieldNames(Modifiers), modifier_names) |field, shown| {
            if (std.mem.eql(u8, name, shown)) {
                @field(modifiers, field) = true;
                break;
            }
        } else return error.UnknownEvent;
    }
    return modifiers;
}

/// Takes a modifier such as "ctrl+" off the front of a key name. "+" alone is a key.
fn takeModifier(name: *[]const u8, prefix: []const u8) bool {
    if (name.len <= prefix.len or !std.mem.startsWith(u8, name.*, prefix)) return false;
    name.* = name.*[prefix.len..];
    return true;
}

fn parseKey(state: []const u8, written: []const u8) !KeyEvent {
    const repeat = std.mem.eql(u8, state, "repeat");
    var press: KeyEvent = .{ .key = undefined, .down = repeat or std.mem.eql(u8, state, "down"), .repeat = repeat };
    if (!press.down and !std.mem.eql(u8, state, "up")) return error.UnknownKey;

    // The modifiers come in this order: ctrl+alt+shift+sym+fn+a, never shift+ctrl+a.
    var name = written;
    press.ctrl = takeModifier(&name, "ctrl+");
    press.alt = takeModifier(&name, "alt+");
    press.shift = takeModifier(&name, "shift+");
    press.sym = takeModifier(&name, "sym+");
    press.function = takeModifier(&name, "fn+");
    if (name.len == 1 and name[0] > ' ' and name[0] <= '~') {
        // A letter typed with Shift is its capital, as the keyboard of the device types it.
        press.key = .{ .character = if (press.shift) std.ascii.toUpper(name[0]) else name[0] };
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
    const switch_key = (try Event.parse("key down fn+tab")).key;
    try std.testing.expect(switch_key.function and switch_key.is(.tab) and !switch_key.ctrl);
    const plus = (try Event.parse("key down +")).key;
    try std.testing.expectEqual(Key{ .character = '+' }, plus.key);
    const ctrl_plus = (try Event.parse("key down ctrl++")).key;
    try std.testing.expect(ctrl_plus.ctrl and ctrl_plus.key.character == '+');
}

test "a key is read as it was written" {
    var buffer: [64]u8 = undefined;
    for ([_][]const u8{ "key down a\n", "key up shift+A\n", "key repeat louder\n", "key up sym+;\n", "key down ctrl++\n", "key repeat ctrl+alt+shift+sym+fn+screenshot\n" }) |line|
        try std.testing.expectEqualStrings(line, (try Event.parse(line)).key.print(&buffer));
}

test "what the system says about a low battery is read as it was written" {
    var buffer: [32]u8 = undefined;
    for ([_]LowBattery{ .none, .low, .{ .reminder = 20 }, .{ .count = 0 } }) |warning| {
        const event: Event = .{ .low_battery = warning };
        try std.testing.expectEqual(event, try Event.parse(event.print(&buffer)));
    }
    for ([_][]const u8{ "low_battery", "low_battery reminder", "low_battery count x", "low_battery empty 3" }) |line|
        try std.testing.expectError(error.UnknownEvent, Event.parse(line));
}

test "shift is reported, and a shifted letter is its capital" {
    const capital = (try Event.parse("key down shift+a")).key;
    try std.testing.expect(capital.shift and capital.down and !capital.ctrl);
    try std.testing.expectEqual(Key{ .character = 'A' }, capital.key);
    try std.testing.expectEqual(Key{ .character = 'A' }, (try Event.parse("key down shift+A")).key.key);
    // Without the prefix a capital is still a capital, as before Shift was reported.
    const plain = (try Event.parse("key down A")).key;
    try std.testing.expect(!plain.shift and plain.key.character == 'A');
    const back = (try Event.parse("key up ctrl+shift+tab")).key;
    try std.testing.expect(back.ctrl and back.shift and back.is(.tab) and !back.down);
    try std.testing.expectEqual(Key{ .character = '!' }, (try Event.parse("key down shift+!")).key.key);
    try std.testing.expectError(error.UnknownKey, Event.parse("key down shift+"));
}

test "sym is reported, and the character is the one its layer gives" {
    const bang = (try Event.parse("key down sym+!")).key;
    try std.testing.expect(bang.sym and bang.down and !bang.shift);
    try std.testing.expectEqual(Key{ .character = '!' }, bang.key);
    try std.testing.expect(!(try Event.parse("key down !")).key.sym);
    // Sym with a key that has nothing on its layer is that key, with sym set.
    const letter = (try Event.parse("key up ctrl+alt+shift+sym+fn+tab")).key;
    try std.testing.expect(letter.ctrl and letter.alt and letter.shift and letter.sym and letter.function and letter.is(.tab));
    try std.testing.expectEqual(Key{ .character = 's' }, (try Event.parse("key down s")).key.key);
    try std.testing.expectError(error.UnknownKey, Event.parse("key down sym+"));
}

test "a repeat is a press that says so" {
    const repeat = (try Event.parse("key repeat enter")).key;
    try std.testing.expect(repeat.down and repeat.repeat and repeat.is(.enter));
    try std.testing.expectEqual(KeyEvent.Phase.repeat, repeat.phase());
    try std.testing.expectEqual(KeyEvent.Phase.press, (try Event.parse("key down enter")).key.phase());
    try std.testing.expectEqual(KeyEvent.Phase.release, (try Event.parse("key up enter")).key.phase());
    const press = (try Event.parse("key down enter")).key;
    try std.testing.expect(press.down and !press.repeat);
    try std.testing.expect(!(try Event.parse("key up enter")).key.repeat);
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
    try std.testing.expectEqual(Event{ .tick = 100 }, try Event.parse("tick 100"));
    try std.testing.expectEqual(Event.sync, try Event.parse("sync"));
}

test "the focus comes and goes" {
    try std.testing.expectEqual(Event{ .focus = false }, try Event.parse("focus off"));
    try std.testing.expectEqual(Event{ .focus = true }, try Event.parse("focus on\r\n"));
    for ([_][]const u8{ "focus", "focus maybe", "focus 1" }) |line| try std.testing.expectError(error.UnknownEvent, Event.parse(line));
}

test "device state is written as it is read" {
    var buffer: [32]u8 = undefined;
    for ([_][]const u8{ "battery 82", "battery unknown", "charging on", "plugged on", "wifi 3", "cap lora", "clock 09:05", "date 2026-12-08", "uptime 192", "theme orange", "scale 4", "focus off", "focus on", "hold esc 900", "hold tab 2950", "hold off", "level volume 60", "level muted 0", "level brightness 100", "screenshot saved", "screenshot failed" }) |line| {
        const printed = (try Event.parse(line)).print(&buffer);
        try std.testing.expectEqualStrings(line, printed[0 .. printed.len - 1]);
    }
}

test "the modifiers that are down" {
    const both = (try Event.parse("modifiers shift fn")).modifiers;
    try std.testing.expectEqual(Modifiers{ .shift = true, .function = true }, both);
    try std.testing.expectEqual(Modifiers{}, (try Event.parse("modifiers none")).modifiers);
}

test "unknown events are refused" {
    for ([_][]const u8{ "", "key", "key down", "key sideways a", "key down warp", "battery full", "clock 25:00", "clock +9:05", "date tomorrow", "date 2029-1_2-22", "date +2029-12-22", "uptime -1", "level", "level loud 5", "level volume", "modifiers", "modifiers hyper", "hello there" }) |line| {
        if (Event.parse(line)) |_| return error.ShouldHaveFailed else |_| {}
    }
}

test "random lines are parsed or refused, never a crash" {
    var prng: std.Random.DefaultPrng = .init(0xe7e7);
    const random = prng.random();
    const words = [_][]const u8{ "key", "down", "up", "repeat", "ctrl+", "alt+", "shift+", "sym+", "fn+", "battery", "wifi", "clock", "date", "theme", "scale", "tick", "sync", "cap", "uptime", "charging", "focus", "level", "volume", "modifiers", "shift", "on", "off", "enter", "99", "-1", "25:61", "2026-02-30", "orange", " ", "\t", "\r" };
    var buffer: [64]u8 = undefined;
    for (0..20000) |_| {
        var length: usize = 0;
        for (0..random.uintLessThan(usize, 5)) |_| {
            const word = if (random.boolean()) words[random.uintLessThan(usize, words.len)] else &[_]u8{random.int(u8)};
            if (length + word.len + 1 > buffer.len) break;
            @memcpy(buffer[length..][0..word.len], word);
            length += word.len;
            buffer[length] = ' ';
            length += 1;
        }
        _ = Event.parse(buffer[0..length]) catch continue;
    }
}
