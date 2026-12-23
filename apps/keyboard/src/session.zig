//! A session with a connected computer: the five modes and the Modes list. It decides what the
//! computer gets for each key. Drawing is in draw.zig.

const std = @import("std");
const kit = @import("kit");
const hid = @import("hid.zig");
const keys = @import("keys.zig");
const macros = @import("macros.zig");
const profiles = @import("profile.zig");
const Mouse = @import("mouse.zig").Mouse;
const mouse_step_ms = @import("mouse.zig").step_ms;
const Output = @import("output.zig").Output;
const Slides = @import("slides.zig").Slides;

const Press = keys.Press;

pub const Mode = enum {
    type,
    mouse,
    media,
    slides,
    macros,

    pub fn label(self: Mode) []const u8 {
        return switch (self) {
            .type => "Type",
            .mouse => "Mouse",
            .media => "Media",
            .slides => "Slides",
            .macros => "Macros",
        };
    }

    pub fn summary(self: Mode) []const u8 {
        return switch (self) {
            .type => "Keys & Shortcuts",
            .mouse => "Move & Click",
            .media => "Play & Volume",
            .slides => "Present & Blank",
            .macros => "Saved Actions",
        };
    }

    pub fn title(self: Mode) []const u8 {
        return switch (self) {
            inline else => |mode| "Keyboard / " ++ comptime mode.label(),
        };
    }
};

pub const Effect = union(enum) {
    none,
    /// The screen changed: keys still down belong to the old one.
    changed,
    /// Back to Devices.
    leave,
    /// Opens the macro form on a new macro, or on the one at this place of its kind.
    edit: struct { kind: macros.Kind, nth: ?usize },
};

/// The example of the system's tour that this app reports done; see kit/example.zig.
pub const example_name = "keyboard-mouse";

/// Esc or Tab, released before they count as held.
pub const Tap = enum { esc, tab };

/// How long each character of a text macro takes: 40 a second.
pub const character_ms = 25;

/// A key of Type that the computer holds down.
const Held = struct { key: keys.Key, usage: u8, modifiers: hid.Modifiers };

/// Whether two events are of one key. A letter that went down with Shift comes up without it
/// when Shift came up first.
fn isSameKey(one: keys.Key, other: keys.Key) bool {
    if (one == .character and other == .character)
        return std.ascii.toLower(one.character) == std.ascii.toLower(other.character);
    return std.meta.eql(one, other);
}

/// Room for the names of a few characters that can't be typed, such as six Chinese ones.
pub const missing_size = 20;

/// Text on its way, one character at a time. It is a copy, so editing can't change it.
pub const Typing = struct {
    text: [macros.max_text]u8 = undefined,
    len: usize = 0,
    at: usize = 0,
    pending_ms: u32 = 0,

    /// Characters sent, and those that a US keyboard can send at all, for the progress the screen
    /// shows. A skipped one must not count as typed.
    pub fn progress(self: *const Typing) [2]usize {
        return .{ profiles.typedCount(self.text[0..self.at]), profiles.typedCount(self.text[0..self.len]) };
    }
};

fn characterCount(text: []const u8) usize {
    var count: usize = 0;
    for (text) |byte| count += @intFromBool(byte & 0xC0 != 0x80);
    return count;
}

pub const ModesList = struct {
    selected: Mode,
    previous: Mode,
};

/// The media keys of the Fn layer, as they arrive from Fn+Q to Fn+D.
fn namedMedia(press: Press) ?hid.Media {
    if (press.key != .named) return null;
    return switch (press.key.named) {
        .play => .play_pause,
        .previous => .previous,
        .next => .next,
        .mute => .mute,
        .quieter => .quieter,
        .louder => .louder,
        else => null,
    };
}

/// The media keys of the printed rows, Q W E above A S D, with or without Fn.
fn mediaKey(press: Press) ?hid.Media {
    if (press.key == .named) return namedMedia(press);
    return switch (press.letter() orelse return null) {
        'q' => .play_pause,
        'w' => .previous,
        'e' => .next,
        'a' => .mute,
        's' => .quieter,
        'd' => .louder,
        else => null,
    };
}

/// The usage and modifiers that a key of Type sends, or none for keys that stay here. Shift
/// goes with every key, as on the device: Shift+1 sends Shift+1, and the computer types !.
fn typeStroke(press: Press) ?profiles.Stroke {
    const base: hid.Modifiers = .{ .ctrl = press.ctrl, .alt = press.alt, .shift = press.shift };
    const found: profiles.Stroke = switch (press.key) {
        .character => |character| profiles.stroke(character) orelse return null,
        .named => |named| .{ .usage = profiles.namedUsage(named) orelse return null },
    };
    return .{ .usage = found.usage, .modifiers = base.with(found.modifiers) };
}

/// Moves a selection one step up or down within count places.
fn moved(selected: usize, count: usize, press: Press) usize {
    if (count == 0) return 0;
    if (press.isLetter('f') or press.is(.up)) return selected -| 1;
    if (press.isLetter('x') or press.is(.down)) return @min(selected + 1, count - 1);
    return selected;
}

fn typeNext(out: *Output, typing: *Typing) void {
    while (typing.at < typing.len) {
        const character = typing.text[typing.at];
        typing.at += 1;
        // A character that a US layout lacks, such as Chinese, is skipped.
        const found = profiles.stroke(character) orelse continue;
        out.tapKeys(.{ .modifiers = found.modifiers, .keys = .{ found.usage, 0, 0, 0, 0, 0 } });
        return;
    }
}

pub const Session = struct {
    mode: Mode = .type,
    modes: ?ModesList = null,
    profile: profiles.Profile = .linux,
    held: [6]Held = undefined,
    held_count: usize = 0,
    /// What was sent last, for the status line of Type and Macros.
    status_buffer: [64]u8 = undefined,
    status_len: usize = 0,
    mouse: Mouse = .{},
    media_last: ?hid.Media = null,
    slides: Slides = .{},
    tab: macros.Kind = .shortcut,
    /// Each tab keeps its own selection.
    selection: [2]usize = .{ 0, 0 },
    typing: ?Typing = null,
    /// Macros shows the status instead of the preview, until the next key.
    show_status: bool = false,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

    pub fn status(self: *const Session) []const u8 {
        return self.status_buffer[0..self.status_len];
    }

    fn setStatus(self: *Session, comptime format: []const u8, arguments: anytype) void {
        const written = std.fmt.bufPrint(&self.status_buffer, format, arguments) catch self.status_buffer[0..0];
        self.status_len = written.len;
    }

    pub fn selected(self: *const Session) usize {
        return self.selection[@backingInt(self.tab)];
    }

    /// Keeps each selection inside its list, such as after a macro was added.
    pub fn clampSelection(self: *Session, library: *const macros.Library) void {
        for (std.enums.values(macros.Kind)) |kind| {
            const count = library.countOf(kind);
            const slot = &self.selection[@backingInt(kind)];
            slot.* = if (count == 0) 0 else @min(slot.*, count - 1);
        }
    }

    fn heldReport(self: *const Session) hid.KeyboardReport {
        var report: hid.KeyboardReport = .{};
        for (self.held[0..self.held_count], 0..) |held, index| {
            report.keys[index] = held.usage;
            report.modifiers = report.modifiers.with(held.modifiers);
        }
        return report;
    }

    /// Taps a key while the held ones stay down.
    fn tapOver(self: *Session, out: *Output, usage: u8, modifiers: hid.Modifiers) void {
        var report = self.heldReport();
        report.modifiers = report.modifiers.with(modifiers);
        if (self.held_count < report.keys.len) report.keys[self.held_count] = usage;
        out.send(.{ .keyboard = report });
        out.send(.{ .keyboard = self.heldReport() });
    }

    /// Says what the computer got. A character alone shows as itself, even when it needs Shift,
    /// such as A or !.
    fn describe(self: *Session, press: Press, modifiers: hid.Modifiers) void {
        var buffer: [40]u8 = undefined;
        const text = switch (press.key) {
            .character => |character| if (modifiers.isEmpty() or std.meta.eql(modifiers, profiles.stroke(character).?.modifiers))
                std.fmt.bufPrint(&buffer, "{c}", .{character}) catch ""
            else
                (profiles.Shortcut{ .modifiers = modifiers, .key = .{ .character = character } }).label(self.profile, &buffer),
            .named => |named| if (profiles.Special.fromNamed(named)) |special|
                (profiles.Shortcut{ .modifiers = modifiers, .key = .{ .special = special } }).label(self.profile, &buffer)
            else
                @tagName(named),
        };
        self.setStatus("Sent {s}", .{text});
    }

    fn typeKey(self: *Session, out: *Output, press: Press) void {
        if (press.function) {
            if (press.is(.esc) and press.isNew()) {
                self.tapOver(out, hid.usage.esc, .{ .shift = press.shift });
                self.setStatus("Sent {s}Esc", .{if (press.shift) "Shift+" else ""});
            }
            return;
        }
        if (!press.down) {
            for (self.held[0..self.held_count], 0..) |held, index| {
                if (!isSameKey(held.key, press.key)) continue;
                std.mem.copyForwards(Held, self.held[index .. self.held_count - 1], self.held[index + 1 .. self.held_count]);
                self.held_count -= 1;
                out.send(.{ .keyboard = self.heldReport() });
                return;
            }
            return;
        }
        if (namedMedia(press)) |media| {
            if (!press.repeat or media == .quieter or media == .louder) out.tapMedia(media);
            self.setStatus("Sent {s}", .{media.label()});
            return;
        }
        // The computer repeats a held key by itself.
        if (press.repeat or self.held_count == self.held.len) return;
        const found = typeStroke(press) orelse return;
        self.held[self.held_count] = .{ .key = press.key, .usage = found.usage, .modifiers = found.modifiers };
        self.held_count += 1;
        out.send(.{ .keyboard = self.heldReport() });
        self.describe(press, found.modifiers);
    }

    fn mediaPress(self: *Session, out: *Output, press: Press) void {
        if (!press.down) return;
        const media = mediaKey(press) orelse return;
        // Only quieter and louder repeat while held.
        if (press.repeat and media != .quieter and media != .louder) return;
        out.tapMedia(media);
        self.media_last = media;
    }

    fn sendMacro(self: *Session, out: *Output, library: *const macros.Library) void {
        const macro = library.get(self.tab, self.selected()) orelse return;
        switch (macro.kind) {
            .shortcut => {
                const report = macro.shortcut.press() orelse return;
                out.tapKeys(report);
                var buffer: [40]u8 = undefined;
                self.setStatus("Sent {s}", .{macro.shortcut.label(self.profile, &buffer)});
                self.show_status = true;
            },
            .text => {
                var typing: Typing = .{ .len = macro.text().len };
                @memcpy(typing.text[0..typing.len], macro.text());
                self.typing = typing;
                self.setStatus("Typing {s}", .{macro.name()});
            },
        }
    }

    fn macrosPress(self: *Session, out: *Output, library: *const macros.Library, press: Press) Effect {
        if (self.typing != null or !press.down) return .none;
        self.show_status = false;
        if (press.isLetter('z') and press.isNew()) self.tab = .shortcut;
        if (press.isLetter('c') and press.isNew()) self.tab = .text;
        const slot = &self.selection[@backingInt(self.tab)];
        slot.* = moved(slot.*, library.countOf(self.tab), press);
        if (!press.isNew()) return .none;
        if (press.is(.enter)) self.sendMacro(out, library);
        if (press.isLetter('n')) return .{ .edit = .{ .kind = self.tab, .nth = null } };
        if (press.isLetter('e') and library.get(self.tab, slot.*) != null) return .{ .edit = .{ .kind = self.tab, .nth = slot.* } };
        return .none;
    }

    fn modesPress(self: *Session, press: Press) Effect {
        const list = &(self.modes orelse return .none);
        if (!press.down) return .none;
        const count = std.enums.values(Mode).len;
        list.selected = @fromBackingInt(@intCast(moved(@backingInt(list.selected), count, press)));
        if (!press.isNew()) return .none;
        if (press.character()) |character| if (character >= '1' and character < '1' + count)
            return self.choose(@fromBackingInt(@intCast(character - '1')));
        if (press.is(.enter)) return self.choose(list.selected);
        return .none;
    }

    /// Modes switched from typing to the mouse. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Session) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    fn choose(self: *Session, mode: Mode) Effect {
        if (self.modes) |list| if (list.previous == .type and mode == .mouse) self.reachExample();
        self.modes = null;
        self.mode = mode;
        return .changed;
    }

    /// Lets go of everything and stops what is under way: Modes, leaving, losing focus.
    pub fn interrupt(self: *Session, out: *Output) void {
        self.held_count = 0;
        self.typing = null;
        self.mouse.release(out);
        out.releaseAll();
    }

    /// The connection is gone: nothing can be sent, and nothing may wait for the next one.
    pub fn lose(self: *Session) void {
        self.held_count = 0;
        self.typing = null;
        self.mouse = .{};
        self.modes = null;
    }

    /// Says what the computer got, and names what it didn't get.
    fn finishTyping(self: *Session, typing: *const Typing) void {
        const text = typing.text[0..typing.len];
        const length = profiles.typedCount(text);
        var buffer: [missing_size]u8 = undefined;
        const missing = profiles.missingIn(text, &buffer);
        if (missing.len > 0)
            self.setStatus("Typed {d} of {d}, without {s}.", .{ length, characterCount(text), missing })
        else
            self.setStatus("Typed {d} {s}", .{ length, if (length == 1) "Character" else "Characters" });
        self.typing = null;
        self.show_status = true;
    }

    pub fn stopTyping(self: *Session, out: *Output) void {
        const typing = self.typing orelse return;
        self.typing = null;
        out.releaseAll();
        const done, const total = typing.progress();
        self.setStatus("Stopped at {d}/{d}", .{ done, total });
        self.show_status = true;
    }

    pub fn openModes(self: *Session, out: *Output) Effect {
        self.interrupt(out);
        self.modes = .{ .selected = self.mode, .previous = self.mode };
        return .changed;
    }

    pub fn handle(self: *Session, out: *Output, library: *const macros.Library, press: Press) Effect {
        if (press.function and press.is(.space)) {
            if (!press.isNew() or self.modes != null) return .none;
            return self.openModes(out);
        }
        if (self.modes != null) return self.modesPress(press);
        switch (self.mode) {
            .type => self.typeKey(out, press),
            .mouse => _ = self.mouse.handle(out, press),
            .media => self.mediaPress(out, press),
            .slides => self.slides.handle(out, press),
            .macros => return self.macrosPress(out, library, press),
        }
        return .none;
    }

    /// A tap of Esc or Tab; `shift` says whether Shift was down when it went down.
    pub fn tap(self: *Session, out: *Output, which: Tap, shift: bool) Effect {
        if (self.modes) |list| {
            if (which != .esc) return .none;
            return self.choose(list.previous);
        }
        switch (which) {
            .esc => return .leave,
            .tab => if (self.mode == .type) {
                self.tapOver(out, hid.usage.tab, .{ .shift = shift });
                self.setStatus("Sent {s}Tab", .{if (shift) "Shift+" else ""});
            },
        }
        return .none;
    }

    pub fn tick(self: *Session, out: *Output, elapsed_ms: u32) void {
        self.slides.tick(elapsed_ms);
        if (self.modes != null) return;
        if (self.mode == .mouse) self.mouse.tick(out, elapsed_ms);
        if (self.typing) |*typing| {
            typing.pending_ms +|= elapsed_ms;
            while (typing.pending_ms >= character_ms and typing.at < typing.len) {
                typing.pending_ms -= character_ms;
                typeNext(out, typing);
            }
            if (typing.at >= typing.len) {
                self.finishTyping(typing);
            }
        }
    }

    pub fn tickInterval(self: *const Session) ?u32 {
        var interval: ?u32 = self.slides.tickInterval();
        if (self.modes != null) return interval;
        if (self.typing != null) interval = @min(interval orelse character_ms, character_ms);
        if (self.mode == .mouse and self.mouse.isMoving()) interval = @min(interval orelse mouse_step_ms, mouse_step_ms);
        return interval;
    }
};
