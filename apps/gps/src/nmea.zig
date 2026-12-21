//! NMEA sentences, the text a GPS receiver writes each second: RMC for time, position, speed
//! and course, GGA for the fix, satellites in use, HDOP and altitude, GSV for satellites in view.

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
    hdop: ?f64 = null,
    used: ?u8 = null,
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

    /// Clears the live values, as when the fix is lost.
    fn loseFix(self: *Reading) void {
        self.has_fix = false;
        self.latitude = null;
        self.longitude = null;
        self.speed_kmh = null;
        self.course = null;
        self.altitude = null;
        self.hdop = null;
    }
};

pub const Kind = enum { rmc, gga, gsv, other, invalid };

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

/// "4807.038" with "N" is 48 degrees and 7.038 minutes north.
pub fn parseCoordinate(value: []const u8, hemisphere: []const u8) ?f64 {
    const dot = std.mem.indexOfScalar(u8, value, '.') orelse value.len;
    if (dot < 3 or hemisphere.len != 1) return null;
    const degrees = number(value[0 .. dot - 2]) orelse return null;
    const minutes = number(value[dot - 2 ..]) orelse return null;
    const sign: f64, const most: f64 = switch (hemisphere[0]) {
        'N' => .{ 1, 90 },
        'S' => .{ -1, 90 },
        'E' => .{ 1, 180 },
        'W' => .{ -1, 180 },
        else => return null,
    };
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
    if (day < 1 or day > 31 or month < 1 or month > 12) return null;
    return .{ 2000 + year, month, day };
}

/// Applies one sentence to the reading and says which it was.
pub fn apply(raw: []const u8, reading: *Reading) Kind {
    const line = std.mem.trim(u8, raw, " \r\n");
    if (line.len < 7 or line[0] != '$' or !checksumHolds(line)) return .invalid;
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
        reading.time = parseTime(field(all, 1)) orelse reading.time;
        reading.date = parseDate(field(all, 9)) orelse reading.date;
        if (!std.mem.eql(u8, field(all, 2), "A")) {
            reading.loseFix();
            return .rmc;
        }
        reading.has_fix = true;
        reading.latitude = parseCoordinate(field(all, 3), field(all, 4));
        reading.longitude = parseCoordinate(field(all, 5), field(all, 6));
        reading.speed_kmh = if (number(field(all, 7))) |knots| knots * 1.852 else null;
        reading.course = number(field(all, 8));
        return .rmc;
    }
    if (std.mem.eql(u8, name, "GGA")) {
        reading.used = std.fmt.parseInt(u8, field(all, 7), 10) catch null;
        if (std.mem.eql(u8, field(all, 6), "0") or field(all, 6).len == 0) {
            reading.loseFix();
            return .gga;
        }
        reading.hdop = number(field(all, 8));
        reading.altitude = number(field(all, 9));
        return .gga;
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
    try std.testing.expectApproxEqAbs(48.1173, parseCoordinate("4807.038", "N").?, 1e-4);
    try std.testing.expectApproxEqAbs(-11.5167, parseCoordinate("01131.000", "W").?, 1e-4);
    try std.testing.expectEqual(null, parseCoordinate("12", "N"));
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
    for ([_][2][]const u8{ .{ "9100.000", "N" }, .{ "18100.000", "E" }, .{ "0060.000", "N" }, .{ "nan", "N" }, .{ "00inf", "N" }, .{ "001e3", "N" }, .{ "-100.0", "N" }, .{ "0100.0", "" }, .{ "0100.0", "NE" } }) |case| {
        try std.testing.expectEqual(null, parseCoordinate(case[0], case[1]));
    }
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

test "random lines never crash" {
    var prng: std.Random.DefaultPrng = .init(0x9935);
    const random = prng.random();
    var line: [80]u8 = undefined;
    var reading: Reading = .{};
    const pieces = [_][]const u8{ "$GPRMC", "$GNGGA", "$GPGSV", ",", "A", "V", "N", "E", "1", "08", "4807.038", "*52", "..", "" };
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
