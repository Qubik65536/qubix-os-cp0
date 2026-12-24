//! Map pins as geo URIs (RFC 5870), such as geo:0.00000,0.00000;u=10: latitude and
//! longitude in degrees of WGS-84, an optional altitude in metres and an optional uncertainty.

const std = @import("std");

pub const Pin = struct {
    latitude: f64,
    longitude: f64,
    altitude: ?f64 = null,
    /// How far off the position may be, in metres.
    uncertainty: ?f64 = null,
    /// The numbers exactly as written, to show them without rounding.
    latitude_text: []const u8 = "",
    longitude_text: []const u8 = "",
    altitude_text: []const u8 = "",
};

pub const Error = error{ NotGeo, BadNumber, OutOfRange, UnsupportedCrs };

/// A number as the RFC writes it: an optional minus, digits, and optional decimals.
pub fn number(text: []const u8) Error!f64 {
    const digits = if (std.mem.startsWith(u8, text, "-")) text[1..] else text;
    const dot = std.mem.indexOfScalar(u8, digits, '.') orelse digits.len;
    if (dot == 0 or dot == digits.len - 1) return error.BadNumber;
    for (digits, 0..) |character, index| {
        if (index != dot and !std.ascii.isDigit(character)) return error.BadNumber;
    }
    return std.fmt.parseFloat(f64, text) catch error.BadNumber;
}

/// Reads a geo URI. Parameters other than crs and u are allowed and left out. A query, which
/// some phones add for a label, is left out too.
pub fn parse(uri: []const u8) Error!Pin {
    if (uri.len < 4 or !std.ascii.eqlIgnoreCase(uri[0..4], "geo:")) return error.NotGeo;
    const body = uri[4 .. std.mem.indexOfScalar(u8, uri, '?') orelse uri.len];
    var params = std.mem.splitScalar(u8, body, ';');
    var coordinates = std.mem.splitScalar(u8, params.first(), ',');
    var pin: Pin = .{ .latitude = 0, .longitude = 0 };
    pin.latitude_text = coordinates.first();
    pin.longitude_text = coordinates.next() orelse return error.BadNumber;
    pin.latitude = try number(pin.latitude_text);
    pin.longitude = try number(pin.longitude_text);
    if (coordinates.next()) |altitude| {
        pin.altitude_text = altitude;
        pin.altitude = try number(altitude);
    }
    if (coordinates.next() != null) return error.BadNumber;
    if (@abs(pin.latitude) > 90 or @abs(pin.longitude) > 180) return error.OutOfRange;
    var first = true;
    while (params.next()) |param| : (first = false) {
        const equals = std.mem.indexOfScalar(u8, param, '=') orelse param.len;
        const key = param[0..equals];
        const value = if (equals < param.len) param[equals + 1 ..] else "";
        // The RFC puts crs first. WGS-84 is the only system it defines, and the default.
        if (first and std.ascii.eqlIgnoreCase(key, "crs")) {
            if (!std.ascii.eqlIgnoreCase(value, "wgs84")) return error.UnsupportedCrs;
        } else if (std.ascii.eqlIgnoreCase(key, "u")) {
            const uncertainty = try number(value);
            if (uncertainty < 0) return error.OutOfRange;
            pin.uncertainty = uncertainty;
        }
    }
    return pin;
}

/// Writes a geo URI with five decimals, about a metre at the equator.
pub fn write(pin: Pin, out: []u8) error{NoSpace}![]u8 {
    var length = (std.fmt.bufPrint(out, "geo:{d:.5},{d:.5}", .{ pin.latitude, pin.longitude }) catch return error.NoSpace).len;
    if (pin.altitude) |altitude| length += (std.fmt.bufPrint(out[length..], ",{d:.1}", .{altitude}) catch return error.NoSpace).len;
    if (pin.uncertainty) |uncertainty| length += (std.fmt.bufPrint(out[length..], ";u={d:.0}", .{uncertainty}) catch return error.NoSpace).len;
    return out[0..length];
}

test "a pin is written and read back" {
    const pins = [_]Pin{
        .{ .latitude = 0, .longitude = 0 },
        .{ .latitude = 51.47788, .longitude = -0.00147, .altitude = 46.5, .uncertainty = 10 },
        .{ .latitude = -33.85678, .longitude = 151.21530 },
    };
    for (pins) |pin| {
        var out: [64]u8 = undefined;
        const uri = try write(pin, &out);
        const back = try parse(uri);
        try std.testing.expectApproxEqAbs(pin.latitude, back.latitude, 1e-9);
        try std.testing.expectApproxEqAbs(pin.longitude, back.longitude, 1e-9);
        try std.testing.expectEqual(pin.altitude, back.altitude);
        try std.testing.expectEqual(pin.uncertainty, back.uncertainty);
    }
    var out: [64]u8 = undefined;
    try std.testing.expectEqualStrings("geo:0.00000,0.00000", try write(pins[0], &out));
}

test "the forms of the RFC, and what it refuses" {
    const full = try parse("GEO:48.2010,16.3695,183;crs=wgs84;u=40;x-name=hall?q=ignored");
    try std.testing.expectEqualStrings("48.2010", full.latitude_text);
    try std.testing.expectEqual(183, full.altitude.?);
    try std.testing.expectEqual(40, full.uncertainty.?);
    try std.testing.expectError(error.NotGeo, parse("https://example.org"));
    try std.testing.expectError(error.BadNumber, parse("geo:1.5"));
    try std.testing.expectError(error.BadNumber, parse("geo:1.,2"));
    try std.testing.expectError(error.BadNumber, parse("geo:+1,2"));
    try std.testing.expectError(error.BadNumber, parse("geo:1e3,2"));
    try std.testing.expectError(error.OutOfRange, parse("geo:91,0"));
    try std.testing.expectError(error.OutOfRange, parse("geo:0,180.5"));
    try std.testing.expectError(error.UnsupportedCrs, parse("geo:0,0;crs=moon"));
    try std.testing.expectError(error.OutOfRange, parse("geo:0,0;u=-1"));
}
