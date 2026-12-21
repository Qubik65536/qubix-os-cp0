//! The synthesizer: an oscillator and an envelope for each part, mixed to 16-bit samples.
//!
//! Lead and Echo are square waves, band-limited with PolyBLEP so that high notes don't alias.
//! Bass is a triangle, whose harmonics fall fast enough not to need it. Drum makes its hits
//! from a sine that falls in pitch and from a noise register, as the sound chips of old
//! consoles did. Everything follows from the pattern and the number of the sample, so the
//! same pattern always gives the same samples, which the tests compare.

const std = @import("std");
const patterns = @import("pattern.zig");

const Cell = patterns.Cell;
const Drum = patterns.Drum;
const Part = patterns.Part;
const Pattern = patterns.Pattern;

/// Samples per second, of one channel.
pub const rate = 44100;
/// Room below full scale. The parts' levels add up to 1, so the mix never clips.
const master = 0.9;
/// How loud each part is: Lead, Echo, Bass, Drum. They add up to 1.
const levels = [patterns.parts]f32{ 0.24, 0.14, 0.32, 0.30 };
/// How much of a step a note lasts before it is let go, so that repeated notes are heard.
const gates = [patterns.parts]f32{ 0.8, 0.8, 0.95, 0 };

/// The first sample of a step. A step is a sixteenth note: a quarter of a beat.
pub fn stepStart(step: u64, tempo: u16) u64 {
    return step * rate * 15 / tempo;
}

/// The step that plays at a sample: the last one that starts at or before it.
pub fn stepAt(sample: u64, tempo: u16) u64 {
    return ((sample + 1) * tempo - 1) / (rate * 15);
}

/// The samples in one pass of the pattern.
pub fn loopLength(tempo: u16) u64 {
    return stepStart(patterns.steps, tempo);
}

/// The frequency of a MIDI note in equal temperament, with A4 (69) at 440 Hz.
pub fn frequency(note: u7) f32 {
    return @floatCast(440 * std.math.pow(f64, 2, (@as(f64, @floatFromInt(note)) - 69) / 12));
}

fn milliseconds(ms: f32) f32 {
    return ms * rate / 1000;
}

/// The correction that PolyBLEP adds near a jump of a wave, which takes away most of the
/// aliasing a sharp jump causes. t is the phase from the jump, dt the phase step per sample.
fn polyBlep(t: f32, dt: f32) f32 {
    if (t < dt) {
        const x = t / dt;
        return x + x - x * x - 1;
    }
    if (t > 1 - dt) {
        const x = (t - 1) / dt;
        return x * x + x + x + 1;
    }
    return 0;
}

/// A band-limited square wave, high for the duty part of a cycle. The average is taken away
/// and the result scaled to peak at 1, so that every duty is as loud and starts quietly.
pub fn square(phase: f32, duty: f32, increment: f32) f32 {
    const naive: f32 = if (phase < duty) 1 else -1;
    var falling = phase - duty;
    if (falling < 0) falling += 1;
    const smooth = naive + polyBlep(phase, increment) - polyBlep(falling, increment);
    const average = 2 * duty - 1;
    return std.math.clamp((smooth - average) / (1 + @abs(average)), -1, 1);
}

pub fn triangle(phase: f32) f32 {
    return 4 * @abs(phase - 0.5) - 1;
}

/// A linear envelope: attack to full level, decay to the sustain level, release to silence.
pub const Envelope = struct {
    /// Level change per sample of each stage.
    attack: f32,
    decay: f32,
    sustain: f32,
    release: f32,
    stage: Stage = .idle,
    level: f32 = 0,

    pub const Stage = enum { idle, attack, decay, sustain, release };

    pub fn init(attack_ms: f32, decay_ms: f32, sustain: f32, release_ms: f32) Envelope {
        return .{
            .attack = 1 / @max(1, milliseconds(attack_ms)),
            .decay = (1 - sustain) / @max(1, milliseconds(decay_ms)),
            .sustain = sustain,
            .release = 1 / @max(1, milliseconds(release_ms)),
        };
    }

    /// Starts a note from the level it has, so that a note cut short doesn't click.
    pub fn press(self: *Envelope) void {
        self.stage = .attack;
    }

    pub fn lift(self: *Envelope) void {
        if (self.stage != .idle) self.stage = .release;
    }

    pub fn next(self: *Envelope) f32 {
        switch (self.stage) {
            .idle => {},
            .attack => {
                self.level += self.attack;
                if (self.level >= 1) {
                    self.level = 1;
                    self.stage = .decay;
                }
            },
            .decay => {
                self.level -= self.decay;
                if (self.level <= self.sustain) {
                    self.level = self.sustain;
                    self.stage = if (self.sustain > 0) .sustain else .idle;
                }
            },
            .sustain => {},
            .release => {
                self.level -= self.release;
                if (self.level <= 0) {
                    self.level = 0;
                    self.stage = .idle;
                }
            },
        }
        return self.level;
    }
};

/// The envelope of a part, or of a drum hit.
fn envelopeOf(part: Part, drum: Drum) Envelope {
    return switch (part) {
        .lead => .init(2, 60, 0.55, 40),
        .echo => .init(2, 100, 0.35, 80),
        .bass => .init(3, 40, 0.85, 25),
        .drum => switch (drum) {
            .kick => .init(1, 180, 0, 10),
            .snare => .init(1, 140, 0, 10),
            .hat => .init(1, 45, 0, 10),
            .tom => .init(1, 220, 0, 10),
        },
    };
}

/// A 15-bit noise register, shifted at a set rate. Short mode feeds back from bit 6 instead
/// of bit 1, which repeats after 93 steps and sounds metallic.
pub const Noise = struct {
    register: u15 = 1,
    /// Shifts per sample, and the part of a shift that has built up.
    speed: f32 = 1,
    clock: f32 = 0,
    short: bool = false,

    pub fn next(self: *Noise) f32 {
        self.clock += self.speed;
        while (self.clock >= 1) : (self.clock -= 1) {
            const tap: u4 = if (self.short) 6 else 1;
            const bit = (self.register ^ (self.register >> tap)) & 1;
            self.register = (self.register >> 1) | (bit << 14);
        }
        return if (self.register & 1 == 1) 1 else -1;
    }
};

const Voice = struct {
    envelope: Envelope = .init(1, 1, 0, 1),
    phase: f32 = 0,
    /// Cycles per sample.
    increment: f32 = 0,
    /// Samples until the note is let go.
    gate: u32 = 0,
    drum: Drum = .kick,
    /// For a drum: how far the pitch has still to fall, and how fast it falls.
    sweep: f32 = 0,
    fall: f32 = 1,
    noise: Noise = .{},

    fn start(self: *Voice, part: Part, cell: Cell, step_length: u64) void {
        switch (cell) {
            .rest => return,
            .note => |note| {
                self.increment = frequency(note) / rate;
                self.gate = @intFromFloat(@as(f32, @floatFromInt(step_length)) * gates[@backingInt(part)]);
            },
            .drum => |drum| {
                self.drum = drum;
                self.phase = 0;
                // Pitch falls from start to end with a time constant, as a drum skin does.
                const start_hz: f32, const end_hz: f32, const fall_ms: f32 = switch (drum) {
                    .kick => .{ 160, 45, 25 },
                    .tom => .{ 220, 110, 60 },
                    .snare => .{ 185, 185, 1 },
                    .hat => .{ 0, 0, 1 },
                };
                self.increment = end_hz / rate;
                self.sweep = (start_hz - end_hz) / rate;
                self.fall = @exp(-1 / milliseconds(fall_ms));
                self.noise = .{ .speed = if (drum == .hat) 1 else 0.3, .short = drum == .hat };
            },
        }
        // From the level that the last note still has: a jump to silence would click.
        const level = self.envelope.level;
        self.envelope = envelopeOf(part, self.drum);
        self.envelope.level = level;
        self.envelope.press();
    }

    fn advance(self: *Voice, increment: f32) void {
        self.phase += increment;
        if (self.phase >= 1) self.phase -= 1;
    }

    fn drumSample(self: *Voice) f32 {
        const increment = self.increment + self.sweep;
        self.sweep *= self.fall;
        const tone = @sin(self.phase * 2 * std.math.pi);
        self.advance(increment);
        return switch (self.drum) {
            .kick, .tom => tone,
            .snare => 0.65 * self.noise.next() + 0.35 * triangle(self.phase),
            .hat => self.noise.next(),
        };
    }

    /// The next sample of the part, between -1 and 1.
    fn next(self: *Voice, part: Part) f32 {
        if (self.gate > 0) {
            self.gate -= 1;
            if (self.gate == 0) self.envelope.lift();
        }
        if (self.envelope.stage == .idle) return 0;
        const level = self.envelope.next();
        const wave = switch (part) {
            .lead => square(self.phase, 0.5, self.increment),
            .echo => square(self.phase, 0.25, self.increment),
            .bass => triangle(self.phase),
            .drum => return self.drumSample() * level,
        };
        self.advance(self.increment);
        return wave * level;
    }
};

pub fn toSample(value: f32) i16 {
    return @intFromFloat(@round(std.math.clamp(value, -1, 1) * master * std.math.maxInt(i16)));
}

pub const Synth = struct {
    /// The number of the next sample, counted from the start of the first step.
    sample: u64 = 0,
    voices: [patterns.parts]Voice = @splat(.{}),

    /// Goes to a sample in silence. Notes start again at the next step.
    pub fn seek(self: *Synth, sample: u64) void {
        self.* = .{ .sample = sample };
    }

    /// The next sample of the mix, between -1 and 1: the sum of the parts at their levels.
    pub fn mix(self: *Synth, pattern: *const Pattern) f32 {
        const tempo = pattern.tempo;
        const step = stepAt(self.sample, tempo);
        if (stepStart(step, tempo) == self.sample) {
            const length = stepStart(step + 1, tempo) - self.sample;
            for (&self.voices, 0..) |*voice, index| {
                const part: Part = @fromBackingInt(@intCast(index));
                voice.start(part, pattern.at(part, @intCast(step % patterns.steps)), length);
            }
        }
        var sum: f32 = 0;
        for (&self.voices, levels, 0..) |*voice, level, index| sum += voice.next(@fromBackingInt(@intCast(index))) * level;
        self.sample += 1;
        return sum;
    }

    /// Fills the buffer with the next samples.
    pub fn render(self: *Synth, pattern: *const Pattern, out: []i16) void {
        for (out) |*sample| sample.* = toSample(self.mix(pattern));
    }
};

// Too large for the stack.
var test_samples: [2 * rate]i16 = undefined;
var test_other: [2 * rate]i16 = undefined;

/// The average number of samples between rising zero crossings.
fn averagePeriod(samples: []const f32) f32 {
    var first: ?usize = null;
    var last: usize = 0;
    var count: usize = 0;
    for (samples[1..], 1..) |value, index| {
        if (samples[index - 1] < 0 and value >= 0) {
            if (first == null) first = index;
            last = index;
            count += 1;
        }
    }
    return @as(f32, @floatFromInt(last - first.?)) / @as(f32, @floatFromInt(count - 1));
}

test "A4 is 440 Hz, as square and as triangle" {
    try std.testing.expectApproxEqAbs(440, frequency(69), 0.001);
    try std.testing.expectApproxEqAbs(261.63, frequency(60), 0.01);
    var wave: [rate]f32 = undefined;
    for ([_]enum { square, triangle }{ .square, .triangle }) |shape| {
        var phase: f32 = 0;
        const increment = frequency(69) / rate;
        for (&wave) |*value| {
            value.* = if (shape == .square) square(phase, 0.25, increment) else triangle(phase);
            phase += increment;
            if (phase >= 1) phase -= 1;
        }
        // 100.23 samples a cycle at 44.1 kHz, within one sample.
        try std.testing.expectApproxEqAbs(@as(f32, rate) / 440, averagePeriod(&wave), 1);
    }
}

test "the synthesizer plays A4 at 440 Hz" {
    var pattern: Pattern = .{};
    for (0..patterns.steps) |step| pattern.set(.lead, step, .{ .note = 69 });
    var synth: Synth = .{};
    var wave: [rate / 10]f32 = undefined;
    for (&wave) |*value| value.* = synth.mix(&pattern);
    // The first note lasts 80% of a step: 100 ms at 120 bpm, so the first 4000 samples.
    try std.testing.expectApproxEqAbs(@as(f32, rate) / 440, averagePeriod(wave[0..4000]), 1);
}

test "a square wave stays within full scale at every duty and pitch" {
    for ([_]f32{ 0.125, 0.25, 0.5 }) |duty| {
        for ([_]u7{ patterns.lowest_note, 69, patterns.highest_note }) |note| {
            const increment = frequency(note) / rate;
            var phase: f32 = 0;
            for (0..rate / 10) |_| {
                const value = square(phase, duty, increment);
                try std.testing.expect(value >= -1 and value <= 1);
                phase += increment;
                if (phase >= 1) phase -= 1;
            }
        }
    }
}

test "an envelope rises, falls to the sustain level and is released" {
    var envelope: Envelope = .init(10, 20, 0.5, 30);
    try std.testing.expectEqual(0, envelope.next());
    envelope.press();
    var samples: usize = 0;
    while (envelope.stage == .attack) : (samples += 1) _ = envelope.next();
    try std.testing.expectApproxEqAbs(milliseconds(10), @as(f32, @floatFromInt(samples)), 1);
    try std.testing.expectEqual(1, envelope.level);
    samples = 0;
    while (envelope.stage == .decay) : (samples += 1) _ = envelope.next();
    try std.testing.expectApproxEqAbs(milliseconds(20), @as(f32, @floatFromInt(samples)), 1);
    try std.testing.expectEqual(0.5, envelope.level);
    for (0..1000) |_| try std.testing.expectEqual(0.5, envelope.next());
    envelope.lift();
    samples = 0;
    while (envelope.stage == .release) : (samples += 1) {
        const level = envelope.next();
        try std.testing.expect(level >= 0 and level <= 0.5);
    }
    // From half level, half the release time.
    try std.testing.expectApproxEqAbs(milliseconds(15), @as(f32, @floatFromInt(samples)), 1);
    try std.testing.expectEqual(0, envelope.next());
    // A drum has no sustain: it ends by itself.
    var hit: Envelope = envelopeOf(.drum, .hat);
    hit.press();
    for (0..rate) |_| _ = hit.next();
    try std.testing.expectEqual(Envelope.Stage.idle, hit.stage);
}

test "steps follow the tempo" {
    try std.testing.expectEqual(5512, stepStart(1, 120)); // 125 ms
    try std.testing.expectEqual(2 * rate, loopLength(120)); // 16 steps of 125 ms
    try std.testing.expectEqual(4 * rate, loopLength(60));
    for ([_]u16{ patterns.lowest_tempo, 97, 120, 133, patterns.highest_tempo }) |tempo| {
        for (0..40) |step| {
            const start = stepStart(step, tempo);
            try std.testing.expectEqual(step, stepAt(start, tempo));
            if (start > 0) try std.testing.expectEqual(step - 1, stepAt(start - 1, tempo));
            // Each step is the length that the tempo asks for, within a sample.
            const length: f64 = @floatFromInt(stepStart(step + 1, tempo) - start);
            try std.testing.expectApproxEqAbs(rate * 15.0 / @as(f64, @floatFromInt(tempo)), length, 1);
        }
    }
}

test "a note that cuts the last one short doesn't click" {
    // C4 on each step of Bass: at 240 bpm the last note still sounds when the next one starts.
    var pattern: Pattern = .{ .tempo = patterns.highest_tempo };
    for (0..patterns.steps) |step| pattern.set(.bass, step, .{ .note = 60 });
    var synth: Synth = .{};
    var last = synth.mix(&pattern);
    var steepest: f32 = 0;
    for (0..rate) |_| {
        const value = synth.mix(&pattern);
        steepest = @max(steepest, @abs(value - last));
        last = value;
    }
    // A triangle moves by 4 times its frequency a second, and the attack adds 1 in 3 ms.
    try std.testing.expect(steepest < levels[2] * (4 * frequency(60) / rate + 1 / milliseconds(3)) * 1.01);
}

test "an empty pattern is silence" {
    var synth: Synth = .{};
    synth.render(&.{}, &test_samples);
    for (test_samples) |sample| try std.testing.expectEqual(0, sample);
}

test "the mix of every part at once never clips" {
    var pattern: Pattern = .{ .tempo = patterns.highest_tempo };
    for (0..patterns.steps) |step| {
        pattern.set(.lead, step, .{ .note = patterns.highest_note });
        pattern.set(.echo, step, .{ .note = @intCast(patterns.highest_note - step) });
        pattern.set(.bass, step, .{ .note = patterns.lowest_note });
        pattern.set(.drum, step, .{ .drum = @fromBackingInt(@intCast(step % 4)) });
    }
    var synth: Synth = .{};
    var peak: f32 = 0;
    for (0..2 * rate) |_| peak = @max(peak, @abs(synth.mix(&pattern)));
    try std.testing.expect(peak <= 1);
    try std.testing.expect(peak > 0.3);
}

test "the same pattern gives the same samples, in one piece or in many" {
    const pattern = patterns.sample();
    var whole: Synth = .{};
    whole.render(&pattern, &test_samples);
    var pieces: Synth = .{};
    var at: usize = 0;
    var size: usize = 1;
    while (at < test_other.len) : (size = size * 3 % 997 + 1) {
        const end = @min(at + size, test_other.len);
        pieces.render(&pattern, test_other[at..end]);
        at = end;
    }
    try std.testing.expectEqualSlices(i16, &test_samples, &test_other);
    // A whole loop of the sample has sound in every step.
    for (0..patterns.steps) |step| {
        const start = stepStart(step, pattern.tempo);
        var loudest: u16 = 0;
        for (test_samples[start..stepStart(step + 1, pattern.tempo)]) |sample| loudest = @max(loudest, @abs(sample));
        try std.testing.expect(loudest > 1000);
    }
}

test "after a seek, notes start again at the next step" {
    const pattern = patterns.sample();
    var synth: Synth = .{};
    synth.seek(stepStart(3, pattern.tempo) + 10);
    var out: [100]i16 = undefined;
    synth.render(&pattern, &out);
    for (out) |sample| try std.testing.expectEqual(0, sample);
    // At a step's start, the step plays as it does after a seek to it from anywhere else.
    synth.seek(stepStart(4, pattern.tempo));
    synth.render(&pattern, &out);
    var fresh: Synth = .{};
    fresh.seek(stepStart(4, pattern.tempo));
    var again: [100]i16 = undefined;
    fresh.render(&pattern, &again);
    try std.testing.expectEqualSlices(i16, &again, &out);
    try std.testing.expect(out[99] != 0);
}
