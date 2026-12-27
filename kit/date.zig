//! Dates, written as "Dec 18, 2026".

const std = @import("std");

const months = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
const weekdays = [_][]const u8{ "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" };

pub const Date = struct {
    year: u16 = 1970,
    month: u8 = 1,
    day: u8 = 1,

    /// Parses 2026-12-18. A day that no calendar has, such as 2026-02-30, is an error.
    pub fn parse(text: []const u8) !Date {
        var parts = std.mem.splitScalar(u8, text, '-');
        const date: Date = .{
            .year = std.fmt.parseInt(u16, parts.first(), 10) catch return error.InvalidDate,
            .month = std.fmt.parseInt(u8, parts.next() orelse "", 10) catch return error.InvalidDate,
            .day = std.fmt.parseInt(u8, parts.next() orelse "", 10) catch return error.InvalidDate,
        };
        if (parts.next() != null or date.year < 1970 or date.year > 9999) return error.InvalidDate;
        if (date.month < 1 or date.month > 12) return error.InvalidDate;
        if (date.day < 1 or date.day > std.time.epoch.getDaysInMonth(date.year, @fromBackingInt(@intCast(date.month)))) return error.InvalidDate;
        return date;
    }

    /// The date some days after Jan 1, 1970.
    pub fn fromDays(days: u47) Date {
        const year_day = (std.time.epoch.EpochDay{ .day = days }).calculateYearDay();
        const month_day = year_day.calculateMonthDay();
        return .{ .year = year_day.year, .month = month_day.month.numeric(), .day = @as(u8, month_day.day_index) + 1 };
    }

    pub fn weekday(self: Date) []const u8 {
        // Sakamoto's method: each month shifts the weekday by a fixed amount, and January and
        // February count to the year before.
        const shifts = [_]u32{ 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 };
        const year: u32 = if (self.month < 3) self.year - 1 else self.year;
        return weekdays[(year + year / 4 - year / 100 + year / 400 + shifts[self.month - 1] + self.day) % 7];
    }

    pub fn print(self: Date, buffer: *[12]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{s} {d}, {d}", .{ months[self.month - 1], self.day, self.year }) catch unreachable;
    }
};

test "a date is parsed and written" {
    const date = try Date.parse("2026-12-18");
    var buffer: [12]u8 = undefined;
    try std.testing.expectEqualStrings("Dec 18, 2026", date.print(&buffer));
    for ([_][]const u8{ "", "2026", "2026-13-01", "2026-00-01", "2026-12-32", "2026-12-18-1", "a-b-c" }) |text| {
        try std.testing.expectError(error.InvalidDate, Date.parse(text));
    }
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
