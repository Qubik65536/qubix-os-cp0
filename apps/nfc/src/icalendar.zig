//! Calendar events in the iCalendar format (RFC 5545): the first event of a text/calendar
//! record, with its start, time zone and length, read and written.

const std = @import("std");
const contentline = @import("contentline.zig");

pub const Form = enum {
    /// Ends in Z: a moment in UTC.
    utc,
    /// With a TZID parameter: local time in a named time zone.
    zoned,
    /// Neither: the same clock time wherever the reader is.
    floating,
    /// A whole day, with no time.
    date,
};

pub const DateTime = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    form: Form = .utc,

    /// Days since Jan 1, 1970, by the proleptic Gregorian calendar.
    pub fn days(self: DateTime) i64 {
        const year: i64 = @as(i64, self.year) - @intFromBool(self.month <= 2);
        const era = @divFloor(year, 400);
        const year_of_era = year - era * 400;
        const month: i64 = self.month;
        const day_of_year = @divFloor(153 * (if (month > 2) month - 3 else month + 9) + 2, 5) + self.day - 1;
        const day_of_era = year_of_era * 365 + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100) + day_of_year;
        return era * 146_097 + day_of_era - 719_468;
    }

    pub fn seconds(self: DateTime) i64 {
        return self.days() * 86_400 + @as(i64, self.hour) * 3600 + @as(i64, self.minute) * 60 + self.second;
    }
};

pub const Zone = struct {
    /// The TZID, such as Europe/Lisbon.
    id: []const u8,
    /// The standard offset from UTC in minutes, from the calendar's VTIMEZONE, if it has one.
    offset_minutes: ?i32 = null,
};

pub const Event = struct {
    /// UID, which RFC 5545 requires.
    uid: []const u8 = "",
    summary: []const u8 = "",
    location: []const u8 = "",
    description: []const u8 = "",
    start: DateTime,
    /// For a zoned start.
    zone: ?Zone = null,
    /// From DTEND or DURATION. None when the event has neither.
    duration_seconds: ?i64 = null,
};

pub const Error = error{ NoSpace, NoEvent, Unfinished, BadDate, BadDuration };

fn digits(text: []const u8) Error!u16 {
    for (text) |character| if (!std.ascii.isDigit(character)) return error.BadDate;
    return std.fmt.parseInt(u16, text, 10) catch error.BadDate;
}

/// Reads 20261219, 20261219T180000 or 20261219T180000Z.
pub fn parseDateTime(text: []const u8, has_zone: bool) Error!DateTime {
    if (text.len < 8) return error.BadDate;
    var value: DateTime = .{
        .year = try digits(text[0..4]),
        .month = @intCast(@min(try digits(text[4..6]), 99)),
        .day = @intCast(@min(try digits(text[6..8]), 99)),
        .form = .date,
    };
    if (value.month < 1 or value.month > 12 or value.day < 1 or value.day > 31) return error.BadDate;
    if (text.len == 8) return value;
    if (text.len < 15 or text[8] != 'T') return error.BadDate;
    value.hour = @intCast(@min(try digits(text[9..11]), 99));
    value.minute = @intCast(@min(try digits(text[11..13]), 99));
    // 60 is a leap second.
    value.second = @intCast(@min(try digits(text[13..15]), 99));
    if (value.hour > 23 or value.minute > 59 or value.second > 60) return error.BadDate;
    const rest = text[15..];
    if (std.mem.eql(u8, rest, "Z")) {
        value.form = .utc;
    } else if (rest.len == 0) {
        value.form = if (has_zone) .zoned else .floating;
    } else return error.BadDate;
    return value;
}

/// Reads a duration such as PT1H30M, P1D or P2W, in seconds.
pub fn parseDuration(text: []const u8) Error!i64 {
    var at: usize = 0;
    var sign: i64 = 1;
    if (at < text.len and (text[at] == '+' or text[at] == '-')) {
        if (text[at] == '-') sign = -1;
        at += 1;
    }
    if (at >= text.len or text[at] != 'P') return error.BadDuration;
    at += 1;
    var total: i64 = 0;
    var in_time = false;
    var any = false;
    while (at < text.len) {
        if (text[at] == 'T') {
            if (in_time) return error.BadDuration;
            in_time = true;
            at += 1;
            continue;
        }
        const start = at;
        while (at < text.len and std.ascii.isDigit(text[at])) at += 1;
        if (at == start or at >= text.len or at - start > 9) return error.BadDuration;
        const amount = std.fmt.parseInt(i64, text[start..at], 10) catch return error.BadDuration;
        const unit: i64 = switch (text[at]) {
            'W' => if (in_time) return error.BadDuration else 7 * 86_400,
            'D' => if (in_time) return error.BadDuration else 86_400,
            'H' => if (in_time) 3600 else return error.BadDuration,
            'M' => if (in_time) 60 else return error.BadDuration,
            'S' => if (in_time) 1 else return error.BadDuration,
            else => return error.BadDuration,
        };
        total += amount * unit;
        any = true;
        at += 1;
    }
    if (!any) return error.BadDuration;
    return sign * total;
}

/// Reads an offset such as +0100 or -0530, in minutes.
fn parseOffset(text: []const u8) ?i32 {
    if (text.len != 5 and text.len != 7) return null;
    const sign: i32 = switch (text[0]) {
        '+' => 1,
        '-' => -1,
        else => return null,
    };
    const hours = digits(text[1..3]) catch return null;
    const minutes = digits(text[3..5]) catch return null;
    return sign * (@as(i32, hours) * 60 + minutes);
}

/// Reads the first event. Text values stay escaped; contentline.unescape shows them. The
/// standard offset of its time zone comes from a VTIMEZONE with the same TZID.
pub fn parse(text: []const u8, buffer: []u8) Error!Event {
    const unfolded = try contentline.unfold(text, buffer);
    var event: Event = .{ .start = .{ .year = 1970, .month = 1, .day = 1 } };
    var has_start = false;
    var end: ?DateTime = null;
    var in_event = false;
    var done = false;
    // The current VTIMEZONE and its STANDARD part.
    var zone_id: []const u8 = "";
    var in_standard = false;
    // A reminder in an event has a description and a duration of its own.
    var in_alarm = false;
    var offsets: [4]struct { id: []const u8, minutes: i32 } = undefined;
    var offset_count: usize = 0;
    var lines = std.mem.splitScalar(u8, unfolded, '\n');
    while (lines.next()) |raw| {
        const line = contentline.parseLine(raw) orelse continue;
        if (line.is("BEGIN")) {
            if (std.ascii.eqlIgnoreCase(line.value, "VEVENT") and !done) in_event = true;
            if (std.ascii.eqlIgnoreCase(line.value, "STANDARD")) in_standard = true;
            if (std.ascii.eqlIgnoreCase(line.value, "VALARM")) in_alarm = true;
            continue;
        }
        if (line.is("END")) {
            if (std.ascii.eqlIgnoreCase(line.value, "VEVENT") and in_event) {
                in_event = false;
                done = true;
            }
            if (std.ascii.eqlIgnoreCase(line.value, "STANDARD")) in_standard = false;
            if (std.ascii.eqlIgnoreCase(line.value, "VALARM")) in_alarm = false;
            if (std.ascii.eqlIgnoreCase(line.value, "VTIMEZONE")) zone_id = "";
            continue;
        }
        if (line.is("TZID") and !in_event) zone_id = line.value;
        if (in_standard and line.is("TZOFFSETTO") and zone_id.len > 0 and offset_count < offsets.len) {
            if (parseOffset(line.value)) |minutes| {
                offsets[offset_count] = .{ .id = zone_id, .minutes = minutes };
                offset_count += 1;
            }
        }
        if (!in_event or in_alarm) continue;
        const tzid = contentline.param(line.params, "TZID");
        if (line.is("UID")) event.uid = line.value;
        if (line.is("SUMMARY")) event.summary = line.value;
        if (line.is("LOCATION")) event.location = line.value;
        if (line.is("DESCRIPTION")) event.description = line.value;
        if (line.is("DTSTART")) {
            event.start = try parseDateTime(line.value, tzid != null);
            if (tzid) |id| event.zone = .{ .id = id };
            has_start = true;
        }
        if (line.is("DTEND")) end = try parseDateTime(line.value, tzid != null);
        if (line.is("DURATION")) event.duration_seconds = try parseDuration(line.value);
    }
    if (!done) return if (in_event) error.Unfinished else error.NoEvent;
    if (!has_start) return error.BadDate;
    if (end) |finish| {
        event.duration_seconds = finish.seconds() - event.start.seconds();
    } else if (event.duration_seconds == null and event.start.form == .date) {
        // RFC 5545: an event on a date with neither ends after one day.
        event.duration_seconds = 86_400;
    }
    if (event.zone) |*zone| {
        for (offsets[0..offset_count]) |offset| {
            if (std.mem.eql(u8, offset.id, zone.id)) zone.offset_minutes = offset.minutes;
        }
    }
    return event;
}

pub fn writeDateTime(value: DateTime, buffer: *[16]u8) []const u8 {
    if (value.form == .date) return std.fmt.bufPrint(buffer, "{d:0>4}{d:0>2}{d:0>2}", .{ value.year, value.month, value.day }) catch unreachable;
    return std.fmt.bufPrint(buffer, "{d:0>4}{d:0>2}{d:0>2}T{d:0>2}{d:0>2}{d:0>2}{s}", .{
        value.year, value.month, value.day, value.hour, value.minute, value.second, if (value.form == .utc) "Z" else "",
    }) catch unreachable;
}

pub fn writeDuration(total: i64, buffer: *[32]u8) []const u8 {
    const sign = if (total < 0) "-" else "";
    const value: u64 = @abs(total);
    if (value % 86_400 == 0 and value > 0) return std.fmt.bufPrint(buffer, "{s}P{d}D", .{ sign, value / 86_400 }) catch unreachable;
    return std.fmt.bufPrint(buffer, "{s}P{d}DT{d}H{d}M{d}S", .{ sign, value / 86_400, value / 3600 % 24, value / 60 % 60, value % 60 }) catch unreachable;
}

/// A length as people write it, such as 90 min, 2 h, 1 h 30 min, 45 s or 2 days. Nothing is left out: the form of an event reads
/// it back.
pub fn printLength(seconds: i64, out: []u8) []const u8 {
    if (seconds <= 0) return "None";
    if (@mod(seconds, 86_400) == 0) {
        const days = @divTrunc(seconds, 86_400);
        return std.fmt.bufPrint(out, "{d} day{s}", .{ days, if (days == 1) "" else "s" }) catch "";
    }
    var writer: std.Io.Writer = .fixed(out);
    const minutes = @divTrunc(seconds, 60);
    // People say 90 min.
    const hours = if (minutes < 120) 0 else @divTrunc(minutes, 60);
    for ([_]i64{ hours, minutes - hours * 60, @mod(seconds, 60) }, [_][]const u8{ "h", "min", "s" }) |amount, unit| {
        if (amount > 0) writer.print("{s}{d} {s}", .{ if (writer.end > 0) " " else "", amount, unit }) catch return "";
    }
    return writer.buffered();
}

fn writeOffset(minutes: i32, buffer: *[8]u8) []const u8 {
    const value: u32 = @abs(minutes);
    return std.fmt.bufPrint(buffer, "{s}{d:0>2}{d:0>2}", .{ if (minutes < 0) "-" else "+", value / 60, value % 60 }) catch unreachable;
}

/// Writes a calendar with one event. A zoned event gets the VTIMEZONE that RFC 5545 asks for,
/// with its standard offset. DTSTAMP, also required, is the time the event was written.
pub fn write(event: Event, stamp: DateTime, out: []u8) error{NoSpace}![]u8 {
    var writer: contentline.Writer = .{ .out = out };
    writer.line("BEGIN", "VCALENDAR");
    writer.line("VERSION", "2.0");
    writer.line("PRODID", "-//Qubix OS//NFC//EN");
    var offset_buffer: [8]u8 = undefined;
    if (event.zone) |zone| {
        writer.line("BEGIN", "VTIMEZONE");
        writer.line("TZID", zone.id);
        writer.line("BEGIN", "STANDARD");
        writer.line("DTSTART", "19700101T000000");
        const offset = writeOffset(zone.offset_minutes orelse 0, &offset_buffer);
        writer.line("TZOFFSETFROM", offset);
        writer.line("TZOFFSETTO", offset);
        writer.line("END", "STANDARD");
        writer.line("END", "VTIMEZONE");
    }
    writer.line("BEGIN", "VEVENT");
    writer.line("UID", event.uid);
    var date_buffer: [16]u8 = undefined;
    var utc_stamp = stamp;
    utc_stamp.form = .utc;
    writer.line("DTSTAMP", writeDateTime(utc_stamp, &date_buffer));
    writer.raw("DTSTART");
    if (event.start.form == .date) writer.raw(";VALUE=DATE");
    if (event.zone) |zone| {
        writer.raw(";TZID=");
        writer.raw(zone.id);
    }
    writer.line("", writeDateTime(event.start, &date_buffer));
    var duration_buffer: [32]u8 = undefined;
    if (event.duration_seconds) |duration| writer.line("DURATION", writeDuration(duration, &duration_buffer));
    if (event.summary.len > 0) writer.line("SUMMARY", event.summary);
    if (event.location.len > 0) writer.line("LOCATION", event.location);
    if (event.description.len > 0) writer.line("DESCRIPTION", event.description);
    writer.line("END", "VEVENT");
    writer.line("END", "VCALENDAR");
    return writer.result();
}

test "days and seconds since 1970" {
    try std.testing.expectEqual(0, (DateTime{ .year = 1970, .month = 1, .day = 1 }).seconds());
    try std.testing.expectEqual(11016, (DateTime{ .year = 2000, .month = 2, .day = 29 }).days());
    try std.testing.expectEqual(20806, (DateTime{ .year = 2026, .month = 12, .day = 19 }).days());
}

test "events are written and read back: UTC, zoned, floating and a whole day" {
    const events = [_]Event{
        .{ .uid = "workshop-1@example.org", .summary = "Open workshop", .start = .{ .year = 2026, .month = 12, .day = 19, .hour = 18 }, .duration_seconds = 90 * 60 },
        .{
            .uid = "talk-2@example.org",
            .summary = "Evening talk",
            .location = "Main hall\\, ground floor",
            .start = .{ .year = 2026, .month = 12, .day = 20, .hour = 19, .minute = 30, .form = .zoned },
            .zone = .{ .id = "Europe/Lisbon", .offset_minutes = 0 },
            .duration_seconds = 45 * 60,
        },
        .{ .uid = "call-3@example.org", .summary = "Call", .start = .{ .year = 2027, .month = 1, .day = 4, .hour = 9, .form = .floating }, .duration_seconds = 1800 },
        .{ .uid = "fair-4@example.org", .summary = "Fair", .start = .{ .year = 2027, .month = 3, .day = 1, .form = .date }, .duration_seconds = 2 * 86_400 },
        .{
            .uid = "zone-5@example.org",
            .summary = "Late start",
            .start = .{ .year = 2027, .month = 2, .day = 1, .hour = 7, .form = .zoned },
            .zone = .{ .id = "Asia/Kolkata", .offset_minutes = 330 },
        },
    };
    const stamp: DateTime = .{ .year = 2026, .month = 12, .day = 1, .hour = 12 };
    for (events) |event| {
        var out: [1024]u8 = undefined;
        const text = try write(event, stamp, &out);
        var buffer: [1024]u8 = undefined;
        const back = try parse(text, &buffer);
        try std.testing.expectEqualStrings(event.uid, back.uid);
        try std.testing.expectEqualStrings(event.summary, back.summary);
        try std.testing.expectEqualStrings(event.location, back.location);
        try std.testing.expectEqual(event.start, back.start);
        try std.testing.expectEqual(event.duration_seconds, back.duration_seconds);
        try std.testing.expectEqual(event.zone == null, back.zone == null);
        if (event.zone) |zone| {
            try std.testing.expectEqualStrings(zone.id, back.zone.?.id);
            try std.testing.expectEqual(zone.offset_minutes, back.zone.?.offset_minutes);
        }
    }
}

test "an event from another device: DTEND, folded lines and other components" {
    const text = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VTODO\r\nSUMMARY:not this\r\nEND:VTODO\r\n" ++
        "BEGIN:VEVENT\r\nUID:x@example.org\r\nDTSTART:20261219T180000Z\r\nDTEND:20261219T193000Z\r\n" ++
        "SUMMARY:Open\r\n  workshop\r\nBEGIN:VALARM\r\nSUMMARY:reminder\r\nDTSTART:20200101\r\nEND:VALARM\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nSUMMARY:second\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n";
    var buffer: [512]u8 = undefined;
    const event = try parse(text, &buffer);
    try std.testing.expectEqualStrings("Open workshop", event.summary);
    try std.testing.expectEqual(90 * 60, event.duration_seconds.?);
    try std.testing.expectEqual(Form.utc, event.start.form);
}

test "durations and dates, good and bad" {
    try std.testing.expectEqual(5400, try parseDuration("PT1H30M"));
    try std.testing.expectEqual(5400, try parseDuration("PT90M"));
    try std.testing.expectEqual(-86_400, try parseDuration("-P1D"));
    try std.testing.expectEqual(14 * 86_400 + 1, try parseDuration("P2WT1S"));
    for ([_][]const u8{ "", "P", "PT", "1H", "P1H", "PT1D", "PT1X", "PTT1H", "P9999999999D" }) |bad| {
        try std.testing.expectError(error.BadDuration, parseDuration(bad));
    }
    for ([_][]const u8{ "2026121", "20261319", "20261200", "20261219T25", "20261219T240000", "20261219X180000", "20261219T180000+01" }) |bad| {
        try std.testing.expectError(error.BadDate, parseDateTime(bad, false));
    }
    var buffer: [256]u8 = undefined;
    try std.testing.expectError(error.NoEvent, parse("BEGIN:VCALENDAR\nEND:VCALENDAR\n", &buffer));
    try std.testing.expectError(error.Unfinished, parse("BEGIN:VEVENT\nDTSTART:20261219\n", &buffer));
    try std.testing.expectError(error.BadDate, parse("BEGIN:VEVENT\nSUMMARY:x\nEND:VEVENT\n", &buffer));
}
