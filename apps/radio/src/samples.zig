//! An invented band for the emulator, the tests and the pictures: carriers with a tone, some of them weak
//! and some with pauses, in noise, and the false signal that receivers have in their middle. It gives
//! the bytes that a receiver would, so everything after the radio works as with a real one. The
//! frequencies are not those of real stations.

const std = @import("std");
const dsp = @import("dsp.zig");

pub const Station = struct {
    hz: u32,
    mode: dsp.Mode,
    /// The sound: one tone.
    tone: f64,
    /// 1 is the most that the receiver can give.
    strength: f32,
    /// It sends for half of this time, and is silent for the other half.
    period_ms: ?u64 = null,
};

pub const stations = [_]Station{
    .{ .hz = 89_300_000, .mode = .fm, .tone = 523.25, .strength = 0.1 },
    .{ .hz = 98_200_000, .mode = .fm, .tone = 587.33, .strength = 0.025 },
    .{ .hz = 98_500_000, .mode = .fm, .tone = 440, .strength = 0.25 },
    .{ .hz = 98_800_000, .mode = .fm, .tone = 659.25, .strength = 0.04 },
    .{ .hz = 104_100_000, .mode = .fm, .tone = 783.99, .strength = 0.08 },
    .{ .hz = 118_100_000, .mode = .am, .tone = 700, .strength = 0.05, .period_ms = 6000 },
    .{ .hz = 121_500_000, .mode = .am, .tone = 1000, .strength = 0.2 },
    .{ .hz = 145_500_000, .mode = .nfm, .tone = 1000, .strength = 0.15 },
    .{ .hz = 145_562_500, .mode = .nfm, .tone = 800, .strength = 0.02, .period_ms = 5000 },
    .{ .hz = 433_920_000, .mode = .nfm, .tone = 1200, .strength = 0.1, .period_ms = 1500 },
};

/// Noise and the false signal in the middle.
const noise = 0.01;
const false_signal = 0.03;
/// Stations further from the middle don't get through the receiver's filter.
const reach_hz = 640_000;

const Point = [2]f32;

fn times(a: Point, b: Point) Point {
    return .{ a[0] * b[0] - a[1] * b[1], a[0] * b[1] + a[1] * b[0] };
}

fn turn(turns: f64) Point {
    return .{ @floatCast(@cos(std.math.tau * turns)), @floatCast(@sin(std.math.tau * turns)) };
}

/// The point at an angle of less than half a radian, without a sine.
fn smallTurn(angle: f32) Point {
    const square = angle * angle;
    return .{ 1 - square / 2 * (1 - square / 12), angle * (1 - square / 6 * (1 - square / 20)) };
}

pub const Generator = struct {
    random: std.Random.DefaultPrng = .init(1),
    blocks: u64 = 0,
    carriers: [stations.len]Point = @splat(.{ 1, 0 }),
    tones: [stations.len]Point = @splat(.{ 1, 0 }),

    fn isSending(self: *const Generator, station: *const Station) bool {
        const period = station.period_ms orelse return true;
        return self.blocks * 5 % period < period / 2;
    }

    /// The next 5 ms at a receiver that is tuned to a frequency.
    pub fn make(self: *Generator, tuned_hz: i64, bytes: *[dsp.block_bytes]u8) void {
        var re: [dsp.input_block]f32 = undefined;
        var im: [dsp.input_block]f32 = undefined;
        for (&re, &im) |*x, *y| {
            // The sum of four even numbers is close to what noise is.
            const word = self.random.next();
            var sums: [2]i32 = .{ -510, -510 };
            for (0..4) |index| {
                sums[0] += @as(u8, @truncate(word >> @intCast(index * 8)));
                sums[1] += @as(u8, @truncate(word >> @intCast(32 + index * 8)));
            }
            x.* = @as(f32, @floatFromInt(sums[0])) * (noise / 147.8) + false_signal;
            y.* = @as(f32, @floatFromInt(sums[1])) * (noise / 147.8);
        }
        for (&stations, &self.carriers, &self.tones) |*station, *carrier, *tone| {
            const away = @as(i64, station.hz) - tuned_hz;
            if (@abs(away) > reach_hz or !self.isSending(station)) continue;
            const step = turn(@as(f64, @floatFromInt(away)) / dsp.input_rate);
            const tone_step = turn(station.tone / dsp.input_rate);
            const swing: f32 = switch (station.mode) {
                .fm => std.math.tau * 50_000.0 / @as(f32, dsp.input_rate),
                .nfm => std.math.tau * 2_500.0 / @as(f32, dsp.input_rate),
                .am => 0,
            };
            for (&re, &im) |*x, *y| {
                tone.* = times(tone.*, tone_step);
                carrier.* = times(carrier.*, step);
                if (swing > 0) carrier.* = times(carrier.*, smallTurn(swing * tone.*[1]));
                const strength = if (station.mode == .am) station.strength * (1 + 0.5 * tone.*[1]) else station.strength;
                x.* += carrier.*[0] * strength;
                y.* += carrier.*[1] * strength;
            }
            // Each step is a little too long or too short.
            for ([_]*Point{ carrier, tone }) |point| {
                const length = @sqrt(point[0] * point[0] + point[1] * point[1]);
                point.* = .{ point[0] / length, point[1] / length };
            }
        }
        for (re, im, 0..) |x, y, index| {
            bytes[index * 2] = @intFromFloat(std.math.clamp(@round(x * 128 + 127.5), 0, 255));
            bytes[index * 2 + 1] = @intFromFloat(std.math.clamp(@round(y * 128 + 127.5), 0, 255));
        }
        self.blocks += 1;
    }
};
