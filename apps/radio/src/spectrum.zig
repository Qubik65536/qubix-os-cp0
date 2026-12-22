//! The strength of each frequency in the samples, with the fast Fourier transform, and the level of the
//! noise between the signals.

const std = @import("std");

pub const bins = 1024;
const half = bins / 2;
const lanes = 8;
const Lane = @Vector(lanes, f32);

/// The turns of every pass, one after another: 1, 2, 4 and so on up to half of the length. Worked out
/// once, as sines would take longer than all the rest.
const Tables = struct {
    cosines: [bins]f32 = undefined,
    sines: [bins]f32 = undefined,
    window: [bins]f32 = undefined,

    fn init() Tables {
        var self: Tables = .{};
        var size: usize = 1;
        while (size < bins) : (size *= 2) for (0..size) |index| {
            const angle = -std.math.pi * @as(f64, @floatFromInt(index)) / @as(f64, @floatFromInt(size));
            self.cosines[size + index] = @floatCast(@cos(angle));
            self.sines[size + index] = @floatCast(@sin(angle));
        };
        // A Hann window, scaled so that all bins together have the mean power of the samples.
        const scale = @sqrt(8.0 / 3.0) / @as(f64, bins);
        for (&self.window, 0..) |*weight, index| weight.* = @floatCast(scale * (0.5 - 0.5 * @cos(std.math.tau * @as(f64, @floatFromInt(index)) / bins)));
        return self;
    }
};

pub const Spectrum = struct {
    tables: Tables,
    re: [bins]f32 = undefined,
    im: [bins]f32 = undefined,
    sum: [bins]f32 = @splat(0),
    count: u32 = 0,

    pub fn init() Spectrum {
        return .{ .tables = .init() };
    }

    pub fn reset(self: *Spectrum) void {
        self.sum = @splat(0);
        self.count = 0;
    }

    /// The radix-2 algorithm of Cooley and Tukey. The samples are already in bit-reversed order.
    fn transform(self: *Spectrum) void {
        var size: usize = 1;
        while (size < bins) : (size *= 2) {
            var start: usize = 0;
            while (start < bins) : (start += size * 2) {
                if (size < lanes) {
                    for (0..size) |index| {
                        const a = start + index;
                        const c = self.tables.cosines[size + index];
                        const s = self.tables.sines[size + index];
                        const x = self.re[a + size] * c - self.im[a + size] * s;
                        const y = self.re[a + size] * s + self.im[a + size] * c;
                        self.re[a + size] = self.re[a] - x;
                        self.im[a + size] = self.im[a] - y;
                        self.re[a] += x;
                        self.im[a] += y;
                    }
                    continue;
                }
                var index: usize = 0;
                while (index < size) : (index += lanes) {
                    const a = start + index;
                    const c: Lane = self.tables.cosines[size + index ..][0..lanes].*;
                    const s: Lane = self.tables.sines[size + index ..][0..lanes].*;
                    const re: Lane = self.re[a..][0..lanes].*;
                    const im: Lane = self.im[a..][0..lanes].*;
                    const other_re: Lane = self.re[a + size ..][0..lanes].*;
                    const other_im: Lane = self.im[a + size ..][0..lanes].*;
                    const x = other_re * c - other_im * s;
                    const y = other_re * s + other_im * c;
                    self.re[a..][0..lanes].* = re + x;
                    self.im[a..][0..lanes].* = im + y;
                    self.re[a + size ..][0..lanes].* = re - x;
                    self.im[a + size ..][0..lanes].* = im - y;
                }
            }
        }
    }

    /// Adds the spectrum of some samples. Their mean is left out: it is the receiver's own.
    pub fn add(self: *Spectrum, re: *const [bins]f32, im: *const [bins]f32) void {
        var mean_re: f32 = 0;
        var mean_im: f32 = 0;
        for (re, im) |x, y| {
            mean_re += x;
            mean_im += y;
        }
        mean_re /= bins;
        mean_im /= bins;
        for (re, im, self.tables.window, 0..) |x, y, weight, index| {
            const at = @bitReverse(@as(u10, @intCast(index)));
            self.re[at] = (x - mean_re) * weight;
            self.im[at] = (y - mean_im) * weight;
        }
        self.transform();
        for (&self.sum, self.re, self.im) |*sum, x, y| sum.* += x * x + y * y;
        self.count += 1;
    }

    /// The mean power of each bin since the last reset, from the lowest frequency to the highest. The
    /// one in the middle is what the receiver is tuned to.
    pub fn read(self: *const Spectrum, out: *[bins]f32) void {
        const share = 1 / @as(f32, @floatFromInt(@max(self.count, 1)));
        for (out, 0..) |*power, index| power.* = @max(self.sum[(index + half) % bins] * share, 1e-14);
    }
};

/// The power of the noise in one bin: what a fifth of the bins stay below. Signals raise the others.
/// The edges are left out, where the receiver's own filter falls off.
pub fn noiseOf(powers: *const [bins]f32) f32 {
    const edge = bins / 12;
    var sorted: [bins - 2 * edge]f32 = powers[edge .. bins - edge].*;
    std.mem.sortUnstable(f32, &sorted, {}, std.sort.asc(f32));
    // A fifth of the bins lie this much below the mean when noise is measured ten times.
    return sorted[sorted.len / 5] * 1.35;
}

pub fn decibels(power: f32) f32 {
    return 10 * std.math.log10(@max(power, 1e-14));
}

// Too large for the stack.
var test_spectrum: Spectrum = undefined;

test "a tone is in its bin with its power, on its side of the middle" {
    const spectrum = &test_spectrum;
    spectrum.* = .init();
    var re: [bins]f32 = undefined;
    var im: [bins]f32 = undefined;
    for (&re, &im, 0..) |*x, *y, index| {
        const angle = -std.math.tau * 100.0 * @as(f64, @floatFromInt(index)) / bins;
        // With a mean, as receivers have it.
        x.* = @floatCast(0.5 * @cos(angle) + 0.1);
        y.* = @floatCast(0.5 * @sin(angle) - 0.1);
    }
    spectrum.add(&re, &im);
    spectrum.add(&re, &im);
    var powers: [bins]f32 = undefined;
    spectrum.read(&powers);
    try std.testing.expectEqual(half - 100, std.mem.indexOfMax(f32, &powers));
    var sum: f32 = 0;
    for (powers) |power| sum += power;
    try std.testing.expectApproxEqAbs(0.25, sum, 0.001);
    try std.testing.expect(powers[half] < 1e-9 and powers[half + 100] < 1e-9);
}

test "the noise is found below a strong signal" {
    const spectrum = &test_spectrum;
    spectrum.* = .init();
    var random: std.Random.DefaultPrng = .init(7);
    for (0..10) |_| {
        var re: [bins]f32 = undefined;
        var im: [bins]f32 = undefined;
        for (&re, &im, 0..) |*x, *y, index| {
            const angle = std.math.tau * 50.0 * @as(f64, @floatFromInt(index)) / bins;
            x.* = @floatCast(0.5 * @cos(angle) + 0.01 * random.random().floatNorm(f64));
            y.* = @floatCast(0.5 * @sin(angle) + 0.01 * random.random().floatNorm(f64));
        }
        spectrum.add(&re, &im);
    }
    var powers: [bins]f32 = undefined;
    spectrum.read(&powers);
    try std.testing.expectApproxEqAbs(decibels(0.0002 / @as(f32, bins)), decibels(noiseOf(&powers)), 0.7);
}
