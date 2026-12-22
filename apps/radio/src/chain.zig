//! All that is made of one stream of samples: the sound, how strong the station is above the noise, the
//! squelch, and the rows of the waterfall.

const std = @import("std");
const dsp = @import("dsp.zig");
const spectrum = @import("spectrum.zig");

const Spectrum = spectrum.Spectrum;
const bins = spectrum.bins;

/// The columns of the picture.
pub const columns = 312;
/// How many spectra one row is the mean of: one for each block of 5 ms.
const row_blocks = 20;
/// Behind another app nobody sees the rows, and the noise is still needed for the squelch.
const hidden_blocks = 10;
const wide_bin = @as(f64, dsp.input_rate) / bins;
const narrow_bin = @as(f64, dsp.middle_rate) / bins;
/// The squelch closes this much below where it opens, and this many blocks later, so that a voice that
/// fades isn't cut to pieces.
const slack_db = 3;
const hang_blocks = 50;

/// How much of the band the picture shows.
pub const Width = enum {
    wide,
    narrow,

    pub fn span(self: Width) u32 {
        return switch (self) {
            .wide => 720_000,
            .narrow => 160_000,
        };
    }
};

/// How many decibels each column is above the noise.
pub const Row = [columns]u8;

/// The strongest bin of each column.
fn draw(powers: *const [bins]f32, bin_hz: f64, middle_hz: f64, span: f64, noise: f32, row: *Row) void {
    const first = bins / 2 + (middle_hz - span / 2) / bin_hz;
    const step = span / bin_hz / columns;
    const floor = spectrum.decibels(noise);
    for (row, 0..) |*value, column| {
        const from: usize = @intFromFloat(@max(first + step * @as(f64, @floatFromInt(column)), 0));
        const to: usize = @intFromFloat(@max(first + step * @as(f64, @floatFromInt(column + 1)), 0));
        const start = @min(from, bins - 1);
        const strongest = std.mem.max(f32, powers[start..std.math.clamp(to, start + 1, bins)]);
        value.* = @intFromFloat(@round(std.math.clamp(spectrum.decibels(strongest) - floor, 0, 99)));
    }
}

pub const Chain = struct {
    demodulator: dsp.Demodulator,
    wide: Spectrum,
    narrow: Spectrum,
    width: Width = .wide,
    /// How far above the noise a station must be to be heard, in decibels. 0 lets everything through.
    squelch: u8 = 0,
    is_hidden: bool = false,

    /// The last reading of the whole band, and how many there were since the receiver was tuned.
    powers: [bins]f32 = @splat(0),
    readings: u32 = 0,
    row: Row = @splat(0),
    /// The noise in one bin of the wide spectrum. 0 until the first reading.
    noise: f32 = 0,
    level: f32 = 0,
    is_open: bool = false,
    hang: u32 = 0,
    volume: f32 = 0,
    blocks: u64 = 0,

    pub fn init(emphasis_us: u32) Chain {
        return .{ .demodulator = .init(emphasis_us), .wide = .init(), .narrow = .init() };
    }

    /// The samples from here on are from another frequency.
    pub fn retuned(self: *Chain) void {
        self.demodulator.reset();
        self.wide.reset();
        self.narrow.reset();
        self.readings = 0;
        self.noise = 0;
        self.level = 0;
        self.is_open = false;
        self.volume = 0;
    }

    pub fn setMode(self: *Chain, mode: dsp.Mode) void {
        self.demodulator.setMode(mode);
        self.level = 0;
    }

    /// How far the station is above the noise in its channel. Null before the noise is known.
    pub fn signal(self: *const Chain) ?f32 {
        if (self.noise == 0) return null;
        const noise_width = self.demodulator.mode.noiseWidth() / @as(f32, wide_bin);
        return @max(spectrum.decibels(self.level) - spectrum.decibels(self.noise * noise_width), 0);
    }

    fn decide(self: *Chain) void {
        if (self.squelch == 0) {
            self.is_open = true;
            return;
        }
        const strength = self.signal() orelse return;
        const limit: f32 = @floatFromInt(self.squelch);
        if (strength >= limit) {
            self.is_open = true;
            self.hang = hang_blocks;
        } else if (strength < limit - slack_db) {
            self.hang -|= 1;
            if (self.hang == 0) self.is_open = false;
        }
    }

    fn read(self: *Chain) void {
        self.wide.read(&self.powers);
        self.wide.reset();
        const noise = spectrum.noiseOf(&self.powers);
        self.noise = if (self.noise == 0) noise else self.noise + (noise - self.noise) * 0.3;
        self.readings += 1;
        if (self.is_hidden) return;
        if (self.width == .wide) return draw(&self.powers, wide_bin, dsp.offset_hz, Width.wide.span(), self.noise, &self.row);
        var powers: [bins]f32 = undefined;
        self.narrow.read(&powers);
        self.narrow.reset();
        draw(&powers, narrow_bin, 0, Width.narrow.span(), self.noise * @as(f32, @floatCast(narrow_bin / wide_bin)), &self.row);
    }

    /// Takes 5 ms of samples and gives 5 ms of sound. True when there is a new row and a new reading.
    pub fn run(self: *Chain, bytes: *const [dsp.block_bytes]u8, sound: *[dsp.audio_block]i16) bool {
        var values: [dsp.audio_block]f32 = undefined;
        const demodulator = &self.demodulator;
        demodulator.run(bytes, &values);
        // Over some 25 ms.
        self.level = if (self.level == 0) demodulator.power else self.level + (demodulator.power - self.level) * 0.2;
        self.decide();
        // It goes on and off within a block, not at once, which would click.
        const goal: f32 = if (self.is_open) 1 else 0;
        const step = (goal - self.volume) / dsp.audio_block;
        for (sound, values) |*value, exact| {
            self.volume += step;
            value.* = @intFromFloat(@round(exact * self.volume * 32767));
        }
        self.volume = goal;

        self.blocks += 1;
        if (self.is_hidden and self.blocks % hidden_blocks != 0) return false;
        self.wide.add(demodulator.re[0..bins], demodulator.im[0..bins]);
        if (self.width == .narrow and !self.is_hidden) self.narrow.add(demodulator.middle_re[0..bins], demodulator.middle_im[0..bins]);
        if (self.wide.count < row_blocks) return false;
        self.read();
        return true;
    }
};

const samples = @import("samples.zig");

// Too large for the stack.
var test_chain: Chain = undefined;
var test_sound: [dsp.audio_rate]f32 = undefined;

/// Listens to the invented band, and leaves the last second of sound in test_sound.
fn listen(hz: u32, mode: dsp.Mode, squelch: u8, width: Width) void {
    test_chain = .init(50);
    test_chain.setMode(mode);
    test_chain.squelch = squelch;
    test_chain.width = width;
    var generator: samples.Generator = .{};
    var bytes: [dsp.block_bytes]u8 = undefined;
    var sound: [dsp.audio_block]i16 = undefined;
    for (0..300) |index| {
        generator.make(@as(i64, hz) - dsp.offset_hz, &bytes);
        _ = test_chain.run(&bytes, &sound);
        if (index >= 100) for (test_sound[(index - 100) * dsp.audio_block ..][0..dsp.audio_block], sound) |*value, exact| {
            value.* = @as(f32, @floatFromInt(exact)) / 32767;
        };
    }
}

/// How much stronger a tone is than all else in the sound, in decibels.
fn purity(hz: f64) f32 {
    var all: f32 = 0;
    for (test_sound) |value| all += value * value;
    all /= test_sound.len;
    const tone = dsp.toneIn(&test_sound, hz);
    return spectrum.decibels(tone * tone / 2) - spectrum.decibels(all - tone * tone / 2);
}

test "fm gives back the tone of the station, and not that of the weaker one beside it" {
    listen(98_500_000, .fm, 0, .wide);
    // 50 of 75 kHz, times 0.7.
    try std.testing.expectApproxEqAbs(0.467, dsp.toneIn(&test_sound, 440), 0.01);
    try std.testing.expect(purity(440) > 40);
    try std.testing.expect(dsp.toneIn(&test_sound, 659.25) < 0.001);
    listen(98_800_000, .fm, 0, .wide);
    try std.testing.expectApproxEqAbs(0.46, dsp.toneIn(&test_sound, 659.25), 0.02);
    try std.testing.expect(purity(659.25) > 25);
}

test "nfm and am give back their tones" {
    listen(145_500_000, .nfm, 9, .narrow);
    try std.testing.expectApproxEqAbs(0.5, dsp.toneIn(&test_sound, 1000), 0.03);
    try std.testing.expect(purity(1000) > 30);
    listen(121_500_000, .am, 9, .narrow);
    try std.testing.expectApproxEqAbs(0.35, dsp.toneIn(&test_sound, 1000), 0.02);
    try std.testing.expect(purity(1000) > 30);
    // 1 kHz beside its frequency, as with a receiver that isn't exact.
    listen(145_501_000, .nfm, 9, .narrow);
    try std.testing.expectApproxEqAbs(0.5, dsp.toneIn(&test_sound, 1000), 0.03);
}

test "the squelch is silent without a station, and noise is not a signal" {
    listen(145_300_000, .nfm, 9, .wide);
    try std.testing.expectEqual(0, std.mem.max(f32, &test_sound));
    try std.testing.expect(!test_chain.is_open);
    try std.testing.expect(test_chain.signal().? < 3);
    listen(145_300_000, .nfm, 0, .wide);
    try std.testing.expect(std.mem.max(f32, &test_sound) > 0.05);
    listen(98_500_000, .fm, 12, .wide);
    try std.testing.expect(test_chain.is_open);
    try std.testing.expect(test_chain.signal().? > 20);
}

test "a row shows the station in the middle, the weaker one on its side, and noise between them" {
    listen(145_500_000, .nfm, 0, .wide);
    // 62.5 kHz further is 27 columns to the right.
    const row = &test_chain.row;
    try std.testing.expect(std.mem.max(u8, row[154..158]) > 35);
    try std.testing.expect(std.mem.max(u8, row[181..185]) > 15);
    try std.testing.expect(std.mem.max(u8, row[190..]) < 8);
    // The false signal of the receiver would be on the left, but it is left out as the mean.
    try std.testing.expect(std.mem.max(u8, row[0..150]) < 8);
    listen(145_500_000, .nfm, 0, .narrow);
    try std.testing.expect(std.mem.max(u8, row[154..158]) > 35);
    try std.testing.expect(std.mem.max(u8, row[274..282]) > 15);
}

test "out of sight there are no rows, and the squelch still knows the noise" {
    test_chain = .init(50);
    test_chain.is_hidden = true;
    var generator: samples.Generator = .{};
    var bytes: [dsp.block_bytes]u8 = undefined;
    var sound: [dsp.audio_block]i16 = undefined;
    var readings: usize = 0;
    for (0..400) |_| {
        generator.make(98_500_000 - dsp.offset_hz, &bytes);
        readings += @intFromBool(test_chain.run(&bytes, &sound));
    }
    try std.testing.expectEqual(2, readings);
    try std.testing.expect(test_chain.signal().? > 20);
}
