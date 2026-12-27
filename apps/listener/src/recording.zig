//! Recorded radio data, played back in real time in place of the radio: RSSI samples per
//! channel and the pulses of demodulated bursts. The emulator and the tests use src/sample.rec.
//!
//! A recording is text, one record per line, with # for comments:
//!
//!     channels 433.92 434.12               the channels, in MHz, in order
//!     rssi 1200 -95 -52                    a time in ms, then one sample per channel in dBm,
//!                                          or - where the receiver took none
//!     pulses 1300 433.92 350 1050 ...      a time, a channel and the durations of a burst's
//!                                          pulses in microseconds, high first
//!
//! Times rise from line to line. At the end the recording starts again.

const std = @import("std");

pub const max_channels = 8;
pub const max_pulses = 128;
/// The time from one sample to the next when a recording has only one row.
const default_step_ms = 100;

/// A frequency in kHz, from MHz with up to three decimals, such as 433.92.
pub fn parseMhz(text: []const u8) ?u32 {
    const dot = std.mem.indexOfScalar(u8, text, '.') orelse text.len;
    const whole = std.fmt.parseInt(u32, text[0..dot], 10) catch return null;
    if (whole == 0 or whole > 10_000) return null;
    var fraction: u32 = 0;
    if (dot < text.len) {
        const decimals = text[dot + 1 ..];
        if (decimals.len == 0 or decimals.len > 3) return null;
        fraction = std.fmt.parseInt(u32, decimals, 10) catch return null;
        for (decimals.len..3) |_| fraction *= 10;
    }
    return whole * 1000 + fraction;
}

pub const Pulses = struct {
    khz: u32 = 0,
    durations: [max_pulses]u16 = undefined,
    count: usize = 0,
    /// The line has more of them.
    is_cut: bool = false,

    pub fn slice(self: *const Pulses) []const u16 {
        return self.durations[0..self.count];
    }
};

pub const Line = union(enum) {
    channels: struct { khz: [max_channels]u32, count: usize },
    rssi: struct { ms: u32, dbm: [max_channels]?i16, count: usize },
    pulses: struct { ms: u32, pulses: Pulses },
};

pub fn parseLine(raw: []const u8) error{BadLine}!?Line {
    const line = std.mem.trim(u8, std.mem.sliceTo(raw, '#'), " \t\r");
    if (line.len == 0) return null;
    var words = std.mem.tokenizeAny(u8, line, " \t");
    const kind = words.next().?;
    if (std.mem.eql(u8, kind, "channels")) {
        var khz: [max_channels]u32 = undefined;
        var count: usize = 0;
        while (words.next()) |word| : (count += 1) {
            if (count == max_channels) return error.BadLine;
            khz[count] = parseMhz(word) orelse return error.BadLine;
        }
        if (count == 0) return error.BadLine;
        return .{ .channels = .{ .khz = khz, .count = count } };
    }
    const ms = std.fmt.parseInt(u32, words.next() orelse return error.BadLine, 10) catch return error.BadLine;
    if (std.mem.eql(u8, kind, "rssi")) {
        var dbm: [max_channels]?i16 = @splat(null);
        var count: usize = 0;
        while (words.next()) |word| : (count += 1) {
            if (count == max_channels) return error.BadLine;
            if (std.mem.eql(u8, word, "-")) continue;
            const value = std.fmt.parseInt(i16, word, 10) catch return error.BadLine;
            if (value < -140 or value > 20) return error.BadLine;
            dbm[count] = value;
        }
        return .{ .rssi = .{ .ms = ms, .dbm = dbm, .count = count } };
    }
    if (std.mem.eql(u8, kind, "pulses")) {
        var pulses: Pulses = .{ .khz = parseMhz(words.next() orelse return error.BadLine) orelse return error.BadLine };
        while (words.next()) |word| {
            const duration = std.fmt.parseInt(u16, word, 10) catch return error.BadLine;
            if (pulses.count == max_pulses) {
                pulses.is_cut = true;
                continue;
            }
            pulses.durations[pulses.count] = duration;
            pulses.count += 1;
        }
        return .{ .pulses = .{ .ms = ms, .pulses = pulses } };
    }
    return error.BadLine;
}

/// What a stretch of playback brought: the strongest sample of each channel, or none where the
/// receiver took no sample, and the last pulses.
pub const Frame = struct {
    dbm: [max_channels]?i16 = @splat(null),
    pulses: ?Pulses = null,
};

pub const Recording = struct {
    text: []const u8,
    khz: [max_channels]u32 = undefined,
    channel_count: usize = 0,
    /// Where the first record after the channels starts.
    body: usize = 0,
    /// How long one pass takes: the last time and one step more, which together can be longer than
    /// the largest time of a row.
    duration_ms: u64 = 0,
    /// Bursts with more pulses than are kept.
    cut_bursts: usize = 0,

    /// Checks every line, so that playback never meets a broken one.
    pub fn init(text: []const u8) error{ BadLine, NoChannels, TimeGoesBack, Empty }!Recording {
        var recording: Recording = .{ .text = text };
        var lines = std.mem.splitScalar(u8, text, '\n');
        var last: ?u32 = null;
        var before_last: ?u32 = null;
        while (lines.next()) |raw| {
            const line = try parseLine(raw) orelse continue;
            switch (line) {
                .channels => |channels| {
                    if (recording.channel_count > 0) return error.BadLine;
                    recording.khz = channels.khz;
                    recording.channel_count = channels.count;
                    recording.body = lines.index orelse text.len;
                },
                .rssi, .pulses => {
                    if (recording.channel_count == 0) return error.NoChannels;
                    const ms = switch (line) {
                        .rssi => |rssi| rssi.ms,
                        .pulses => |pulses| pulses.ms,
                        else => unreachable,
                    };
                    if (last) |previous| if (ms < previous) return error.TimeGoesBack;
                    if (line == .pulses and line.pulses.pulses.is_cut) recording.cut_bursts += 1;
                    if (line == .rssi) {
                        if (line.rssi.count != recording.channel_count) return error.BadLine;
                        if (last != ms) before_last = last;
                    }
                    last = ms;
                },
            }
        }
        const end = last orelse return error.Empty;
        const step: u32 = if (before_last) |previous| @max(end - previous, 1) else default_step_ms;
        recording.duration_ms = @as(u64, end) + step;
        return recording;
    }
};

pub const Playback = struct {
    recording: Recording,
    at: usize = 0,
    /// Time played in the current pass.
    ms: u64 = 0,

    pub fn init(recording: Recording) Playback {
        return .{ .recording = recording, .at = recording.body };
    }

    /// Plays `elapsed_ms` more and collects what it brought.
    pub fn advance(self: *Playback, elapsed_ms: u32, frame: *Frame) void {
        frame.* = .{};
        var remaining: u64 = elapsed_ms;
        const text = self.recording.text;
        // A long pause plays at most one pass.
        remaining = @min(remaining, self.recording.duration_ms);
        const until = self.ms + remaining;
        while (true) {
            if (self.at >= text.len) {
                if (until < self.recording.duration_ms) {
                    self.ms = until;
                    return;
                }
                // Start again from the top, with the time that is left.
                self.at = self.recording.body;
                self.ms = 0;
                return self.advanceRest(until - self.recording.duration_ms, frame);
            }
            const end = std.mem.indexOfScalarPos(u8, text, self.at, '\n') orelse text.len;
            const line = (parseLine(text[self.at..end]) catch null) orelse {
                self.at = end + 1;
                continue;
            };
            const ms = switch (line) {
                .rssi => |rssi| rssi.ms,
                .pulses => |pulses| pulses.ms,
                .channels => 0,
            };
            if (ms > until) {
                self.ms = until;
                return;
            }
            switch (line) {
                .rssi => |rssi| for (rssi.dbm[0..rssi.count], 0..) |taken, channel| {
                    const value = taken orelse continue;
                    frame.dbm[channel] = if (frame.dbm[channel]) |strongest| @max(strongest, value) else value;
                },
                .pulses => |pulses| frame.pulses = pulses.pulses,
                .channels => {},
            }
            self.at = end + 1;
        }
    }

    /// The rest after a wrap, adding to what the frame holds.
    fn advanceRest(self: *Playback, elapsed_ms: u64, frame: *Frame) void {
        const kept = frame.*;
        self.advance(@intCast(@min(elapsed_ms, self.recording.duration_ms -| 1)), frame);
        for (&frame.dbm, kept.dbm) |*value, old| {
            if (old) |strongest| value.* = if (value.*) |new| @max(new, strongest) else strongest;
        }
        if (frame.pulses == null) frame.pulses = kept.pulses;
    }

    pub fn channels(self: *const Playback) []const u32 {
        return self.recording.khz[0..self.recording.channel_count];
    }
};

pub const sample = @embedFile("sample.rec");

test "frequencies are read in kHz" {
    try std.testing.expectEqual(433_920, parseMhz("433.92").?);
    try std.testing.expectEqual(868_000, parseMhz("868").?);
    try std.testing.expectEqual(315_005, parseMhz("315.005").?);
    for ([_][]const u8{ "", "0", "433.", "433.1234", "x", "-433", "99999" }) |bad| try std.testing.expectEqual(null, parseMhz(bad));
}

test "the sample recording plays back in real time, and starts again" {
    const recording = try Recording.init(sample);
    try std.testing.expectEqual(6, recording.channel_count);
    try std.testing.expectEqual(433_920, recording.khz[4]);
    try std.testing.expectEqual(60_000, recording.duration_ms);
    var playback: Playback = .init(recording);
    var frame: Frame = .{};
    playback.advance(0, &frame);
    try std.testing.expect(frame.dbm[0] != null); // the sample at 0 ms
    // The first burst: 433.92 MHz from 3.0 s.
    playback.advance(3200, &frame);
    try std.testing.expect(frame.dbm[4].? > -75);
    try std.testing.expect(frame.dbm[0].? < -85);
    // The gap from 24 s to 26 s: no samples.
    playback.advance(24_500 - 3200, &frame);
    playback.advance(1000, &frame);
    for (frame.dbm[0..6]) |value| try std.testing.expectEqual(null, value);
    // Bursts with pulses carry them.
    var pulses_seen: usize = 0;
    for (0..400) |_| {
        playback.advance(100, &frame);
        if (frame.pulses) |pulses| {
            pulses_seen += 1;
            try std.testing.expectEqual(50, pulses.count);
        }
    }
    // 40 s more, past the end and around: the bursts with pulses at 30 s and 47 s.
    try std.testing.expectEqual(2, pulses_seen);
    try std.testing.expect(playback.ms < 60_000);
}

test "a recording with weeks between its rows plays, ends and starts again" {
    const recording = try Recording.init("channels 433.92\nrssi 0 -91\nrssi 2160000000 -58\n");
    try std.testing.expectEqual(@as(u64, 4_320_000_000), recording.duration_ms);
    var playback: Playback = .init(recording);
    var frame: Frame = .{};
    playback.advance(0, &frame);
    try std.testing.expectEqual(-91, frame.dbm[0].?);
    playback.advance(2_160_000_000, &frame);
    try std.testing.expectEqual(-58, frame.dbm[0].?);
    playback.advance(2_159_999_999, &frame);
    try std.testing.expectEqual(null, frame.dbm[0]);
    // The final tick leads to the first row.
    playback.advance(1, &frame);
    try std.testing.expectEqual(-91, frame.dbm[0].?);
    try std.testing.expectEqual(0, playback.ms);
}

test "the largest time still leaves room for the last row" {
    const recording = try Recording.init("channels 433.92\nrssi 4294967295 -58\n");
    var playback: Playback = .init(recording);
    var frame: Frame = .{};
    playback.advance(std.math.maxInt(u32), &frame);
    try std.testing.expectEqual(-58, frame.dbm[0].?);
    for (0..3) |_| playback.advance(std.math.maxInt(u32), &frame);
    try std.testing.expect(playback.ms < recording.duration_ms);
}

test "broken recordings are refused" {
    try std.testing.expectError(error.Empty, Recording.init("channels 433.92\n"));
    try std.testing.expectError(error.NoChannels, Recording.init("rssi 0 -90\n"));
    try std.testing.expectError(error.BadLine, Recording.init("channels 433.92\nrssi 0 -90 -91\n"));
    try std.testing.expectError(error.TimeGoesBack, Recording.init("channels 433.92\nrssi 100 -90\nrssi 0 -90\n"));
    try std.testing.expectError(error.BadLine, Recording.init("channels 433.92\nhello 0\n"));
    try std.testing.expectError(error.BadLine, Recording.init("channels 433.92\nrssi 0 -900\n"));
}

test "random lines are parsed or refused, never a crash" {
    var prng: std.Random.DefaultPrng = .init(0x5e7);
    const random = prng.random();
    const words = [_][]const u8{ "channels", "rssi", "pulses", "433.92", "-", "-90", "0", "99999999999", "#", " ", "\t", "1050" };
    var buffer: [96]u8 = undefined;
    for (0..20_000) |_| {
        var length: usize = 0;
        for (0..random.uintLessThan(usize, 8)) |_| {
            const word = if (random.boolean()) words[random.uintLessThan(usize, words.len)] else &[_]u8{random.int(u8)};
            if (length + word.len + 1 > buffer.len) break;
            @memcpy(buffer[length..][0..word.len], word);
            length += word.len;
            buffer[length] = ' ';
            length += 1;
        }
        _ = parseLine(buffer[0..length]) catch continue;
    }
}
