//! Hands the sound to the player as it is made. The receiver and the speaker each have a clock, and no two
//! are the same, so what waits for the speaker would slowly grow or run out. A sample in 240 more or less,
//! which nobody hears, keeps it between two limits.

const std = @import("std");
const kit = @import("kit");
const dsp = @import("dsp.zig");

/// The player starts with this much silence: samples come 91 ms at a time, and the app looks 20 times a
/// second.
const lead_ms = 200;
/// The least that waited for the player in the last second should be between these.
const least_ms = 40;
const most_ms = 160;
const watch_ms = 1000;
/// After a player that stopped, how long until the next try.
const retry_ms = 3000;
const bytes_a_ms = dsp.audio_rate * 2 / 1000;

pub const Speaker = struct {
    output: kit.audio.Output,
    is_wanted: bool = false,
    problem: ?[]const u8 = null,
    retry_left_ms: u32 = 0,
    /// The least that waited since the watch began.
    least: usize = std.math.maxInt(usize),
    watched_ms: u32 = 0,
    /// Samples to add to each block or to leave out.
    change: i2 = 0,

    pub fn init(output: kit.audio.Output) Speaker {
        var self: Speaker = .{ .output = output };
        // The sound never ends, so a player that reads only files is no use.
        self.output.stream_only = true;
        return self;
    }

    /// A pipe takes 4 KB at once on Linux and 512 bytes elsewhere when it has room, so a small piece never
    /// waits.
    fn give(self: *Speaker, samples: []const i16) void {
        var rest = samples;
        while (rest.len > 0) {
            const command = if (self.output.command) |*running| running else return;
            // Full: the player is far behind, and this is left out.
            if (command.room() == .full) return;
            const piece = rest[0..@min(rest.len, 240)];
            self.output.write(piece);
            rest = rest[piece.len..];
        }
    }

    fn silence(self: *Speaker) void {
        const none: [dsp.audio_block]i16 = @splat(0);
        for (0..lead_ms / 5) |_| self.give(&none);
    }

    fn open(self: *Speaker) void {
        self.output.open();
        self.problem = if (self.output.choice == .off) null else self.output.problem;
        self.retry_left_ms = retry_ms;
        self.least = std.math.maxInt(usize);
        self.watched_ms = 0;
        self.change = 0;
        self.silence();
    }

    pub fn start(self: *Speaker) void {
        if (self.is_wanted) return;
        self.is_wanted = true;
        self.open();
    }

    pub fn stop(self: *Speaker) void {
        self.is_wanted = false;
        self.problem = null;
        self.output.close();
    }

    /// Before the sound of a tick: looks after the player.
    pub fn tick(self: *Speaker, elapsed_ms: u32) void {
        if (!self.is_wanted or self.output.choice == .off) return;
        if (self.output.command) |*command| if (command.room() == .closed) {
            self.output.close();
            self.problem = "The sound stopped.";
            self.retry_left_ms = retry_ms;
        };
        const command = if (self.output.command) |*running| running else {
            self.retry_left_ms -|= elapsed_ms;
            if (self.retry_left_ms == 0) self.open();
            return;
        };
        const waiting = command.unread() orelse return;
        // It ran out, as after a change of frequency: a gap now, rather than many small ones.
        if (waiting == 0) self.silence();
        self.least = @min(self.least, waiting);
        self.watched_ms += elapsed_ms;
        if (self.watched_ms < watch_ms) return;
        self.change = if (self.least < least_ms * bytes_a_ms) 1 else if (self.least > most_ms * bytes_a_ms) -1 else 0;
        self.least = std.math.maxInt(usize);
        self.watched_ms = 0;
    }

    pub fn play(self: *Speaker, block: *const [dsp.audio_block]i16) void {
        if (self.change < 0) return self.give(block[0 .. block.len - 1]);
        self.give(block);
        if (self.change > 0) self.give(block[block.len - 1 ..]);
    }
};

test "without sound it has no problem, and a missing player is one" {
    const io = std.testing.io;
    const block: [dsp.audio_block]i16 = @splat(0);
    var speaker: Speaker = .init(.{ .io = io, .rate = dsp.audio_rate, .choice = .off });
    speaker.start();
    speaker.tick(50);
    speaker.play(&block);
    try std.testing.expectEqual(null, speaker.problem);
    speaker.stop();
    // afplay reads only files.
    speaker = .init(.{ .io = io, .rate = dsp.audio_rate, .choice = .{ .player = .aplay } });
    speaker.output.command = null;
    speaker.is_wanted = true;
    speaker.problem = "There is no audio player.";
    speaker.retry_left_ms = 100;
    speaker.tick(50);
    speaker.play(&block);
    try std.testing.expect(speaker.problem != null);
    speaker.stop();
}

test "it keeps what waits between the limits, and starts again with a gap" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const io = std.testing.io;
    const block: [dsp.audio_block]i16 = @splat(0);
    var speaker: Speaker = .init(.{ .io = io, .rate = dsp.audio_rate });
    defer speaker.stop();
    speaker.is_wanted = true;
    // A player that takes nothing.
    speaker.output.command = try .start(io, &.{ "sleep", "20" }, .{ .input = true, .output = false });
    speaker.output.running = .pacat;
    speaker.tick(50);
    try std.testing.expectEqual(lead_ms * bytes_a_ms, speaker.output.command.?.unread().?);
    speaker.tick(watch_ms);
    try std.testing.expectEqual(1, speaker.change);
    speaker.play(&block);
    try std.testing.expectEqual(lead_ms * bytes_a_ms + 482, speaker.output.command.?.unread().?);
    speaker.least = std.math.maxInt(usize);
    speaker.tick(watch_ms);
    try std.testing.expectEqual(-1, speaker.change);
    // Full: it never waits.
    for (0..400) |_| speaker.play(&block);
}
