//! From the samples of the receiver to sound. A sample is a pair of numbers, I and Q: the strength of the
//! radio wave at two points a quarter of a turn apart, so that it says also which side of the tuned
//! frequency a signal is on.
//!
//!     1.44 MHz   the receiver's samples. The station is 240 kHz above their middle, where a zero-IF
//!                tuner has a false signal of its own
//!     240 kHz    the station moved to the middle, and only 85 kHz on each side of it kept
//!     48 kHz     fm: the turns of the wave are the sound. nfm, am: first a second, narrow filter
//!
//! Everything goes in blocks of 5 ms, without a clock or memory of its own from the system.

const std = @import("std");

pub const input_rate = 1_440_000;
/// How far the station is above the frequency that the receiver is tuned to.
pub const offset_hz = 240_000;
pub const middle_rate = 240_000;
pub const audio_rate = 48_000;
/// The samples of a block at each rate.
pub const input_block = input_rate / 200;
pub const middle_block = middle_rate / 200;
pub const audio_block = audio_rate / 200;
pub const block_bytes = input_block * 2;

const lanes = 8;
const Lane = @Vector(lanes, f32);

/// The weights of a low-pass filter: a sinc with a Hamming window, which lets 0.2% of what is beyond
/// its edge through. The edge is in turns per sample, and the weights add up to one.
fn lowPass(edge: f64, weights: []f32) void {
    const middle = @as(f64, @floatFromInt(weights.len - 1)) / 2;
    var sum: f64 = 0;
    for (0..2) |pass| for (weights, 0..) |*weight, index| {
        const x = @as(f64, @floatFromInt(index)) - middle;
        const sinc = if (x == 0) 2 * edge else @sin(std.math.tau * edge * x) / (std.math.pi * x);
        const window = 0.54 + 0.46 * @cos(std.math.pi * x / middle);
        if (pass == 0) sum += sinc * window else weight.* = @floatCast(sinc * window / sum);
    };
}

/// Whole lanes only, so every length here is a multiple of 8.
fn dot(comptime length: usize, a: *const [length]f32, b: *const [length]f32) f32 {
    comptime std.debug.assert(length % lanes == 0);
    var sum: Lane = @splat(0);
    comptime var at = 0;
    inline while (at < length) : (at += lanes) sum += @as(Lane, a[at..][0..lanes].*) * @as(Lane, b[at..][0..lanes].*);
    return @reduce(.Add, sum);
}

/// The samples of a signal with those from before that a filter still needs.
fn Past(comptime taps: usize, comptime input: usize, comptime factor: usize) type {
    return struct {
        const Self = @This();
        const kept = taps - factor;

        values: [kept + input]f32 = @splat(0),

        fn take(self: *Self, in: *const [input]f32) void {
            std.mem.copyForwards(f32, self.values[0..kept], self.values[input..]);
            @memcpy(self.values[kept..], in);
        }

        /// What the result with this number is made of.
        fn window(self: *const Self, index: usize) *const [taps]f32 {
            return self.values[index * factor ..][0..taps];
        }
    };
}

/// A low-pass filter that keeps one of so many results.
fn Filter(comptime taps: usize, comptime input: usize, comptime factor: usize) type {
    return struct {
        const Self = @This();

        weights: [taps]f32 = undefined,
        past: Past(taps, input, factor) = .{},

        fn run(self: *Self, in: *const [input]f32, out: *[input / factor]f32) void {
            self.past.take(in);
            for (out, 0..) |*value, index| value.* = dot(taps, self.past.window(index), &self.weights);
        }
    };
}

/// Moves the station to the middle and keeps what is around it, in one step: the weights of the filter
/// already hold the turns. One turn takes six samples and one of six results is kept, so the results
/// need no turning.
const Front = struct {
    const taps = 88;
    const factor = input_rate / middle_rate;

    cosines: [taps]f32 = undefined,
    sines: [taps]f32 = undefined,
    re: Past(taps, input_block, factor) = .{},
    im: Past(taps, input_block, factor) = .{},

    fn init() Front {
        var self: Front = .{};
        var weights: [taps]f32 = undefined;
        lowPass(112_500.0 / @as(f64, input_rate), &weights);
        for (weights, &self.cosines, &self.sines, 0..) |weight, *cosine, *sine, index| {
            const angle = std.math.tau * @as(f64, @floatFromInt(index % factor)) * offset_hz / input_rate;
            cosine.* = @floatCast(weight * @cos(angle));
            sine.* = @floatCast(weight * @sin(angle));
        }
        return self;
    }

    fn run(self: *Front, re: *const [input_block]f32, im: *const [input_block]f32, out_re: *[middle_block]f32, out_im: *[middle_block]f32) void {
        self.re.take(re);
        self.im.take(im);
        for (out_re, out_im, 0..) |*real, *imaginary, index| {
            const a = self.re.window(index);
            const b = self.im.window(index);
            var sum_re: Lane = @splat(0);
            var sum_im: Lane = @splat(0);
            comptime var at = 0;
            inline while (at < taps) : (at += lanes) {
                const x: Lane = a[at..][0..lanes].*;
                const y: Lane = b[at..][0..lanes].*;
                const c: Lane = self.cosines[at..][0..lanes].*;
                const s: Lane = self.sines[at..][0..lanes].*;
                sum_re += x * c + y * s;
                sum_im += y * c - x * s;
            }
            real.* = @reduce(.Add, sum_re);
            imaginary.* = @reduce(.Add, sum_im);
        }
    }
};

/// The angle of a point, within 0.00001. The polynomial for the arc tangent is number 13 of Hastings,
/// Approximations for Digital Computers (1955).
fn angleOf(y: Lane, x: Lane) Lane {
    const zero: Lane = @splat(0);
    const ax = @abs(x);
    const ay = @abs(y);
    const a = @min(ax, ay) / @max(@max(ax, ay), @as(Lane, @splat(1e-20)));
    const s = a * a;
    var sum: Lane = @splat(0.0208351);
    inline for (.{ -0.0851330, 0.1801410, -0.3302995, 0.9998660 }) |factor| sum = sum * s + @as(Lane, @splat(factor));
    const low = sum * a;
    const quarter: Lane = @splat(std.math.pi / 2.0);
    const half: Lane = @splat(std.math.pi);
    const first = @select(f32, ay > ax, quarter - low, low);
    const upper = @select(f32, x < zero, half - first, first);
    return @select(f32, y < zero, -upper, upper);
}

/// How far the wave turned from one sample to the next, which is what FM changes.
fn Turns(comptime length: usize) type {
    return struct {
        re: [length + 1]f32 = @splat(0),
        im: [length + 1]f32 = @splat(0),

        fn run(self: *@This(), re: *const [length]f32, im: *const [length]f32, scale: f32, out: *[length]f32) void {
            self.re[0] = self.re[length];
            self.im[0] = self.im[length];
            @memcpy(self.re[1..], re);
            @memcpy(self.im[1..], im);
            var at: usize = 0;
            while (at < length) : (at += lanes) {
                const a: Lane = self.re[at + 1 ..][0..lanes].*;
                const b: Lane = self.im[at + 1 ..][0..lanes].*;
                const c: Lane = self.re[at..][0..lanes].*;
                const d: Lane = self.im[at..][0..lanes].*;
                out[at..][0..lanes].* = angleOf(b * c - a * d, a * c + b * d) * @as(Lane, @splat(scale));
            }
        }
    };
}

/// The mean of I² + Q², where 1 is the most that the receiver can give.
fn powerOf(re: []const f32, im: []const f32) f32 {
    var sum: Lane = @splat(0);
    var at: usize = 0;
    while (at < re.len) : (at += lanes) {
        const x: Lane = re[at..][0..lanes].*;
        const y: Lane = im[at..][0..lanes].*;
        sum += x * x + y * y;
    }
    return @reduce(.Add, sum) / @as(f32, @floatFromInt(re.len));
}

/// The share of the way that a first-order filter goes in one sample of sound.
fn follow(seconds: f64) f32 {
    return @floatCast(1 - @exp(-1 / (audio_rate * seconds)));
}

/// How a station sends its sound.
pub const Mode = enum {
    /// Wide FM, as in FM broadcast: up to 75 kHz to each side.
    fm,
    /// Narrow FM, as in amateur radio: 2.5 or 5 kHz to each side.
    nfm,
    /// Amplitude modulation, as aircraft use.
    am,

    /// How far the channel reaches to each side.
    pub fn halfWidth(self: Mode) u32 {
        return switch (self) {
            .fm => 100_000,
            .nfm => 7_000,
            .am => 4_500,
        };
    }

    /// How much of the noise the filters let through, in Hz.
    pub fn noiseWidth(self: Mode) f32 {
        return switch (self) {
            .fm => 225_000,
            .nfm => 17_000,
            .am => 11_500,
        };
    }
};

/// What stations of narrow FM raise from 300 Hz on is lowered again, with 1 kHz as loud as before.
const narrow_emphasis_s = 1.0 / (std.math.tau * 300.0);
const narrow_gain = 3.48;

pub const Demodulator = struct {
    mode: Mode = .fm,
    front: Front,
    /// For the sound of FM broadcast: up to 15 kHz, without the 19 kHz tone that marks stereo.
    wide: Filter(200, middle_block, middle_rate / audio_rate) = .{},
    narrow_re: Filter(264, middle_block, middle_rate / audio_rate) = .{},
    narrow_im: Filter(264, middle_block, middle_rate / audio_rate) = .{},
    /// For speech: up to 3.4 kHz.
    voice: Filter(120, audio_block, 1) = .{},
    wide_turns: Turns(middle_block) = .{},
    narrow_turns: Turns(audio_block) = .{},
    /// The share of a step for lowering what broadcast stations raise.
    broadcast_step: f32,
    lowered: f32 = 0,
    /// The mean of the sound, which a station beside its frequency shifts, and the carrier of AM.
    mean: f32 = 0,
    carrier: f32 = 0,
    /// The strength of the channel in the last block.
    power: f32 = 0,
    re: [input_block]f32 = undefined,
    im: [input_block]f32 = undefined,
    middle_re: [middle_block]f32 = undefined,
    middle_im: [middle_block]f32 = undefined,

    /// Broadcast stations raise high notes with a time constant of 50 or 75 microseconds.
    pub fn init(emphasis_us: u32) Demodulator {
        var self: Demodulator = .{ .front = .init(), .broadcast_step = follow(@as(f64, @floatFromInt(emphasis_us)) / 1e6) };
        lowPass(17_000.0 / @as(f64, middle_rate), &self.wide.weights);
        lowPass(3_900.0 / @as(f64, audio_rate), &self.voice.weights);
        self.setMode(.fm);
        return self;
    }

    pub fn setMode(self: *Demodulator, mode: Mode) void {
        self.mode = mode;
        lowPass(@as(f64, @floatFromInt(mode.halfWidth() + 1500)) / middle_rate, &self.narrow_re.weights);
        self.narrow_im.weights = self.narrow_re.weights;
        self.reset();
    }

    /// Forgets the last station.
    pub fn reset(self: *Demodulator) void {
        self.front.re = .{};
        self.front.im = .{};
        self.wide.past = .{};
        self.narrow_re.past = .{};
        self.narrow_im.past = .{};
        self.voice.past = .{};
        self.wide_turns = .{};
        self.narrow_turns = .{};
        self.lowered = 0;
        self.mean = 0;
        self.carrier = 0;
    }

    fn lower(self: *Demodulator, sound: *[audio_block]f32, step: f32, gain: f32) void {
        const mean_step = comptime follow(0.02);
        for (sound) |*value| {
            self.lowered += (value.* - self.lowered) * step;
            self.mean += (self.lowered - self.mean) * mean_step;
            value.* = (self.lowered - self.mean) * gain;
        }
    }

    /// The sound is the change of the strength around that of the carrier, so a weak station is as
    /// loud as a strong one.
    fn envelope(self: *Demodulator, re: *const [audio_block]f32, im: *const [audio_block]f32, out: *[audio_block]f32) void {
        const step = comptime follow(0.1);
        for (re, im, out) |x, y, *value| {
            const strength = @sqrt(x * x + y * y);
            // At the start there is no mean yet.
            self.carrier = if (self.carrier == 0) strength else self.carrier + (strength - self.carrier) * step;
            value.* = strength / @max(self.carrier, 1e-9) - 1;
        }
    }

    /// 5 ms of samples, a byte for I and one for Q, give 5 ms of sound between -1 and 1. Louder peaks
    /// are cut.
    pub fn run(self: *Demodulator, bytes: *const [block_bytes]u8, sound: *[audio_block]f32) void {
        for (&self.re, &self.im, 0..) |*real, *imaginary, index| {
            real.* = (@as(f32, @floatFromInt(bytes[index * 2])) - 127.5) / 128;
            imaginary.* = (@as(f32, @floatFromInt(bytes[index * 2 + 1])) - 127.5) / 128;
        }
        self.front.run(&self.re, &self.im, &self.middle_re, &self.middle_im);
        if (self.mode == .fm) {
            self.power = powerOf(&self.middle_re, &self.middle_im);
            var turns: [middle_block]f32 = undefined;
            // 75 kHz to a side is full strength.
            self.wide_turns.run(&self.middle_re, &self.middle_im, @as(f32, middle_rate) / (std.math.tau * 75_000.0), &turns);
            self.wide.run(&turns, sound);
            self.lower(sound, self.broadcast_step, 0.7);
        } else {
            var re: [audio_block]f32 = undefined;
            var im: [audio_block]f32 = undefined;
            self.narrow_re.run(&self.middle_re, &re);
            self.narrow_im.run(&self.middle_im, &im);
            self.power = powerOf(&re, &im);
            var raw: [audio_block]f32 = undefined;
            if (self.mode == .am) {
                self.envelope(&re, &im, &raw);
                self.voice.run(&raw, sound);
                for (sound) |*value| value.* *= 0.7;
            } else {
                self.narrow_turns.run(&re, &im, @as(f32, audio_rate) / (std.math.tau * 5_000.0), &raw);
                self.voice.run(&raw, sound);
                self.lower(sound, comptime follow(narrow_emphasis_s), narrow_gain);
            }
        }
        for (sound) |*value| value.* = std.math.clamp(value.*, -1, 1);
    }
};

/// How strong a tone is in some sound: 1 for a sine at full strength.
pub fn toneIn(sound: []const f32, hz: f64) f32 {
    var re: f64 = 0;
    var im: f64 = 0;
    for (sound, 0..) |value, index| {
        const angle = std.math.tau * hz * @as(f64, @floatFromInt(index)) / audio_rate;
        re += value * @cos(angle);
        im += value * @sin(angle);
    }
    return @floatCast(2 * @sqrt(re * re + im * im) / @as(f64, @floatFromInt(sound.len)));
}

test "a low-pass filter keeps what is below its edge and nothing beyond" {
    var weights: [200]f32 = undefined;
    lowPass(17_000.0 / 240_000.0, &weights);
    for ([_][3]f64{ .{ 0, 1, 0.001 }, .{ 1000, 1, 0.005 }, .{ 15_000, 1, 0.02 }, .{ 19_000, 0, 0.02 }, .{ 24_000, 0, 0.004 }, .{ 100_000, 0, 0.004 } }) |case| {
        var re: f64 = 0;
        var im: f64 = 0;
        for (weights, 0..) |weight, index| {
            const angle = std.math.tau * case[0] / 240_000 * @as(f64, @floatFromInt(index));
            re += weight * @cos(angle);
            im += weight * @sin(angle);
        }
        try std.testing.expectApproxEqAbs(case[1], @sqrt(re * re + im * im), case[2]);
    }
}

test "the angle is right all around" {
    for (0..720) |step| {
        const angle = (@as(f32, @floatFromInt(step)) - 359.5) * std.math.pi / 360;
        const found = angleOf(@splat(3 * @sin(angle)), @splat(3 * @cos(angle)));
        try std.testing.expectApproxEqAbs(angle, found[0], 2e-5);
    }
    try std.testing.expectEqual(0, angleOf(@splat(0), @splat(0))[7]);
}
