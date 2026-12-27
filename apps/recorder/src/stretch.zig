//! Plays speech faster at its own pitch. Leaving samples out would make a voice high, so this takes
//! short pieces of the recording, puts them closer together and fades each into the next. Every
//! piece comes from the place nearby that goes on best from the one before (WSOLA, waveform
//! similarity overlap-add).

const std = @import("std");

/// The longest piece, in samples: 20 ms at up to 51,200 a second, less above that.
pub const max_hop = 1024;

pub const Stretch = struct {
    /// Samples that each step makes, and how far from its place a piece may come.
    hop: usize,
    reach: usize,
    /// Pieces are compared in every so many samples, which is enough for speech.
    skip: usize,
    /// 150 is one and a half times as fast.
    percent: u32,
    start: usize,
    steps: usize = 0,
    /// What would follow the last piece: the next one starts most like this.
    tail: [max_hop]i16 = undefined,

    pub fn init(rate: u32, percent: u32, start: usize) Stretch {
        const hop = std.math.clamp(rate / 50, 16, max_hop);
        return .{ .hop = hop, .reach = hop / 2, .skip = @max(1, rate / 8000), .percent = percent, .start = start };
    }

    /// How alike two pieces are, whatever their loudness.
    fn likeness(self: *const Stretch, piece: []const i16) f32 {
        var product: f32 = 0;
        var energy: f32 = 1;
        var index: usize = 0;
        while (index < self.hop) : (index += self.skip) {
            const value: f32 = @floatFromInt(piece[index]);
            product += value * @as(f32, @floatFromInt(self.tail[index]));
            energy += value * value;
        }
        return product / @sqrt(energy);
    }

    /// Makes the next samples. `source.read(frame, out)` gives samples of the recording, and silence
    /// past its end. Returns how many: `hop`, or 0 once the recording has ended.
    pub fn next(self: *Stretch, source: anytype, frames: usize, out: *[max_hop]i16) usize {
        const place = self.start + self.steps * self.hop * self.percent / 100;
        if (place >= frames) return 0;
        defer self.steps += 1;
        if (self.steps == 0) {
            source.read(place, out[0..self.hop]);
            source.read(place + self.hop, self.tail[0..self.hop]);
            return self.hop;
        }
        var nearby: [3 * max_hop]i16 = undefined;
        const from = place -| self.reach;
        const offsets = place + self.reach - from;
        source.read(from, nearby[0 .. offsets + 2 * self.hop]);
        var best: usize = 0;
        var best_likeness = -std.math.inf(f32);
        var offset: usize = 0;
        while (offset <= offsets) : (offset += self.skip) {
            const found = self.likeness(nearby[offset..][0..self.hop]);
            if (found > best_likeness) {
                best_likeness = found;
                best = offset;
            }
        }
        const hop: i32 = @intCast(self.hop);
        for (out[0..self.hop], self.tail[0..self.hop], nearby[best..][0..self.hop], 0..) |*to, old, new, index| {
            const share: i32 = @intCast(index);
            to.* = @intCast(@divTrunc(@as(i32, old) * (hop - share) + @as(i32, new) * share, hop));
        }
        @memcpy(self.tail[0..self.hop], nearby[best + self.hop ..][0..self.hop]);
        return self.hop;
    }
};

/// A tone in place of a recording.
const TestTone = struct {
    frequency: f64,
    rate: f64,
    frames: usize,

    pub fn read(self: *const TestTone, frame: usize, out: []i16) void {
        for (out, frame..) |*value, index| {
            const angle = 2 * std.math.pi * self.frequency * @as(f64, @floatFromInt(index)) / self.rate;
            value.* = if (index < self.frames) @intFromFloat(10_000 * @sin(angle)) else 0;
        }
    }
};

test "a tone played faster ends sooner, at the same pitch and loudness" {
    const Static = struct {
        var made: [48000 * 2]i16 = undefined;
    };
    for ([_]u32{ 16000, 48000 }) |rate| for ([_]u32{ 150, 200 }) |percent| for ([_]f64{ 110, 220, 1000 }) |frequency| {
        const source: TestTone = .{ .frequency = frequency, .rate = @floatFromInt(rate), .frames = 2 * rate };
        var stretch: Stretch = .init(rate, percent, 0);
        var out: [max_hop]i16 = undefined;
        var length: usize = 0;
        while (true) {
            const count = stretch.next(&source, source.frames, &out);
            if (count == 0) break;
            @memcpy(Static.made[length..][0..count], out[0..count]);
            length += count;
        }
        const wanted = 2 * rate * 100 / percent;
        try std.testing.expect(length >= wanted and length < wanted + stretch.hop);
        // Without the last step, which fades into the silence after the recording.
        const heard = Static.made[0 .. length - 2 * stretch.hop];
        var rising: usize = 0;
        for (heard[0 .. heard.len - 1], heard[1..]) |a, b| {
            if (a < 0 and b >= 0) rising += 1;
        }
        const pitch = @as(f64, @floatFromInt(rising * rate)) / @as(f64, @floatFromInt(heard.len));
        try std.testing.expectApproxEqRel(frequency, pitch, 0.03);
        // Pieces that didn't fit would cancel each other here and there.
        const window = rate / 50;
        var at: usize = 0;
        while (at + window <= heard.len) : (at += window) {
            var peak: u16 = 0;
            for (heard[at..][0..window]) |value| peak = @max(peak, @abs(value));
            try std.testing.expect(peak > 8_500 and peak <= 10_000);
        }
    };
}

test "nothing comes after the end, and a rate of any size works" {
    var out: [max_hop]i16 = undefined;
    for ([_]u32{ 1, 8000, 44100, 192_000 }) |rate| {
        const source: TestTone = .{ .frequency = 100, .rate = @floatFromInt(rate), .frames = 5000 };
        var stretch: Stretch = .init(rate, 200, 4000);
        var steps: usize = 0;
        while (stretch.next(&source, source.frames, &out) > 0) steps += 1;
        try std.testing.expect(steps > 0 and steps < 100);
        var past: Stretch = .init(rate, 150, 5000);
        try std.testing.expectEqual(0, past.next(&source, source.frames, &out));
    }
}
