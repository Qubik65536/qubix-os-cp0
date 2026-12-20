//! Timings: an infrared frame as pulses and spaces in microseconds, the first a pulse. This is
//! what a LIRC device sends, and what it gives when it receives, one sample at a time.
//!
//! A receiver sample (LIRC mode2) is 32 bits: the kind in the top byte and microseconds in
//! the other three. The text form is that of ir-ctl, "+9000 -4500 +560", or that of mode2,
//! "pulse 9000", "space 4500" and "timeout 125000", so a capture made on any Linux computer
//! can be played back.

const std = @import("std");

/// The longest frame kept. A LIRC device takes an odd number of timings, so a frame that
/// ends with a pulse fits, and TV and audio remotes need fewer than 200.
pub const max_timings = 511;
/// A space at least this long ends a frame. NEC leaves about 40 ms before its repeat code.
pub const gap_us = 20_000;
/// Linux refuses to send a longer frame (IR_MAX_DURATION in the kernel).
pub const max_frame_us = 500_000;
/// Fewer timings than this are noise, such as light from a lamp.
pub const min_timings = 3;

/// The kinds of LIRC mode2 samples, from linux/lirc.h.
pub const Kind = enum(u8) { space = 0, pulse = 1, frequency = 2, timeout = 3, overflow = 4, _ };

pub const value_mask: u32 = 0x00FF_FFFF;

pub fn sample(kind: Kind, value: u32) u32 {
    return @as(u32, @backingInt(kind)) << 24 | @min(value, value_mask);
}

pub fn kindOf(value: u32) Kind {
    return @fromBackingInt(@intCast(value >> 24));
}

/// The length of a frame, in microseconds.
pub fn duration(timings: []const u32) u64 {
    var total: u64 = 0;
    for (timings) |value| total += value;
    return total;
}

/// Gathers samples into a frame: from the first pulse to a long space or a timeout.
pub const Assembler = struct {
    timings: [max_timings]u32 = undefined,
    len: usize = 0,
    /// A frame is ready. The next sample starts a new one.
    complete: bool = false,
    /// The frame in progress was too long and is skipped until the next gap.
    skipping: bool = false,

    pub fn reset(self: *Assembler) void {
        self.* = .{};
    }

    /// The finished frame, valid until the next sample.
    pub fn frame(self: *const Assembler) []const u32 {
        return self.timings[0..self.len];
    }

    /// A frame has started and not ended.
    pub fn busy(self: *const Assembler) bool {
        return self.len > 0 and !self.complete;
    }

    /// Ends the frame in progress, as when the receiver has been quiet for a while. Returns
    /// true when that gives a frame.
    pub fn flush(self: *Assembler) bool {
        if (self.complete) return false;
        const was_skipping = self.skipping;
        self.skipping = false;
        // The trailing space belongs to the gap, not to the frame.
        if (self.len % 2 == 0 and self.len > 0) self.len -= 1;
        if (was_skipping or self.len < min_timings) {
            self.len = 0;
            return false;
        }
        self.complete = true;
        return true;
    }

    fn add(self: *Assembler, value: u32, is_pulse: bool) void {
        if (self.skipping or value == 0) return;
        const expects_pulse = self.len % 2 == 0;
        // Two samples of the same kind in a row are one longer timing.
        if (expects_pulse != is_pulse) {
            self.timings[self.len - 1] +|= value;
            return;
        }
        if (self.len == max_timings) {
            self.skipping = true;
            return;
        }
        self.timings[self.len] = value;
        self.len += 1;
    }

    /// Takes one mode2 sample. Returns true when it completes a frame.
    pub fn feed(self: *Assembler, value: u32) bool {
        if (self.complete) {
            self.len = 0;
            self.complete = false;
        }
        const microseconds = value & value_mask;
        switch (kindOf(value)) {
            .pulse => self.add(microseconds, true),
            .space => {
                // Silence before the first pulse isn't part of anything.
                if (self.len == 0 and !self.skipping) return false;
                if (microseconds >= gap_us) return self.flush();
                self.add(microseconds, false);
            },
            .timeout => return self.flush(),
            // The receiver lost samples, so the frame is wrong.
            .overflow => {
                self.len = 0;
                self.skipping = false;
            },
            .frequency => {},
            _ => {},
        }
        return false;
    }
};

pub const ParseError = error{ InvalidTimings, TooManyTimings };

/// Reads the text form into mode2 samples. A # starts a comment.
pub fn parse(text: []const u8, out: []u32) ParseError![]u32 {
    var len: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |whole| {
        const line = whole[0 .. std.mem.indexOfScalar(u8, whole, '#') orelse whole.len];
        var words = std.mem.tokenizeAny(u8, line, " \t\r,");
        while (words.next()) |word| {
            const kind: Kind, const number = switch (word[0]) {
                '+' => .{ .pulse, word[1..] },
                '-' => .{ .space, word[1..] },
                else => named: {
                    const kind: Kind = if (std.mem.eql(u8, word, "pulse"))
                        .pulse
                    else if (std.mem.eql(u8, word, "space"))
                        .space
                    else if (std.mem.eql(u8, word, "timeout"))
                        .timeout
                    else if (std.mem.eql(u8, word, "carrier"))
                        .frequency
                    else
                        return error.InvalidTimings;
                    break :named .{ kind, words.next() orelse return error.InvalidTimings };
                },
            };
            const value = std.fmt.parseInt(u32, number, 10) catch return error.InvalidTimings;
            if (len == out.len) return error.TooManyTimings;
            out[len] = sample(kind, value);
            len += 1;
        }
    }
    return out[0..len];
}

/// Writes a frame in the ir-ctl form, on one line.
pub fn write(writer: *std.Io.Writer, timings: []const u32) std.Io.Writer.Error!void {
    for (timings, 0..) |value, index| {
        if (index > 0) try writer.writeByte(' ');
        try writer.print("{c}{d}", .{ @as(u8, if (index % 2 == 0) '+' else '-'), value });
    }
}

fn feedAll(assembler: *Assembler, samples: []const u32) usize {
    var frames: usize = 0;
    for (samples) |value| {
        if (assembler.feed(value)) frames += 1;
    }
    return frames;
}

test "a capture is trimmed: no silence before, no gap after, repeated kinds joined" {
    var assembler: Assembler = .{};
    var buffer: [32]u32 = undefined;
    const samples = try parse(
        \\space 800000        # waiting for the button
        \\pulse 2400 space 600 +600 -300 -300 +1200
        \\space 600 pulse 600 space 45000
        \\
    , &buffer);
    try std.testing.expectEqual(1, feedAll(&assembler, samples));
    try std.testing.expectEqualSlices(u32, &.{ 2400, 600, 600, 600, 1200, 600, 600 }, assembler.frame());
    // A timeout ends a frame too; one that is too short is noise.
    try std.testing.expect(!assembler.feed(sample(.pulse, 50)));
    try std.testing.expect(!assembler.feed(sample(.timeout, 125000)));
    try std.testing.expect(!assembler.busy());
}

test "an overflow drops the frame, and a frame that is too long is skipped to the gap" {
    var assembler: Assembler = .{};
    _ = assembler.feed(sample(.pulse, 9000));
    _ = assembler.feed(sample(.overflow, 0));
    try std.testing.expect(!assembler.busy());
    for (0..max_timings + 10) |index| _ = assembler.feed(sample(if (index % 2 == 0) .pulse else .space, 500));
    try std.testing.expect(!assembler.feed(sample(.space, gap_us)));
    try std.testing.expect(!assembler.busy());
    _ = feedAll(&assembler, &.{ sample(.pulse, 9000), sample(.space, 2250), sample(.pulse, 560) });
    try std.testing.expect(assembler.flush());
    try std.testing.expectEqual(3, assembler.frame().len);
}

test "the text form is read and written" {
    var buffer: [8]u32 = undefined;
    const samples = try parse("+9000 -4500\npulse 560 timeout 125000 carrier 38000", &buffer);
    try std.testing.expectEqual(5, samples.len);
    try std.testing.expectEqual(Kind.timeout, kindOf(samples[3]));
    try std.testing.expectEqual(560, samples[2] & value_mask);
    try std.testing.expectError(error.InvalidTimings, parse("+9000 -x", &buffer));
    try std.testing.expectError(error.InvalidTimings, parse("pulse", &buffer));
    try std.testing.expectError(error.TooManyTimings, parse("+1 -1 +1 -1 +1 -1 +1 -1 +1", &buffer));
    var text: [64]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&text);
    try write(&writer, &.{ 9000, 2250, 560 });
    try std.testing.expectEqualStrings("+9000 -2250 +560", writer.buffered());
}

test "random samples never break the assembler" {
    var prng: std.Random.DefaultPrng = .init(0x7135);
    const random = prng.random();
    var assembler: Assembler = .{};
    for (0..50_000) |_| {
        const kind: Kind = @fromBackingInt(@intCast(random.uintAtMost(u8, 6)));
        const value = if (random.boolean()) random.uintAtMost(u32, 30_000) else random.int(u32);
        if (assembler.feed(sample(kind, value))) {
            const frame = assembler.frame();
            try std.testing.expect(frame.len % 2 == 1 and frame.len >= min_timings and frame.len <= max_timings);
        }
        try std.testing.expect(assembler.len <= max_timings);
    }
}
