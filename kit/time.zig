//! Local time: the time zone of the device, and the date and time of day of a moment.
//!
//! The zone comes from TZ when it is set, else from /etc/localtime, as for other Linux
//! programs. TZ names a file, such as "Europe/Paris" in /usr/share/zoneinfo or a path, or is
//! a rule of POSIX, such as "CET-1CEST,M3.5.0,M10.5.0/3". A zone file lists the changes of
//! offset up to some year, and may end with such a rule for the years after. Without a zone
//! the time is UTC, as it is with a TZ that is neither. Nothing is allocated: an app keeps a
//! `Zone`.

const std = @import("std");
const Date = @import("date.zig").Date;

const Map = std.process.Environ.Map;

/// The changes of offset kept from a zone file: the latest, when it has more. A file of a
/// zone with summer time lists about 240 up to 2037.
pub const max_transitions = 512;
/// The largest zone file read. They are a few kilobytes.
const max_file = 16 * 1024;
const zone_folder = "/usr/share/zoneinfo/";

/// A date and a time of day, with no zone of its own.
pub const DateTime = struct {
    year: u16 = 1970,
    month: u8 = 1,
    day: u8 = 1,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,

    /// The date and time some seconds after the start of 1970. Earlier moments are that start.
    /// Earlier and later ones are the first second of 1970 and the last one of 9999, as a year has four digits.
    pub fn fromSeconds(seconds: i64) DateTime {
        const last_second = 253_402_300_799;
        const epoch: std.time.epoch.EpochSeconds = .{ .secs = @intCast(std.math.clamp(seconds, 0, last_second)) };
        const year_day = epoch.getEpochDay().calculateYearDay();
        const month_day = year_day.calculateMonthDay();
        const day_seconds = epoch.getDaySeconds();
        return .{
            .year = year_day.year,
            .month = month_day.month.numeric(),
            .day = @as(u8, month_day.day_index) + 1,
            .hour = day_seconds.getHoursIntoDay(),
            .minute = day_seconds.getMinutesIntoHour(),
            .second = day_seconds.getSecondsIntoMinute(),
        };
    }

    pub fn date(self: DateTime) Date {
        return .{ .year = self.year, .month = self.month, .day = self.day };
    }
};

fn isLeap(year: i64) bool {
    return @mod(year, 4) == 0 and (@mod(year, 100) != 0 or @mod(year, 400) == 0);
}

/// Days from Jan 1, 1970 to Jan 1 of a year.
fn daysToYear(year: i64) i64 {
    var days: i64 = 0;
    var at: i64 = 1970;
    while (at < year) : (at += 1) days += if (isLeap(at)) 366 else 365;
    while (at > year) : (at -= 1) days -= if (isLeap(at - 1)) 366 else 365;
    return days;
}

fn daysInMonth(year: i64, month: u8) u8 {
    const lengths = [_]u8{ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
    return if (month == 2 and isLeap(year)) 29 else lengths[month - 1];
}

/// Days from Jan 1 of a year to the first of a month.
fn daysToMonth(year: i64, month: u8) i64 {
    var days: i64 = 0;
    for (1..month) |earlier| days += daysInMonth(year, @intCast(earlier));
    return days;
}

/// The day of a year on which summer time starts or ends, as a POSIX rule gives it.
const Day = union(enum) {
    /// Mm.w.d: day d (0 is Sunday) of week w (5 is the last) of month m.
    month_week: struct { month: u8, week: u8, weekday: u8 },
    /// Jn: day n from 1 to 365, never counting Feb 29.
    julian: u16,
    /// n: day n from 0 to 365, counting Feb 29.
    zero_based: u16,

    /// Days from Jan 1, 1970 to this day of a year.
    fn daysSinceEpoch(self: Day, year: i64) i64 {
        const start = daysToYear(year);
        switch (self) {
            .zero_based => |day| return start + day,
            .julian => |day| return start + day - 1 + @intFromBool(isLeap(year) and day >= 60),
            .month_week => |rule| {
                const first = start + daysToMonth(year, rule.month);
                // Jan 1, 1970 was a Thursday, day 4.
                const first_weekday = @mod(first + 4, 7);
                var day_of_month = 1 + @mod(@as(i64, rule.weekday) - first_weekday, 7) + (@as(i64, rule.week) - 1) * 7;
                while (day_of_month > daysInMonth(year, rule.month)) day_of_month -= 7;
                return first + day_of_month - 1;
            },
        }
    }
};

/// A rule of POSIX, such as "CET-1CEST,M3.5.0,M10.5.0/3": the standard offset, and the summer
/// offset with the days and local times when it starts and ends.
pub const Rule = struct {
    /// Seconds east of UTC. POSIX writes them west, so "CET-1" is +3600.
    standard: i32,
    summer: ?struct {
        offset: i32,
        start: Day,
        start_time: i32,
        end: Day,
        end_time: i32,
    } = null,

    const Reader = struct {
        text: []const u8,
        at: usize = 0,

        fn peek(self: *const Reader) u8 {
            return if (self.at < self.text.len) self.text[self.at] else 0;
        }

        fn skip(self: *Reader, character: u8) bool {
            if (self.peek() != character) return false;
            self.at += 1;
            return true;
        }

        fn number(self: *Reader) !u32 {
            const start = self.at;
            while (std.ascii.isDigit(self.peek())) self.at += 1;
            if (self.at == start) return error.BadRule;
            return std.fmt.parseInt(u32, self.text[start..self.at], 10) catch error.BadRule;
        }

        /// A name such as CET, or <+0330> for one with signs and digits.
        fn name(self: *Reader) !void {
            if (self.skip('<')) {
                while (self.peek() != '>') : (self.at += 1) if (self.peek() == 0) return error.BadRule;
                self.at += 1;
                return;
            }
            const start = self.at;
            while (std.ascii.isAlphabetic(self.peek())) self.at += 1;
            if (self.at - start < 3) return error.BadRule;
        }

        /// [+-]hh[:mm[:ss]] in seconds. Times of day in rules may pass 24 hours.
        fn duration(self: *Reader) !i32 {
            const sign: i32 = if (self.skip('-')) -1 else blk: {
                _ = self.skip('+');
                break :blk 1;
            };
            var seconds: i64 = @as(i64, try self.number()) * 3600;
            if (self.skip(':')) seconds += @as(i64, try self.number()) * 60;
            if (self.skip(':')) seconds += try self.number();
            if (seconds > 167 * 3600) return error.BadRule;
            return sign * @as(i32, @intCast(seconds));
        }

        fn day(self: *Reader) !Day {
            if (self.skip('M')) {
                const month = try self.number();
                if (!self.skip('.')) return error.BadRule;
                const week = try self.number();
                if (!self.skip('.')) return error.BadRule;
                const weekday = try self.number();
                if (month < 1 or month > 12 or week < 1 or week > 5 or weekday > 6) return error.BadRule;
                return .{ .month_week = .{ .month = @intCast(month), .week = @intCast(week), .weekday = @intCast(weekday) } };
            }
            if (self.skip('J')) {
                const julian = try self.number();
                if (julian < 1 or julian > 365) return error.BadRule;
                return .{ .julian = @intCast(julian) };
            }
            const zero_based = try self.number();
            if (zero_based > 365) return error.BadRule;
            return .{ .zero_based = @intCast(zero_based) };
        }

        /// A day and its time, 02:00 unless given.
        fn change(self: *Reader) !struct { Day, i32 } {
            const when = try self.day();
            return .{ when, if (self.skip('/')) try self.duration() else 2 * 3600 };
        }
    };

    pub fn parse(text: []const u8) !Rule {
        var reader: Reader = .{ .text = text };
        try reader.name();
        // "UTC" alone has no offset; POSIX wants one, and everyone reads it as 0.
        const standard: i32 = if (reader.peek() == 0) 0 else -(try reader.duration());
        var rule: Rule = .{ .standard = standard };
        if (reader.peek() == 0) return rule;
        try reader.name();
        const summer = if (reader.peek() == 0 or reader.peek() == ',') standard + 3600 else -(try reader.duration());
        // Without days, summer time follows the rule of the United States.
        var start: struct { Day, i32 } = .{ .{ .month_week = .{ .month = 3, .week = 2, .weekday = 0 } }, 2 * 3600 };
        var end: struct { Day, i32 } = .{ .{ .month_week = .{ .month = 11, .week = 1, .weekday = 0 } }, 2 * 3600 };
        if (reader.skip(',')) {
            start = try reader.change();
            if (!reader.skip(',')) return error.BadRule;
            end = try reader.change();
        }
        if (reader.peek() != 0) return error.BadRule;
        rule.summer = .{ .offset = summer, .start = start[0], .start_time = start[1], .end = end[0], .end_time = end[1] };
        return rule;
    }

    /// The offset at a moment, in seconds east of UTC.
    pub fn offsetAt(self: Rule, utc_seconds: i64) i32 {
        const summer = self.summer orelse return self.standard;
        const year = DateTime.fromSeconds(utc_seconds + self.standard).year;
        // The start is given in standard time, the end in summer time.
        const starts = summer.start.daysSinceEpoch(year) * std.time.s_per_day + summer.start_time - self.standard;
        const ends = summer.end.daysSinceEpoch(year) * std.time.s_per_day + summer.end_time - summer.offset;
        const is_summer = if (starts < ends)
            utc_seconds >= starts and utc_seconds < ends
        else
            // South of the equator, summer spans the new year.
            utc_seconds < ends or utc_seconds >= starts;
        return if (is_summer) summer.offset else self.standard;
    }
};

pub const Zone = struct {
    /// The offset before the first change, in seconds east of UTC.
    first_offset: i32 = 0,
    /// When each change happens, in seconds since 1970 in UTC, and the offset from then on.
    times: [max_transitions]i64 = undefined,
    offsets: [max_transitions]i32 = undefined,
    count: usize = 0,
    /// The rule after the last change, or for all time when there is no list.
    rule: ?Rule = null,

    pub const utc: Zone = .{};

    /// Reads a zone file (TZif, RFC 8536): its list of changes in 64 bits, and its rule.
    pub fn parse(bytes: []const u8) !Zone {
        const header_size = 44;
        var at: usize = 0;
        var version: u8 = 0;
        // A file of version 2 or later has the list twice: in 32 bits, then in 64. Only the
        // second counts.
        for (0..2) |pass| {
            if (bytes.len < at + header_size or !std.mem.eql(u8, bytes[at..][0..4], "TZif")) return error.BadZone;
            version = bytes[at + 4];
            const counts = bytes[at + 20 ..][0..24];
            const isut = std.mem.readInt(u32, counts[0..4], .big);
            const isstd = std.mem.readInt(u32, counts[4..8], .big);
            const leaps = std.mem.readInt(u32, counts[8..12], .big);
            const times: usize = std.mem.readInt(u32, counts[12..16], .big);
            const types: usize = std.mem.readInt(u32, counts[16..20], .big);
            const chars = std.mem.readInt(u32, counts[20..24], .big);
            const time_size: usize = if (pass == 0) 4 else 8;
            const body = at + header_size;
            const size = times * time_size + times + types * 6 + chars + leaps * (time_size + 4) + isstd + isut;
            if (bytes.len < body + size or types == 0) return error.BadZone;
            if (pass == 0 and version >= '2') {
                at = body + size;
                continue;
            }
            var zone: Zone = .{};
            const type_start = body + times * time_size + times;
            const offsetOf = struct {
                fn get(data: []const u8, start: usize, count: usize, index: usize) !i32 {
                    if (index >= count) return error.BadZone;
                    return std.mem.readInt(i32, data[start + index * 6 ..][0..4], .big);
                }
            }.get;
            zone.first_offset = try offsetOf(bytes, type_start, types, 0);
            const first = times -| max_transitions;
            for (first..times) |index| {
                const time: i64 = if (time_size == 8)
                    std.mem.readInt(i64, bytes[body + index * 8 ..][0..8], .big)
                else
                    std.mem.readInt(i32, bytes[body + index * 4 ..][0..4], .big);
                const offset = try offsetOf(bytes, type_start, types, bytes[body + times * time_size + index]);
                // The changes that were dropped end at the first kept one.
                if (index == first and first > 0) zone.first_offset = offset;
                zone.times[zone.count] = time;
                zone.offsets[zone.count] = offset;
                zone.count += 1;
            }
            // The rule follows the 64-bit data, between two newlines.
            const end = body + size;
            if (time_size == 8 and end < bytes.len and bytes[end] == '\n') {
                const line = std.mem.sliceTo(bytes[end + 1 ..], '\n');
                if (line.len > 0) zone.rule = Rule.parse(line) catch null;
            }
            return zone;
        }
        return error.BadZone;
    }

    /// The zone of TZ, else of /etc/localtime, else UTC.
    pub fn load(io: std.Io, environment: *const Map) Zone {
        var buffer: [max_file]u8 = undefined;
        const cwd = std.Io.Dir.cwd();
        if (environment.get("TZ")) |given| {
            const name = if (std.mem.startsWith(u8, given, ":")) given[1..] else given;
            if (name.len == 0) return .utc;
            var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
            const path = if (std.fs.path.isAbsolute(name)) name else std.fmt.bufPrint(&path_buffer, zone_folder ++ "{s}", .{name}) catch name;
            if (cwd.readFile(io, path, &buffer)) |bytes| {
                if (parse(bytes)) |zone| return zone else |_| {}
            } else |_| {}
            // A TZ that is neither means UTC, as the C library reads it.
            return if (Rule.parse(name)) |rule| .{ .rule = rule } else |_| .utc;
        }
        const bytes = cwd.readFile(io, "/etc/localtime", &buffer) catch return .utc;
        return parse(bytes) catch .utc;
    }

    /// The offset at a moment, in seconds east of UTC.
    pub fn offsetAt(self: *const Zone, utc_seconds: i64) i32 {
        if (self.count == 0 or utc_seconds >= self.times[self.count - 1]) {
            if (self.rule) |rule| return rule.offsetAt(utc_seconds);
        }
        var offset = self.first_offset;
        for (self.times[0..self.count], self.offsets[0..self.count]) |time, change| {
            if (time > utc_seconds) break;
            offset = change;
        }
        return offset;
    }

    /// The local date and time of a moment, given in seconds since 1970 in UTC.
    pub fn local(self: *const Zone, utc_seconds: i64) DateTime {
        return .fromSeconds(utc_seconds + self.offsetAt(utc_seconds));
    }
};

/// A zone file of version 2 with these changes, their offsets and a rule, for the tests.
fn testFile(comptime times: []const i64, comptime offsets: []const i32, comptime rule: []const u8) [2 * 44 + 7 + times.len * 9 + offsets.len * 6 + 4 + rule.len + 2]u8 {
    var file: [2 * 44 + 7 + times.len * 9 + offsets.len * 6 + 4 + rule.len + 2]u8 = @splat(0);
    var at: usize = 0;
    inline for (.{ 4, 8 }) |time_size| {
        @memcpy(file[at..][0..4], "TZif");
        file[at + 4] = '2';
        std.mem.writeInt(u32, file[at + 32 ..][0..4], if (time_size == 4) 0 else times.len, .big);
        std.mem.writeInt(u32, file[at + 36 ..][0..4], if (time_size == 4) 1 else offsets.len, .big);
        std.mem.writeInt(u32, file[at + 40 ..][0..4], if (time_size == 4) 1 else 4, .big);
        at += 44;
        if (time_size == 4) {
            at += 6 + 1; // one type of 0 seconds, one character
            continue;
        }
        for (times) |time| {
            std.mem.writeInt(i64, file[at..][0..8], time, .big);
            at += 8;
        }
        // Change number n switches to type n + 1; type 0 is the one before the first change.
        for (0..times.len) |index| {
            file[at] = @intCast(index + 1);
            at += 1;
        }
        for (offsets) |offset| {
            std.mem.writeInt(i32, file[at..][0..4], offset, .big);
            at += 6;
        }
        at += 4; // the names
    }
    file[at] = '\n';
    @memcpy(file[at + 1 ..][0..rule.len], rule);
    file[at + 1 + rule.len] = '\n';
    return file;
}

test "dates and times from seconds" {
    try std.testing.expectEqual(DateTime{}, DateTime.fromSeconds(0));
    try std.testing.expectEqual(DateTime{}, DateTime.fromSeconds(-5));
    try std.testing.expectEqual(DateTime{ .year = 9999, .month = 12, .day = 31, .hour = 23, .minute = 59, .second = 59 }, DateTime.fromSeconds(std.math.maxInt(i64)));
    const moment = DateTime.fromSeconds(1_797_768_420); // Dec 20, 2026, 12:07 UTC
    try std.testing.expectEqual(DateTime{ .year = 2026, .month = 12, .day = 20, .hour = 12, .minute = 7 }, moment);
    try std.testing.expectEqualStrings("Sunday", moment.date().weekday());
}

test "the rules of POSIX" {
    const paris = try Rule.parse("CET-1CEST,M3.5.0,M10.5.0/3");
    // 2026: summer from Mar 29, 01:00 UTC to Oct 25, 01:00 UTC.
    try std.testing.expectEqual(3600, paris.offsetAt(1_774_745_999));
    try std.testing.expectEqual(7200, paris.offsetAt(1_774_746_000));
    try std.testing.expectEqual(7200, paris.offsetAt(1_792_889_999));
    try std.testing.expectEqual(3600, paris.offsetAt(1_792_890_000));
    // South of the equator: summer from Oct 4, 2026, 02:00 local (16:00 UTC the day before).
    const sydney = try Rule.parse("AEST-10AEDT,M10.1.0,M4.1.0/3");
    try std.testing.expectEqual(36000, sydney.offsetAt(1_791_043_199));
    try std.testing.expectEqual(39600, sydney.offsetAt(1_791_043_200));
    try std.testing.expectEqual(39600, sydney.offsetAt(1_767_225_600)); // Jan 1, 2026
    // Without days, the rule of the United States: Mar 8, 2026, 02:00 EST.
    const new_york = try Rule.parse("EST5EDT");
    try std.testing.expectEqual(-18000, new_york.offsetAt(1_772_953_199));
    try std.testing.expectEqual(-14400, new_york.offsetAt(1_772_953_200));
    try std.testing.expectEqual(19800, (try Rule.parse("<+0530>-5:30")).offsetAt(0));
    try std.testing.expectEqual(0, (try Rule.parse("UTC")).offsetAt(0));
    try std.testing.expectEqual(-10800, (try Rule.parse("<-03>3")).offsetAt(0));
    for ([_][]const u8{ "", "C", "CET-1CEST,M13.5.0,M10.5.0", "CET-1CEST,M3.5.0", "CET-1x", "<+05" }) |text| {
        try std.testing.expectError(error.BadRule, Rule.parse(text));
    }
}

test "julian days count Feb 29 or not" {
    // Day 60 is Mar 1 in every year for Jn, and Feb 29 in a leap year for n.
    try std.testing.expectEqual(daysToYear(2028) + 60, (Day{ .julian = 60 }).daysSinceEpoch(2028));
    try std.testing.expectEqual(daysToYear(2028) + 59, (Day{ .zero_based = 59 }).daysSinceEpoch(2028));
    try std.testing.expectEqual(daysToYear(1969), -365);
}

test "a zone file gives its changes, then its rule" {
    const file = testFile(&.{ 1000, 100_000 }, &.{ 3600, 7200, 3600 }, "CET-1CEST,M3.5.0,M10.5.0/3");
    const zone = try Zone.parse(&file);
    try std.testing.expectEqual(2, zone.count);
    try std.testing.expectEqual(3600, zone.offsetAt(0));
    try std.testing.expectEqual(7200, zone.offsetAt(1000));
    try std.testing.expectEqual(7200, zone.offsetAt(99_999));
    try std.testing.expectEqual(3600, zone.offsetAt(100_000));
    try std.testing.expectEqual(7200, zone.offsetAt(1_774_746_000));
    try std.testing.expectEqual(DateTime{ .year = 2026, .month = 12, .day = 20, .hour = 13, .minute = 7 }, zone.local(1_797_768_420));
    try std.testing.expectError(error.BadZone, Zone.parse("TZif"));
    try std.testing.expectError(error.BadZone, Zone.parse(file[0..60]));
}

test "TZ chooses the zone, and a missing one is UTC" {
    const io = std.testing.io;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("TZ", "JST-9");
    try std.testing.expectEqual(32400, Zone.load(io, &environment).offsetAt(0));
    try environment.put("TZ", ":");
    try std.testing.expectEqual(0, Zone.load(io, &environment).offsetAt(1_797_768_420));
    try environment.put("TZ", "/no/such/zone");
    try std.testing.expectEqual(0, Zone.load(io, &environment).offsetAt(1_797_768_420));

    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const file = testFile(&.{0}, &.{ 0, -18000 }, "");
    try directory.dir.writeFile(io, .{ .sub_path = "zone", .data = &file });
    var folder: [1024]u8 = undefined;
    const root = folder[0..try directory.dir.realPathFile(io, ".", &folder)];
    var path: [1100]u8 = undefined;
    try environment.put("TZ", try std.fmt.bufPrint(&path, ":{s}/zone", .{root}));
    try std.testing.expectEqual(-18000, Zone.load(io, &environment).offsetAt(1_797_768_420));
}

test "the zone files of this computer, where it has them" {
    const io = std.testing.io;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    // Jul 1 and Dec 20, 2026, and Jul 1, 2050, past the list of a full file.
    const moments = [_]i64{ 1_782_864_000, 1_797_768_420, 2_540_246_400 };
    for ([_]struct { []const u8, [3]i32 }{
        .{ "Europe/Paris", .{ 7200, 3600, 7200 } },
        .{ "Australia/Sydney", .{ 36000, 39600, 36000 } },
    }) |case| {
        try environment.put("TZ", case[0]);
        var path: [64]u8 = undefined;
        std.Io.Dir.cwd().access(io, try std.fmt.bufPrint(&path, zone_folder ++ "{s}", .{case[0]}), .{}) catch return error.SkipZigTest;
        const zone = Zone.load(io, &environment);
        try std.testing.expect(zone.count > 0);
        for (moments, case[1]) |moment, offset| try std.testing.expectEqual(offset, zone.offsetAt(moment));
    }
}
