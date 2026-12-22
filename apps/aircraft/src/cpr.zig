//! Positions in ADS-B are sent in the Compact Position Reporting format: only where in a zone of the
//! Earth the aircraft is, with two sets of zones, even and odd, that messages take turns with. Two
//! messages of both kinds give the place, and so does one with a place nearby that is known.

const std = @import("std");
const kit = @import("kit");
const Coordinates = @import("mode_s.zig").Coordinates;

const Place = kit.geo.Place;
const tau = std.math.tau;

/// Positions have 17 bits.
const steps = 131072.0;

fn part(value: u17) f64 {
    return @as(f64, @floatFromInt(value)) / steps;
}

/// How many zones of longitude there are at a latitude: 59 at the equator and 1 at the poles.
fn zonesAt(latitude: f64) f64 {
    const lat = @abs(latitude);
    if (lat < 1e-9) return 59;
    if (lat > 87) return 1;
    if (lat == 87) return 2;
    const cosine = @cos(lat * tau / 360);
    const share = 1 - (1 - @cos(tau / 60.0)) / (cosine * cosine);
    return @floor(tau / std.math.acos(share));
}

/// Aircraft on the ground send the same 17 bits for a quarter of the zone, so four times finer.
fn span(is_surface: bool) f64 {
    return if (is_surface) 90 else 360;
}

fn wrapped(longitude: f64) f64 {
    return @mod(longitude + 180, 360) - 180;
}

/// The place from an even and an odd message of the same aircraft, sent within a few seconds. The
/// newer one says where it is. On the ground there are several, and the one nearest to `near` counts.
pub fn global(even: Coordinates, odd: Coordinates, is_odd_newer: bool, is_surface: bool, near: ?Place) ?Place {
    if (is_surface and near == null) return null;
    const whole = span(is_surface);
    const lat_even = part(even.latitude);
    const lat_odd = part(odd.latitude);
    const zone = @floor(59 * lat_even - 60 * lat_odd + 0.5);
    var south_even = whole / 60 * (@mod(zone, 60) + lat_even);
    var south_odd = whole / 59 * (@mod(zone, 59) + lat_odd);
    if (is_surface) {
        // One place in each hemisphere: 90 degrees apart.
        if (south_even - near.?.latitude > 45) south_even -= 90;
        if (south_odd - near.?.latitude > 45) south_odd -= 90;
    } else {
        if (south_even >= 270) south_even -= 360;
        if (south_odd >= 270) south_odd -= 360;
    }
    if (@abs(south_even) > 90 or @abs(south_odd) > 90) return null;
    // The aircraft went over a border of zones between the two.
    const zones = zonesAt(south_even);
    if (zones != zonesAt(south_odd)) return null;

    const latitude = if (is_odd_newer) south_odd else south_even;
    const lon_even = part(even.longitude);
    const lon_odd = part(odd.longitude);
    const m = @floor(lon_even * (zones - 1) - lon_odd * zones + 0.5);
    const count = @max(zones - @as(f64, if (is_odd_newer) 1 else 0), 1);
    var longitude = whole / count * (@mod(m, count) + if (is_odd_newer) lon_odd else lon_even);
    if (is_surface) {
        // Four places, 90 degrees apart.
        longitude += 90 * @round((near.?.longitude - longitude) / 90);
    }
    return .{ .latitude = latitude, .longitude = wrapped(longitude) };
}

/// The place from one message, near one that is known: within 180 nautical miles, or 45 on the ground.
pub fn local(at: Coordinates, is_surface: bool, near: Place) ?Place {
    const odd: f64 = if (at.is_odd) 1 else 0;
    const height = span(is_surface) / (60 - odd);
    const lat = part(at.latitude);
    const row = @floor(near.latitude / height) + @floor(0.5 + @mod(near.latitude, height) / height - lat);
    const latitude = height * (row + lat);
    if (@abs(latitude) > 90) return null;
    const width = span(is_surface) / @max(zonesAt(latitude) - odd, 1);
    const lon = part(at.longitude);
    const column = @floor(near.longitude / width) + @floor(0.5 + @mod(near.longitude, width) / width - lon);
    return .{ .latitude = latitude, .longitude = wrapped(width * (column + lon)) };
}

/// The bits for a place, for samples.
pub fn encode(place: Place, is_odd: bool, is_surface: bool) Coordinates {
    const odd: f64 = if (is_odd) 1 else 0;
    const height = span(is_surface) / (60 - odd);
    const lat = @floor(steps * @mod(place.latitude, height) / height + 0.5);
    const latitude = height * (lat / steps + @floor(place.latitude / height));
    const width = span(is_surface) / @max(zonesAt(latitude) - odd, 1);
    const lon = @floor(steps * @mod(place.longitude, width) / width + 0.5);
    return .{ .is_odd = is_odd, .latitude = @truncate(@as(u32, @intFromFloat(lat))), .longitude = @truncate(@as(u32, @intFromFloat(lon))) };
}

const mode_s = @import("mode_s.zig");

fn coordinatesOf(line: []const u8) Coordinates {
    return switch (mode_s.decode(&mode_s.parseLine(line).?).?.data) {
        .airborne => |airborne| airborne.coordinates,
        .surface => |surface| surface.coordinates,
        else => unreachable,
    };
}

fn expectPlace(latitude: f64, longitude: f64, place: ?Place) !void {
    try std.testing.expectApproxEqAbs(latitude, place.?.latitude, 1e-5);
    try std.testing.expectApproxEqAbs(longitude, place.?.longitude, 1e-5);
}

test "the published pair in the air gives its place, and each half does with a place nearby" {
    const even = coordinatesOf("*8D40621D58C382D690C8AC2863A7;");
    const odd = coordinatesOf("*8D40621D58C386435CC412692AD6;");
    // The even one is the newer.
    try expectPlace(52.25720, 3.91937, global(even, odd, false, false, null));
    try expectPlace(52.25720, 3.91937, local(even, false, .{ .latitude = 52.258, .longitude = 3.918 }));
}

test "the published pair on the ground gives its place near the receiver" {
    const near: Place = .{ .latitude = 51.990, .longitude = 4.375 };
    const even = coordinatesOf("*8C4841753AAB238733C8CD4020B1;");
    const odd = coordinatesOf("*8C4841753A8A35323FAEBDAC702D;");
    try expectPlace(52.32061, 4.73473, global(even, odd, true, true, near));
    try std.testing.expectEqual(null, global(even, odd, true, true, null));
    try expectPlace(52.320561, 4.735735, local(coordinatesOf("*8C4841753A9A153237AEF0F275BE;"), true, near));
}

test "the zones get fewer towards the poles" {
    try std.testing.expectEqual(59, zonesAt(0));
    try std.testing.expectEqual(59, zonesAt(10.4));
    try std.testing.expectEqual(58, zonesAt(10.5));
    try std.testing.expectEqual(36, zonesAt(-52.2));
    try std.testing.expectEqual(2, zonesAt(86.9));
    try std.testing.expectEqual(1, zonesAt(89));
}

test "any place comes back from its two halves" {
    var prng: std.Random.DefaultPrng = .init(1090);
    const random = prng.random();
    var same_zone: usize = 0;
    for (0..20_000) |_| {
        const place: Place = .{ .latitude = random.float(f64) * 176 - 88, .longitude = random.float(f64) * 359.9 - 179.95 };
        for ([_]bool{ false, true }) |is_surface| {
            const even = encode(place, false, is_surface);
            const odd = encode(place, true, is_surface);
            // The receiver is somewhere within 40 km.
            const near = kit.geo.moved(place, random.float(f64) * 360, random.float(f64) * 40);
            for ([_]?Place{ global(even, odd, true, is_surface, near), global(even, odd, false, is_surface, near), local(even, is_surface, near), local(odd, is_surface, near) }) |found| {
                // None when the two halves round to both sides of a border.
                try std.testing.expect(kit.geo.distanceKm(place, found orelse continue) < 0.01);
                same_zone += 1;
            }
        }
    }
    try std.testing.expect(same_zone > 159_000);
}
