//! The part of SGP4 for orbits of 225 minutes and longer, known as SDP4: the pull of the Sun and the
//! Moon, and the resonance of orbits that take half a day or a day with the shape of the Earth.
//!
//! The model and the names of its terms come from Spacetrack Report No. 3 and its revision by
//! Vallado, Crawford, Hujsak and Kelso (AIAA 2006-6753). Angles are in radians and times in minutes.

const std = @import("std");

const tau = std.math.tau;

/// How fast the Earth turns, in radians a minute.
const earth_rate = 4.37526908801129966e-3;
/// Below this inclination the periodic terms are worked out without dividing by its sine.
const low_inclination = 0.2;
/// The step of the integration of a resonant orbit.
const step = 720.0;

/// The Sun or the Moon as SGP4 sees it: how fast it moves and how round its orbit is.
const Body = struct { rate: f64, eccentricity: f64, strength: f64 };
const sun: Body = .{ .rate = 1.19459e-5, .eccentricity = 0.01675, .strength = 2.9864797e-6 };
const moon: Body = .{ .rate = 1.5835218e-4, .eccentricity = 0.05490, .strength = 4.7968065e-7 };

/// The orbit at a moment, as the terms below change it.
pub const Orbit = struct {
    eccentricity: f64,
    inclination: f64,
    node: f64,
    perigee: f64,
    anomaly: f64,
    /// Radians a minute.
    motion: f64,
};

/// How fast the near-Earth part turns the orbit, and what the integration needs of it.
pub const Rates = struct { anomaly: f64, perigee: f64, node: f64 };

/// Where a body stands to the orbit, as the sines and cosines of its angles.
const Direction = struct { cos_g: f64, sin_g: f64, cos_i: f64, sin_i: f64, cos_h: f64, sin_h: f64 };

/// What one body does to the orbit: its slow drift, and the terms that come and go.
const Pull = struct {
    body: Body,
    /// The place of the body at the epoch.
    phase: f64,
    // Drift, in units a minute.
    eccentricity: f64,
    inclination: f64,
    anomaly: f64,
    perigee: f64,
    /// Not yet divided by the sine of the inclination.
    node: f64,
    // The periodic terms.
    e2: f64,
    e3: f64,
    i2: f64,
    i3: f64,
    l2: f64,
    l3: f64,
    l4: f64,
    gh2: f64,
    gh3: f64,
    gh4: f64,
    h2: f64,
    h3: f64,

    fn init(body: Body, phase: f64, at: Direction, orbit: *const Orbit) Pull {
        const sin_i = @sin(orbit.inclination);
        const cos_i = @cos(orbit.inclination);
        const sin_w = @sin(orbit.perigee);
        const cos_w = @cos(orbit.perigee);
        const e = orbit.eccentricity;
        const ee = e * e;
        const bb = 1 - ee;

        const a1 = at.cos_g * at.cos_h + at.sin_g * at.cos_i * at.sin_h;
        const a3 = -at.sin_g * at.cos_h + at.cos_g * at.cos_i * at.sin_h;
        const a7 = -at.cos_g * at.sin_h + at.sin_g * at.cos_i * at.cos_h;
        const a8 = at.sin_g * at.sin_i;
        const a9 = at.sin_g * at.sin_h + at.cos_g * at.cos_i * at.cos_h;
        const a10 = at.cos_g * at.sin_i;
        const a2 = cos_i * a7 + sin_i * a8;
        const a4 = cos_i * a9 + sin_i * a10;
        const a5 = -sin_i * a7 + cos_i * a8;
        const a6 = -sin_i * a9 + cos_i * a10;

        const x1 = a1 * cos_w + a2 * sin_w;
        const x2 = a3 * cos_w + a4 * sin_w;
        const x3 = -a1 * sin_w + a2 * cos_w;
        const x4 = -a3 * sin_w + a4 * cos_w;
        const x5 = a5 * sin_w;
        const x6 = a6 * sin_w;
        const x7 = a5 * cos_w;
        const x8 = a6 * cos_w;

        const z31 = 12 * x1 * x1 - 3 * x3 * x3;
        const z32 = 24 * x1 * x2 - 6 * x3 * x4;
        const z33 = 12 * x2 * x2 - 3 * x4 * x4;
        const z1 = 2 * (3 * (a1 * a1 + a2 * a2) + z31 * ee) + bb * z31;
        const z2 = 2 * (6 * (a1 * a3 + a2 * a4) + z32 * ee) + bb * z32;
        const z3 = 2 * (3 * (a3 * a3 + a4 * a4) + z33 * ee) + bb * z33;
        const z11 = -6 * a1 * a5 + ee * (-24 * x1 * x7 - 6 * x3 * x5);
        const z12 = -6 * (a1 * a6 + a3 * a5) + ee * (-24 * (x2 * x7 + x1 * x8) - 6 * (x3 * x6 + x4 * x5));
        const z13 = -6 * a3 * a6 + ee * (-24 * x2 * x8 - 6 * x4 * x6);
        const z21 = 6 * a2 * a5 + ee * (24 * x1 * x5 - 6 * x3 * x7);
        const z22 = 6 * (a4 * a5 + a2 * a6) + ee * (24 * (x2 * x5 + x1 * x6) - 6 * (x4 * x7 + x3 * x8));
        const z23 = 6 * a4 * a6 + ee * (24 * x2 * x6 - 6 * x4 * x8);

        const s3 = body.strength / orbit.motion;
        const s2 = -0.5 * s3 / @sqrt(bb);
        const s4 = s3 * @sqrt(bb);
        const s1 = -15 * e * s4;
        const s5 = x1 * x3 + x2 * x4;
        const s6 = x2 * x3 + x1 * x4;
        const s7 = x2 * x4 - x1 * x3;

        // Close to the plane of the equator the node has no meaning, and its drift no effect.
        const has_node = orbit.inclination >= 5.2359877e-2 and orbit.inclination <= std.math.pi - 5.2359877e-2;
        return .{
            .body = body,
            .phase = phase,
            .eccentricity = s1 * body.rate * s5,
            .inclination = s2 * body.rate * (z11 + z13),
            .anomaly = -body.rate * s3 * (z1 + z3 - 14 - 6 * ee),
            .perigee = s4 * body.rate * (z31 + z33 - 6),
            .node = if (has_node) -body.rate * s2 * (z21 + z23) else 0,
            .e2 = 2 * s1 * s6,
            .e3 = 2 * s1 * s7,
            .i2 = 2 * s2 * z12,
            .i3 = 2 * s2 * (z13 - z11),
            .l2 = -2 * s3 * z2,
            .l3 = -2 * s3 * (z3 - z1),
            .l4 = -2 * s3 * (-21 - 9 * ee) * body.eccentricity,
            .gh2 = 2 * s4 * z32,
            .gh3 = 2 * s4 * (z33 - z31),
            .gh4 = -18 * s4 * body.eccentricity,
            .h2 = -2 * s2 * z22,
            .h3 = -2 * s2 * (z23 - z21),
        };
    }

    /// The periodic terms at a time: of the eccentricity, the inclination, the anomaly, the
    /// perigee and the node.
    fn periodic(self: *const Pull, minutes: f64) [5]f64 {
        const mean = self.phase + self.body.rate * minutes;
        const true_angle = mean + 2 * self.body.eccentricity * @sin(mean);
        const s = @sin(true_angle);
        const f2 = 0.5 * s * s - 0.25;
        const f3 = -0.5 * s * @cos(true_angle);
        return .{
            self.e2 * f2 + self.e3 * f3,
            self.i2 * f2 + self.i3 * f3,
            self.l2 * f2 + self.l3 * f3 + self.l4 * s,
            self.gh2 * f2 + self.gh3 * f3 + self.gh4 * s,
            self.h2 * f2 + self.h3 * f3,
        };
    }
};

/// One term of a resonance: strength * sin(perigee * w + longitude * l - phase).
const Term = struct { strength: f64, w: f64, l: f64, phase: f64 };

/// An orbit whose period is about a day or half a day meets the same bumps of the Earth again and
/// again, so its motion is integrated in steps.
const Resonance = struct {
    is_daily: bool,
    terms: [10]Term,
    count: usize,
    longitude: f64,
    rate: f64,
    motion: f64,
    perigee: f64,
    perigee_rate: f64,

    fn ofDay(orbit: *const Orbit, semi_major: f64) [3]Term {
        const ee = orbit.eccentricity * orbit.eccentricity;
        const cos_i = @cos(orbit.inclination);
        const sin_i = @sin(orbit.inclination);
        const base = 3 * orbit.motion * orbit.motion / (semi_major * semi_major);
        const f220 = 0.75 * (1 + cos_i) * (1 + cos_i);
        const f311 = 0.9375 * sin_i * sin_i * (1 + 3 * cos_i) - 0.75 * (1 + cos_i);
        const f330 = 1.875 * (1 + cos_i) * (1 + cos_i) * (1 + cos_i);
        const g200 = 1 + ee * (-2.5 + 0.8125 * ee);
        const g310 = 1 + 2 * ee;
        const g300 = 1 + ee * (-6 + 6.60937 * ee);
        return .{
            .{ .strength = base * f311 * g310 * 2.1460748e-6 / semi_major, .w = 0, .l = 1, .phase = 0.13130908 },
            .{ .strength = 2 * base * f220 * g200 * 1.7891679e-6, .w = 0, .l = 2, .phase = 2 * 2.8843198 },
            .{ .strength = 3 * base * f330 * g300 * 2.2123015e-7 / semi_major, .w = 0, .l = 3, .phase = 3 * 0.37448087 },
        };
    }

    fn ofHalfDay(orbit: *const Orbit, semi_major: f64) [10]Term {
        const e = orbit.eccentricity;
        const cubic = struct {
            fn at(x: f64, c: [4]f64) f64 {
                return c[0] + x * (c[1] + x * (c[2] + x * c[3]));
            }
        }.at;
        const is_flat = e > 0.65;
        const g201 = -0.306 - (e - 0.64) * 0.440;
        const g211 = cubic(e, if (is_flat) .{ -72.099, 331.819, -508.738, 266.724 } else .{ 3.616, -13.2470, 16.2900, 0 });
        const g310 = cubic(e, if (is_flat) .{ -346.844, 1582.851, -2415.925, 1246.113 } else .{ -19.302, 117.3900, -228.4190, 156.5910 });
        const g322 = cubic(e, if (is_flat) .{ -342.585, 1554.908, -2366.899, 1215.972 } else .{ -18.9068, 109.7927, -214.6334, 146.5816 });
        const g410 = cubic(e, if (is_flat) .{ -1052.797, 4758.686, -7193.992, 3651.957 } else .{ -41.122, 242.6940, -471.0940, 313.9530 });
        const g422 = cubic(e, if (is_flat) .{ -3581.690, 16178.110, -24462.770, 12422.520 } else .{ -146.407, 841.8800, -1629.014, 1083.4350 });
        const g520 = cubic(e, if (e > 0.715) .{ -5149.66, 29936.92, -54087.36, 31324.56 } else if (is_flat) .{ 1464.74, -4664.75, 3763.64, 0 } else .{ -532.114, 3017.977, -5740.032, 3708.2760 });
        const is_long = e >= 0.7;
        const g533 = cubic(e, if (is_long) .{ -37995.780, 161616.52, -229838.20, 109377.94 } else .{ -919.22770, 4988.6100, -9064.7700, 5542.21 });
        const g521 = cubic(e, if (is_long) .{ -51752.104, 218913.95, -309468.16, 146349.42 } else .{ -822.71072, 4568.6173, -8491.4146, 5337.524 });
        const g532 = cubic(e, if (is_long) .{ -40023.880, 170470.89, -242699.48, 115605.82 } else .{ -853.66600, 4690.2500, -8624.7700, 5341.4 });

        const c = @cos(orbit.inclination);
        const s = @sin(orbit.inclination);
        const cc = c * c;
        const ss = s * s;
        const f220 = 0.75 * (1 + 2 * c + cc);
        const f221 = 1.5 * ss;
        const f321 = 1.875 * s * (1 - 2 * c - 3 * cc);
        const f322 = -1.875 * s * (1 + 2 * c - 3 * cc);
        const f441 = 35 * ss * f220;
        const f442 = 39.3750 * ss * ss;
        const f522 = 9.84375 * s * (ss * (1 - 2 * c - 5 * cc) + 0.33333333 * (-2 + 4 * c + 6 * cc));
        const f523 = s * (4.92187512 * ss * (-2 - 4 * c + 10 * cc) + 6.56250012 * (1 + 2 * c - 3 * cc));
        const f542 = 29.53125 * s * (2 - 8 * c + cc * (-12 + 8 * c + 10 * cc));
        const f543 = 29.53125 * s * (-2 - 8 * c + cc * (12 + 8 * c - 10 * cc));

        const inverse = 1 / semi_major;
        const second = 3 * orbit.motion * orbit.motion * inverse * inverse;
        const r22 = second * 1.7891679e-6;
        const r32 = second * inverse * 3.7393792e-7;
        const r44 = 2 * second * inverse * inverse * 7.3636953e-9;
        const r52 = second * inverse * inverse * inverse * 1.1428639e-7;
        const r54 = 2 * second * inverse * inverse * inverse * 2.1765803e-9;
        const g22 = 5.7686396;
        const g32 = 0.95240898;
        const g44 = 1.8014998;
        const g52 = 1.0508330;
        const g54 = 4.4108898;
        return .{
            .{ .strength = r22 * f220 * g201, .w = 2, .l = 1, .phase = g22 },
            .{ .strength = r22 * f221 * g211, .w = 0, .l = 1, .phase = g22 },
            .{ .strength = r32 * f321 * g310, .w = 1, .l = 1, .phase = g32 },
            .{ .strength = r32 * f322 * g322, .w = -1, .l = 1, .phase = g32 },
            .{ .strength = r44 * f441 * g410, .w = 2, .l = 2, .phase = g44 },
            .{ .strength = r44 * f442 * g422, .w = 0, .l = 2, .phase = g44 },
            .{ .strength = r52 * f522 * g520, .w = 1, .l = 1, .phase = g52 },
            .{ .strength = r52 * f523 * g532, .w = -1, .l = 1, .phase = g52 },
            .{ .strength = r54 * f542 * g521, .w = 1, .l = 2, .phase = g54 },
            .{ .strength = r54 * f543 * g533, .w = -1, .l = 2, .phase = g54 },
        };
    }

    /// The motion and the longitude at a time, by steps from the epoch. Nothing is kept between
    /// calls, so the same time always gives the same place.
    fn at(self: *const Resonance, minutes: f64) struct { motion: f64, longitude: f64 } {
        const direction: f64 = if (minutes < 0) -step else step;
        var time: f64 = 0;
        var longitude = self.longitude;
        var motion = self.motion;
        while (true) {
            const w = self.perigee + self.perigee_rate * time;
            var first: f64 = 0;
            var second: f64 = 0;
            for (self.terms[0..self.count]) |term| {
                const angle = term.w * w + term.l * longitude - term.phase;
                first += term.strength * @sin(angle);
                second += term.l * term.strength * @cos(angle);
            }
            const speed = motion + self.rate;
            second *= speed;
            const left = minutes - time;
            const by = if (@abs(left) >= step) direction else left;
            longitude += speed * by + first * by * by / 2;
            motion += first * by + second * by * by / 2;
            if (@abs(left) < step) return .{ .motion = motion, .longitude = longitude };
            time += by;
        }
    }
};

pub const DeepSpace = struct {
    pulls: [2]Pull,
    /// Sidereal time at the epoch.
    sidereal: f64,
    resonance: ?Resonance,

    /// The orbit at its epoch, given in days since 1950, with the rates of the near-Earth part.
    /// semi_major is in Earth radii.
    pub fn init(orbit: *const Orbit, epoch_days: f64, sidereal: f64, semi_major: f64, rates: Rates) DeepSpace {
        const day = epoch_days + 18261.5;
        const cos_node = @cos(orbit.node);
        const sin_node = @sin(orbit.node);

        // Where the Moon's orbit lies to the plane of the equator.
        const moon_node = @rem(4.5236020 - 9.2422029e-4 * day, tau);
        const cos_i = 0.91375164 - 0.03568096 * @cos(moon_node);
        const sin_i = @sqrt(1 - cos_i * cos_i);
        const sin_h = 0.089683511 * @sin(moon_node) / sin_i;
        const cos_h = @sqrt(1 - sin_h * sin_h);
        const moon_perigee = 5.8351514 + 0.0019443680 * day;
        const turn = std.math.atan2(0.39785416 * @sin(moon_node) / sin_i, cos_h * @cos(moon_node) + 0.91744867 * sin_h * @sin(moon_node));
        const g = moon_perigee + turn - moon_node;

        const pulls = [2]Pull{
            .init(sun, @rem(6.2565837 + 0.017201977 * day, tau), .{
                .cos_g = 0.1945905,
                .sin_g = -0.98088458,
                .cos_i = 0.91744867,
                .sin_i = 0.39785416,
                .cos_h = cos_node,
                .sin_h = sin_node,
            }, orbit),
            .init(moon, @rem(4.7199672 + 0.22997150 * day - moon_perigee, tau), .{
                .cos_g = @cos(g),
                .sin_g = @sin(g),
                .cos_i = cos_i,
                .sin_i = sin_i,
                .cos_h = cos_h * cos_node + sin_h * sin_node,
                .sin_h = sin_node * cos_h - cos_node * sin_h,
            }, orbit),
        };
        var self: DeepSpace = .{ .pulls = pulls, .sidereal = sidereal, .resonance = null };

        const is_daily = orbit.motion > 0.0034906585 and orbit.motion < 0.0052359877;
        const is_half = orbit.motion >= 8.26e-3 and orbit.motion <= 9.24e-3 and orbit.eccentricity >= 0.5;
        if (!is_daily and !is_half) return self;
        const slow = self.drift(orbit.inclination);
        var resonance: Resonance = .{
            .is_daily = is_daily,
            .terms = undefined,
            .count = if (is_daily) 3 else 10,
            .motion = orbit.motion,
            .perigee = orbit.perigee,
            .perigee_rate = rates.perigee,
            .longitude = undefined,
            .rate = undefined,
        };
        if (is_daily) {
            resonance.terms[0..3].* = Resonance.ofDay(orbit, semi_major);
            resonance.longitude = @rem(orbit.anomaly + orbit.node + orbit.perigee - sidereal, tau);
            resonance.rate = rates.anomaly + rates.perigee + rates.node - earth_rate + slow.anomaly + slow.perigee + slow.node - orbit.motion;
        } else {
            resonance.terms = Resonance.ofHalfDay(orbit, semi_major);
            resonance.longitude = @rem(orbit.anomaly + 2 * orbit.node - 2 * sidereal, tau);
            resonance.rate = rates.anomaly + slow.anomaly + 2 * (rates.node + slow.node - earth_rate) - orbit.motion;
        }
        self.resonance = resonance;
        return self;
    }

    /// The drift of both bodies together, in units a minute.
    fn drift(self: *const DeepSpace, inclination: f64) struct { eccentricity: f64, inclination: f64, anomaly: f64, perigee: f64, node: f64 } {
        const a = &self.pulls[0];
        const b = &self.pulls[1];
        const sine = @sin(inclination);
        const node = if (sine != 0) (a.node + b.node) / sine else 0;
        return .{
            .eccentricity = a.eccentricity + b.eccentricity,
            .inclination = a.inclination + b.inclination,
            .anomaly = a.anomaly + b.anomaly,
            .perigee = a.perigee + b.perigee - @cos(inclination) * node,
            .node = node,
        };
    }

    /// Adds what has built up since the epoch. The drift is that of the orbit at its epoch.
    pub fn addDrift(self: *const DeepSpace, orbit: *Orbit, epoch_inclination: f64, minutes: f64) void {
        const rates = self.drift(epoch_inclination);
        orbit.eccentricity += rates.eccentricity * minutes;
        orbit.inclination += rates.inclination * minutes;
        orbit.perigee += rates.perigee * minutes;
        orbit.node += rates.node * minutes;
        orbit.anomaly += rates.anomaly * minutes;
        const resonance = &(self.resonance orelse return);
        const theta = @rem(self.sidereal + minutes * earth_rate, tau);
        const now = resonance.at(minutes);
        orbit.motion = now.motion;
        orbit.anomaly = if (resonance.is_daily)
            now.longitude - orbit.node - orbit.perigee + theta
        else
            now.longitude - 2 * orbit.node + 2 * theta;
    }

    /// Adds the terms that come and go with the Sun and the Moon.
    pub fn addPeriodic(self: *const DeepSpace, orbit: *Orbit, minutes: f64) void {
        const a = self.pulls[0].periodic(minutes);
        const b = self.pulls[1].periodic(minutes);
        const pe = a[0] + b[0];
        const pinc = a[1] + b[1];
        const pl = a[2] + b[2];
        const pgh = a[3] + b[3];
        const ph = a[4] + b[4];
        orbit.inclination += pinc;
        orbit.eccentricity += pe;
        const s = @sin(orbit.inclination);
        const c = @cos(orbit.inclination);
        if (orbit.inclination >= low_inclination) {
            orbit.perigee += pgh - c * ph / s;
            orbit.node += ph / s;
            orbit.anomaly += pl;
            return;
        }
        // Lyddane's way for orbits close to the equator, where the node is hard to tell.
        const sin_node = @sin(orbit.node);
        const cos_node = @cos(orbit.node);
        const alpha = s * sin_node + ph * cos_node + pinc * c * sin_node;
        const beta = s * cos_node - ph * sin_node + pinc * c * cos_node;
        // Between nothing and a full turn, as the makers of the elements have it: this way isn't the
        // same for an angle and for that angle less a turn.
        const before = @mod(orbit.node, tau);
        const sum = orbit.anomaly + orbit.perigee + c * before + pl + pgh - pinc * before * s;
        orbit.node = @mod(std.math.atan2(alpha, beta), tau);
        if (@abs(before - orbit.node) > std.math.pi) orbit.node += if (orbit.node < before) tau else -tau;
        orbit.anomaly += pl;
        orbit.perigee = sum - orbit.anomaly - c * orbit.node;
    }
};
