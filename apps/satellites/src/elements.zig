//! Reads orbital elements from text, in the two formats that they are published in: CSV with the
//! names of the CCSDS standard for orbit messages (502.0-B-3), which CelesTrak recommends, and the
//! older two-line elements (TLE), with or without a line for the name.
//!
//! CSV is the one to fetch: since July 2026 new satellites have numbers of six digits, which don't
//! fit into two lines.

const std = @import("std");
const kit = @import("kit");
const sgp4 = @import("sgp4.zig");

const tau = std.math.tau;
const days_per_minute = 1440.0;
/// Two-line elements have two digits for the year, which start with this one, the first with a
/// satellite. A time in CSV has to be in the same hundred years.
const first_year = 1957;

pub const Name = kit.Text(24);

pub const Entry = struct {
    name: Name = .{},
    /// The catalogue number, which stays with a satellite for ever.
    number: u32 = 0,
    elements: sgp4.Elements,
};

fn number(text: []const u8) !f64 {
    const value = try std.fmt.parseFloat(f64, std.mem.trim(u8, text, " "));
    // "nan" and "inf" are numbers for the parser, but no orbit has them.
    return if (std.math.isFinite(value)) value else error.InvalidNumber;
}

/// A part of a time, which has digits and no sign.
fn digits(text: []const u8) !i64 {
    if (text.len == 0) return error.InvalidTime;
    var value: i64 = 0;
    for (text) |character| {
        if (!std.ascii.isDigit(character)) return error.InvalidTime;
        value = value * 10 + character - '0';
    }
    return value;
}

fn radians(degrees: f64) f64 {
    return degrees * tau / 360;
}

/// Seconds since 1970 at the start of a year.
fn yearStart(year: i64) i64 {
    const before = year - 1;
    const leap_days = @divFloor(before, 4) - @divFloor(before, 100) + @divFloor(before, 400);
    return ((year - 1970) * 365 + leap_days - 477) * 86400;
}

fn daysIn(year: i64) i64 {
    return @divExact(yearStart(year + 1) - yearStart(year), 86400);
}

/// The seconds of a time such as 2026-12-22T04:07:02.257824, in UTC.
fn timeOf(whole: []const u8) !f64 {
    const text = std.mem.trimEnd(u8, whole, "Z");
    if (text.len < 19 or text[4] != '-' or text[7] != '-' or text[10] != 'T' or text[13] != ':' or text[16] != ':') return error.InvalidTime;
    const year = try digits(text[0..4]);
    const month = try digits(text[5..7]);
    const day = try digits(text[8..10]);
    if (year < first_year or year >= first_year + 100 or month < 1 or month > 12) return error.InvalidTime;
    const starts = [_]i64{ 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365 };
    const at: usize = @intCast(month);
    const leap_day = daysIn(year) - 365;
    if (day < 1 or day > starts[at] - starts[at - 1] + if (month == 2) leap_day else 0) return error.InvalidTime;
    const days = starts[at - 1] + day - 1 + if (month > 2) leap_day else 0;
    const hour = try digits(text[11..13]);
    const minute = try digits(text[14..16]);
    // 60 is a leap second.
    if (hour > 23 or minute > 59 or try digits(text[17..19]) > 60) return error.InvalidTime;
    if (text.len > 19) {
        if (text[19] != '.') return error.InvalidTime;
        for (text[20..]) |character| if (!std.ascii.isDigit(character)) return error.InvalidTime;
    }
    const second = try std.fmt.parseFloat(f64, text[17..]);
    return @as(f64, @floatFromInt(yearStart(year) + days * 86400 + hour * 3600 + minute * 60)) + second;
}

/// The columns of a CSV file that count here.
const Column = enum { OBJECT_NAME, EPOCH, MEAN_MOTION, ECCENTRICITY, INCLINATION, RA_OF_ASC_NODE, ARG_OF_PERICENTER, MEAN_ANOMALY, NORAD_CAT_ID, BSTAR };
const Columns = std.enums.EnumArray(Column, ?usize);
const max_columns = 32;

fn columnsOf(header: []const u8) ?Columns {
    var columns: Columns = .initFill(null);
    var fields = std.mem.splitScalar(u8, header, ',');
    var index: usize = 0;
    while (fields.next()) |field| : (index += 1) {
        const column = std.meta.stringToEnum(Column, std.mem.trim(u8, field, " \"")) orelse continue;
        columns.set(column, index);
    }
    for (std.enums.values(Column)) |column| if (columns.get(column) == null) return null;
    return columns;
}

/// Splits a line at its commas. A field with a comma in it stands in quotes.
fn split(line: []const u8, out: *[max_columns][]const u8) []const []const u8 {
    var count: usize = 0;
    var rest = line;
    while (count < max_columns) {
        const is_quoted = std.mem.startsWith(u8, rest, "\"");
        const from: usize = if (is_quoted) (std.mem.indexOfScalarPos(u8, rest, 1, '"') orelse rest.len) else 0;
        const end = std.mem.indexOfScalarPos(u8, rest, from, ',') orelse rest.len;
        out[count] = std.mem.trim(u8, rest[0..end], " \"");
        count += 1;
        if (end == rest.len) break;
        rest = rest[end + 1 ..];
    }
    return out[0..count];
}

fn parseCsvLine(line: []const u8, columns: *const Columns) !Entry {
    var buffer: [max_columns][]const u8 = undefined;
    const fields = split(line, &buffer);
    var values: std.enums.EnumArray(Column, []const u8) = undefined;
    for (std.enums.values(Column)) |column| {
        const at = columns.get(column).?;
        if (at >= fields.len) return error.TooShort;
        values.set(column, fields[at]);
    }
    return .{
        .name = .init(values.get(.OBJECT_NAME)),
        .number = try std.fmt.parseInt(u32, values.get(.NORAD_CAT_ID), 10),
        .elements = .{
            .epoch = try timeOf(values.get(.EPOCH)),
            .motion = try number(values.get(.MEAN_MOTION)) * tau / days_per_minute,
            .eccentricity = try number(values.get(.ECCENTRICITY)),
            .inclination = radians(try number(values.get(.INCLINATION))),
            .node = radians(try number(values.get(.RA_OF_ASC_NODE))),
            .perigee = radians(try number(values.get(.ARG_OF_PERICENTER))),
            .anomaly = radians(try number(values.get(.MEAN_ANOMALY))),
            .drag = try number(values.get(.BSTAR)),
        },
    };
}

/// The last digit of a line is the sum of the others, where a minus counts as one.
fn isIntact(line: []const u8) bool {
    if (line.len < 69) return false;
    var sum: usize = 0;
    for (line[0..68]) |character| sum += switch (character) {
        '0'...'9' => character - '0',
        '-' => 1,
        else => 0,
    };
    return line[68] == '0' + @as(u8, @intCast(sum % 10));
}

/// A number with an exponent and without its point, such as " 28098-4" for 0.28098e-4.
fn packedNumber(text: []const u8) !f64 {
    const trimmed = std.mem.trim(u8, text, " ");
    if (trimmed.len < 3) return error.InvalidNumber;
    const mantissa = trimmed[0 .. trimmed.len - 2];
    const exponent = try std.fmt.parseInt(i32, trimmed[trimmed.len - 2 ..], 10);
    const is_negative = mantissa[0] == '-';
    const plain = std.mem.trimStart(u8, mantissa, "+-");
    const value = @as(f64, @floatFromInt(try std.fmt.parseInt(u32, plain, 10))) * std.math.pow(f64, 10, @floatFromInt(exponent - @as(i32, @intCast(plain.len))));
    return if (is_negative) -value else value;
}

/// Five characters. From 100000 on the first is a letter, without I and O.
fn catalogueNumber(text: []const u8) !u32 {
    const trimmed = std.mem.trim(u8, text, " ");
    if (trimmed.len == 0) return error.InvalidNumber;
    const first = trimmed[0];
    if (!std.ascii.isUpper(first)) return std.fmt.parseInt(u32, trimmed, 10);
    const place = std.mem.indexOfScalar(u8, "ABCDEFGHJKLMNPQRSTUVWXYZ", first) orelse return error.InvalidNumber;
    return @as(u32, @intCast(place + 10)) * 10000 + try std.fmt.parseInt(u32, trimmed[1..], 10);
}

/// Two lines of elements. The sums at their ends aren't looked at here.
pub fn parseTwoLines(name: []const u8, one: []const u8, two: []const u8) !Entry {
    if (one.len < 62 or two.len < 63) return error.TooShort;
    const satellite = try catalogueNumber(two[2..7]);
    if (try catalogueNumber(one[2..7]) != satellite) return error.OtherSatellite;
    const short_year = try digits(std.mem.trim(u8, one[18..20], " "));
    const year = short_year + @as(i64, if (short_year < first_year - 1900) 2000 else 1900);
    const day = number(one[20..32]) catch return error.InvalidTime;
    if (day < 1 or day >= @as(f64, @floatFromInt(daysIn(year) + 1))) return error.InvalidTime;
    return .{
        .name = .init(name),
        .number = satellite,
        .elements = .{
            .epoch = @as(f64, @floatFromInt(yearStart(year))) + (day - 1) * 86400,
            .motion = try number(two[52..63]) * tau / days_per_minute,
            .eccentricity = @as(f64, @floatFromInt(try std.fmt.parseInt(u32, std.mem.trim(u8, two[26..33], " "), 10))) * 1e-7,
            .inclination = radians(try number(two[8..16])),
            .node = radians(try number(two[17..25])),
            .perigee = radians(try number(two[34..42])),
            .anomaly = radians(try number(two[43..51])),
            .drag = try packedNumber(one[53..61]),
        },
    };
}

/// The satellites of a file, one after the other. A damaged one is left out.
pub const Reader = struct {
    lines: std.mem.TokenIterator(u8, .any),
    columns: ?Columns = null,

    pub fn init(text: []const u8) Reader {
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        const columns = columnsOf(lines.peek() orelse "");
        if (columns != null) _ = lines.next();
        return .{ .lines = lines, .columns = columns };
    }

    pub fn next(self: *Reader) ?Entry {
        if (self.columns) |*columns| {
            while (self.lines.next()) |line| return parseCsvLine(line, columns) catch continue;
            return null;
        }
        var name: []const u8 = "";
        while (self.lines.next()) |line| {
            if (!std.mem.startsWith(u8, line, "1 ") or line.len < 69) {
                // Some files put "0 " before the name.
                name = std.mem.trim(u8, if (std.mem.startsWith(u8, line, "0 ")) line[2..] else line, " ");
                continue;
            }
            const second = self.lines.peek() orelse return null;
            if (!std.mem.startsWith(u8, second, "2 ")) continue;
            _ = self.lines.next();
            defer name = "";
            if (!isIntact(line) or !isIntact(second)) continue;
            var entry = parseTwoLines(name, line, second) catch continue;
            if (name.len == 0) entry.name.print("Satellite {d}", .{entry.number});
            return entry;
        }
        return null;
    }
};

const csv_header = "OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,EPHEMERIS_TYPE,CLASSIFICATION_TYPE,NORAD_CAT_ID,ELEMENT_SET_NO,REV_AT_EPOCH,BSTAR,MEAN_MOTION_DOT,MEAN_MOTION_DDOT\n";

test "times of both formats are the same moment" {
    try std.testing.expectEqual(0, yearStart(1970));
    try std.testing.expectEqual(946684800, yearStart(2000));
    try std.testing.expectEqual(1767225600, yearStart(2026));
    try std.testing.expectEqual(951782400, try timeOf("2000-02-29T00:00:00"));
    try std.testing.expectEqual(1797912422.5, try timeOf("2026-12-22T04:07:02.500000"));
    try std.testing.expectError(error.InvalidTime, timeOf("2026-13-22T04:07:02"));
}

test "a CSV file is read by the names of its columns, and damaged lines are left out" {
    const text = csv_header ++
        "SAMPLE STATION,2026-001A,2026-12-22T00:00:00.000000,15.5,.0005,51.6,120.5,80.25,279.75,0,U,100001,999,1,.2E-3,.1E-4,0\r\n" ++
        "BROKEN,2026-001B,yesterday,15.5,.0005,51.6,120.5,80.25,279.75,0,U,100002,999,1,.2E-3,.1E-4,0\n" ++
        "SHORT,2026\n" ++
        "\"LAST, IN QUOTES\",2026-001C,2026-12-22T12:00:00,1.0027,.0001,0.05,1,2,3,0,U,7,999,1,-.35E-4,0,0";
    var reader: Reader = .init(text);
    const first = reader.next().?;
    try std.testing.expectEqualStrings("SAMPLE STATION", first.name.get());
    try std.testing.expectEqual(100001, first.number);
    try std.testing.expectApproxEqAbs(15.5 * tau / 1440.0, first.elements.motion, 1e-12);
    try std.testing.expectApproxEqAbs(radians(120.5), first.elements.node, 1e-12);
    try std.testing.expectApproxEqAbs(0.0002, first.elements.drag, 1e-12);
    const last = reader.next().?;
    try std.testing.expectEqualStrings("LAST, IN QUOTES", last.name.get());
    try std.testing.expectApproxEqAbs(-0.000035, last.elements.drag, 1e-12);
    try std.testing.expectEqual(null, reader.next());
}

test "two-line elements are read with and without a name, and checked" {
    const one = "1 88888U          80275.98708465  .00073094  13844-3  66816-4 0    87";
    const two = "2 88888  72.8435 115.9689 0086731  52.6988 110.5714 16.05824518  1058";
    var reader: Reader = .init("0 TEST CASE\n" ++ one ++ "\n" ++ two ++ "\n" ++ one ++ "\n" ++ two ++ "\n" ++ one[0..60] ++ "999      0    87\n" ++ two);
    const named = reader.next().?;
    try std.testing.expectEqualStrings("TEST CASE", named.name.get());
    try std.testing.expectEqual(88888, named.number);
    try std.testing.expectApproxEqAbs(0.66816e-4, named.elements.drag, 1e-12);
    try std.testing.expectApproxEqAbs(0.0086731, named.elements.eccentricity, 1e-12);
    // 1980 was a leap year: day 275 is October 1.
    try std.testing.expectApproxEqAbs(try timeOf("1980-10-01T23:41:24.113760"), named.elements.epoch, 1e-3);
    const nameless = reader.next().?;
    try std.testing.expectEqualStrings("Satellite 88888", nameless.name.get());
    try std.testing.expectEqual(null, reader.next());
    try std.testing.expectEqual(null, @as(?Entry, blk: {
        var other: Reader = .init("not elements at all\nnor this");
        break :blk other.next();
    }));
}

test "impossible times and numbers leave out one line, and the others stay" {
    try std.testing.expectEqual(1709164800, try timeOf("2024-02-29T00:00:00Z"));
    // A leap second.
    try std.testing.expectEqual(1483228800, try timeOf("2016-12-31T23:59:60"));
    for ([_][]const u8{
        "2026-02-30T26:65:00",  "2026-02-29T00:00:00", "2100-02-29T00:00:00",  "2026-04-31T00:00:00",    "2026-12-22T24:00:00",
        "2026-12-22T23:60:00",  "2026-12-22T23:59:61", "2026-12-22T00:00:nan", "2026-12-22T00:00:inf",   "2026-12-22T00:00:-5",
        "2026-12-22T00:00:1e9", "2026-12-22T+1:00:00", "2026-12-22T00-00-00",  "2026-12-22T00:00:00.1x", "0026-12-22T00:00:00",
        "9999-12-22T00:00:00",
    }) |bad| try std.testing.expectError(error.InvalidTime, timeOf(bad));
    const rest = ",0,U,100001,999,1,.2E-3,.1E-4,0\n";
    const good = ",2026-12-22T00:00:00,1.0027,.0005,51.6,120.5,80.25,279.75" ++ rest;
    const text = csv_header ++ "FIRST,2026-001A" ++ good ++
        "SECONDS,2026-001A,2026-12-22T00:00:nan,1.0027,.0005,51.6,120.5,80.25,279.75" ++ rest ++
        "DATE,2026-001A,2026-02-30T26:65:00,1.0027,.0005,51.6,120.5,80.25,279.75" ++ rest ++
        "MOTION,2026-001A,2026-12-22T00:00:00,inf,.0005,51.6,120.5,80.25,279.75" ++ rest ++
        "ANGLE,2026-001A,2026-12-22T00:00:00,1.0027,.0005,51.6,nan,80.25,279.75" ++ rest ++
        "DRAG,2026-001A,2026-12-22T00:00:00,1.0027,.0005,51.6,120.5,80.25,279.75,0,U,100001,999,1,-inf,0,0\n" ++
        "LAST,2026-001A" ++ good;
    var reader: Reader = .init(text);
    try std.testing.expectEqualStrings("FIRST", reader.next().?.name.get());
    try std.testing.expectEqualStrings("LAST", reader.next().?.name.get());
    try std.testing.expectEqual(null, reader.next());
}

/// A line of elements with the right digit at its end.
fn withSum(line: *const [68]u8) [69]u8 {
    var whole: [69]u8 = line.* ++ "0".*;
    while (!isIntact(&whole)) whole[68] += 1;
    return whole;
}

test "two lines need a day of their year and the same satellite" {
    const two = withSum("2 88888  72.8435 115.9689 0086731  52.6988 110.5714 16.05824518  105");
    const other = withSum("2 88889  72.8435 115.9689 0086731  52.6988 110.5714 16.05824518  105");
    const good = withSum("1 88888U          80366.98708465  .00073094  13844-3  66816-4 0    8");
    const ordinary_year = withSum("1 88888U          81366.98708465  .00073094  13844-3  66816-4 0    8");
    const day_zero = withSum("1 88888U          80000.98708465  .00073094  13844-3  66816-4 0    8");
    const beyond = withSum("1 88888U          80367.00000000  .00073094  13844-3  66816-4 0    8");
    const not_finite = withSum("1 88888U          80         nan  .00073094  13844-3  66816-4 0    8");
    for ([_][69]u8{ ordinary_year, day_zero, beyond, not_finite }) |one| try std.testing.expectError(error.InvalidTime, parseTwoLines("", &one, &two));
    try std.testing.expectError(error.OtherSatellite, parseTwoLines("", &good, &other));
    var reader: Reader = .init(&(day_zero ++ "\n".* ++ two ++ "\n".* ++ good ++ "\n".* ++ other ++ "\nLAST\n".* ++ good ++ "\n".* ++ two));
    try std.testing.expectEqualStrings("LAST", reader.next().?.name.get());
    try std.testing.expectEqual(null, reader.next());
}

test "a letter stands for the first two digits of a large number" {
    try std.testing.expectEqual(100000, try catalogueNumber("A0000"));
    try std.testing.expectEqual(180001, try catalogueNumber("J0001"));
    try std.testing.expectEqual(5, try catalogueNumber("    5"));
    try std.testing.expectError(error.InvalidNumber, catalogueNumber("I0000"));
}
