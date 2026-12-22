//! Places on the Earth and directions from one to another: distance, bearing, and where to look for
//! something in the sky. Angles are in degrees and distances in kilometres. The Earth is the
//! ellipsoid of WGS 84, as GPS has it; only distances along the ground take it as a ball, which is
//! right within half a percent.

const std = @import("std");

const tau = std.math.tau;

const equator_km = 6378.137;
const flattening = 1.0 / 298.257223563;
const mean_radius_km = 6371.0;

pub const Place = struct {
    /// North is positive.
    latitude: f64,
    /// East is positive.
    longitude: f64,
    altitude_km: f64 = 0,
};

/// Where something is, as seen from a place.
pub const Look = struct {
    /// From north by way of east, 0 to 360.
    azimuth: f64,
    /// Over the horizon, -90 to 90.
    elevation: f64,
    distance_km: f64,
};

fn radians(degrees: f64) f64 {
    return degrees * tau / 360;
}

/// Radians as degrees from 0 to 360.
fn turned(angle: f64) f64 {
    return @mod(angle * 360 / tau, 360);
}

pub fn dot(a: [3]f64, b: [3]f64) f64 {
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}

/// A place as distances from the centre of the Earth, with axes that turn with it: to 0° N 0° E, to
/// 0° N 90° E and to the north pole.
pub fn fromCentre(place: Place) [3]f64 {
    const lat = radians(place.latitude);
    const lon = radians(place.longitude);
    const squared = flattening * (2 - flattening);
    const curve = equator_km / @sqrt(1 - squared * @sin(lat) * @sin(lat));
    const across = (curve + place.altitude_km) * @cos(lat);
    return .{ across * @cos(lon), across * @sin(lon), (curve * (1 - squared) + place.altitude_km) * @sin(lat) };
}

/// The direction straight up at a place.
pub fn up(place: Place) [3]f64 {
    const lat = radians(place.latitude);
    const lon = radians(place.longitude);
    return .{ @cos(lat) * @cos(lon), @cos(lat) * @sin(lon), @sin(lat) };
}

/// Where to look from a place for a point given as distances from the centre of the Earth.
pub fn lookAt(from: Place, point: [3]f64) Look {
    const here = fromCentre(from);
    const lat = radians(from.latitude);
    const lon = radians(from.longitude);
    const away = [3]f64{ point[0] - here[0], point[1] - here[1], point[2] - here[2] };
    const east = dot(away, .{ -@sin(lon), @cos(lon), 0 });
    const north = dot(away, .{ -@sin(lat) * @cos(lon), -@sin(lat) * @sin(lon), @cos(lat) });
    const height = dot(away, up(from));
    const distance = @sqrt(dot(away, away));
    return .{
        .azimuth = turned(std.math.atan2(east, north)),
        .elevation = if (distance == 0) 90 else std.math.asin(std.math.clamp(height / distance, -1, 1)) * 360 / tau,
        .distance_km = distance,
    };
}

/// Along the ground, the shortest way.
pub fn distanceKm(a: Place, b: Place) f64 {
    const half_lat = @sin(radians(b.latitude - a.latitude) / 2);
    const half_lon = @sin(radians(b.longitude - a.longitude) / 2);
    const h = half_lat * half_lat + @cos(radians(a.latitude)) * @cos(radians(b.latitude)) * half_lon * half_lon;
    return 2 * mean_radius_km * std.math.asin(@min(1, @sqrt(h)));
}

/// The direction in which the shortest way to b starts at a.
pub fn bearing(a: Place, b: Place) f64 {
    const lat_a = radians(a.latitude);
    const lat_b = radians(b.latitude);
    const by = radians(b.longitude - a.longitude);
    return turned(std.math.atan2(@sin(by) * @cos(lat_b), @cos(lat_a) * @sin(lat_b) - @sin(lat_a) * @cos(lat_b) * @cos(by)));
}

/// The place at a distance and a bearing along the ground. The altitude stays.
pub fn moved(from: Place, toward: f64, km: f64) Place {
    const lat = radians(from.latitude);
    const angle = km / mean_radius_km;
    const sine = @sin(lat) * @cos(angle) + @cos(lat) * @sin(angle) * @cos(radians(toward));
    const by = std.math.atan2(@sin(radians(toward)) * @sin(angle) * @cos(lat), @cos(angle) - @sin(lat) * sine);
    return .{
        .latitude = std.math.asin(std.math.clamp(sine, -1, 1)) * 360 / tau,
        .longitude = @mod(from.longitude + by * 360 / tau + 180, 360) - 180,
        .altitude_km = from.altitude_km,
    };
}

/// The nearest of the eight points of the compass, such as "NE".
pub fn compassPoint(degrees: f64) []const u8 {
    const points = [_][]const u8{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
    return points[@as(usize, @intFromFloat(@round(@mod(degrees, 360) / 45))) % 8];
}

/// Reads a place that a person typed: "51.4779 -0.0015", with or without a comma, or with letters
/// in place of signs, "51.4779 N 0.0015 W". Latitude comes first unless the letters say otherwise.
pub fn parse(text: []const u8) ?Place {
    var values: [2]f64 = undefined;
    var letters: [2]?u8 = .{ null, null };
    var count: usize = 0;
    var waiting: ?u8 = null;
    var at: usize = 0;
    while (at < text.len) {
        const character = std.ascii.toUpper(text[at]);
        switch (character) {
            ' ', ',', ';' => at += 1,
            'N', 'S', 'E', 'W' => {
                // A letter belongs to the number before it, unless that has one.
                if (count > 0 and letters[count - 1] == null) {
                    letters[count - 1] = character;
                } else if (waiting == null) waiting = character else return null;
                at += 1;
            },
            '+', '-', '.', '0'...'9' => {
                var end = at + 1;
                while (end < text.len and (std.ascii.isDigit(text[end]) or text[end] == '.')) end += 1;
                if (count == 2) return null;
                values[count] = std.fmt.parseFloat(f64, text[at..end]) catch return null;
                letters[count] = waiting;
                waiting = null;
                count += 1;
                at = end;
            },
            else => return null,
        }
    }
    if (count != 2 or waiting != null) return null;
    var is_east_first = false;
    for (&values, letters, 0..) |*value, letter, index| {
        const named = letter orelse continue;
        if (value.* < 0) return null;
        if (named == 'S' or named == 'W') value.* = -value.*;
        const is_east = named == 'E' or named == 'W';
        if (index == 0) is_east_first = is_east else if (is_east == is_east_first and letters[0] != null) return null;
        if (index == 1 and !is_east) is_east_first = true;
    }
    const place: Place = if (is_east_first) .{ .latitude = values[1], .longitude = values[0] } else .{ .latitude = values[0], .longitude = values[1] };
    if (@abs(place.latitude) > 90 or @abs(place.longitude) > 180) return null;
    return place;
}

/// A place as a person reads it, such as "51.4779 N, 0.0015 W", with room for 32 bytes.
pub fn write(place: Place, buffer: []u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.4} {c}, {d:.4} {c}", .{
        @abs(place.latitude),  @as(u8, if (place.latitude < 0) 'S' else 'N'),
        @abs(place.longitude), @as(u8, if (place.longitude < 0) 'W' else 'E'),
    }) catch "";
}

const greenwich: Place = .{ .latitude = 51.4779, .longitude = -0.0015 };
const eiffel_tower: Place = .{ .latitude = 48.8584, .longitude = 2.2945 };

test "the way from Greenwich to the Eiffel Tower and back" {
    try std.testing.expectApproxEqAbs(335, distanceKm(greenwich, eiffel_tower), 2);
    const toward = bearing(greenwich, eiffel_tower);
    try std.testing.expectEqualStrings("SE", compassPoint(toward));
    const there = moved(greenwich, toward, distanceKm(greenwich, eiffel_tower));
    try std.testing.expectApproxEqAbs(eiffel_tower.latitude, there.latitude, 1e-6);
    try std.testing.expectApproxEqAbs(eiffel_tower.longitude, there.longitude, 1e-6);
    // Over the line where the date changes.
    try std.testing.expectApproxEqAbs(-179.5, moved(.{ .latitude = 0, .longitude = 179.5 }, 90, mean_radius_km * tau / 360.0).longitude, 1e-6);
}

test "the ellipsoid is flat at the poles, and up is up" {
    try std.testing.expectApproxEqAbs(6378.137, fromCentre(.{ .latitude = 0, .longitude = 0 })[0], 1e-9);
    try std.testing.expectApproxEqAbs(6356.7523, fromCentre(.{ .latitude = 90, .longitude = 0 })[2], 1e-3);
    var above = greenwich;
    above.altitude_km = 400;
    const look = lookAt(greenwich, fromCentre(above));
    try std.testing.expectApproxEqAbs(90, look.elevation, 1e-4);
    try std.testing.expectApproxEqAbs(400, look.distance_km, 1e-6);
}

test "something high and far away is low over the horizon, in its direction" {
    var there = moved(greenwich, 270, 100);
    there.altitude_km = 10;
    const look = lookAt(greenwich, fromCentre(there));
    try std.testing.expectApproxEqAbs(270, look.azimuth, 0.7);
    // The ground bends away by 0.45 degrees over 100 km.
    try std.testing.expectApproxEqAbs(5.7 - 0.45, look.elevation, 0.1);
}

test "a typed place is read with signs or with letters, and nonsense isn't" {
    for ([_][]const u8{ "51.4779 -0.0015", "51.4779,-0.0015", " 51.4779 N, 0.0015 W ", "51.4779n 0.0015w", "N 51.4779 W 0.0015", "0.0015 W 51.4779 N", "51.4779 0.0015W" }) |text| {
        const place = parse(text) orelse {
            std.debug.print("not read: {s}\n", .{text});
            return error.TestUnexpectedResult;
        };
        try std.testing.expectApproxEqAbs(greenwich.latitude, place.latitude, 1e-9);
        try std.testing.expectApproxEqAbs(greenwich.longitude, place.longitude, 1e-9);
    }
    for ([_][]const u8{ "", "51", "51 0 3", "91 0", "51 181", "London", "51 N 3 S", "-51 S 3 E", "51..3 0", "N N 51 0" }) |text| try std.testing.expectEqual(null, parse(text));
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("51.4779 N, 0.0015 W", write(greenwich, &buffer));
    try std.testing.expectEqualStrings("89.9999 S, 179.9999 W", write(.{ .latitude = -89.9999, .longitude = -179.9999 }, &buffer));
}

test "points of the compass" {
    try std.testing.expectEqualStrings("N", compassPoint(359));
    try std.testing.expectEqualStrings("N", compassPoint(22));
    try std.testing.expectEqualStrings("NE", compassPoint(23));
    try std.testing.expectEqualStrings("NW", compassPoint(-45));
}
