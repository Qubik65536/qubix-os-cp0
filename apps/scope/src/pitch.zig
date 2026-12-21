//! Pitch detection with the YIN method, and the note and cents of a frequency. YIN finds the
//! period at which the signal best repeats itself, which keeps working when the peaks are cut
//! flat by clipping. A cent is one hundredth of a semitone.

const std = @import("std");

/// A dip of the normalised difference below this is a period.
const threshold = 0.15;
/// Without a dip this deep anywhere, the signal has no steady pitch.
const weakest = 0.4;
/// Quieter than this, as a share of full scale, is silence: no pitch at all.
const silence = 1e-4;
/// Samples compared at a time.
const lanes = 8;

/// The range of a piano, A0 to C8, with room on both sides.
pub const lowest_hz = 27;
pub const highest_hz = 5000;
const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };

pub const Note = struct {
    name: []const u8,
    octave: i32,
    /// From -50 to +50: how far the frequency is above the note.
    cents: f32,
};

/// The nearest note in equal temperament, with A4 at 440 Hz.
pub fn noteOf(frequency: f32) Note {
    const semitones = 12 * std.math.log2(@as(f64, frequency) / 440.0) + 69;
    const nearest = @round(semitones);
    const number: i32 = @intFromFloat(nearest);
    return .{
        .name = names[@intCast(@mod(number, 12))],
        .octave = @divFloor(number, 12) - 1,
        .cents = @floatCast((semitones - nearest) * 100),
    };
}

/// How much two pieces of the signal differ: the sum of the squared differences. As long as
/// `lanes` divides the length, all of both is compared.
fn difference(first: []const f32, second: []const f32) f32 {
    var sums: @Vector(lanes, f32) = @splat(0);
    var at: usize = 0;
    while (at + lanes <= first.len) : (at += lanes) {
        const a: @Vector(lanes, f32) = first[at..][0..lanes].*;
        const b: @Vector(lanes, f32) = second[at..][0..lanes].*;
        const delta = a - b;
        sums += delta * delta;
    }
    return @reduce(.Add, sums);
}

/// The deepest of the dips from one lag to another, both included.
fn deepest(normalised: []const f32, from: usize, to: usize) usize {
    return from + std.mem.indexOfMin(f32, normalised[from .. to + 1]);
}

/// The bottom of a dip between two samples: a parabola through it and its neighbours.
fn bottom(normalised: []const f32, lag: usize) f64 {
    const before: f64 = normalised[lag - 1];
    const at: f64 = normalised[lag];
    const after: f64 = normalised[lag + 1];
    const curve = before - 2 * at + after;
    const lag_exact: f64 = @floatFromInt(lag);
    return if (curve > 0) lag_exact + 0.5 * (before - after) / curve else lag_exact;
}

/// The frequency of the signal in Hz, or null for silence, a signal without a steady pitch or
/// one out of range. It needs a few more than 2 * rate / lowest_hz samples, up to 4096.
pub fn detect(all: []const i16, rate: u32) ?f32 {
    const longest: usize = rate / lowest_hz;
    if (all.len < 2 * longest + lanes or all.len > 4096) return null;
    var samples: [4096]f32 = undefined;
    for (samples[0..all.len], all) |*sample, value| sample.* = @as(f32, @floatFromInt(value)) / 32768;
    // The longer the piece, the less noise moves the dips: all that the longest lag leaves.
    const window = (all.len - longest - 1) / lanes * lanes;
    var energy: f32 = 0;
    for (samples[0..window]) |value| energy += value * value;
    if (@sqrt(energy / @as(f32, @floatFromInt(window))) < silence) return null;

    // The difference of the signal with itself, delayed, normalised by its running mean.
    var buffer: [2048]f32 = undefined;
    const normalised = buffer[0 .. longest + 2];
    normalised[0] = 1;
    var running: f64 = 0;
    for (normalised[1..], 1..) |*value, lag| {
        const differs = difference(samples[0..window], samples[lag..][0..window]);
        running += differs;
        value.* = if (running > 0) @floatCast(@as(f64, differs) * @as(f64, @floatFromInt(lag)) / running) else 1;
    }
    // The first dip below the threshold, at its bottom, which noise can hide behind a smaller
    // one; else the deepest dip. The search starts above the range: a tone too high for it
    // must not pass for one an octave lower.
    const period = for (2..longest + 1) |lag| {
        if (normalised[lag] < threshold) break deepest(normalised, lag, @min(lag + lag / 4 + 1, longest + 1));
    } else deepest(normalised, 2, longest + 1);
    // At the end of the range it is no dip: the signal may repeat only later.
    if (normalised[period] >= weakest or period > longest) return null;
    var exact = bottom(normalised, period);
    // A tone repeats after two periods, four and so on, where the same error of a part of a
    // sample counts for less.
    var multiple: f64 = 2;
    while (exact * multiple + 2 <= @as(f64, @floatFromInt(longest))) : (multiple *= 2) {
        const near: usize = @intFromFloat(@round(exact * multiple));
        const dip = deepest(normalised, near - 1, near + 1);
        if (normalised[dip] >= threshold) break;
        exact = bottom(normalised, dip) / multiple;
    }
    const frequency = @as(f64, @floatFromInt(rate)) / exact;
    return if (frequency < lowest_hz or frequency > highest_hz) null else @floatCast(frequency);
}

fn tone(samples: []i16, frequency: f64, amplitude: f64, rate: f64) void {
    for (samples, 0..) |*value, t| {
        const level = std.math.clamp(amplitude * @sin(2 * std.math.pi * frequency * @as(f64, @floatFromInt(t)) / rate), -1.0, 1.0);
        value.* = @intFromFloat(@round(level * 32767));
    }
}

var test_samples: [4096]i16 = undefined;

test "440 Hz is A4 and in tune" {
    tone(&test_samples, 440, 0.35, 48000);
    const frequency = detect(&test_samples, 48000).?;
    try std.testing.expectApproxEqAbs(440, frequency, 0.3);
    const note = noteOf(frequency);
    try std.testing.expectEqualStrings("A", note.name);
    try std.testing.expectEqual(4, note.octave);
    try std.testing.expectApproxEqAbs(0, note.cents, 1);
}

test "446 Hz is A4, about 23 cents sharp" {
    tone(&test_samples, 446, 0.35, 48000);
    const note = noteOf(detect(&test_samples, 48000).?);
    try std.testing.expectEqualStrings("A", note.name);
    try std.testing.expectApproxEqAbs(23.4, note.cents, 1);
}

test "silence has no pitch" {
    test_samples = @splat(0);
    try std.testing.expectEqual(null, detect(&test_samples, 48000));
}

test "a clipped input still has its pitch" {
    tone(&test_samples, 440, 4, 48000);
    try std.testing.expectEqual(32767, std.mem.max(i16, &test_samples));
    try std.testing.expectApproxEqAbs(440, detect(&test_samples, 48000).?, 0.5);
}

test "low and high notes, at the recorder's rate too" {
    tone(&test_samples, 82.41, 0.3, 48000);
    try std.testing.expectApproxEqAbs(82.41, detect(&test_samples, 48000).?, 0.2);
    tone(&test_samples, 1046.5, 0.3, 48000);
    try std.testing.expectEqualStrings("C", noteOf(detect(&test_samples, 48000).?).name);
    tone(&test_samples, 261.63, 0.3, 16000);
    const middle_c = noteOf(detect(&test_samples, 16000).?);
    try std.testing.expectEqualStrings("C", middle_c.name);
    try std.testing.expectEqual(4, middle_c.octave);
}

test "every octave of a piano is in tune, with harmonics, a weak fundamental, noise and clipping" {
    var prng: std.Random.DefaultPrng = .init(0x7e57);
    const random = prng.random();
    // A0 to A7, and C8.
    for ([_]u8{ 21, 33, 45, 57, 69, 81, 93, 105, 108 }) |number| {
        const frequency = 440 * std.math.pow(f64, 2, (@as(f64, @floatFromInt(number)) - 69) / 12);
        for ([_]enum { sine, harmonics, weak, noisy, clipped }{ .sine, .harmonics, .weak, .noisy, .clipped }) |kind| {
            // Sampled at 48 kHz, the harmonics of C8 fall between the samples and hide its dip.
            if (kind == .weak and number == 108) continue;
            for (&test_samples, 0..) |*value, t| {
                const angle = 2 * std.math.pi * frequency * @as(f64, @floatFromInt(t)) / 48000;
                const level = switch (kind) {
                    .sine => 0.3 * @sin(angle),
                    .harmonics => 0.2 * @sin(angle) + 0.1 * @sin(2 * angle + 1) + 0.07 * @sin(3 * angle + 2),
                    .weak => 0.03 * @sin(angle) + 0.2 * @sin(2 * angle + 1) + 0.15 * @sin(3 * angle + 2),
                    .noisy => 0.1 * @sin(angle) + 0.02 * (random.float(f64) * 2 - 1),
                    .clipped => std.math.clamp(3 * @sin(angle), -1, 1),
                };
                value.* = @intFromFloat(@round(level * 32767));
            }
            const found = detect(&test_samples, 48000) orelse return error.NoPitch;
            const cents = 1200 * std.math.log2(found / frequency);
            try std.testing.expectApproxEqAbs(0, cents, @as(f64, if (kind == .noisy) 30 else 1));
        }
    }
}

test "a tone out of range has no pitch, rather than that of another octave" {
    for ([_]f64{ 20, 24, 5200, 6000, 8000, 12000, 15000 }) |frequency| {
        tone(&test_samples, frequency, 0.3, 48000);
        try std.testing.expectEqual(null, detect(&test_samples, 48000));
    }
}

test "noise has no steady pitch" {
    var prng: std.Random.DefaultPrng = .init(0x7015e);
    const random = prng.random();
    for (&test_samples) |*value| value.* = random.int(i16) >> 2;
    try std.testing.expectEqual(null, detect(&test_samples, 48000));
}

test "notes are named with sharps and octaves" {
    try std.testing.expectEqualStrings("C#", noteOf(277.18).name);
    try std.testing.expectEqual(-1, noteOf(8.18).octave);
    // Half a semitone above A4 is as far from A4 as from A#4.
    try std.testing.expectApproxEqAbs(50, @abs(noteOf(440 * std.math.pow(f32, 2, 0.5 / 12.0)).cents), 0.5);
}
