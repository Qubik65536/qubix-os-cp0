//! The rules of a low battery: a reminder, a warning that stays, and a count after which the system turns the device off.
//!
//! The system follows them for whatever is in front (see device_controls.zig), and the runtime of the app in front shows what they say.

const std = @import("std");
const events = @import("event.zig");

/// From this charge down, in percent, a reminder comes once.
pub const reminder_from = 20;
/// Above this the reminder can come, and below it the warnings are for good.
const between = 5;
/// From this charge down the device turns off.
pub const empty_from = 3;
/// How long the count is.
pub const count_ms = 15_000;

/// Whether a charge read just now still says that the battery is empty.
pub fn isEmpty(percent: u8, on_charger: bool) bool {
    return !on_charger and percent <= empty_from;
}

pub const Watch = struct {
    warning: events.LowBattery = .none,
    /// The reminder has come, and comes again only after the charger or a fuller battery.
    was_reminded: bool = false,
    /// When the count began.
    counts_from: i64 = 0,
    /// The system was told that the count is over. It is told once.
    is_told: bool = false,

    /// Takes the state of the battery, and returns what to show now.
    pub fn follow(self: *Watch, percent: u8, on_charger: bool, now_ms: i64) events.LowBattery {
        if (on_charger or percent > reminder_from or percent == between) {
            self.* = .{};
        } else if (percent > between) {
            const shows = !self.was_reminded or self.warning == .reminder;
            self.* = .{ .warning = if (shows) .{ .reminder = percent } else .none, .was_reminded = true };
        } else if (percent > empty_from) {
            self.* = .{ .warning = .low };
        } else {
            if (self.warning != .count and !self.is_told) self.counts_from = now_ms;
            self.was_reminded = false;
            const left_ms = std.math.clamp(self.counts_from + count_ms - now_ms, 0, count_ms);
            // A device that is still on after it was turned off says why, and the warning goes on.
            self.warning = if (self.is_told) .low else .{ .count = @intCast(std.math.divCeil(i64, left_ms, 1000) catch unreachable) };
        }
        return self.warning;
    }

    /// Enter closes the reminder.
    pub fn dismiss(self: *Watch) void {
        if (self.warning == .reminder) self.warning = .none;
    }

    /// Whether the count has reached its end.
    pub fn isOver(self: *const Watch) bool {
        return self.warning == .count and self.warning.count == 0;
    }

    /// The system turns the device off now.
    pub fn told(self: *Watch) void {
        self.is_told = true;
        self.warning = .low;
    }

    /// The last reading was wrong, or there is none: the count starts over if the next one is low again.
    pub fn doubt(self: *Watch) void {
        self.* = .{};
    }
};

test "the reminder comes once, until the charger or a fuller battery" {
    var watch: Watch = .{};
    try std.testing.expectEqual(events.LowBattery.none, watch.follow(21, false, 0));
    try std.testing.expectEqual(events.LowBattery{ .reminder = 20 }, watch.follow(20, false, 0));
    try std.testing.expectEqual(events.LowBattery{ .reminder = 19 }, watch.follow(19, false, 0));
    watch.dismiss();
    for ([_]u8{ 19, 12, 6 }) |percent| try std.testing.expectEqual(events.LowBattery.none, watch.follow(percent, false, 0));
    try std.testing.expectEqual(events.LowBattery.none, watch.follow(6, true, 0));
    try std.testing.expectEqual(events.LowBattery{ .reminder = 6 }, watch.follow(6, false, 0));
    // An open reminder goes by itself on the charger.
    try std.testing.expectEqual(events.LowBattery.none, watch.follow(6, true, 0));
}

test "every charge has its warning, and none on the charger" {
    for (0..101) |charge| {
        const percent: u8 = @intCast(charge);
        var watch: Watch = .{};
        const wanted: events.LowBattery = switch (percent) {
            0...3 => .{ .count = 15 },
            4 => .low,
            6...20 => .{ .reminder = percent },
            else => .none,
        };
        try std.testing.expectEqual(wanted, watch.follow(percent, false, 1000));
        try std.testing.expectEqual(events.LowBattery.none, watch.follow(percent, true, 1000));
        try std.testing.expectEqual(!watch.isOver() and percent <= 3, isEmpty(percent, false));
        try std.testing.expect(!isEmpty(percent, true));
    }
}

test "the count takes 15 seconds, and the charger or a better reading ends it" {
    var watch: Watch = .{};
    try std.testing.expectEqual(events.LowBattery{ .count = 15 }, watch.follow(3, false, 5000));
    try std.testing.expectEqual(events.LowBattery{ .count = 1 }, watch.follow(2, false, 19_999));
    try std.testing.expect(!watch.isOver());
    _ = watch.follow(2, false, 20_000);
    try std.testing.expect(watch.isOver());
    for ([_]struct { u8, bool }{ .{ 3, true }, .{ 4, false } }) |better| {
        _ = watch.follow(better[0], better[1], 20_000);
        try std.testing.expect(!watch.isOver());
        // It starts from the beginning.
        try std.testing.expectEqual(events.LowBattery{ .count = 15 }, watch.follow(3, false, 21_000));
        _ = watch.follow(3, false, 36_000);
        try std.testing.expect(watch.isOver());
    }
    watch.doubt();
    try std.testing.expectEqual(events.LowBattery{ .count = 15 }, watch.follow(3, false, 40_000));
}

test "the system is told once, until the battery was better" {
    var watch: Watch = .{};
    _ = watch.follow(3, false, 0);
    _ = watch.follow(3, false, count_ms);
    watch.told();
    for ([_]u8{ 3, 2, 0 }) |percent| {
        try std.testing.expectEqual(events.LowBattery.low, watch.follow(percent, false, 10 * count_ms));
        try std.testing.expect(!watch.isOver());
    }
    _ = watch.follow(3, true, 0);
    try std.testing.expectEqual(events.LowBattery{ .count = 15 }, watch.follow(3, false, 0));
}
