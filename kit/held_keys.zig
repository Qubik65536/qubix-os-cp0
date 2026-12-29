//! Who a held key belongs to. The screen that saw a key go down gets its repeats and its
//! release; a screen or program that didn't see the press gets neither.
//!
//! A change of screen, such as opening a demo, help or a dialog, hands the keys that are down
//! over: their repeats and their release are dropped, so that a held Enter that opened
//! something can't act again in it. The old screen gets their releases at once, if it is still
//! there, to end what they started. A fresh press always goes through, so a release that never
//! came can't swallow the next press.
//!
//! A key can come up with the name of another layer, such as F as Up, when Fn went down after it. Its
//! release then gets the name of its press, so that nothing stays down.

const std = @import("std");
const events = @import("event.zig");
const keyboard = @import("keyboard.zig");
const limits = @import("limits.zig");

const Key = events.Key;
const KeyEvent = events.KeyEvent;

/// Whether two keys are the same key of the keyboard. A letter may go down with Shift and come
/// up without it.
pub fn sameKey(a: Key, b: Key) bool {
    return switch (a) {
        .named => |named| b == .named and b.named == named,
        .character => |character| b == .character and std.ascii.toLower(b.character) == std.ascii.toLower(character),
    };
}

/// The releases of the keys that were handed over, for the screen that had them.
pub const Releases = struct {
    events: [HeldKeys.capacity]KeyEvent = undefined,
    count: usize = 0,

    pub fn all(self: *const Releases) []const KeyEvent {
        return self.events[0..self.count];
    }
};

pub const HeldKeys = struct {
    /// More keys than the keyboard can hold down at once.
    pub const capacity = 8;

    held: [capacity]?Held = @splat(null),
    /// Counts presses, so that the oldest can make room.
    presses: u32 = 0,

    const Held = struct {
        press: KeyEvent,
        /// It went down on a screen that has gone, so its repeats and release are dropped.
        handed_over: bool = false,
        /// It went down while the count of Turn Off covered the app, which took it with `coveredKey`. See app.zig.
        covered: bool = false,
        order: u32 = 0,
    };

    fn find(self: *HeldKeys, key: Key) ?*?Held {
        for (&self.held) |*slot| if (slot.*) |held| if (sameKey(held.press.key, key)) return slot;
        return null;
    }

    /// The key that comes up: one with this name, or else one that has it on another layer.
    fn findReleased(self: *HeldKeys, key: Key) ?*?Held {
        if (self.find(key)) |slot| return slot;
        for (&self.held) |*slot| if (slot.*) |held| if (keyboard.isSamePlace(held.press.key, key)) return slot;
        return null;
    }

    /// Room for a press. When every key seems down, releases went missing: the oldest key that
    /// was handed over makes room, or else the oldest key.
    fn free(self: *HeldKeys) *?Held {
        for (&self.held) |*slot| if (slot.* == null) return slot;
        limits.reach(.held_keys, capacity, "HeldKeys");
        var oldest = &self.held[0];
        for (&self.held) |*slot| {
            const held = slot.*.?;
            const current = oldest.*.?;
            if (held.handed_over != current.handed_over) {
                if (held.handed_over) oldest = slot;
            } else if (held.order < current.order) oldest = slot;
        }
        return oldest;
    }

    /// Whether a key went down behind the count, and its repeats and its release go where its press went.
    pub fn isCovered(self: *HeldKeys, key: Key) bool {
        const slot = self.find(key) orelse return false;
        return slot.*.?.covered;
    }

    /// Follows a key that the app took behind the count.
    pub fn cover(self: *HeldKeys, event: KeyEvent) void {
        _ = self.filter(event);
        if (event.phase() == .press) if (self.find(event.key)) |slot| {
            slot.*.?.covered = true;
        };
    }

    /// Treats an Esc or Tab that is down as one that went down behind the count: its release still ends the hold, and is no tap.
    pub fn coverHolds(self: *HeldKeys) void {
        for (&self.held) |*slot| if (slot.*) |*held| {
            if (!held.handed_over and (held.press.is(.esc) or held.press.is(.tab))) held.covered = true;
        };
    }

    /// The event, or null when it is a repeat or a release that doesn't belong here.
    pub fn filter(self: *HeldKeys, event: KeyEvent) ?KeyEvent {
        switch (event.phase()) {
            .press => {
                const slot = self.find(event.key) orelse self.free();
                self.presses +%= 1;
                slot.* = .{ .press = event, .order = self.presses };
                return event;
            },
            .repeat => {
                const slot = self.find(event.key) orelse return null;
                return if (slot.*.?.handed_over) null else event;
            },
            .release => {
                const slot = self.findReleased(event.key) orelse return null;
                defer slot.* = null;
                const held = slot.*.?;
                if (held.handed_over) return null;
                if (sameKey(held.press.key, event.key)) return event;
                var release = held.press;
                release.down = false;
                return release;
            },
        }
    }

    /// Whether a key went down here and is still down.
    pub fn isDown(self: *HeldKeys, key: Key) bool {
        const slot = self.find(key) orelse return false;
        return !slot.*.?.handed_over;
    }

    /// Hands the keys that are down to the next screen: their repeats and their release are
    /// dropped. Returns their releases, for the screen that had them if it is still there. No screen had
    /// a key that went down behind the count, so that one stays as it is.
    pub fn handOver(self: *HeldKeys) Releases {
        var releases: Releases = .{};
        for (&self.held) |*slot| if (slot.*) |*held| if (!held.handed_over and !held.covered) {
            held.handed_over = true;
            var release = held.press;
            release.down = false;
            releases.events[releases.count] = release;
            releases.count += 1;
        };
        return releases;
    }

    /// Forgets every key, such as when the app leaves the front: what comes up later went down
    /// somewhere else.
    pub fn forget(self: *HeldKeys) void {
        self.held = @splat(null);
    }
};

fn typed(character: u8, phase: KeyEvent.Phase) KeyEvent {
    return .{ .key = .{ .character = character }, .down = phase != .release, .repeat = phase == .repeat };
}

fn pressed(name: events.NamedKey, phase: KeyEvent.Phase) KeyEvent {
    return .{ .key = .{ .named = name }, .down = phase != .release, .repeat = phase == .repeat };
}

test "a key's repeats and release come only after its press" {
    var held: HeldKeys = .{};
    try std.testing.expectEqual(null, held.filter(typed('a', .repeat)));
    try std.testing.expectEqual(null, held.filter(typed('a', .release)));
    try std.testing.expect(held.filter(typed('a', .press)) != null);
    try std.testing.expect(held.isDown(.{ .character = 'a' }));
    try std.testing.expect(held.filter(typed('a', .repeat)) != null);
    try std.testing.expect(held.filter(typed('a', .release)) != null);
    try std.testing.expect(!held.isDown(.{ .character = 'a' }));
    try std.testing.expectEqual(null, held.filter(typed('a', .release)));
}

test "a key held across a change of screen is dropped until it comes up" {
    var held: HeldKeys = .{};
    _ = held.filter(pressed(.enter, .press));
    const releases = held.handOver();
    try std.testing.expectEqual(1, releases.all().len);
    try std.testing.expect(releases.all()[0].is(.enter) and !releases.all()[0].down);
    try std.testing.expectEqual(null, held.filter(pressed(.enter, .repeat)));
    try std.testing.expectEqual(null, held.filter(pressed(.enter, .release)));
    // Handed over once: a second change has nothing more to give.
    try std.testing.expectEqual(0, held.handOver().all().len);
    try std.testing.expect(held.filter(pressed(.enter, .press)) != null);
    try std.testing.expect(held.filter(pressed(.enter, .repeat)) != null);
}

test "a key taken behind the count stays with who took it, also across a change of screen" {
    var held: HeldKeys = .{};
    _ = held.filter(pressed(.space, .press));
    held.cover(pressed(.tab, .press));
    try std.testing.expect(held.isCovered(.{ .named = .tab }) and !held.isCovered(.{ .named = .space }));
    try std.testing.expectEqual(1, held.handOver().all().len);
    held.cover(pressed(.tab, .repeat));
    try std.testing.expect(held.isCovered(.{ .named = .tab }));
    held.cover(pressed(.tab, .release));
    try std.testing.expect(!held.isCovered(.{ .named = .tab }));
    // The next press is an ordinary one.
    held.cover(pressed(.tab, .press));
    _ = held.filter(pressed(.tab, .press));
    try std.testing.expect(!held.isCovered(.{ .named = .tab }));
}

test "an Esc or Tab that is down can go on as if it went down behind the count, and other keys are handed over" {
    var held: HeldKeys = .{};
    _ = held.filter(pressed(.tab, .press));
    _ = held.filter(typed('a', .press));
    held.coverHolds();
    try std.testing.expect(held.isCovered(.{ .named = .tab }) and !held.isCovered(.{ .character = 'a' }));
    const releases = held.handOver();
    try std.testing.expectEqual(1, releases.all().len);
    try std.testing.expectEqual('a', releases.all()[0].key.character);
    held.cover(pressed(.tab, .release));
    try std.testing.expect(!held.isCovered(.{ .named = .tab }));
}

test "a fresh press goes through even when the release of the last one never came" {
    var held: HeldKeys = .{};
    _ = held.filter(pressed(.space, .press));
    _ = held.handOver();
    // The release was lost: the next press is still a press, and its repeats are its own.
    try std.testing.expect(held.filter(pressed(.space, .press)) != null);
    try std.testing.expect(held.filter(pressed(.space, .repeat)) != null);
    try std.testing.expect(held.filter(pressed(.space, .release)) != null);
}

test "a letter that went down with Shift comes up without it" {
    var held: HeldKeys = .{};
    _ = held.filter(.{ .key = .{ .character = 'A' }, .down = true, .shift = true });
    try std.testing.expect(held.filter(typed('a', .release)) != null);
    // Ctrl may come up first, too.
    _ = held.filter(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    try std.testing.expect(held.filter(pressed(.space, .repeat)) != null);
    try std.testing.expectEqual(1, held.handOver().all().len);
}

test "a key that comes up on another layer comes up as it went down" {
    var held: HeldKeys = .{};
    _ = held.filter(typed('f', .press));
    const release = held.filter(pressed(.up, .release)).?;
    try std.testing.expect(!release.down and release.key.character == 'f');
    try std.testing.expect(!held.isDown(.{ .character = 'f' }));
    // Of two keys, such as F and an arrow of a PC keyboard, the one with the name itself comes up.
    _ = held.filter(typed('f', .press));
    _ = held.filter(pressed(.up, .press));
    try std.testing.expect(held.filter(pressed(.up, .release)).?.is(.up));
    try std.testing.expect(held.isDown(.{ .character = 'f' }));
    // A key that was handed over is dropped under each of its names, and so is one that never went down.
    _ = held.handOver();
    try std.testing.expectEqual(null, held.filter(pressed(.up, .release)));
    try std.testing.expectEqual(null, held.filter(pressed(.up, .release)));
}

test "forgetting drops every key, and more keys than fit keep the newest" {
    var held: HeldKeys = .{};
    _ = held.filter(pressed(.enter, .press));
    _ = held.handOver();
    _ = held.filter(pressed(.space, .press));
    for ("abcdefghij") |character| _ = held.filter(typed(character, .press));
    try std.testing.expect(held.isDown(.{ .character = 'j' }));
    // The keys handed over made room first, then the oldest.
    try std.testing.expect(!held.isDown(.{ .named = .space }) and !held.isDown(.{ .character = 'a' }));
    try std.testing.expect(held.isDown(.{ .character = 'c' }));
    held.forget();
    try std.testing.expectEqual(null, held.filter(typed('j', .release)));
    try std.testing.expectEqual(0, held.handOver().all().len);
}
