//! SGP4: where a satellite is at a time, from its orbital elements. This is the model that the
//! published elements are made for, so no other gives the same places.
//!
//! The model comes from Spacetrack Report No. 3 and its revision by Vallado, Crawford, Hujsak and
//! Kelso (AIAA 2006-6753), whose verification cases are in vectors.txt. It is right within a few
//! kilometres on the day of the elements, and loses one to a few kilometres with each day after.

const std = @import("std");
const DeepSpace = @import("deep_space.zig").DeepSpace;
const Orbit = @import("deep_space.zig").Orbit;

const tau = std.math.tau;

// The Earth as WGS 72 has it, which the elements are fitted with.
pub const earth_radius_km = 6378.135;
const mu = 398600.8;
const j2 = 0.001082616;
const j3 = -0.00000253881;
const j4 = -0.00000165597;
const j3_by_j2 = j3 / j2;
/// Earth radii to the power 1.5, a minute.
const xke = 60.0 / @sqrt(earth_radius_km * earth_radius_km * earth_radius_km / mu);
const km_per_second = earth_radius_km * xke / 60.0;

/// From this period on the Sun and the Moon count, in minutes.
const deep_space_period = 225.0;

/// The mean orbit at its epoch. Angles are in radians.
pub const Elements = struct {
    /// Seconds since 1970, UTC.
    epoch: f64,
    /// Radians a minute.
    motion: f64,
    eccentricity: f64,
    inclination: f64,
    node: f64,
    perigee: f64,
    anomaly: f64,
    /// B*, how strongly the air slows the satellite, in 1 / Earth radii.
    drag: f64,
};

/// Ten years, in minutes. The model is wrong long before, and a resonant orbit takes a step for each
/// half day, so a time much further away would hold the app up.
const furthest = 3653 * 1440.0;

/// Kilometres, and kilometres a second, with the axes of the true equator and the mean equinox.
pub const State = struct { position: [3]f64, velocity: [3]f64 };

/// The satellite has come down, or the elements are too old or not those of an orbit.
pub const Error = error{NoOrbit};

/// The Earth's turn at a time in seconds since 1970, in radians: Greenwich mean sidereal time. UTC
/// stands in for UT1, which is never a second away.
pub fn siderealTime(seconds: f64) f64 {
    const centuries = (seconds - 946728000) / 86400.0 / 36525.0;
    const turn = 67310.54841 + centuries * ((876600.0 * 3600 + 8640184.812866) + centuries * (0.093104 - centuries * 6.2e-6));
    return @mod(turn * tau / 86400.0, tau);
}

pub const Satellite = struct {
    elements: Elements,
    /// The mean motion without the effect of J2 that the elements have in them.
    motion: f64,
    anomaly_rate: f64,
    perigee_rate: f64,
    node_rate: f64,
    /// The node's drift by drag.
    node_drag: f64,
    c1: f64,
    c4: f64,
    c5: f64,
    d2: f64 = 0,
    d3: f64 = 0,
    d4: f64 = 0,
    t2: f64,
    t3: f64 = 0,
    t4: f64 = 0,
    t5: f64 = 0,
    eta: f64,
    perigee_drag: f64,
    anomaly_drag: f64,
    start_term: f64,
    /// Low perigees lose height too fast for the finer terms of drag, and high ones don't need them.
    is_simple: bool,
    deep_space: ?DeepSpace = null,

    pub fn init(elements: Elements) Error!Satellite {
        const e = elements.eccentricity;
        const ee = e * e;
        const bb = 1 - ee;
        inline for (@typeInfo(Elements).@"struct".field_names) |name| if (!std.math.isFinite(@field(elements, name))) return error.NoOrbit;
        if (!(elements.motion > 0) or !(e >= 0) or !(e < 1)) return error.NoOrbit;
        const cos_i = @cos(elements.inclination);
        const sin_i = @sin(elements.inclination);
        const cc = cos_i * cos_i;

        // Kozai's mean motion to Brouwer's.
        const guess = std.math.pow(f64, xke / elements.motion, 2.0 / 3.0);
        const d1 = 0.75 * j2 * (3 * cc - 1) / (@sqrt(bb) * bb);
        var del = d1 / (guess * guess);
        const better = guess * (1 - del * del - del * (1.0 / 3.0 + 134 * del * del / 81));
        del = d1 / (better * better);
        const motion = elements.motion / (1 + del);

        const a = std.math.pow(f64, xke / motion, 2.0 / 3.0);
        const p = a * bb;
        const con41 = 3 * cc - 1;
        const x1mth2 = 1 - cc;
        const perigee_radius = a * (1 - e);

        // The height where the model of the air starts depends on how low the perigee is.
        const perigee_km = (perigee_radius - 1) * earth_radius_km;
        const s_km: f64 = if (perigee_km < 98) 20 else if (perigee_km < 156) perigee_km - 78 else 78;
        const s4 = s_km / earth_radius_km + 1;
        const qoms = std.math.pow(f64, (120 - s_km) / earth_radius_km, 4);

        const tsi = 1 / (a - s4);
        const eta = a * e * tsi;
        const etasq = eta * eta;
        const eeta = e * eta;
        const psisq = @abs(1 - etasq);
        const coef = qoms * std.math.pow(f64, tsi, 4);
        const coef1 = coef / std.math.pow(f64, psisq, 3.5);
        const c2 = coef1 * motion * (a * (1 + 1.5 * etasq + eeta * (4 + etasq)) +
            0.375 * j2 * tsi / psisq * con41 * (8 + 3 * etasq * (8 + etasq)));
        const c1 = elements.drag * c2;
        const is_round = e <= 1.0e-4;
        const c3 = if (is_round) 0 else -2 * coef * tsi * j3_by_j2 * motion * sin_i / e;
        const c4 = 2 * motion * coef1 * a * bb * (eta * (2 + 0.5 * etasq) + e * (0.5 + 2 * etasq) -
            j2 * tsi / (a * psisq) * (-3 * con41 * (1 - 2 * eeta + etasq * (1.5 - 0.5 * eeta)) +
                0.75 * x1mth2 * (2 * etasq - eeta * (1 + etasq)) * @cos(2 * elements.perigee)));
        const c5 = 2 * coef1 * a * bb * (1 + 2.75 * (etasq + eeta) + eeta * etasq);

        const temp1 = 1.5 * j2 / (p * p) * motion;
        const temp2 = 0.5 * temp1 * j2 / (p * p);
        const temp3 = -0.46875 * j4 / (p * p * p * p) * motion;
        const beta = @sqrt(bb);
        const anomaly_rate = motion + 0.5 * temp1 * beta * con41 + 0.0625 * temp2 * beta * (13 - 78 * cc + 137 * cc * cc);
        const perigee_rate = -0.5 * temp1 * (1 - 5 * cc) + 0.0625 * temp2 * (7 - 114 * cc + 395 * cc * cc) +
            temp3 * (3 - 36 * cc + 49 * cc * cc);
        const node_first = -temp1 * cos_i;
        const node_rate = node_first + (0.5 * temp2 * (4 - 19 * cc) + 2 * temp3 * (3 - 7 * cc)) * cos_i;

        var self: Satellite = .{
            .elements = elements,
            .motion = motion,
            .anomaly_rate = anomaly_rate,
            .perigee_rate = perigee_rate,
            .node_rate = node_rate,
            .node_drag = 3.5 * bb * node_first * c1,
            .c1 = c1,
            .c4 = c4,
            .c5 = c5,
            .t2 = 1.5 * c1,
            .eta = eta,
            .perigee_drag = elements.drag * c3 * @cos(elements.perigee),
            .anomaly_drag = if (is_round) 0 else -2.0 / 3.0 * coef * elements.drag / eeta,
            .start_term = std.math.pow(f64, 1 + eta * @cos(elements.anomaly), 3),
            .is_simple = perigee_radius < 220.0 / earth_radius_km + 1,
        };
        if (tau / motion >= deep_space_period) {
            self.is_simple = true;
            const orbit: Orbit = .{
                .eccentricity = e,
                .inclination = elements.inclination,
                .node = elements.node,
                .perigee = elements.perigee,
                .anomaly = elements.anomaly,
                .motion = motion,
            };
            // Days since the start of 1950, less one, as the model counts them.
            const epoch_days = elements.epoch / 86400 + 7306;
            self.deep_space = .init(&orbit, epoch_days, siderealTime(elements.epoch), a, .{ .anomaly = anomaly_rate, .perigee = perigee_rate, .node = node_rate });
        }
        if (!self.is_simple) {
            const c1sq = c1 * c1;
            self.d2 = 4 * a * tsi * c1sq;
            const temp = self.d2 * tsi * c1 / 3;
            self.d3 = (17 * a + s4) * temp;
            self.d4 = 0.5 * temp * a * tsi * (221 * a + 31 * s4) * c1;
            self.t3 = self.d2 + 2 * c1sq;
            self.t4 = 0.25 * (3 * self.d3 + c1 * (12 * self.d2 + 10 * c1sq));
            self.t5 = 0.2 * (3 * self.d4 + 12 * c1 * self.d3 + 6 * self.d2 * self.d2 + 15 * c1sq * (2 * self.d2 + c1sq));
        }
        return self;
    }

    /// The mean orbit after some minutes, with what drag, the Sun and the Moon have added up to.
    fn meanOrbit(self: *const Satellite, t: f64) Error!struct { orbit: Orbit, semi_major: f64 } {
        const elements = &self.elements;
        const mean = elements.anomaly + self.anomaly_rate * t;
        var orbit: Orbit = .{
            .eccentricity = elements.eccentricity,
            .inclination = elements.inclination,
            .node = elements.node + self.node_rate * t + self.node_drag * t * t,
            .perigee = elements.perigee + self.perigee_rate * t,
            .anomaly = mean,
            .motion = self.motion,
        };
        var shrink = 1 - self.c1 * t;
        var rounder = elements.drag * self.c4 * t;
        var ahead = self.t2 * t * t;
        if (!self.is_simple) {
            const swing = self.perigee_drag * t + self.anomaly_drag * (std.math.pow(f64, 1 + self.eta * @cos(mean), 3) - self.start_term);
            orbit.anomaly = mean + swing;
            orbit.perigee -= swing;
            shrink -= t * t * (self.d2 + t * (self.d3 + t * self.d4));
            rounder += elements.drag * self.c5 * (@sin(orbit.anomaly) - @sin(elements.anomaly));
            ahead += t * t * t * (self.t3 + t * (self.t4 + t * self.t5));
        }
        if (self.deep_space) |*deep| deep.addDrift(&orbit, elements.inclination, t);
        if (!(orbit.motion > 0)) return error.NoOrbit;
        const semi_major = std.math.pow(f64, xke / orbit.motion, 2.0 / 3.0) * shrink * shrink;
        orbit.motion = xke / std.math.pow(f64, semi_major, 1.5);
        orbit.eccentricity -= rounder;
        if (!(orbit.eccentricity < 1) or orbit.eccentricity < -0.001 or !(semi_major > 0)) return error.NoOrbit;
        orbit.eccentricity = @max(orbit.eccentricity, 1.0e-6);
        orbit.anomaly += self.motion * ahead;
        // Each angle within one turn, as the periodic terms expect them.
        const sum = @rem(orbit.anomaly + orbit.perigee + orbit.node, tau);
        orbit.node = @rem(orbit.node, tau);
        orbit.perigee = @rem(orbit.perigee, tau);
        orbit.anomaly = @rem(sum - orbit.perigee - orbit.node, tau);
        return .{ .orbit = orbit, .semi_major = semi_major };
    }

    /// The state a number of minutes after the epoch, which may be negative.
    pub fn after(self: *const Satellite, minutes: f64) Error!State {
        // Written so that it also catches a time that is no number, with which the steps never end.
        if (!(@abs(minutes) <= furthest)) return error.NoOrbit;
        const mean = try self.meanOrbit(minutes);
        const a = mean.semi_major;
        var orbit = mean.orbit;
        if (self.deep_space) |*deep| {
            deep.addPeriodic(&orbit, minutes);
            if (orbit.inclination < 0) {
                orbit.inclination = -orbit.inclination;
                orbit.node += std.math.pi;
                orbit.perigee -= std.math.pi;
            }
            if (orbit.eccentricity < 0 or orbit.eccentricity > 1) return error.NoOrbit;
        }
        const sin_i = @sin(orbit.inclination);
        const cos_i = @cos(orbit.inclination);
        const cc = cos_i * cos_i;

        // The long-period terms.
        const e = orbit.eccentricity;
        const axn = e * @cos(orbit.perigee);
        const inverse = 1 / (a * (1 - e * e));
        const ayn = e * @sin(orbit.perigee) - inverse * 0.5 * j3_by_j2 * sin_i;
        // Not divided by zero for an orbit right against the turn of the Earth.
        const over = if (@abs(cos_i + 1) > 1.5e-12) 1 + cos_i else 1.5e-12;
        const xl = orbit.anomaly + orbit.perigee + orbit.node - inverse * 0.25 * j3_by_j2 * sin_i * (3 + 5 * cos_i) / over * axn;

        // Kepler's equation.
        const u = @rem(xl - orbit.node, tau);
        var eo = u;
        for (0..10) |_| {
            const s = @sin(eo);
            const c = @cos(eo);
            const by = std.math.clamp((u - ayn * c + axn * s - eo) / (1 - c * axn - s * ayn), -0.95, 0.95);
            eo += by;
            if (@abs(by) < 1.0e-12) break;
        }
        const s = @sin(eo);
        const c = @cos(eo);
        const ecose = axn * c + ayn * s;
        const esine = axn * s - ayn * c;
        const el2 = axn * axn + ayn * ayn;
        const pl = a * (1 - el2);
        if (pl < 0) return error.NoOrbit;

        // The short-period terms.
        const r = a * (1 - ecose);
        const beta = @sqrt(1 - el2);
        const part = esine / (1 + beta);
        const sin_u = a / r * (s - ayn - axn * part);
        const cos_u = a / r * (c - axn + ayn * part);
        const sin_2u = 2 * sin_u * cos_u;
        const cos_2u = 1 - 2 * sin_u * sin_u;
        const temp1 = 0.5 * j2 / pl;
        const temp2 = temp1 / pl;
        const con41 = 3 * cc - 1;
        const x1mth2 = 1 - cc;
        const distance = r * (1 - 1.5 * temp2 * beta * con41) + 0.5 * temp1 * x1mth2 * cos_2u;
        if (!(distance >= 1) or !std.math.isFinite(distance)) return error.NoOrbit;
        const angle = std.math.atan2(sin_u, cos_u) - 0.25 * temp2 * (7 * cc - 1) * sin_2u;
        const node = orbit.node + 1.5 * temp2 * cos_i * sin_2u;
        const inclination = orbit.inclination + 1.5 * temp2 * cos_i * sin_i * cos_2u;
        const outwards = @sqrt(a) * esine / r - orbit.motion * temp1 * x1mth2 * sin_2u / xke;
        const forwards = @sqrt(pl) / r + orbit.motion * temp1 * (x1mth2 * cos_2u + 1.5 * con41) / xke;

        const m = [3]f64{ -@sin(node) * @cos(inclination), @cos(node) * @cos(inclination), @sin(inclination) };
        const n = [3]f64{ @cos(node), @sin(node), 0 };
        var state: State = undefined;
        for (&state.position, &state.velocity, m, n) |*position, *velocity, mk, nk| {
            const up = mk * @sin(angle) + nk * @cos(angle);
            const along = mk * @cos(angle) - nk * @sin(angle);
            position.* = distance * up * earth_radius_km;
            velocity.* = (outwards * up + forwards * along) * km_per_second;
        }
        return state;
    }

    /// The state at a time in seconds since 1970.
    pub fn at(self: *const Satellite, seconds: f64) Error!State {
        return self.after((seconds - self.elements.epoch) / 60);
    }
};

/// Compares the model with a case of vectors.txt: a line for each time, with minutes since the epoch,
/// the position and the velocity.
fn expectCases(text: []const u8, count: *usize) !void {
    const parseTwoLines = @import("elements.zig").parseTwoLines;
    var satellite: Satellite = undefined;
    var one: []const u8 = "";
    var is_orbit = false;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        if (line[1] == ' ' and line.len > 60 and line[0] == '1' and std.mem.count(u8, line, ".") < 6) {
            one = line;
            continue;
        }
        if (std.mem.startsWith(u8, line, "2 ") and std.mem.count(u8, line, ".") < 6) {
            is_orbit = if (Satellite.init((try parseTwoLines("", one, line)).elements)) |made| made: {
                satellite = made;
                break :made true;
            } else |_| false;
            continue;
        }
        var values: [7]f64 = undefined;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        for (&values) |*value| value.* = try std.fmt.parseFloat(f64, fields.next().?);
        try std.testing.expect(is_orbit);
        const state = satellite.after(values[0]) catch |err| {
            std.debug.print("{s}: no state after {d} minutes\n", .{ one, values[0] });
            return err;
        };
        for (0..3) |axis| {
            std.testing.expectApproxEqAbs(values[1 + axis], state.position[axis], position_tolerance) catch |err| {
                std.debug.print("{s}: {d} minutes: {any}\n", .{ one, values[0], state.position });
                return err;
            };
            try std.testing.expectApproxEqAbs(values[4 + axis], state.velocity[axis], 1e-5);
        }
        count.* += 1;
    }
}

/// A metre. The cases have nine digits.
const position_tolerance = 1e-3;

test "the published verification cases give the published places" {
    var count: usize = 0;
    try expectCases(@embedFile("vectors.txt"), &count);
    try std.testing.expect(count > 300);
}

test "sidereal time at the start of 2000 and a day later" {
    try std.testing.expectApproxEqAbs(280.46062, siderealTime(946728000) * 360 / tau, 1e-4);
    // The Earth turns by almost one degree more than a full turn in a day.
    try std.testing.expectApproxEqAbs(281.44627, siderealTime(946728000 + 86400) * 360 / tau, 1e-4);
}

test "elements that are no orbit are refused" {
    const good: Elements = .{ .epoch = 0, .motion = 0.06, .eccentricity = 0.001, .inclination = 1, .node = 0, .perigee = 0, .anomaly = 0, .drag = 0 };
    _ = try Satellite.init(good);
    var bad = good;
    bad.motion = 0;
    try std.testing.expectError(error.NoOrbit, Satellite.init(bad));
    bad = good;
    bad.eccentricity = 1.2;
    try std.testing.expectError(error.NoOrbit, Satellite.init(bad));
    inline for (@typeInfo(Elements).@"struct".field_names) |name| for ([_]f64{ std.math.nan(f64), std.math.inf(f64), -std.math.inf(f64) }) |value| {
        bad = good;
        @field(bad, name) = value;
        try std.testing.expectError(error.NoOrbit, Satellite.init(bad));
    };
}

test "a time that is no number, or decades from the elements, has no place and ends at once" {
    // An orbit of a day, whose place is worked out in steps.
    const daily: Satellite = try .init(.{ .epoch = 0, .motion = 1.0027 * tau / 1440.0, .eccentricity = 0.001, .inclination = 0.1, .node = 0, .perigee = 0, .anomaly = 0, .drag = 0 });
    try std.testing.expect(daily.deep_space.?.resonance != null);
    _ = try daily.after(1440);
    _ = try daily.after(-1440 * 365);
    for ([_]f64{ std.math.nan(f64), std.math.inf(f64), -std.math.inf(f64), 1e300, 1440.0 * 366 * 50 }) |minutes| {
        try std.testing.expectError(error.NoOrbit, daily.after(minutes));
    }
}
