//! Makes speech that arrives equally loud, whoever speaks and however far they are from the microphone.
//!
//! A person who holds the device in front of them is quiet: nothing on the way from their microphone to our speaker makes them louder.
//! So this measures how loud the speech is and turns it up or down. Sound that is too quiet for speech changes nothing: the gain stays what
//! it was, so noise alone isn't turned up, but noise in the pauses of a quiet speaker is, together with their voice.
//! At the end it holds back single peaks, so that nothing is cut off, which would crackle.

const std = @import("std");
const codec = @import("codec.zig");
const Place = @import("kit").audio_route.Place;

/// Decibels under the loudest sample there is.
const Aim = struct {
    /// Where the loud parts of the speech are brought to. Whole sentences are about 5 dB quieter.
    speech: f32,
    /// No sample is louder.
    peak: f32,
    /// The most that quiet speech is turned up.
    gain: f32,

    fn of(place: Place) Aim {
        return switch (place) {
            // The speaker is small, and people hold the device away from their ears.
            .speaker => .{ .speech = -10, .peak = -1, .gain = 24 },
            // As loud as calm music, and also a shout or a crackle on the way can't be louder than the peak.
            .ears, .unknown => .{ .speech = -20, .peak = -9, .gain = 12 },
        };
    }
};

/// Anything quieter is no speech.
const gate = power(-50);
/// Speech counts as begun after this long. Until then the level is found faster.
const start_samples = codec.rate / 2;

fn power(decibels: f32) f32 {
    return std.math.pow(f32, 10, decibels / 10);
}

fn amplitude(decibels: f32) f32 {
    return std.math.pow(f32, 10, decibels / 20);
}

/// How much of the way to a new value one sample goes, for a filter that takes so many seconds for most of it.
fn step(seconds: f32) f32 {
    return 1 - @exp(-1 / (seconds * codec.rate));
}

pub const Leveler = struct {
    place: Place = .unknown,
    /// The mean of the squares over the last 25 ms, where 1 is the loudest.
    now: f32 = 0,
    /// The same for the loud parts of the speech so far. Null before any.
    speech: ?f32 = null,
    /// How many samples of speech there were.
    heard: usize = 0,
    gain: f32 = 1,
    /// What holds back a peak, 1 for nothing.
    hold: f32 = 1,
    /// The place that the gain was made for.
    gained_for: Place = .unknown,

    fn measure(self: *Leveler, value: f32) void {
        self.now += (value * value - self.now) * comptime step(0.025);
        if (self.now < gate) return;
        const before = self.speech orelse self.now;
        const seconds = if (self.now > before) comptime step(0.03) else if (self.heard < start_samples) comptime step(0.15) else comptime step(3);
        self.speech = before + (self.now - before) * seconds;
        self.heard +|= 1;
    }

    pub fn apply(self: *Leveler, samples: []i16) void {
        const aim: Aim = .of(self.place);
        const wanted = power(aim.speech);
        const most = amplitude(aim.gain);
        const peak = amplitude(aim.peak);
        if (self.gained_for != self.place) {
            self.gained_for = self.place;
            // The gain of the speaker must not fade out in someone's ears.
            if (self.speech) |speech| self.gain = @min(self.gain, most, @sqrt(wanted / speech));
        }
        for (samples) |*sample| {
            const value = @as(f32, @floatFromInt(sample.*)) / 32768;
            self.measure(value);
            const target = if (self.speech) |speech| @min(most, @sqrt(wanted / speech)) else 1;
            self.gain += (target - self.gain) * if (target < self.gain) comptime step(0.005) else comptime step(0.05);
            const louder = value * self.gain;
            self.hold += (1 - self.hold) * comptime step(0.05);
            if (@abs(louder) * self.hold > peak) self.hold = peak / @abs(louder);
            sample.* = @intFromFloat(@round(std.math.clamp(louder * self.hold, -peak, peak) * 32767));
        }
    }
};

/// Something like speech: syllables of a deep tone with overtones, five a second, and a pause of a second after every two. The
/// loudest sample is so many decibels under full scale.
fn speak(samples: []i16, first: usize, decibels: f32) void {
    for (samples, first..) |*sample, index| {
        const seconds = @as(f32, @floatFromInt(index % (3 * codec.rate))) / codec.rate;
        const swell = if (seconds < 2) @abs(@sin(std.math.pi * 5 * seconds)) else 0;
        const turn = 2 * std.math.pi * 150 * seconds;
        const voice = (@sin(turn) + 0.6 * @sin(2 * turn) + 0.4 * @sin(5 * turn)) / 1.7;
        sample.* = @intFromFloat(voice * swell * amplitude(decibels) * 32767);
    }
}

/// The mean and the peak of the parts that aren't a pause, in decibels.
fn loudnessOf(samples: []const i16) struct { mean: f32, peak: f32 } {
    var sum: f64 = 0;
    var peak: f32 = 0;
    for (samples) |sample| {
        const value = @as(f32, @floatFromInt(sample)) / 32768;
        sum += value * value;
        peak = @max(peak, @abs(value));
    }
    return .{ .mean = 10 * std.math.log10(@as(f32, @floatCast(sum / @as(f64, @floatFromInt(samples.len))))), .peak = 20 * std.math.log10(peak) };
}

test "quiet and loud speech come out equally loud, louder on the speaker than at the ears, and never cut off" {
    var samples: [8 * codec.rate]i16 = undefined;
    for ([_]Place{ .speaker, .ears, .unknown }) |place| for ([_]f32{ -30, -24, -18, -6, 0 }) |given| {
        var leveler: Leveler = .{ .place = place };
        speak(&samples, 0, given);
        const before = loudnessOf(samples[6 * codec.rate ..]);
        // In pieces of every size, as the codec gives them.
        var at: usize = 0;
        while (at < samples.len) {
            const end = @min(samples.len, at + 1 + at % 700);
            leveler.apply(samples[at..end]);
            at = end;
        }
        const aim: Aim = .of(place);
        const all = loudnessOf(&samples);
        try std.testing.expect(all.peak <= aim.peak + 0.05);
        // The last two seconds are speech without a pause.
        const after = loudnessOf(samples[6 * codec.rate ..]);
        if (before.mean + aim.gain > aim.speech) {
            try std.testing.expect(after.mean > aim.speech - 5 and after.mean < aim.speech + 1);
        } else try std.testing.expectApproxEqAbs(before.mean + aim.gain, after.mean, 2);
    };
}

test "noise alone isn't turned up, and a pause changes nothing" {
    var samples: [4 * codec.rate]i16 = undefined;
    var random: std.Random.DefaultPrng = .init(5);
    var leveler: Leveler = .{ .place = .speaker };
    // Only noise, 60 dB under the loudest sample: it stays as it is.
    for (&samples) |*sample| sample.* = random.random().intRangeAtMost(i16, -32, 32);
    const noise = loudnessOf(&samples).mean;
    leveler.apply(&samples);
    try std.testing.expectApproxEqAbs(noise, loudnessOf(&samples).mean, 0.5);
    // Speech and then a long pause: the gain stands still.
    speak(samples[0 .. 2 * codec.rate], 0, -20);
    leveler.apply(samples[0 .. 2 * codec.rate]);
    @memset(&samples, 0);
    leveler.apply(samples[0..codec.rate]);
    const gain = leveler.gain;
    leveler.apply(&samples);
    try std.testing.expectApproxEqAbs(gain, leveler.gain, gain * 0.02);
    try std.testing.expectEqual(0, std.mem.max(i16, &samples));
    // So noise in a pause gets the gain of the speech before it.
    for (&samples) |*sample| sample.* = random.random().intRangeAtMost(i16, -32, 32);
    leveler.apply(&samples);
    try std.testing.expectApproxEqAbs(noise + 20 * std.math.log10(gain), loudnessOf(&samples).mean, 0.5);
}

test "a loud peer after a quiet one is held back from the first sample" {
    var samples: [2 * codec.rate]i16 = undefined;
    for ([_]Place{ .speaker, .ears }) |place| {
        var leveler: Leveler = .{ .place = place };
        speak(&samples, 0, -30);
        leveler.apply(&samples);
        speak(&samples, 0, 0);
        leveler.apply(&samples);
        try std.testing.expect(loudnessOf(&samples).peak <= Aim.of(place).peak + 0.05);
    }
}

test "headphones that are plugged in while someone talks get less at once" {
    var samples: [2 * codec.rate]i16 = undefined;
    var leveler: Leveler = .{ .place = .speaker };
    speak(&samples, 0, -20);
    leveler.apply(&samples);
    const gain = leveler.gain;
    for ([_]Place{ .ears, .unknown }) |place| {
        leveler.place = .speaker;
        leveler.gained_for = .speaker;
        leveler.gain = gain;
        leveler.place = place;
        // From the first sample on, 10 dB less than on the speaker.
        var first = [1]i16{512};
        leveler.apply(&first);
        try std.testing.expect(@as(f32, @floatFromInt(first[0])) <= 512 * gain * amplitude(-9.5));
        speak(&samples, 0, -20);
        leveler.apply(&samples);
        const after = loudnessOf(&samples);
        try std.testing.expect(after.mean < -19 and after.peak <= -8.9);
    }
}
