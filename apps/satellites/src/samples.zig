//! Invented satellites for the emulator and the pictures, over the Royal Observatory in Greenwich. Their
//! orbits are of kinds that exist, and their names say that they are samples.

const std = @import("std");
const kit = @import("kit");
const library = @import("library.zig");
const sgp4 = @import("sgp4.zig");

const tau = std.math.tau;

/// When the clock starts without a real one, as in the tests: Dec 18, 2026, 14:07 UTC.
pub const start_s: f64 = 1797602820;

const Orbit = struct {
    name: []const u8,
    group: library.Group,
    /// Turns a day.
    turns: f64,
    inclination: f64,
    /// From the meridian of Greenwich at midnight, and along the orbit from the equator, in degrees.
    node: f64,
    anomaly: f64,
};

const orbits = [_]Orbit{
    .{ .name = "SAMPLE STATION", .group = .visual, .turns = 15.5, .inclination = 51.6, .node = 64, .anomaly = 250 },
    .{ .name = "SAMPLE TELESCOPE", .group = .visual, .turns = 15.2, .inclination = 48.5, .node = 200, .anomaly = 40 },
    .{ .name = "SAMPLE STAGE 1", .group = .visual, .turns = 14.1, .inclination = 71, .node = 90, .anomaly = 120 },
    .{ .name = "SAMPLE STAGE 2", .group = .visual, .turns = 14.3, .inclination = 82.5, .node = 20, .anomaly = 10 },
    .{ .name = "SAMPLE STAGE 3", .group = .visual, .turns = 13.9, .inclination = 98.6, .node = 310, .anomaly = 200 },
    .{ .name = "SAMPLE STAGE 4", .group = .visual, .turns = 14.8, .inclination = 65, .node = 150, .anomaly = 300 },
    .{ .name = "SAMPLE RADIO 1", .group = .amateur, .turns = 14.8, .inclination = 64.5, .node = 260, .anomaly = 70 },
    .{ .name = "SAMPLE RADIO 2", .group = .amateur, .turns = 12.8, .inclination = 82.5, .node = 35, .anomaly = 160 },
    .{ .name = "SAMPLE RADIO 3", .group = .amateur, .turns = 15.1, .inclination = 97.6, .node = 120, .anomaly = 20 },
    .{ .name = "SAMPLE WEATHER", .group = .weather, .turns = 14.2, .inclination = 98.7, .node = 170, .anomaly = 280 },
};

const first_number = 900001;

/// Frequencies in the bands of satellites, for the numbers from first_number on.
pub const radios =
    \\900001 145.800 voice
    \\900001 437.800 repeater
    \\900007 436.800 FM
    \\900008 435.640 SSB
    \\900008 435.605 beacon
    \\900009 145.950 FM
    \\900010 137.900 pictures
;

/// Fills a library with elements from the midnight before a time, so that they are never old.
pub fn fill(satellites: *library.Library, now: f64) void {
    const epoch = @floor(now / 86400) * 86400;
    satellites.* = .{ .is_sample = true };
    for (orbits, first_number..) |orbit, number| satellites.put(.{
        .name = .init(orbit.name),
        .number = @intCast(number),
        .elements = .{
            .epoch = epoch,
            .motion = orbit.turns * tau / 1440,
            .eccentricity = 0.001,
            .inclination = orbit.inclination * tau / 360,
            .node = @mod(orbit.node * tau / 360 + sgp4.siderealTime(epoch), tau),
            .perigee = 0,
            .anomaly = orbit.anomaly * tau / 360,
            .drag = 1e-4,
        },
    }, orbit.group);
}
