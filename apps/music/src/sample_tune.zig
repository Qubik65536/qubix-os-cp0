//! The invented music of the sample songs: slow notes of a scale, each song with its own. It is
//! made as it plays, so no recording is needed.

const std = @import("std");

/// How long a note lasts, in milliseconds.
const note_ms = 320;
/// Semitones of a scale whose notes all go together.
const scale = [_]u8{ 0, 3, 5, 7, 10, 12, 15, 17 };

pub const Tune = struct {
    /// Which song it is.
    number: u32,
    seconds: u32,
    /// Frames made so far.
    made: u64 = 0,

    /// The next left and right samples, at the rate. Null at the end of the song.
    pub fn next(self: *Tune, rate: u32) ?[2]i16 {
        if (self.made >= @as(u64, self.seconds) * rate) return null;
        const frames_per_note = rate * note_ms / 1000;
        const note: u32 = @intCast(self.made / frames_per_note);
        const time = @as(f32, @floatFromInt(self.made)) / @as(f32, @floatFromInt(rate));
        const since = @as(f32, @floatFromInt(self.made % frames_per_note)) / @as(f32, @floatFromInt(rate));
        self.made += 1;
        const step = scale[(note * (self.number % 5 + 2) + note / 8) % scale.len];
        const base = 110 * std.math.pow(f32, 2, @as(f32, @floatFromInt(self.number % 7 + step)) / 12);
        // Each note starts softly and fades, and the bass goes on below it.
        const loudness = @min(1, since * 80) * @exp(-since * 6);
        const high = @sin(2 * std.math.pi * 2 * base * time) * loudness;
        const low = @sin(2 * std.math.pi * @as(f32, 55) * time) * 0.4;
        const to_left: f32 = if (note % 2 == 0) 0.8 else 0.5;
        const loudest = 9000;
        return .{ @intFromFloat((high * to_left + low) * loudest), @intFromFloat((high * (1.3 - to_left) + low) * loudest) };
    }
};

test "a tune ends after its length and is another one for each song" {
    var one: Tune = .{ .number = 1, .seconds = 2 };
    var two: Tune = .{ .number = 2, .seconds = 2 };
    var frames: usize = 0;
    var differ = false;
    while (one.next(8000)) |frame| : (frames += 1) {
        if (!std.meta.eql(frame, two.next(8000).?)) differ = true;
    }
    try std.testing.expectEqual(16000, frames);
    try std.testing.expect(differ);
}
