//! Pitch detection with the YIN method, and the note and cents of a frequency. YIN finds the
//! period at which the signal best repeats itself, which keeps working when the peaks are cut
//! flat by clipping. A cent is one hundredth of a semitone.

const std = @import("std");

/// The part of the signal that is compared with itself.
const window = 1024;
/// A dip of the normalised difference below this is a period.
const threshold = 0.15;
/// Without a dip this deep anywhere, the signal has no steady pitch.
const weakest = 0.4;
/// Quieter than this, as a share of full scale, is silence: no pitch at all.
const silence = 1e-4;

pub const lowest_hz = 50;
pub const highest_hz = 2000;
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

/// The frequency of the signal in Hz, or null for silence or a signal without a steady pitch.
/// It needs at least window + rate / lowest_hz samples, and uses the newest.
pub fn detect(all: []const i16, rate: u32) ?f32 {
    const longest: usize = rate / lowest_hz;
    const shortest: usize = rate / highest_hz;
    if (all.len < window + longest + 1) return null;
    const samples = all[all.len - window - longest - 1 ..];
    var energy: f64 = 0;
    for (samples[0..window]) |value| energy += @as(f64, @floatFromInt(value)) * @as(f64, @floatFromInt(value));
    if (@sqrt(energy / window) / 32768 < silence) return null;

    // The difference of the signal with itself, delayed, normalised by its running mean.
    var normalised: [2048]f32 = undefined;
    normalised[0] = 1;
    var running: f64 = 0;
    for (1..longest + 1) |lag| {
        var difference: f64 = 0;
        for (0..window) |j| {
            const delta = @as(f64, @floatFromInt(samples[j])) - @as(f64, @floatFromInt(samples[j + lag]));
            difference += delta * delta;
        }
        running += difference;
        normalised[lag] = if (running > 0) @floatCast(difference * @as(f64, @floatFromInt(lag)) / running) else 1;
    }
    // The first dip below the threshold, at the bottom of its valley; else the deepest dip.
    var chosen: ?usize = null;
    var lag = shortest;
    while (lag < longest) : (lag += 1) {
        if (normalised[lag] < threshold) {
            while (lag + 1 < longest and normalised[lag + 1] < normalised[lag]) lag += 1;
            chosen = lag;
            break;
        }
    }
    if (chosen == null) {
        var deepest = shortest;
        for (shortest..longest) |candidate| {
            if (normalised[candidate] < normalised[deepest]) deepest = candidate;
        }
        if (normalised[deepest] < weakest) chosen = deepest;
    }
    const period = chosen orelse return null;
    // A parabola through the dip and its neighbours finds the period between two samples.
    var exact: f64 = @floatFromInt(period);
    if (period > 1 and period + 1 <= longest) {
        const before: f64 = normalised[period - 1];
        const at: f64 = normalised[period];
        const after: f64 = normalised[period + 1];
        const curve = before - 2 * at + after;
        if (curve > 0) exact += 0.5 * (before - after) / curve;
    }
    return @floatCast(@as(f64, @floatFromInt(rate)) / exact);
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
