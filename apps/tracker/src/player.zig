//! Playback: makes the samples a little ahead of the clock and hands them to the output, and
//! says which step is heard now, so that the screen follows the sound.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const patterns = @import("pattern.zig");
const synth = @import("synth.zig");

const Pattern = patterns.Pattern;

/// How far a stream is written ahead of the clock. More than a tick, so that the player never
/// runs dry; little, so that an edit is heard within a step.
pub const lead_ms = 60;
/// A player that takes nothing for this long is stuck, and the clock goes on without it.
const longest_start_ms = 1000;
/// How often the app wants a tick while it plays.
pub const tick_ms = 20;
/// The samples made at a time for a stream. A pipe with room takes them at once: that is 4 KB on
/// Linux, and 512 bytes elsewhere.
const piece = 240;
/// How long a clip for afplay is.
const clip_seconds = 16;

// Too large for the stack: 16 seconds of samples.
var clip: [clip_seconds * synth.rate]i16 = undefined;

fn samplesOf(ms: u64) u64 {
    return ms * synth.rate / 1000;
}

pub const Player = struct {
    output: kit.audio.Output,
    synth: synth.Synth = .{},
    playing: bool = false,
    /// Time since playing started, by the ticks.
    elapsed_ms: u64 = 0,
    /// Samples handed to the output, counted from the start.
    written: u64 = 0,
    /// The player has taken the first samples, or it was given up.
    has_begun: bool = false,
    /// How long it has been waited for.
    waited_ms: u32 = 0,

    fn clock(self: *const Player) u64 {
        return samplesOf(self.elapsed_ms);
    }

    /// Makes a clip from a sample on, and plays it.
    fn startClip(self: *Player, pattern: *const Pattern, from: u64) void {
        if (self.synth.sample != from) self.synth.seek(from);
        self.synth.render(pattern, &clip);
        self.output.playClip(&clip);
        self.written = from + clip.len;
    }

    fn isFull(self: *const Player) bool {
        return if (self.output.command) |*command| command.room() == .full else false;
    }

    /// Hands the output what it needs until the next tick.
    fn feed(self: *Player, pattern: *const Pattern) void {
        const now = self.clock();
        switch (self.output.kind()) {
            .none => {},
            .stream, .discard => {
                // The player is far behind. The keys go on, and it skips to now once it reads.
                if (self.isFull()) return;
                // Behind the clock, as after a pause: skip to now rather than play late.
                if (self.written < now) {
                    self.synth.seek(now);
                    self.written = now;
                }
                var samples: [piece]i16 = undefined;
                const target = now + samplesOf(lead_ms);
                while (self.written < target and self.output.kind() != .none and !self.isFull()) {
                    const part = samples[0..@min(piece, target - self.written)];
                    self.synth.render(pattern, part);
                    self.output.write(part);
                    self.written += part.len;
                }
            },
            .clip => if (self.written <= now) self.startClip(pattern, now),
        }
    }

    /// Starts the loop from its first step.
    pub fn start(self: *Player, pattern: *const Pattern) void {
        self.stop();
        self.output.open();
        self.* = .{ .output = self.output, .playing = true };
        self.feed(pattern);
    }

    pub fn stop(self: *Player) void {
        if (!self.playing) return;
        self.output.close();
        self.playing = false;
    }

    /// Whether the player still starts. The clock waits for it: else the sound stayed behind the steps on the screen for as
    /// long as that took, and an edit came later too. Only Linux tells it.
    fn isStarting(self: *Player, elapsed_ms: u32) bool {
        if (self.has_begun) return false;
        self.waited_ms += elapsed_ms;
        const unread = if (self.output.command) |*command| command.unread() orelse 0 else 0;
        self.has_begun = unread < self.written * 2 or self.waited_ms >= longest_start_ms;
        return !self.has_begun;
    }

    /// Time has passed.
    pub fn advance(self: *Player, pattern: *const Pattern, elapsed_ms: u32) void {
        if (!self.playing or self.isStarting(elapsed_ms)) return;
        self.elapsed_ms += elapsed_ms;
        self.feed(pattern);
    }

    /// The pattern has changed. A stream plays the change within its lead; a clip is made
    /// again from now.
    pub fn edited(self: *Player, pattern: *const Pattern) void {
        if (self.playing and self.output.kind() == .clip) self.startClip(pattern, self.clock());
    }

    /// The step that is heard now, from 0 to 15, or null when stopped.
    pub fn heardStep(self: *const Player, tempo: u16) ?usize {
        if (!self.playing) return null;
        const heard = self.clock() -| samplesOf(self.output.latencyMs());
        return @intCast(synth.stepAt(heard, tempo) % patterns.steps);
    }
};

test "a stream is written ahead of the clock, and the heard step follows the clock" {
    const pattern = patterns.sample();
    var player: Player = .{ .output = .{ .io = std.testing.io, .rate = synth.rate, .choice = .off } };
    try std.testing.expectEqual(null, player.heardStep(pattern.tempo));
    player.start(&pattern);
    try std.testing.expectEqual(samplesOf(lead_ms), player.written);
    try std.testing.expectEqual(0, player.heardStep(pattern.tempo));
    for (0..6) |_| player.advance(&pattern, tick_ms);
    try std.testing.expectEqual(samplesOf(120 + lead_ms), player.written);
    try std.testing.expectEqual(0, player.heardStep(pattern.tempo)); // a step is 125 ms at 120 bpm
    player.advance(&pattern, 10);
    try std.testing.expectEqual(1, player.heardStep(pattern.tempo));
    // A whole loop later, the same step again.
    for (0..100) |_| player.advance(&pattern, tick_ms);
    try std.testing.expectEqual(1, player.heardStep(pattern.tempo));
    // After a long pause it skips ahead and stays the lead ahead.
    player.advance(&pattern, 5000);
    try std.testing.expectEqual(samplesOf(player.elapsed_ms + lead_ms), player.written);
    try std.testing.expectEqual(player.written, player.synth.sample);
    player.stop();
    try std.testing.expectEqual(null, player.heardStep(pattern.tempo));
}

test "playing again starts from the first step" {
    const pattern = patterns.sample();
    var player: Player = .{ .output = .{ .io = std.testing.io, .rate = synth.rate, .choice = .off } };
    player.start(&pattern);
    player.advance(&pattern, 700);
    try std.testing.expectEqual(5, player.heardStep(pattern.tempo));
    player.start(&pattern);
    try std.testing.expectEqual(0, player.heardStep(pattern.tempo));
    player.stop();
}

test "a player that doesn't read never makes the app wait" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var pattern: Pattern = .{};
    pattern.tempo = 120;
    var player: Player = .{ .output = .{ .io = io, .rate = synth.rate, .choice = .{ .player = .aplay }, .stand_in = &.{ "/bin/sleep", "9" } } };
    const began = std.Io.Clock.awake.now(io).toMilliseconds();
    player.start(&pattern);
    for (0..200) |_| player.advance(&pattern, tick_ms);
    try std.testing.expect(player.written < player.clock());
    try std.testing.expectEqual(null, player.output.problem);
    player.stop();
    try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - began < 5000);

    // The clock waits for one that starts, where the system tells it.
    player.output.stand_in = &.{ "/bin/sh", "-c", "sleep 0.5; exec cat > /dev/null" };
    player.start(&pattern);
    for (0..5) |_| player.advance(&pattern, tick_ms);
    try std.testing.expectEqual(if (builtin.os.tag == .linux) 0 else samplesOf(5 * tick_ms), player.clock());
    for (0..500) |_| {
        if (player.clock() >= samplesOf(200) and player.written >= player.clock()) break;
        io.sleep(.fromMilliseconds(10), .awake) catch {};
        player.advance(&pattern, tick_ms);
    }
    try std.testing.expectEqual(player.clock() + samplesOf(lead_ms), player.written);
    player.stop();

    // Once it reads on, the samples go on from now.
    player.output.stand_in = &.{ "/bin/sh", "-c", "sleep 0.3; exec cat > /dev/null" };
    player.start(&pattern);
    for (0..100) |_| player.advance(&pattern, tick_ms);
    try std.testing.expect(player.written < player.clock());
    for (0..500) |_| {
        io.sleep(.fromMilliseconds(10), .awake) catch {};
        player.advance(&pattern, tick_ms);
        if (player.written >= player.clock()) break;
    }
    try std.testing.expectEqual(player.clock() + samplesOf(lead_ms), player.written);
    try std.testing.expectEqual(player.written, player.synth.sample);
    player.stop();

    // One that has ended is said.
    player.output.stand_in = &.{"/usr/bin/true"};
    player.start(&pattern);
    for (0..500) |_| {
        if (player.output.problem != null) break;
        io.sleep(.fromMilliseconds(10), .awake) catch {};
        player.advance(&pattern, tick_ms);
    }
    try std.testing.expectEqualStrings("The audio player stopped.", player.output.problem.?);
    player.stop();
}
