//! Bursts: signals that crossed the trigger level, found on each channel, and a log of the
//! recent ones. A burst ends after a short quiet below the trigger, or at once when the
//! receiver stops sampling its channel.

const std = @import("std");
const recording = @import("recording.zig");

pub const trigger_dbm: i16 = -75;
/// Within this much below the trigger a burst goes on, so that it doesn't break up.
const hysteresis_db = 3;
const quiet_ms = 200;
/// A burst can't go on over a longer time without a sample: what was on the air then isn't known.
const longest_gap_ms = 300;
/// Pulses that arrive this soon after a burst on the same channel belong to it.
const pulses_after_ms = 1000;
pub const max_log = 64;

/// A point in time on two clocks. The real one is for people, and can jump when the network sets it.
/// Lengths and ages come from the steady one, which only goes forward.
pub const Moment = struct {
    steady_ms: i64,
    /// UTC.
    real_ms: i64,
};

pub const Burst = struct {
    id: u32,
    /// The time it started, in ms of the real clock (UTC).
    start_ms: i64,
    /// The same moment on the steady clock.
    steady_ms: i64 = 0,
    khz: u32,
    peak_dbm: i16,
    duration_ms: u32,
    pulses: recording.Pulses = .{},
};

const Open = struct {
    start: Moment,
    /// On the steady clock, as the next one.
    last_strong_ms: i64,
    last_sample_ms: i64,
    peak_dbm: i16,
    pulses: recording.Pulses = .{},
};

pub const Log = struct {
    items: [max_log]Burst = undefined,
    count: usize = 0,
    /// Where the next one goes in the ring.
    next: usize = 0,
    next_id: u32 = 1,

    pub fn add(self: *Log, burst: Burst) void {
        var added = burst;
        added.id = self.next_id;
        self.next_id += 1;
        self.items[self.next] = added;
        self.next = (self.next + 1) % max_log;
        self.count = @min(self.count + 1, max_log);
    }

    /// A burst by its age: 0 is the newest.
    pub fn newest(self: *const Log, index: usize) *const Burst {
        return &self.items[(self.next + max_log - 1 - index) % max_log];
    }

    pub fn indexOf(self: *const Log, id: u32) ?usize {
        for (0..self.count) |index| if (self.newest(index).id == id) return index;
        return null;
    }

    pub fn get(self: *const Log, id: u32) ?*const Burst {
        return self.newest(self.indexOf(id) orelse return null);
    }

    /// The newest burst on a channel, for pulses that arrive after it ended.
    fn newestOn(self: *Log, khz: u32) ?*Burst {
        for (0..self.count) |index| {
            const burst = &self.items[(self.next + max_log - 1 - index) % max_log];
            if (burst.khz == khz) return burst;
        }
        return null;
    }
};

pub fn Detector(comptime channels: usize) type {
    return struct {
        const Self = @This();

        open: [channels]?Open = @splat(null),
        /// The time between samples, added to the last strong one to give the length.
        period_ms: u32 = 100,

        fn close(self: *Self, channel: usize, khz: u32, log: *Log) void {
            const burst = self.open[channel] orelse return;
            self.open[channel] = null;
            log.add(.{
                .id = 0,
                .start_ms = burst.start.real_ms,
                .steady_ms = burst.start.steady_ms,
                .khz = khz,
                .peak_dbm = burst.peak_dbm,
                // A signal that stays for weeks has the longest length that fits.
                .duration_ms = std.math.lossyCast(u32, burst.last_strong_ms - burst.start.steady_ms + self.period_ms),
                .pulses = burst.pulses,
            });
        }

        /// One sample of a channel. None means the receiver didn't listen to it.
        pub fn feed(self: *Self, channel: usize, khz: u32, dbm: ?i16, now: Moment, log: *Log) void {
            const value = dbm orelse return self.close(channel, khz, log);
            const now_ms = now.steady_ms;
            if (self.open[channel]) |burst| if (now_ms - burst.last_sample_ms > longest_gap_ms) self.close(channel, khz, log);
            if (self.open[channel]) |*burst| {
                burst.last_sample_ms = now_ms;
                if (value >= trigger_dbm - hysteresis_db) {
                    burst.last_strong_ms = now_ms;
                    burst.peak_dbm = @max(burst.peak_dbm, value);
                } else if (now_ms - burst.last_strong_ms >= quiet_ms) self.close(channel, khz, log);
            } else if (value >= trigger_dbm) {
                self.open[channel] = .{ .start = now, .last_strong_ms = now_ms, .last_sample_ms = now_ms, .peak_dbm = value };
            }
        }

        /// Pulses go with the open burst of their channel, or with the one that just ended.
        pub fn attach(self: *Self, channel: ?usize, pulses: recording.Pulses, now: Moment, log: *Log) void {
            if (channel) |index| if (self.open[index]) |*burst| {
                burst.pulses = pulses;
                return;
            };
            const recent = log.newestOn(pulses.khz) orelse return;
            if (now.steady_ms - recent.steady_ms <= @as(i64, recent.duration_ms) + pulses_after_ms) recent.pulses = pulses;
        }
    };
}

/// The tests' real clock is ahead of the steady one.
fn at(ms: i64) Moment {
    return .{ .steady_ms = ms, .real_ms = ms + 5000 };
}

test "a burst starts at the trigger, rides out a dip and ends after a quiet" {
    var detector: Detector(2) = .{};
    var log: Log = .{};
    const samples = [_]i16{ -95, -70, -60, -77, -65, -90, -90, -90, -95 };
    for (samples, 0..) |dbm, step| detector.feed(0, 433_920, dbm, at(@intCast(step * 100)), &log);
    try std.testing.expectEqual(1, log.count);
    const burst = log.newest(0);
    try std.testing.expectEqual(5100, burst.start_ms);
    try std.testing.expectEqual(-60, burst.peak_dbm);
    try std.testing.expectEqual(400, burst.duration_ms);
    try std.testing.expectEqual(1, burst.id);
}

test "no sample ends a burst at once, and pulses join their burst" {
    var detector: Detector(2) = .{};
    var log: Log = .{};
    detector.feed(1, 433_420, -60, at(0), &log);
    var pulses: recording.Pulses = .{ .khz = 433_420, .count = 2 };
    pulses.durations[0] = 350;
    pulses.durations[1] = 1050;
    detector.attach(1, pulses, at(50), &log);
    detector.feed(1, 433_420, null, at(100), &log);
    try std.testing.expectEqual(1, log.count);
    try std.testing.expectEqual(2, log.newest(0).pulses.count);
    // Pulses after the end still find it, but not much later.
    detector.feed(0, 433_220, -50, at(1000), &log);
    detector.feed(0, 433_220, null, at(1100), &log);
    pulses.khz = 433_220;
    detector.attach(null, pulses, at(1500), &log);
    try std.testing.expectEqual(2, log.newest(0).pulses.count);
    log.items[(log.next + max_log - 1) % max_log].pulses = .{};
    detector.attach(null, pulses, at(9000), &log);
    try std.testing.expectEqual(0, log.newest(0).pulses.count);
}

test "the length of a burst doesn't follow a clock that is set" {
    var detector: Detector(1) = .{};
    var log: Log = .{};
    detector.feed(0, 433_920, -60, .{ .steady_ms = 0, .real_ms = 9_000_000 }, &log);
    // The network sets the clock back by an hour, and later ahead by a day.
    detector.feed(0, 433_920, -60, .{ .steady_ms = 100, .real_ms = 5_400_100 }, &log);
    detector.feed(0, 433_920, -60, .{ .steady_ms = 200, .real_ms = 91_800_200 }, &log);
    detector.feed(0, 433_920, null, .{ .steady_ms = 300, .real_ms = 0 }, &log);
    try std.testing.expectEqual(1, log.count);
    try std.testing.expectEqual(300, log.newest(0).duration_ms);
    try std.testing.expectEqual(9_000_000, log.newest(0).start_ms);
}

test "a burst doesn't go on over a time without samples" {
    var detector: Detector(1) = .{};
    var log: Log = .{};
    detector.feed(0, 433_920, -60, at(0), &log);
    detector.feed(0, 433_920, -60, at(longest_gap_ms), &log);
    detector.feed(0, 433_920, -60, at(longest_gap_ms + 2000), &log);
    try std.testing.expectEqual(1, log.count);
    try std.testing.expectEqual(longest_gap_ms + 100, log.newest(0).duration_ms);
    detector.feed(0, 433_920, null, at(longest_gap_ms + 2100), &log);
    try std.testing.expectEqual(2, log.count);
    try std.testing.expectEqual(100, log.newest(0).duration_ms);
}

test "a signal that never ends has the longest length that fits" {
    var detector: Detector(1) = .{};
    var log: Log = .{};
    detector.feed(0, 433_920, -60, at(0), &log);
    // As after seven weeks of samples.
    const long: i64 = std.math.maxInt(u32);
    detector.open[0].?.last_strong_ms = long;
    detector.open[0].?.last_sample_ms = long;
    detector.feed(0, 433_920, null, at(long + 100), &log);
    try std.testing.expectEqual(std.math.maxInt(u32), log.newest(0).duration_ms);
    detector.attach(null, .{ .khz = 433_920, .count = 1 }, at(long + 200), &log);
    try std.testing.expectEqual(1, log.newest(0).pulses.count);
}

test "the log keeps the newest bursts, each with its own number" {
    var log: Log = .{};
    for (0..max_log + 10) |index| log.add(.{ .id = 0, .start_ms = @intCast(index), .khz = 433_920, .peak_dbm = -60, .duration_ms = 100 });
    try std.testing.expectEqual(max_log, log.count);
    try std.testing.expectEqual(max_log + 10, log.newest(0).id);
    try std.testing.expectEqual(11, log.newest(max_log - 1).id);
    try std.testing.expectEqual(null, log.indexOf(10));
    try std.testing.expectEqual(3, log.indexOf(max_log + 7).?);
}
