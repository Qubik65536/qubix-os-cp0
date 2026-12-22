//! Finds when satellites pass over a place: when each rises, is highest and sets, in which directions,
//! and when it can be seen with the eye. That takes a satellite in the sunlight over a dark place.
//!
//! Times are seconds since 1970. The search skips the time in which a satellite can't come over the
//! horizon, so a day of one near the Earth takes a few hundred steps of SGP4.

const std = @import("std");
const kit = @import("kit");
const sgp4 = @import("sgp4.zig");

const geo = kit.geo;
const tau = std.math.tau;

/// How fast the Earth turns, in radians a second.
const earth_rate = 7.29211514670698e-5;
const light_km_s = 299792.458;
/// The shortest step of the search. A pass worth a row takes minutes.
const least_step = 15.0;
/// A pass is found down to this many seconds.
const precision = 0.2;
/// A satellite that is up for longer than this isn't one that passes.
const longest_pass = 20 * 3600.0;
/// Lower than this, houses, trees and haze are in the way.
pub const least_top = 10.0;
/// The Sun this far under the horizon leaves the sky dark enough for the brighter satellites.
const dark_sun = -6.0;
/// How finely the time in which a satellite can be seen is found.
const eye_step = 5.0;

/// A satellite as seen from a place.
pub const View = struct {
    look: geo.Look,
    /// Kilometres a second. It comes nearer while this is negative.
    range_rate: f64,
    is_sunlit: bool,

    /// How much higher than sent a signal arrives, in the unit of the frequency.
    pub fn doppler(self: View, frequency: f64) f64 {
        return -frequency * self.range_rate / light_km_s;
    }
};

pub const Point = struct {
    at: f64 = 0,
    azimuth: f64 = 0,
    elevation: f64 = 0,
};

pub const Span = struct { from: f64, to: f64 };

/// Why a satellite can't be seen on a pass: the sky is bright, or the satellite is in the Earth's
/// shadow, at least while it is high enough.
pub const Hidden = enum { daylight, shadow };

pub const Pass = struct {
    /// The satellite, by its place in the app's table.
    satellite: u16 = 0,
    rise: Point = .{},
    top: Point = .{},
    set: Point = .{},
    /// When it stands high enough in the sunlight over a dark place.
    eye: ?Span = null,
    /// The highest it gets in that time.
    eye_top: f64 = 0,
    hidden: Hidden = .shadow,

    pub fn isLive(self: *const Pass, now: f64) bool {
        return now >= self.rise.at and now < self.set.at;
    }
};

/// From the axes of the elements to those that turn with the Earth.
fn turnedWithEarth(vector: [3]f64, sidereal: f64) [3]f64 {
    const s = @sin(sidereal);
    const c = @cos(sidereal);
    return .{ c * vector[0] + s * vector[1], c * vector[1] - s * vector[0], vector[2] };
}

/// The direction of the Sun, right within a hundredth of a degree. From the low-precision formulas of
/// the Astronomical Almanac.
fn sunDirection(at: f64) [3]f64 {
    const days = (at - 946728000) / 86400;
    const mean = (357.528 + 0.9856003 * days) * tau / 360;
    const longitude = (280.460 + 0.9856474 * days + 1.915 * @sin(mean) + 0.020 * @sin(2 * mean)) * tau / 360;
    const tilt = (23.439 - 0.0000004 * days) * tau / 360;
    return .{ @cos(longitude), @cos(tilt) * @sin(longitude), @sin(tilt) * @sin(longitude) };
}

/// How high the Sun stands over a place, in degrees.
pub fn sunElevation(place: geo.Place, at: f64) f64 {
    const sun = turnedWithEarth(sunDirection(at), sgp4.siderealTime(at));
    return std.math.asin(std.math.clamp(geo.dot(sun, geo.up(place)), -1, 1)) * 360 / tau;
}

/// Whether the Earth's shadow, taken as a cylinder, leaves a satellite in the light.
fn isSunlit(position: [3]f64, at: f64) bool {
    const sun = sunDirection(at);
    const toward = geo.dot(position, sun);
    if (toward > 0) return true;
    return geo.dot(position, position) - toward * toward > sgp4.earth_radius_km * sgp4.earth_radius_km;
}

pub fn viewFrom(place: geo.Place, satellite: *const sgp4.Satellite, at: f64) sgp4.Error!View {
    const state = try satellite.at(at);
    const sidereal = sgp4.siderealTime(at);
    const position = turnedWithEarth(state.position, sidereal);
    var velocity = turnedWithEarth(state.velocity, sidereal);
    velocity[0] += earth_rate * position[1];
    velocity[1] -= earth_rate * position[0];
    const here = geo.fromCentre(place);
    const away = [3]f64{ position[0] - here[0], position[1] - here[1], position[2] - here[2] };
    const look = geo.lookAt(place, position);
    return .{
        .look = look,
        .range_rate = geo.dot(velocity, away) / @max(look.distance_km, 1),
        .is_sunlit = isSunlit(state.position, at),
    };
}

/// Searches the passes of one satellite over one place.
pub const Finder = struct {
    place: geo.Place,
    satellite: *const sgp4.Satellite,
    /// The furthest the ground under the satellite can be from the place while it is up, in radians.
    horizon: f64,
    /// The fastest it moves over the ground, in radians a second.
    speed: f64,

    pub fn init(place: geo.Place, satellite: *const sgp4.Satellite) Finder {
        const e = satellite.elements.eccentricity;
        const motion = satellite.motion / 60;
        const semi_major = std.math.cbrt(398600.8 / (motion * motion));
        const furthest = @max(semi_major * (1 + e), sgp4.earth_radius_km + 100);
        return .{
            .place = place,
            .satellite = satellite,
            // The margins make up for the flat Earth, and for what bends the orbit.
            .horizon = std.math.acos((sgp4.earth_radius_km - 25) / furthest) + 0.03,
            .speed = 1.02 * motion * @sqrt(1 - e * e) / ((1 - e) * (1 - e)) + earth_rate,
        };
    }

    fn pointAt(self: *const Finder, at: f64) sgp4.Error!Point {
        const state = try self.satellite.at(at);
        const look = geo.lookAt(self.place, turnedWithEarth(state.position, sgp4.siderealTime(at)));
        return .{ .at = at, .azimuth = look.azimuth, .elevation = look.elevation };
    }

    /// How long it surely stays under the horizon, at least the shortest step.
    fn safeStep(self: *const Finder, at: f64) sgp4.Error!f64 {
        const state = try self.satellite.at(at);
        const position = turnedWithEarth(state.position, sgp4.siderealTime(at));
        const here = geo.fromCentre(self.place);
        const cosine = geo.dot(position, here) / @sqrt(geo.dot(position, position) * geo.dot(here, here));
        const angle = std.math.acos(std.math.clamp(cosine, -1, 1));
        return @max(least_step, (angle - self.horizon) / self.speed);
    }

    /// The time between two at which it crosses the horizon.
    fn crossing(self: *const Finder, down: f64, over: f64) sgp4.Error!Point {
        var low = down;
        var high = over;
        while (@abs(high - low) > precision) {
            const middle = (low + high) / 2;
            if ((try self.pointAt(middle)).elevation > 0) high = middle else low = middle;
        }
        return self.pointAt(high);
    }

    /// From a time at which it is up to the horizon, forwards or back. Null when it stays up.
    fn edge(self: *const Finder, start: f64, direction: f64) sgp4.Error!?Point {
        const step = direction * @max(least_step, tau / (self.satellite.motion / 60) / 400);
        var at = start;
        while (@abs(at - start) < longest_pass) {
            const beyond = at + step;
            if ((try self.pointAt(beyond)).elevation <= 0) return try self.crossing(beyond, at);
            at = beyond;
        }
        return null;
    }

    /// The highest point between rise and set: the best of some samples, then closer around it.
    fn highest(self: *const Finder, from: f64, to: f64) sgp4.Error!Point {
        const samples = 24;
        var step = (to - from) / samples;
        var best = try self.pointAt((from + to) / 2);
        for (0..samples + 1) |index| {
            const point = try self.pointAt(from + step * @as(f64, @floatFromInt(index)));
            if (point.elevation > best.elevation) best = point;
        }
        while (step > precision) {
            step /= 2;
            for ([_]f64{ best.at - step, best.at + step }) |at| {
                const point = try self.pointAt(at);
                if (point.elevation > best.elevation) best = point;
            }
        }
        return best;
    }

    /// The first stretch of a pass in which it can be seen, or why there is none.
    fn lookForEye(self: *const Finder, pass: *Pass) sgp4.Error!void {
        var is_dark = false;
        var from: ?f64 = null;
        var to: f64 = 0;
        var at = pass.rise.at;
        // The Sun hardly moves during a pass near the Earth, but a high one can take hours.
        const step = @max(eye_step, (pass.set.at - pass.rise.at) / 400);
        while (at <= pass.set.at) : (at += step) {
            const view = try viewFrom(self.place, self.satellite, at);
            const is_dark_now = sunElevation(self.place, at) < dark_sun;
            is_dark = is_dark or is_dark_now;
            if (is_dark_now and view.is_sunlit and view.look.elevation >= least_top) {
                if (from == null) from = at;
                to = at;
                pass.eye_top = @max(pass.eye_top, view.look.elevation);
            } else if (from != null) break;
        }
        if (from) |start| pass.eye = .{ .from = start, .to = to };
        pass.hidden = if (is_dark) .shadow else .daylight;
    }

    /// The first pass that is under way at `from`, or rises before `until`. After the last one, null.
    /// The next search starts at the end of the pass.
    pub fn next(self: *const Finder, from: f64, until: f64) sgp4.Error!?Pass {
        var at = from;
        while (at < until) {
            const here = try self.pointAt(at);
            if (here.elevation <= 0) {
                at += try self.safeStep(at);
                continue;
            }
            const rise = try self.edge(at, -1) orelse return null;
            const set = try self.edge(at, 1) orelse return null;
            if (rise.at >= until) return null;
            const top = try self.highest(rise.at, set.at);
            if (top.elevation >= least_top) {
                var pass: Pass = .{ .rise = rise, .top = top, .set = set };
                try self.lookForEye(&pass);
                return pass;
            }
            at = set.at + 60;
        }
        return null;
    }
};

const greenwich = kit.place.sample;

/// A round orbit like that of a space station, over the place at its epoch.
fn sampleOrbit(epoch: f64) sgp4.Elements {
    return .{ .epoch = epoch, .motion = 15.5 * tau / 1440.0, .eccentricity = 0.0005, .inclination = 51.6 * tau / 360.0, .node = sgp4.siderealTime(epoch) - 1.2, .perigee = 0, .anomaly = 1.3, .drag = 1e-4 };
}

test "the Sun stands where the almanac has it" {
    // Noon in Greenwich at the solstices and at the equinox of 2026.
    try std.testing.expectApproxEqAbs(90 - 51.4779 + 23.44, sunElevation(greenwich, 1782043200), 0.1);
    try std.testing.expectApproxEqAbs(90 - 51.4779 - 23.44, sunElevation(greenwich, 1797854400), 0.1);
    try std.testing.expect(sunElevation(greenwich, 1797854400 + 12 * 3600) < -60);
}

test "the search skips time and still finds every pass that small steps find" {
    const start: f64 = 1797703200;
    for ([_]f64{ 15.5, 14.2, 12.6, 2.0056 }, [_]f64{ 0.0005, 0.01, 0.001, 0.02 }) |turns, eccentricity| {
        var elements = sampleOrbit(start);
        elements.motion = turns * tau / 1440.0;
        elements.eccentricity = eccentricity;
        elements.inclination = 1.4;
        const satellite: sgp4.Satellite = try .init(elements);
        const finder: Finder = .init(greenwich, &satellite);
        var found: usize = 0;
        var from = start;
        while (try finder.next(from, start + 86400)) |pass| {
            try std.testing.expect(pass.rise.at < pass.top.at and pass.top.at < pass.set.at);
            try std.testing.expectApproxEqAbs(0, pass.rise.elevation, 0.05);
            try std.testing.expectApproxEqAbs(0, pass.set.elevation, 0.05);
            from = pass.set.at + 1;
            found += 1;
        }
        var expected: usize = 0;
        var best: f64 = -90;
        var at = start;
        while (at < start + 86400 or best > -90) : (at += 10) {
            const elevation = (try viewFrom(greenwich, &satellite, at)).look.elevation;
            if (elevation > 0) best = @max(best, elevation) else {
                if (best >= least_top) expected += 1;
                best = -90;
            }
        }
        try std.testing.expect(expected > 0);
        try std.testing.expectEqual(expected, found);
    }
}

test "a satellite that stands still has no passes" {
    var elements = sampleOrbit(1797703200);
    elements.motion = 1.0027 * tau / 1440.0;
    elements.inclination = 0.001;
    elements.eccentricity = 0.0001;
    elements.node = sgp4.siderealTime(elements.epoch);
    elements.anomaly = 0;
    const satellite: sgp4.Satellite = try .init(elements);
    const finder: Finder = .init(greenwich, &satellite);
    try std.testing.expect((try finder.pointAt(elements.epoch)).elevation > 20);
    try std.testing.expectEqual(null, try finder.next(elements.epoch, elements.epoch + 86400));
}

test "the range rate is how the distance changes, and gives the Doppler shift" {
    const satellite: sgp4.Satellite = try .init(sampleOrbit(1797703200));
    const finder: Finder = .init(greenwich, &satellite);
    const pass = (try finder.next(1797703200, 1797703200 + 86400)).?;
    const at = pass.rise.at + 30;
    const view = try viewFrom(greenwich, &satellite, at);
    const before = try viewFrom(greenwich, &satellite, at - 0.5);
    const after = try viewFrom(greenwich, &satellite, at + 0.5);
    try std.testing.expectApproxEqAbs(after.look.distance_km - before.look.distance_km, view.range_rate, 1e-3);
    // It comes nearer, so the signal is higher: up to 10 kHz at 437 MHz.
    try std.testing.expect(view.doppler(437_000) > 3 and view.doppler(437_000) < 11);
    try std.testing.expectApproxEqAbs(0, (try viewFrom(greenwich, &satellite, pass.top.at)).doppler(437_000), 1.5);
}

test "a pass can be seen in the evening, not by day, and not in the shadow at midnight" {
    var seen: usize = 0;
    var by_day: usize = 0;
    var in_shadow: usize = 0;
    const start: f64 = 1797703200;
    for (0..12) |index| {
        var elements = sampleOrbit(start);
        elements.node += @as(f64, @floatFromInt(index)) * tau / 12.0;
        const satellite: sgp4.Satellite = try .init(elements);
        const finder: Finder = .init(greenwich, &satellite);
        var from = start;
        while (try finder.next(from, start + 86400)) |pass| : (from = pass.set.at + 1) {
            const sun = sunElevation(greenwich, pass.top.at);
            if (pass.eye) |eye| {
                seen += 1;
                try std.testing.expect(eye.from >= pass.rise.at and eye.to <= pass.set.at);
                try std.testing.expect(pass.eye_top >= least_top and pass.eye_top <= pass.top.elevation + 0.01);
                try std.testing.expect(sun < dark_sun + 1 and sun > -40);
            } else if (pass.hidden == .daylight) {
                by_day += 1;
                try std.testing.expect(sun > dark_sun - 1);
            } else in_shadow += 1;
        }
    }
    try std.testing.expect(seen > 0 and by_day > 0 and in_shadow > 0);
}
