//! Looks for the next strong station up or down. It reads the spectrum of a megahertz at a time, so a whole
//! band takes a few seconds, and stays in the band where it began.

const std = @import("std");
const dsp = @import("dsp.zig");
const spectrum = @import("spectrum.zig");
const stations = @import("stations.zig");

const bins = spectrum.bins;
const bin_hz = @as(f64, dsp.input_rate) / bins;
/// How far from its middle a reading is good.
const reach_hz = 600_000;
/// A station is this much above the noise, or the squelch if that is more.
const strong_db = 12;
/// Without a band it gives up after this much.
const longest_hz = 25_000_000;

/// How strong the channel around a frequency is. What is near its middle counts most, so that a wide
/// station is found at its middle and not beside it.
fn strengthAt(powers: *const [bins]f32, tuned_hz: i64, hz: i64, half_width: u32) f32 {
    const middle = bins / 2 + @as(f64, @floatFromInt(hz - tuned_hz)) / bin_hz;
    const reach = @as(f64, @floatFromInt(half_width)) / bin_hz;
    const first: usize = @intFromFloat(@max(@ceil(middle - reach), 0));
    const last: usize = @intFromFloat(std.math.clamp(@floor(middle + reach), 0, bins - 1));
    var sum: f64 = 0;
    var weights: f64 = 0;
    for (powers[first .. last + 1], first..) |power, index| {
        const weight = 1 - @abs(@as(f64, @floatFromInt(index)) - middle) / (reach + 1);
        sum += power * weight;
        weights += weight;
    }
    return @floatCast(sum / weights);
}

pub const Seek = struct {
    is_up: bool,
    mode: dsp.Mode,
    step: u32,
    limit_db: f32,
    from: u32,
    to: u32,
    start: u32,
    /// The next frequency to look at, and how much is left.
    at: u32,
    left: i64,

    pub const Outcome = union(enum) {
        /// The receiver has to be tuned here for the next reading.
        tune: u32,
        found: u32,
        nothing,
    };

    pub fn init(hz: u32, mode: dsp.Mode, step: u32, squelch: u8, is_up: bool) Seek {
        const band = stations.bandOf(hz);
        // Larger steps could pass over a station.
        const largest: u32 = if (mode == .fm) 100_000 * 3 else 25_000 * 3;
        var self: Seek = .{
            .is_up = is_up,
            .mode = mode,
            .step = @min(step, largest),
            .limit_db = @floatFromInt(@max(squelch, strong_db)),
            .from = if (band) |known| known.from else stations.lowest_hz,
            .to = if (band) |known| known.to else stations.highest_hz,
            .start = hz,
            .at = hz,
            .left = if (band) |known| known.to - known.from else longest_hz,
        };
        self.advance();
        return self;
    }

    fn advance(self: *Seek) void {
        const next = stations.stepped(self.at, self.step, self.is_up);
        self.left -= @max(@as(i64, @intCast(@abs(@as(i64, next) - self.at))), 1);
        // Past the end of the band it goes on at the other one.
        self.at = if (next > self.to or next == self.at and self.is_up) self.from else if (next < self.from or next == self.at) self.to else next;
    }

    /// Looks at a reading of the receiver at a frequency.
    pub fn look(self: *Seek, powers: *const [bins]f32, tuned_hz: i64) Outcome {
        const half = self.mode.halfWidth();
        const margin: i64 = half + self.step / 3;
        const noise = spectrum.noiseOf(powers);
        while (self.left > 0) : (self.advance()) {
            const away = @as(i64, self.at) - tuned_hz;
            if (@abs(away) > reach_hz - margin) {
                // As much as possible of the next reading lies ahead.
                const ahead = reach_hz - margin;
                return .{ .tune = @intCast(@as(i64, self.at) + if (self.is_up) ahead else -ahead) };
            }
            const strength = strengthAt(powers, tuned_hz, self.at, half);
            if (spectrum.decibels(strength) - spectrum.decibels(noise) < self.limit_db) continue;
            const before = strengthAt(powers, tuned_hz, stations.stepped(self.at, self.step, !self.is_up), half);
            const after = strengthAt(powers, tuned_hz, stations.stepped(self.at, self.step, self.is_up), half);
            if (strength > before and strength >= after) return .{ .found = self.at };
        }
        return .nothing;
    }
};

const samples = @import("samples.zig");
const Chain = @import("chain.zig").Chain;

// Too large for the stack.
var test_chain: Chain = undefined;

/// Seeks through the invented band. Returns what it found and how many readings it took.
fn seekFrom(hz: u32, mode: dsp.Mode, khz: f64, is_up: bool) struct { ?u32, usize } {
    var seek: Seek = .init(hz, mode, stations.steps[stations.stepIndex(khz).?], 0, is_up);
    var tuned: i64 = @as(i64, hz) - dsp.offset_hz;
    var generator: samples.Generator = .{};
    test_chain = .init(50);
    test_chain.setMode(mode);
    var bytes: [dsp.block_bytes]u8 = undefined;
    var sound: [dsp.audio_block]i16 = undefined;
    for (1..200) |reading| {
        test_chain.retuned();
        while (true) {
            generator.make(tuned, &bytes);
            if (test_chain.run(&bytes, &sound)) break;
        }
        switch (seek.look(&test_chain.powers, tuned)) {
            .found => |found| return .{ found, reading },
            .nothing => return .{ null, reading },
            .tune => |next| tuned = next,
        }
    }
    return .{ null, 200 };
}

test "it finds the next station up and down, the weak one too, and goes around the band" {
    for ([_]struct { u32, f64, bool, u32 }{
        .{ 98_500_000, 100, true, 98_800_000 },
        .{ 98_800_000, 100, true, 104_100_000 },
        .{ 98_500_000, 50, false, 98_200_000 },
        .{ 98_200_000, 100, false, 89_300_000 },
        .{ 104_100_000, 100, true, 89_300_000 },
        .{ 89_300_000, 100, false, 104_100_000 },
        .{ 98_300_000, 200, true, 98_500_000 },
        // Its step is larger than a channel, so it takes smaller ones.
        .{ 98_800_000, 1000, true, 104_100_000 },
    }) |case| {
        const found, const readings = seekFrom(case[0], .fm, case[1], case[2]);
        try std.testing.expectEqual(case[3], found.?);
        try std.testing.expect(readings < 30);
    }
}

test "it finds narrow stations, and gives up where there is none" {
    try std.testing.expectEqual(145_500_000, seekFrom(144_800_000, .nfm, 12.5, true)[0].?);
    try std.testing.expectEqual(145_562_500, seekFrom(145_500_000, .nfm, 12.5, true)[0].?);
    try std.testing.expectEqual(121_500_000, seekFrom(125_000_000, .am, 25, false)[0].?);
    const found, const readings = seekFrom(200_000_000, .nfm, 25, true);
    try std.testing.expectEqual(null, found);
    try std.testing.expect(readings > 20 and readings < 40);
}
