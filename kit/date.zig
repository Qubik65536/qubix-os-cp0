//! Dates, written as "Dec 18, 2026".

const std = @import("std");

const months = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
const weekdays = [_][]const u8{ "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" };

/// The years that a date has here. The last one is the last with four digits.
const first_year = 1970;
const last_year = 9999;

fn daysInMonth(year: u16, month: u8) u8 {
    return std.time.epoch.getDaysInMonth(year, @fromBackingInt(@intCast(month)));
}

/// Reads a number of digits alone. The reader of Zig also takes a sign, and underscores between the digits.
pub fn parseDigits(comptime T: type, text: []const u8) !T {
    for (text) |character| if (!std.ascii.isDigit(character)) return error.InvalidCharacter;
    return std.fmt.parseInt(T, text, 10);
}

/// A day from Jan 1, 1970 to Dec 31, 9999. What falls outside, or is no day at all, counts as the
/// nearest one that is, so that every date can be printed.
pub const Date = struct {
    year: u16 = 1970,
    month: u8 = 1,
    day: u8 = 1,

    /// Dec 31, 9999, in days after Jan 1, 1970.
    pub const last_day = 2_932_896;

    /// Parses 2026-12-18. A day that no calendar has, such as 2026-02-30, is an error.
    pub fn parse(text: []const u8) !Date {
        var parts = std.mem.splitScalar(u8, text, '-');
        const date: Date = .{
            .year = parseDigits(u16, parts.first()) catch return error.InvalidDate,
            .month = parseDigits(u8, parts.next() orelse "") catch return error.InvalidDate,
            .day = parseDigits(u8, parts.next() orelse "") catch return error.InvalidDate,
        };
        if (parts.next() != null or date.year < first_year or date.year > last_year) return error.InvalidDate;
        if (date.month < 1 or date.month > 12) return error.InvalidDate;
        if (date.day < 1 or date.day > daysInMonth(date.year, date.month)) return error.InvalidDate;
        return date;
    }

    /// This date, or the nearest one when its numbers are no day, as in a record of zeros from C.
    pub fn nearest(self: Date) Date {
        const year = std.math.clamp(self.year, first_year, last_year);
        const month = std.math.clamp(self.month, 1, 12);
        return .{ .year = year, .month = month, .day = std.math.clamp(self.day, 1, daysInMonth(year, month)) };
    }

    /// The date some days after Jan 1, 1970. After `last_day` it stays Dec 31, 9999.
    pub fn fromDays(days: u47) Date {
        const year_day = (std.time.epoch.EpochDay{ .day = @min(days, last_day) }).calculateYearDay();
        const month_day = year_day.calculateMonthDay();
        return .{ .year = year_day.year, .month = month_day.month.numeric(), .day = @as(u8, month_day.day_index) + 1 };
    }

    pub fn weekday(self: Date) []const u8 {
        // Sakamoto's method: each month shifts the weekday by a fixed amount, and January and
        // February count to the year before.
        const shifts = [_]u32{ 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 };
        const date = self.nearest();
        const year: u32 = if (date.month < 3) date.year - 1 else date.year;
        return weekdays[(year + year / 4 - year / 100 + year / 400 + shifts[date.month - 1] + date.day) % 7];
    }

    pub fn print(self: Date, buffer: *[12]u8) []const u8 {
        const date = self.nearest();
        return std.fmt.bufPrint(buffer, "{s} {d}, {d}", .{ months[date.month - 1], date.day, date.year }) catch unreachable;
    }
};

test "a date is parsed and written" {
    const date = try Date.parse("2026-12-18");
    var buffer: [12]u8 = undefined;
    try std.testing.expectEqualStrings("Dec 18, 2026", date.print(&buffer));
    for ([_][]const u8{ "", "2026", "2026-13-01", "2026-00-01", "2026-12-32", "2026-12-18-1", "a-b-c", "2026-12-", "2026--18" }) |text| {
        try std.testing.expectError(error.InvalidDate, Date.parse(text));
    }
}

test "a date has digits alone, with or without zeros in front" {
    for ([_][]const u8{ "2029-1_2-22", "2029-12-2_2", "20_29-12-22", "+2029-12-22", "2029-+12-22", "2029-12-+22", " 2029-12-22", "2029-12-22 " }) |text| {
        try std.testing.expectError(error.InvalidDate, Date.parse(text));
    }
    try std.testing.expectEqual(Date{ .year = 2029, .month = 1, .day = 2 }, try Date.parse("2029-1-2"));
}

test "a day that its month doesn't have is no date" {
    for ([_][]const u8{ "2026-02-28", "2028-02-29", "2000-02-29", "2026-04-30", "2026-12-31" }) |text| _ = try Date.parse(text);
    for ([_][]const u8{ "2026-02-29", "2026-02-30", "2028-02-30", "2100-02-29", "2026-04-31", "2026-06-31", "2026-09-31", "2026-11-31" }) |text| {
        try std.testing.expectError(error.InvalidDate, Date.parse(text));
    }
}

test "weekdays" {
    try std.testing.expectEqualStrings("Friday", (try Date.parse("2026-12-18")).weekday());
    try std.testing.expectEqualStrings("Thursday", (Date{}).weekday());
    try std.testing.expectEqualStrings("Tuesday", (try Date.parse("2028-02-29")).weekday());
}

test "days since 1970" {
    try std.testing.expectEqual(Date{}, Date.fromDays(0));
    try std.testing.expectEqual(try Date.parse("2000-02-29"), Date.fromDays(11016));
}

test "the first and the last day, and what is outside of them, can be printed" {
    var buffer: [12]u8 = undefined;
    const last: Date = .{ .year = 9999, .month = 12, .day = 31 };
    try std.testing.expectEqual(last, Date.fromDays(Date.last_day));
    try std.testing.expectEqualStrings("Dec 31, 9999", last.print(&buffer));
    try std.testing.expectEqualStrings("Friday", last.weekday());
    for ([_]u47{ Date.last_day + 1, 2_932_906, std.math.maxInt(u32), std.math.maxInt(u47) }) |days| try std.testing.expectEqual(last, Date.fromDays(days));
    // A record of zeros, and numbers that no calendar has.
    const zeros: Date = .{ .year = 0, .month = 0, .day = 0 };
    try std.testing.expectEqualStrings("Jan 1, 1970", zeros.print(&buffer));
    try std.testing.expectEqualStrings("Thursday", zeros.weekday());
    const most: Date = .{ .year = std.math.maxInt(u16), .month = 255, .day = 255 };
    try std.testing.expectEqual(last, most.nearest());
    try std.testing.expectEqualStrings("Dec 31, 9999", most.print(&buffer));
    try std.testing.expectEqual(Date{ .year = 2026, .month = 2, .day = 28 }, (Date{ .year = 2026, .month = 2, .day = 30 }).nearest());
    // A real day stays what it is.
    for ([_]u47{ 0, 59, 11016, 20_805, Date.last_day - 1 }) |days| try std.testing.expectEqual(Date.fromDays(days), Date.fromDays(days).nearest());
}
