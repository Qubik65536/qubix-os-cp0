//! The apps for a time of the year. Home shows each on a page of its own, between its first and its last day. All year
//! they are in All Apps and in Search, which open them as any app.
//!
//! QUBIX_SEASONAL_DATE=2026-12-26 stands in for the date of the device, for tests and to look at the page at any time.

const std = @import("std");
const Date = @import("kit").Date;

/// A day of any year.
const Day = struct {
    month: u8,
    day: u8,

    /// Later days have larger numbers.
    fn number(self: Day) u16 {
        return @as(u16, self.month) * 32 + self.day;
    }
};

/// Some days of every year, the first and the last included. They may go over New Year.
pub const Season = struct {
    first: Day,
    last: Day,

    pub fn has(self: Season, date: Date) bool {
        const day = (Day{ .month = date.month, .day = date.day }).number();
        const has_begun = day >= self.first.number();
        const goes_on = day <= self.last.number();
        return if (self.first.number() <= self.last.number()) has_begun and goes_on else has_begun or goes_on;
    }
};

pub const christmas: Season = .{ .first = .{ .month = 12, .day = 10 }, .last = .{ .month = 1, .day = 5 } };
pub const new_year: Season = .{ .first = .{ .month = 12, .day = 20 }, .last = .{ .month = 1, .day = 20 } };

/// The date that counts for the seasons: the one of the environment, or else that of the device. Null while the device
/// doesn't know it: a clock that was never set starts on Jan 1, 1970, which would be in both seasons.
pub fn today(stand_in: ?Date, device: Date) ?Date {
    return stand_in orelse if (device.year > 1970) device else null;
}

/// The date in QUBIX_SEASONAL_DATE. One that is no date counts as missing.
pub fn asked(environment: *const std.process.Environ.Map) ?Date {
    const text = environment.get("QUBIX_SEASONAL_DATE") orelse return null;
    return Date.parse(text) catch {
        std.log.info("QUBIX_SEASONAL_DATE is a date such as 2026-12-26, not {s}", .{text});
        return null;
    };
}

test "each season has its first and its last day, over New Year" {
    for ([_]struct { []const u8, bool, bool }{
        .{ "2026-12-09", false, false },
        .{ "2026-12-10", true, false },
        .{ "2026-12-19", true, false },
        .{ "2026-12-20", true, true },
        .{ "2026-12-31", true, true },
        .{ "2027-01-01", true, true },
        .{ "2027-01-05", true, true },
        .{ "2027-01-06", false, true },
        .{ "2027-01-20", false, true },
        .{ "2027-01-21", false, false },
        .{ "2028-02-29", false, false },
        .{ "2027-06-15", false, false },
        .{ "2027-11-30", false, false },
    }) |case| {
        const date = try Date.parse(case[0]);
        try std.testing.expectEqual(case[1], christmas.has(date));
        try std.testing.expectEqual(case[2], new_year.has(date));
    }
}

test "a season within a year ends with its last day" {
    const summer: Season = .{ .first = .{ .month = 6, .day = 1 }, .last = .{ .month = 8, .day = 31 } };
    for ([_]struct { []const u8, bool }{ .{ "2027-05-31", false }, .{ "2027-06-01", true }, .{ "2027-08-31", true }, .{ "2027-09-01", false } }) |case|
        try std.testing.expectEqual(case[1], summer.has(try Date.parse(case[0])));
}

test "the environment's date comes first, and an unset clock is no date" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    const device = try Date.parse("2026-07-01");
    try std.testing.expectEqual(device, today(asked(&environment), device).?);
    try std.testing.expectEqual(null, today(asked(&environment), .{}));
    try environment.put("QUBIX_SEASONAL_DATE", "2026-12-24");
    try std.testing.expectEqual(try Date.parse("2026-12-24"), today(asked(&environment), device).?);
    for ([_][]const u8{ "", "Christmas", "2026-13-01", "2026-02-30", "2029-1_2-22", "2029-12-2_2", "+2029-12-22", "2029-+12-22" }) |text| {
        try environment.put("QUBIX_SEASONAL_DATE", text);
        try std.testing.expectEqual(device, today(asked(&environment), device).?);
    }
}
