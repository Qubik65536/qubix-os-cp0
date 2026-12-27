//! NMEA sentences, the text a GPS receiver writes each second: RMC for time, position, speed
//! and course, GGA for the fix, satellites in use, HDOP and altitude, GSA for a fix with or
//! without height, PDOP and VDOP, GSV for satellites in view.

const std = @import("std");

/// The satellite systems that send a GSV of their own: GPS, GLONASS, Galileo, BeiDou under both
/// its names, QZSS and NavIC. Any other talker is counted together.
const talkers = [_][]const u8{ "GP", "GL", "GA", "GB", "BD", "GQ", "GI" };

/// What the receiver last said. Live values are null while there is no fix.
pub const Reading = struct {
    /// UTC hours, minutes and seconds.
    time: ?[3]u8 = null,
    /// The UTC date from RMC: the year, month and day.
    date: ?[3]u16 = null,
    has_fix: bool = false,
    latitude: ?f64 = null,
    longitude: ?f64 = null,
    speed_kmh: ?f64 = null,
    course: ?f64 = null,
    altitude: ?f64 = null,
    /// 3 for a fix with a height, 2 for one without, or null when GSA hasn't said so.
    dimensions: ?u8 = null,
    pdop: ?f64 = null,
    hdop: ?f64 = null,
    vdop: ?f64 = null,
    used: ?u8 = null,
    /// The times that the last RMC and the last GGA with a fix give, as they write them.
    rmc_at: ?f64 = null,
    gga_at: ?f64 = null,
    /// Satellites in view by talker, since each satellite system sends its own GSV.
    views: [talkers.len + 1]?u8 = @splat(null),

    /// The satellites in view of every system together, or null before the first GSV.
    pub fn inView(self: *const Reading) ?u8 {
        var sum: ?u8 = null;
        for (self.views) |view| if (view) |count| {
            sum = (sum orelse 0) +| count;
        };
        return sum;
    }

    /// Whether the position and the altitude are of the same moment. Some receivers send GGA
    /// before RMC and others after it, so between the two they are a second apart.
    pub fn isWhole(self: *const Reading) bool {
        return self.has_fix and self.rmc_at != null and self.rmc_at == self.gga_at;
    }

    /// Clears what only GGA says.
    pub fn loseGga(self: *Reading) void {
        self.altitude = null;
        self.hdop = null;
        self.used = null;
        self.gga_at = null;
    }

    /// Clears the live values, as when the fix is lost.
    fn loseFix(self: *Reading) void {
        self.has_fix = false;
        self.latitude = null;
        self.longitude = null;
        self.speed_kmh = null;
        self.course = null;
        self.altitude = null;
        self.dimensions = null;
        self.pdop = null;
        self.hdop = null;
        self.vdop = null;
        self.gga_at = null;
    }
};

pub const Kind = enum { rmc, gga, gsa, gsv, other, invalid };

/// Whether the two hex digits after * match the XOR of the characters between $ and *. A
/// sentence without them was cut short, and its last number may be a wrong one.
fn checksumHolds(line: []const u8) bool {
    const star = std.mem.lastIndexOfScalar(u8, line, '*') orelse return false;
    if (star + 3 > line.len) return false;
    const given = std.fmt.parseInt(u8, line[star + 1 .. star + 3], 16) catch return false;
    var sum: u8 = 0;
    for (line[1..star]) |character| sum ^= character;
    return sum == given;
}

/// A number as sentences write it: digits, with a minus and decimals if needed. Never an
/// exponent or "nan", which parseFloat also reads, nor a size that no reading has.
fn number(text: []const u8) ?f64 {
    if (std.mem.indexOfNone(u8, text, "0123456789.-") != null) return null;
    const value = std.fmt.parseFloat(f64, text) catch return null;
    return if (@abs(value) < 1_000_000) value else null;
}

const Axis = enum { latitude, longitude };

/// "4807.038" with "N" is 48 degrees and 7.038 minutes north.
fn parseCoordinate(axis: Axis, value: []const u8, hemisphere: []const u8) ?f64 {
    const dot = std.mem.indexOfScalar(u8, value, '.') orelse value.len;
    if (dot < 3 or hemisphere.len != 1) return null;
    const degrees = number(value[0 .. dot - 2]) orelse return null;
    const minutes = number(value[dot - 2 ..]) orelse return null;
    const most: f64, const positive: u8, const negative: u8 = switch (axis) {
        .latitude => .{ 90, 'N', 'S' },
        .longitude => .{ 180, 'E', 'W' },
    };
    const sign: f64 = if (hemisphere[0] == positive) 1 else if (hemisphere[0] == negative) -1 else return null;
    const result = degrees + minutes / 60;
    if (degrees < 0 or minutes < 0 or minutes >= 60 or result > most) return null;
    return sign * result;
}

fn parseTime(text: []const u8) ?[3]u8 {
    if (text.len < 6) return null;
    const hours = std.fmt.parseInt(u8, text[0..2], 10) catch return null;
    const minutes = std.fmt.parseInt(u8, text[2..4], 10) catch return null;
    const seconds = std.fmt.parseInt(u8, text[4..6], 10) catch return null;
    if (hours > 23 or minutes > 59 or seconds > 60) return null;
    return .{ hours, minutes, seconds };
}

/// "191226" is Dec 19, 2026. Receivers send two digits of the year: this century's.
fn parseDate(text: []const u8) ?[3]u16 {
    if (text.len != 6) return null;
    const day = std.fmt.parseInt(u16, text[0..2], 10) catch return null;
    const month = std.fmt.parseInt(u16, text[2..4], 10) catch return null;
    const year = std.fmt.parseInt(u16, text[4..6], 10) catch return null;
    if (month < 1 or month > 12) return null;
    // A day that the month doesn't have would date a point of the track on another day.
    if (day < 1 or day > daysIn(2000 + year, month)) return null;
    return .{ 2000 + year, month, day };
}

fn daysIn(year: u16, month: u16) u16 {
    return std.time.epoch.getDaysInMonth(year, @fromBackingInt(@intCast(month)));
}

fn nextDay(date: [3]u16) [3]u16 {
    if (date[2] < daysIn(date[0], date[1])) return .{ date[0], date[1], date[2] + 1 };
    return if (date[1] < 12) .{ date[0], date[1] + 1, 1 } else .{ date[0] + 1, 1, 1 };
}

fn dayBefore(date: [3]u16) [3]u16 {
    if (date[2] > 1) return .{ date[0], date[1], date[2] - 1 };
    if (date[1] == 1) return .{ date[0] - 1, 12, 31 };
    return .{ date[0], date[1] - 1, daysIn(date[0], date[1] - 1) };
}

/// The furthest that a clock without a date is taken to have gone. RMC comes each second.
const longest_step_s = 600;

/// The day of a sentence that gives only the time. Just after midnight it is the next day, and a clock that
/// was put back over midnight is in the day before. Null when the time doesn't say which day it is.
fn dayAt(before: [3]u16, last: [3]u8, time: [3]u8) ?[3]u16 {
    const seconds = struct {
        fn of(clock: [3]u8) i64 {
            return @as(i64, clock[0]) * 3600 + @as(i64, clock[1]) * 60 + clock[2];
        }
    }.of;
    const step = seconds(time) - seconds(last);
    if (step <= longest_step_s - 86_400) return nextDay(before);
    if (step >= 86_400 - longest_step_s) return dayBefore(before);
    return if (step >= -longest_step_s) before else null;
}

/// The moment of a sentence as it writes it, with its fractions, or null for a time that no clock has.
fn moment(text: []const u8) ?f64 {
    return if (parseTime(text) != null) number(text) else null;
}

/// Applies one sentence to the reading and says which it was.
pub fn apply(raw: []const u8, reading: *Reading) Kind {
    // When the end of a line is lost, the next sentence follows on the same one.
    const start = std.mem.lastIndexOfScalar(u8, raw, '$') orelse return .invalid;
    const line = std.mem.trim(u8, raw[start..], " \r\n");
    if (line.len < 7 or !checksumHolds(line)) return .invalid;
    const end = std.mem.lastIndexOfScalar(u8, line, '*') orelse line.len;
    var fields: [20][]const u8 = undefined;
    var count: usize = 0;
    var parts = std.mem.splitScalar(u8, line[1..end], ',');
    while (parts.next()) |part| : (count += 1) {
        if (count == fields.len) break;
        fields[count] = part;
    }
    // The talker, such as GP or GN, comes before the sentence name.
    const name = if (fields[0].len == 5) fields[0][2..] else return .other;
    const field = struct {
        fn at(all: []const []const u8, index: usize) []const u8 {
            return if (index < all.len) all[index] else "";
        }
    }.at;
    const all = fields[0..count];
    if (std.mem.eql(u8, name, "RMC")) {
        const last = reading.time;
        const time = parseTime(field(all, 1));
        reading.time = time orelse last;
        reading.date = parseDate(field(all, 9)) orelse if (reading.date != null and last != null and time != null) dayAt(reading.date.?, last.?, time.?) else reading.date;
        reading.rmc_at = moment(field(all, 1));
        const latitude = parseCoordinate(.latitude, field(all, 3), field(all, 4));
        const longitude = parseCoordinate(.longitude, field(all, 5), field(all, 6));
        // A fix without a position is none, whatever the sentence says.
        if (!std.mem.eql(u8, field(all, 2), "A") or latitude == null or longitude == null) {
            reading.loseFix();
            return .rmc;
        }
        reading.has_fix = true;
        reading.latitude = latitude;
        reading.longitude = longitude;
        reading.speed_kmh = if (number(field(all, 7))) |knots| knots * 1.852 else null;
        reading.course = number(field(all, 8));
        return .rmc;
    }
    if (std.mem.eql(u8, name, "GGA")) {
        reading.used = std.fmt.parseInt(u8, field(all, 7), 10) catch null;
        const quality = std.fmt.parseInt(u8, field(all, 6), 10) catch 0;
        if (quality == 0) {
            reading.loseFix();
            return .gga;
        }
        reading.gga_at = moment(field(all, 1));
        reading.hdop = number(field(all, 8));
        reading.altitude = number(field(all, 9));
        return .gga;
    }
    if (std.mem.eql(u8, name, "GSA")) {
        // Each satellite system sends its own, and one without a satellite in use may say that
        // there is no fix. RMC and GGA say that for all of them.
        const dimensions = std.fmt.parseInt(u8, field(all, 2), 10) catch return .gsa;
        if (dimensions != 2 and dimensions != 3) return .gsa;
        reading.dimensions = dimensions;
        reading.pdop = number(field(all, 15)) orelse reading.pdop;
        reading.vdop = number(field(all, 17)) orelse reading.vdop;
        return .gsa;
    }
    if (std.mem.eql(u8, name, "GSV")) {
        const place = for (talkers, 0..) |talker, index| {
            if (std.mem.eql(u8, fields[0][0..2], talker)) break index;
        } else talkers.len;
        reading.views[place] = std.fmt.parseInt(u8, field(all, 3), 10) catch reading.views[place];
        return .gsv;
    }
    return .other;
}

test "a fix is read from RMC and GGA" {
    var reading: Reading = .{};
    try std.testing.expectEqual(Kind.rmc, apply("$GPRMC,120000.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A*52\r\n", &reading));
    try std.testing.expectEqual(Kind.gga, apply("$GPGGA,120000.00,0000.0060,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,,*5D", &reading));
    try std.testing.expectEqual(Kind.gsv, apply("$GPGSV,1,1,12*7A", &reading));
    try std.testing.expect(reading.has_fix);
    try std.testing.expectApproxEqAbs(0.0001, reading.latitude.?, 1e-9);
    try std.testing.expectApproxEqAbs(4.852, reading.speed_kmh.?, 0.01);
    try std.testing.expectEqual(120, reading.altitude.?);
    try std.testing.expectEqual(8, reading.used.?);
    try std.testing.expectEqual(12, reading.inView().?);
    try std.testing.expectEqual([3]u8{ 12, 0, 0 }, reading.time.?);
    try std.testing.expectEqual([3]u16{ 2026, 12, 19 }, reading.date.?);
}

test "a lost fix clears the live values" {
    var reading: Reading = .{};
    _ = apply("$GPRMC,120000.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A*52", &reading);
    _ = apply("$GPRMC,120100.00,V,,,,,,,191226,,,N*70", &reading);
    try std.testing.expect(!reading.has_fix);
    try std.testing.expectEqual(null, reading.latitude);
    try std.testing.expectEqual([3]u8{ 12, 1, 0 }, reading.time.?);
}

test "coordinates and checksums" {
    try std.testing.expectApproxEqAbs(48.1173, parseCoordinate(.latitude, "4807.038", "N").?, 1e-4);
    try std.testing.expectApproxEqAbs(-11.5167, parseCoordinate(.longitude, "01131.000", "W").?, 1e-4);
    try std.testing.expectEqual(null, parseCoordinate(.latitude, "12", "N"));
    // North of the equator is no place on the longitude.
    try std.testing.expectEqual(null, parseCoordinate(.latitude, "0100.0", "E"));
    try std.testing.expectEqual(null, parseCoordinate(.longitude, "00100.0", "N"));
    var reading: Reading = .{};
    try std.testing.expectEqual(Kind.invalid, apply("$GPGSV,1,1,12*7B", &reading)); // wrong checksum
    try std.testing.expectEqual(Kind.invalid, apply("garbage", &reading));
}

/// A sentence with its checksum, for the tests.
fn sentence(body: []const u8, buffer: []u8) []const u8 {
    var sum: u8 = 0;
    for (body) |character| sum ^= character;
    return std.fmt.bufPrint(buffer, "${s}*{X:0>2}", .{ body, sum }) catch unreachable;
}

test "a sentence that was cut short changes nothing" {
    const whole = "$GPRMC,120000.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A*52";
    for (0..whole.len) |length| {
        var reading: Reading = .{};
        try std.testing.expectEqual(Kind.invalid, apply(whole[0..length], &reading));
        try std.testing.expectEqual(Reading{}, reading);
    }
}

test "numbers that no reading has are left out" {
    for ([_][2][]const u8{ .{ "9100.000", "N" }, .{ "0060.000", "N" }, .{ "nan", "N" }, .{ "00inf", "N" }, .{ "001e3", "N" }, .{ "-100.0", "N" }, .{ "0100.0", "" }, .{ "0100.0", "NE" } }) |case| {
        try std.testing.expectEqual(null, parseCoordinate(.latitude, case[0], case[1]));
    }
    try std.testing.expectEqual(null, parseCoordinate(.longitude, "18100.000", "E"));
    var buffer: [128]u8 = undefined;
    var reading: Reading = .{};
    _ = apply(sentence("GPRMC,120000.00,A,0000.0060,N,00000.0060,E,1e300,inf,191226,,,A", &buffer), &reading);
    _ = apply(sentence("GPGGA,120000.00,0000.0060,N,00000.0060,E,1,08,nan,99999999999999999999.0,M,0.0,M,,", &buffer), &reading);
    try std.testing.expect(reading.has_fix and reading.latitude != null);
    try std.testing.expectEqual(null, reading.speed_kmh);
    try std.testing.expectEqual(null, reading.course);
    try std.testing.expectEqual(null, reading.hdop);
    try std.testing.expectEqual(null, reading.altitude);
}

test "GSA says whether the fix has a height, and how well the satellites are spread" {
    var buffer: [128]u8 = undefined;
    var reading: Reading = .{};
    _ = apply(sentence("GNRMC,120000.000,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A", &buffer), &reading);
    try std.testing.expectEqual(Kind.gsa, apply(sentence("GNGSA,A,3,10,18,31,,,,,,,,,,2.1,0.9,1.9,1", &buffer), &reading));
    // A system without a satellite in use changes nothing.
    for ([_][]const u8{ "GNGSA,A,1,,,,,,,,,,,,,99.9,99.9,99.9,2", "GNGSA,A,3,,,,,,,,,,,,,,,,4", "GNGSA,A,,", "GNGSA" }) |body| {
        try std.testing.expectEqual(Kind.gsa, apply(sentence(body, &buffer), &reading));
    }
    try std.testing.expectEqual(3, reading.dimensions.?);
    try std.testing.expectEqual(2.1, reading.pdop.?);
    try std.testing.expectEqual(1.9, reading.vdop.?);
    try std.testing.expect(reading.has_fix);
    _ = apply(sentence("BDGSA,A,2,06,07,11,,,,,,,,,,6.3,3.1,5.4", &buffer), &reading);
    try std.testing.expectEqual(2, reading.dimensions.?);
    // GSA doesn't give a fix, and a lost one takes its values along.
    _ = apply(sentence("GNGGA,120001.000,,,,,0,00,99.9,,,,,,", &buffer), &reading);
    try std.testing.expect(!reading.has_fix and reading.dimensions == null and reading.pdop == null and reading.vdop == null);
    _ = apply(sentence("GNGSA,A,3,10,18,31,,,,,,,,,,2.1,0.9,1.9,1", &buffer), &reading);
    try std.testing.expect(!reading.has_fix);
}

test "a fix without a position is none" {
    var buffer: [128]u8 = undefined;
    for ([_][]const u8{ "GNRMC,120000.00,A,,,,,2.62,60.0,191226,,,A", "GNRMC,120000.00,A,0000.0060,N,,,2.62,60.0,191226,,,A" }) |body| {
        var reading: Reading = .{ .has_fix = true, .latitude = 1, .longitude = 1, .speed_kmh = 5 };
        try std.testing.expectEqual(Kind.rmc, apply(sentence(body, &buffer), &reading));
        try std.testing.expect(!reading.has_fix and reading.latitude == null and reading.speed_kmh == null);
    }
}

test "a sentence after the start of a lost one still counts" {
    var reading: Reading = .{};
    try std.testing.expectEqual(Kind.gsv, apply("$GNGGA,1200$GPGSV,1,1,12*7A\r", &reading));
    try std.testing.expectEqual(12, reading.inView().?);
    try std.testing.expectEqual(Kind.invalid, apply("$GPGSV,1,1,12*7A$GNGG", &reading));
}

test "the position and the altitude belong together in either order" {
    var buffer: [128]u8 = undefined;
    var reading: Reading = .{};
    const steps = [_]struct { []const u8, bool }{
        .{ "GNGGA,120000.000,0000.0060,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,,", false },
        .{ "GNRMC,120000.000,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A", true },
        .{ "GNGGA,120001.000,0000.0063,N,00000.0067,E,1,08,0.9,121.0,M,0.0,M,,", false },
        .{ "GNRMC,120001.000,A,0000.0063,N,00000.0067,E,2.65,62.7,191226,,,A", true },
        .{ "GNRMC,120002.000,A,0000.0066,N,00000.0073,E,2.68,65.3,191226,,,A", false },
        .{ "GNGGA,120002.000,0000.0066,N,00000.0073,E,1,08,0.9,122.0,M,0.0,M,,", true },
        .{ "GNRMC,120003.000,V,,,,,,,191226,,,N", false },
    };
    for (steps) |step| {
        _ = apply(sentence(step[0], &buffer), &reading);
        try std.testing.expectEqual(step[1], reading.isWhole());
    }
}

test "satellites in view are the sum of every system" {
    var buffer: [128]u8 = undefined;
    var reading: Reading = .{};
    try std.testing.expectEqual(null, reading.inView());
    // Two rounds: a system's new count replaces its old one.
    for ([_][]const u8{ "GPGSV,3,1,11", "GPGSV,3,2,11", "BDGSV,1,1,04", "GLGSV,1,1,03", "GPGSV,3,1,10", "BDGSV,1,1,04" }) |body| {
        try std.testing.expectEqual(Kind.gsv, apply(sentence(body, &buffer), &reading));
    }
    try std.testing.expectEqual(17, reading.inView().?);
    // A count that can't be read keeps the last one.
    _ = apply(sentence("GPGSV,3,1,", &buffer), &reading);
    try std.testing.expectEqual(17, reading.inView().?);
}

test "a point needs an axis, a quality and a time that can be read" {
    var buffer: [128]u8 = undefined;
    const rmc = "GNRMC,120000.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A";
    const gga = "GNGGA,120000.00,0000.0060,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,,";
    for ([_][2][]const u8{
        .{ "GNRMC,120000.00,A,0000.0060,E,00000.0060,N,2.62,60.0,191226,,,A", gga },
        .{ rmc, "GNGGA,120000.00,0000.0060,N,00000.0060,E,x,08,0.9,120.0,M,0.0,M,," },
        .{ "GNRMC,996199.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A", "GNGGA,996199.00,0000.0060,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,," },
    }) |pair| {
        var reading: Reading = .{};
        for (pair) |body| _ = apply(sentence(body, &buffer), &reading);
        try std.testing.expect(!reading.isWhole());
    }
    var reading: Reading = .{};
    for ([_][]const u8{ rmc, gga }) |body| _ = apply(sentence(body, &buffer), &reading);
    try std.testing.expect(reading.isWhole());
}

test "a day that the month doesn't have is no date" {
    try std.testing.expectEqual([3]u16{ 2028, 2, 29 }, parseDate("290228").?);
    for ([_][]const u8{ "300226", "290226", "310426", "000126", "320126", "011326" }) |text| try std.testing.expectEqual(null, parseDate(text));
}

test "a midnight without a date is a new day, and a small step back isn't" {
    var buffer: [128]u8 = undefined;
    for ([_]struct { []const u8, []const u8, []const u8, ?[3]u16 }{
        .{ "235959", "191226", "000000", .{ 2026, 12, 20 } },
        .{ "235960", "311226", "000000", .{ 2027, 1, 1 } },
        .{ "235959", "280228", "000001", .{ 2028, 2, 29 } },
        .{ "235959", "290228", "000001", .{ 2028, 3, 1 } },
        .{ "000000", "010328", "235959", .{ 2028, 2, 29 } },
        .{ "000000", "010127", "235959", .{ 2026, 12, 31 } },
        .{ "120002", "191226", "120001", .{ 2026, 12, 19 } },
        .{ "120002", "191226", "130002", .{ 2026, 12, 19 } },
        // Six hours back is no correction, and not the next day either.
        .{ "180000", "191226", "120000", null },
    }) |case| {
        var reading: Reading = .{};
        var body: [96]u8 = undefined;
        _ = apply(sentence(try std.fmt.bufPrint(&body, "GNRMC,{s}.00,A,0000.0060,N,00000.0060,E,2.62,60.0,{s},,,A", .{ case[0], case[1] }), &buffer), &reading);
        _ = apply(sentence(try std.fmt.bufPrint(&body, "GNRMC,{s}.00,A,0000.0060,N,00000.0060,E,2.62,60.0,,,,A", .{case[2]}), &buffer), &reading);
        try std.testing.expectEqual(case[3], reading.date);
        // The date that the receiver gives always counts.
        _ = apply(sentence("GNRMC,120000.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A", &buffer), &reading);
        try std.testing.expectEqual([3]u16{ 2026, 12, 19 }, reading.date.?);
    }
}

test "random lines never crash" {
    var prng: std.Random.DefaultPrng = .init(0x9935);
    const random = prng.random();
    var line: [80]u8 = undefined;
    var reading: Reading = .{};
    const pieces = [_][]const u8{ "$GPRMC", "$GNGGA", "$GNGSA", "$GPGSV", ",", "A", "V", "N", "E", "1", "08", "4807.038", "*52", "..", "" };
    for (0..20000) |_| {
        var length: usize = 0;
        for (0..random.uintLessThan(usize, 16)) |_| {
            const piece = pieces[random.uintLessThan(usize, pieces.len)];
            if (length + piece.len > line.len) break;
            @memcpy(line[length..][0..piece.len], piece);
            length += piece.len;
        }
        _ = apply(line[0..length], &reading);
    }
}
