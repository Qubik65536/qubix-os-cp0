//! The fast Fourier transform, and the spectrum of a block of samples through a Hann window.

const std = @import("std");

/// Transforms in place: re and im hold the signal, then its spectrum. Their length
/// must be a power of two. This is the iterative radix-2 Cooley-Tukey algorithm.
pub fn transform(re: []f32, im: []f32) void {
    const n = re.len;
    std.debug.assert(n == im.len and std.math.isPowerOfTwo(n));
    // Bit-reversed order first, so that each pass combines neighbours.
    var j: usize = 0;
    for (1..n) |i| {
        var bit = n >> 1;
        while (j & bit != 0) : (bit >>= 1) j ^= bit;
        j |= bit;
        if (i < j) {
            std.mem.swap(f32, &re[i], &re[j]);
            std.mem.swap(f32, &im[i], &im[j]);
        }
    }
    var size: usize = 2;
    while (size <= n) : (size *= 2) {
        const angle = -2 * std.math.pi / @as(f64, @floatFromInt(size));
        var start: usize = 0;
        while (start < n) : (start += size) {
            for (0..size / 2) |k| {
                // The twiddle factor from the angle each time: sums of rotations drift.
                const phase = angle * @as(f64, @floatFromInt(k));
                const w_re: f32 = @floatCast(@cos(phase));
                const w_im: f32 = @floatCast(@sin(phase));
                const a = start + k;
                const b = a + size / 2;
                const t_re = re[b] * w_re - im[b] * w_im;
                const t_im = re[b] * w_im + im[b] * w_re;
                re[b] = re[a] - t_re;
                im[b] = im[a] - t_im;
                re[a] += t_re;
                im[a] += t_im;
            }
        }
    }
}

/// The Hann window at a position of a block of n samples.
pub fn hann(index: usize, n: usize) f32 {
    const x = @as(f64, @floatFromInt(index)) / @as(f64, @floatFromInt(n));
    return @floatCast(0.5 - 0.5 * @cos(2 * std.math.pi * x));
}

/// The level of each frequency in dBFS: a sine at full scale reads about 0 dB in its bin.
/// levels has half as many entries as there are samples; entry k is at k * rate / n Hz.
pub fn spectrum(samples: []const i16, re: []f32, im: []f32, levels: []f32) void {
    const n = samples.len;
    for (samples, 0..) |value, index| {
        re[index] = @as(f32, @floatFromInt(value)) / 32768.0 * hann(index, n);
        im[index] = 0;
    }
    transform(re[0..n], im[0..n]);
    // A sine of amplitude A gives A * n / 2 in its bin, halved by the window's average of 0.5.
    const full_scale = @as(f32, @floatFromInt(n)) / 4;
    for (levels[0 .. n / 2], 0..) |*level, k| {
        const magnitude = @sqrt(re[k] * re[k] + im[k] * im[k]) / full_scale;
        level.* = if (magnitude > 1e-9) 20 * std.math.log10(magnitude) else -180;
    }
}

/// The transform by its definition, slow but plainly right, to check the fast one.
fn naive(re: []const f32, im: []const f32, out_re: []f32, out_im: []f32) void {
    const n = re.len;
    for (0..n) |k| {
        var sum_re: f64 = 0;
        var sum_im: f64 = 0;
        for (0..n) |t| {
            const phase = -2 * std.math.pi * @as(f64, @floatFromInt(k * t % n)) / @as(f64, @floatFromInt(n));
            sum_re += re[t] * @cos(phase) - im[t] * @sin(phase);
            sum_im += re[t] * @sin(phase) + im[t] * @cos(phase);
        }
        out_re[k] = @floatCast(sum_re);
        out_im[k] = @floatCast(sum_im);
    }
}

test "an impulse has a flat spectrum, and a constant only the first bin" {
    var re: [16]f32 = @splat(0);
    var im: [16]f32 = @splat(0);
    re[0] = 1;
    transform(&re, &im);
    for (re, im) |real, imaginary| {
        try std.testing.expectApproxEqAbs(1, real, 1e-6);
        try std.testing.expectApproxEqAbs(0, imaginary, 1e-6);
    }
    re = @splat(2);
    im = @splat(0);
    transform(&re, &im);
    try std.testing.expectApproxEqAbs(32, re[0], 1e-5);
    for (re[1..]) |real| try std.testing.expectApproxEqAbs(0, real, 1e-5);
}

test "a cosine on a bin gives half its size there and at the mirrored bin" {
    const n = 64;
    var re: [n]f32 = undefined;
    var im: [n]f32 = @splat(0);
    for (&re, 0..) |*value, t| value.* = @floatCast(@cos(2 * std.math.pi * 5.0 * @as(f64, @floatFromInt(t)) / n));
    transform(&re, &im);
    for (0..n) |k| {
        const expected: f32 = if (k == 5 or k == n - 5) n / 2 else 0;
        try std.testing.expectApproxEqAbs(expected, re[k], 1e-4);
        try std.testing.expectApproxEqAbs(0, im[k], 1e-4);
    }
}

test "the fast transform matches the definition on noise" {
    const n = 256;
    var prng: std.Random.DefaultPrng = .init(0xff7);
    const random = prng.random();
    var re: [n]f32 = undefined;
    var im: [n]f32 = undefined;
    for (&re, &im) |*real, *imaginary| {
        real.* = random.float(f32) * 2 - 1;
        imaginary.* = random.float(f32) * 2 - 1;
    }
    var expected_re: [n]f32 = undefined;
    var expected_im: [n]f32 = undefined;
    naive(&re, &im, &expected_re, &expected_im);
    transform(&re, &im);
    for (re, im, expected_re, expected_im) |real, imaginary, want_re, want_im| {
        try std.testing.expectApproxEqAbs(want_re, real, 1e-3);
        try std.testing.expectApproxEqAbs(want_im, imaginary, 1e-3);
    }
}

test "a sine at full scale reads 0 dBFS in its bin, and silence reads nothing" {
    const n = 4096;
    const Static = struct {
        var samples: [n]i16 = undefined;
        var re: [n]f32 = undefined;
        var im: [n]f32 = undefined;
        var levels: [n / 2]f32 = undefined;
    };
    // Exactly on bin 100.
    for (&Static.samples, 0..) |*value, t| value.* = @intFromFloat(@round(32767 * @sin(2 * std.math.pi * 100.0 * @as(f64, @floatFromInt(t)) / n)));
    spectrum(&Static.samples, &Static.re, &Static.im, &Static.levels);
    try std.testing.expectApproxEqAbs(0, Static.levels[100], 0.1);
    try std.testing.expectApproxEqAbs(-6.02, Static.levels[99], 0.1); // the Hann window's neighbour
    try std.testing.expect(Static.levels[300] < -100);
    Static.samples = @splat(0);
    spectrum(&Static.samples, &Static.re, &Static.im, &Static.levels);
    try std.testing.expectEqual(-180, std.mem.max(f32, &Static.levels));
}
