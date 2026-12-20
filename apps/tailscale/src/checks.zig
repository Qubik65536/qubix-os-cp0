//! Connection checks with "tailscale ping": reading one reply, keeping the last six checks of a
//! device, and the heights of their bars in the chart.

const std = @import("std");
const Path = @import("status.zig").Path;

pub const kept = 6;
/// A chart never stretches less than this over its full height, so that a few quick replies
/// don't look slow.
const smallest_scale_us = 20_000;

pub const Check = union(enum) {
    reply: struct { path: Path, us: u32 },
    no_reply,
};

/// The round-trip time in the unit "tailscale ping" wrote, in microseconds.
fn parseTime(text: []const u8) ?u32 {
    var end: usize = 0;
    while (end < text.len and (std.ascii.isDigit(text[end]) or text[end] == '.')) end += 1;
    const value = std.fmt.parseFloat(f64, text[0..end]) catch return null;
    const unit = text[end..];
    const scale: f64 = if (std.mem.startsWith(u8, unit, "ms"))
        1000
    else if (std.mem.startsWith(u8, unit, "us") or std.mem.startsWith(u8, unit, "\xc2\xb5s"))
        1
    else if (std.mem.startsWith(u8, unit, "s"))
        1_000_000
    else
        return null;
    return std.math.lossyCast(u32, @round(value * scale));
}

/// Reads the output of "tailscale ping --c 1". A reply reads like
/// "pong from nas (100.64.0.3) via DERP(fra) in 42ms", or "via 192.0.2.20:41641" when direct.
/// Anything else, such as a timeout, is no reply.
pub fn parsePing(output: []const u8) Check {
    var lines = std.mem.tokenizeAny(u8, output, "\r\n");
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "pong from ")) continue;
        const via = std.mem.indexOf(u8, line, ") via ") orelse continue;
        const in = std.mem.lastIndexOf(u8, line, " in ") orelse continue;
        if (in < via) continue;
        const route = line[via + 6 .. in];
        const us = parseTime(line[in + 4 ..]) orelse continue;
        return .{ .reply = .{ .path = if (std.mem.startsWith(u8, route, "DERP")) .relay else .direct, .us = us } };
    }
    return .no_reply;
}

/// The last checks of one device, oldest first.
pub const History = struct {
    checks: [kept]Check = undefined,
    count: usize = 0,

    pub fn add(self: *History, check: Check) void {
        if (self.count == kept) {
            std.mem.copyForwards(Check, self.checks[0 .. kept - 1], self.checks[1..]);
            self.count -= 1;
        }
        self.checks[self.count] = check;
        self.count += 1;
    }

    pub fn all(self: *const History) []const Check {
        return self.checks[0..self.count];
    }

    /// The newest check, or with a "back" of 1 the one before it.
    pub fn latest(self: *const History, back: usize) ?Check {
        if (back >= self.count) return null;
        return self.checks[self.count - 1 - back];
    }

    /// The time that fills the chart's height: the slowest reply, but at least 20 ms.
    pub fn scale(self: *const History) u32 {
        var most: u32 = smallest_scale_us;
        for (self.all()) |check| switch (check) {
            .reply => |reply| most = @max(most, reply.us),
            .no_reply => {},
        };
        return most;
    }
};

/// The height of a reply's bar in a chart "full" pixels high. A reply always shows.
pub fn barHeight(us: u32, scale: u32, full: i32) i32 {
    const height = @as(u64, us) * @as(u64, @intCast(full)) / @max(scale, 1);
    return std.math.clamp(@as(i32, @intCast(@min(height, @as(u64, @intCast(full))))), 2, full);
}

/// A time as people read it: "9 ms", "<1 ms", or seconds when it is slow.
pub fn writeTime(us: u32, buffer: []u8) []const u8 {
    if (us < 1000) return "<1 ms";
    if (us >= 10_000_000) return std.fmt.bufPrint(buffer, "{d} s", .{us / 1_000_000}) catch unreachable;
    return std.fmt.bufPrint(buffer, "{d} ms", .{(us + 500) / 1000}) catch unreachable;
}

test "replies through a relay and direct ones" {
    const relayed = parsePing("pong from nas (100.64.0.3) via DERP(fra) in 42ms\n");
    try std.testing.expectEqual(Path.relay, relayed.reply.path);
    try std.testing.expectEqual(42_000, relayed.reply.us);
    const direct = parsePing("pong from nas (100.64.0.3) via 192.0.2.20:41641 in 9ms\n");
    try std.testing.expectEqual(Path.direct, direct.reply.path);
    try std.testing.expectEqual(9_000, direct.reply.us);
    // An IPv6 path has colons and brackets of its own.
    const six = parsePing("pong from pi (100.64.0.4) via [2001:db8::4]:41641 in 1.5s");
    try std.testing.expectEqual(1_500_000, six.reply.us);
    try std.testing.expectEqual(400, parsePing("pong from a (100.64.0.1) via 192.0.2.1:1 in 0.4ms").reply.us);
    try std.testing.expectEqual(250, parsePing("pong from a (100.64.0.1) via 192.0.2.1:1 in 250\xc2\xb5s").reply.us);
}

test "anything but a pong is no reply" {
    try std.testing.expectEqual(Check.no_reply, parsePing("ping \"100.64.0.4\" timed out\n"));
    try std.testing.expectEqual(Check.no_reply, parsePing(""));
    try std.testing.expectEqual(Check.no_reply, parsePing("pong from a in ms\nlogged in 12 times\n"));
    try std.testing.expectEqual(Check.no_reply, parsePing("pong from a (100.64.0.1) via DERP(fra) in soon"));
}

test "the history keeps the last six checks, oldest first" {
    var history: History = .{};
    try std.testing.expectEqual(null, history.latest(0));
    for (1..9) |ms| history.add(.{ .reply = .{ .path = .direct, .us = @intCast(ms * 1000) } });
    try std.testing.expectEqual(kept, history.count);
    try std.testing.expectEqual(3000, history.checks[0].reply.us);
    try std.testing.expectEqual(8000, history.latest(0).?.reply.us);
    try std.testing.expectEqual(7000, history.latest(1).?.reply.us);
    try std.testing.expectEqual(null, history.latest(kept));
}

test "taller bars mean longer times" {
    var history: History = .{};
    history.add(.{ .reply = .{ .path = .relay, .us = 42_000 } });
    history.add(.no_reply);
    history.add(.{ .reply = .{ .path = .direct, .us = 9_000 } });
    try std.testing.expectEqual(42_000, history.scale());
    try std.testing.expectEqual(60, barHeight(42_000, history.scale(), 60));
    try std.testing.expect(barHeight(9_000, history.scale(), 60) < 60);
    try std.testing.expectEqual(2, barHeight(1, history.scale(), 60));
    // Quick replies alone are measured against 20 ms.
    var quick: History = .{};
    quick.add(.{ .reply = .{ .path = .direct, .us = 5_000 } });
    try std.testing.expectEqual(15, barHeight(5_000, quick.scale(), 60));
}

test "times read as people say them" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("<1 ms", writeTime(400, &buffer));
    try std.testing.expectEqualStrings("9 ms", writeTime(9_000, &buffer));
    try std.testing.expectEqualStrings("1500 ms", writeTime(1_500_000, &buffer));
    try std.testing.expectEqualStrings("12 s", writeTime(12_000_000, &buffer));
}
