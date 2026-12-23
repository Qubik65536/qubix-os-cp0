//! A learned command: an NEC code, or the raw timings of any other protocol. It also says what
//! to send for a press, and again while the button is held.

const std = @import("std");
const nec = @import("nec.zig");
const timings = @import("timings.zig");

pub const default_carrier_hz = nec.carrier_hz;
/// Between the end of a raw frame and the start of the next while the button is held. Most
/// protocols that repeat the whole frame leave 25 to 45 ms.
pub const raw_gap_us = 40_000;

pub const Raw = struct {
    /// The receiver removes the carrier, so a learned command gets the usual 38 kHz.
    carrier_hz: u32 = default_carrier_hz,
    len: u16 = 0,
    /// Within a frame no timing reaches a gap, so 16 bits are enough.
    values: [timings.max_timings]u16 = undefined,

    pub fn fromTimings(frame: []const u32, carrier_hz: u32) Raw {
        var raw: Raw = .{ .carrier_hz = carrier_hz, .len = @intCast(@min(frame.len, timings.max_timings)) };
        for (raw.values[0..raw.len], frame[0..raw.len]) |*kept, value| kept.* = @intCast(@min(value, std.math.maxInt(u16)));
        return raw;
    }

    pub fn slice(self: *const Raw) []const u16 {
        return self.values[0..self.len];
    }
};

pub const Command = union(enum) {
    nec: nec.Code,
    raw: Raw,

    /// What a received frame teaches: NEC when it decodes, otherwise its timings. A repeat
    /// code or noise teaches nothing, so learning goes on.
    pub fn learn(received: []const u32) ?Command {
        if (nec.decode(received)) |decoded| return switch (decoded) {
            .code => |code| .{ .nec = code },
            .repeat => null,
        };
        // Only what a LIRC device can send again: odd, no empty timing, at most half a second.
        if (received.len < 7 or received.len % 2 == 0 or timings.duration(received) > timings.max_frame_us) return null;
        for (received) |value| if (value == 0 or value > std.math.maxInt(u16)) return null;
        return .{ .raw = .fromTimings(received, default_carrier_hz) };
    }

    pub fn carrierHz(self: *const Command) u32 {
        return switch (self.*) {
            .nec => nec.carrier_hz,
            .raw => |*raw| raw.carrier_hz,
        };
    }

    /// The frame for a press.
    pub fn frame(self: *const Command, out: *[timings.max_timings]u32) []const u32 {
        switch (self.*) {
            .nec => |code| return nec.encode(code, out[0..nec.frame_len]),
            .raw => |*raw| {
                for (out[0..raw.len], raw.slice()) |*value, kept| value.* = kept;
                return out[0..raw.len];
            },
        }
    }

    /// The frame sent each period while the button is held.
    pub fn repeatFrame(self: *const Command, out: *[timings.max_timings]u32) []const u32 {
        return switch (self.*) {
            .nec => &nec.repeat_frame,
            .raw => self.frame(out),
        };
    }

    /// From the start of one frame to the start of the next while the button is held.
    pub fn periodUs(self: *const Command) u64 {
        return switch (self.*) {
            .nec => nec.period_us,
            .raw => {
                var buffer: [timings.max_timings]u32 = undefined;
                return timings.duration(self.frame(&buffer)) + raw_gap_us;
            },
        };
    }

    /// Whether both send the same light.
    pub fn eql(self: *const Command, other: *const Command) bool {
        return switch (self.*) {
            .nec => |code| other.* == .nec and code.word() == other.nec.word(),
            .raw => |*raw| other.* == .raw and raw.carrier_hz == other.raw.carrier_hz and std.mem.eql(u16, raw.slice(), other.raw.slice()),
        };
    }

    /// A short name for the tile, such as "NEC" or "Raw".
    pub fn tag(self: *const Command) []const u8 {
        return switch (self.*) {
            .nec => "NEC",
            .raw => "Raw",
        };
    }

    /// What the command is, such as "NEC 10:03", "NEC 2D10:05" or "Raw 23 Timings".
    pub fn describe(self: *const Command, buffer: []u8) []const u8 {
        return switch (self.*) {
            .nec => |code| switch (code.kind()) {
                .nec => std.fmt.bufPrint(buffer, "NEC {X:0>2}:{X:0>2}", .{ code.address(), code.command() }),
                .necx => std.fmt.bufPrint(buffer, "NEC {X:0>4}:{X:0>2}", .{ code.address(), code.command() }),
                .nec32 => std.fmt.bufPrint(buffer, "NEC {X:0>8}", .{code.word()}),
            },
            .raw => |*raw| std.fmt.bufPrint(buffer, "Raw {d} Timings", .{raw.len}),
        } catch "";
    }
};

test "a frame teaches NEC, raw timings, or nothing" {
    var buffer: [nec.frame_len]u32 = undefined;
    const code: nec.Code = .standard(0x10, 0x03);
    try std.testing.expectEqual(code, Command.learn(nec.encode(code, &buffer)).?.nec);
    try std.testing.expectEqual(null, Command.learn(&nec.repeat_frame));
    try std.testing.expectEqual(null, Command.learn(&.{ 600, 600, 600 }));
    const sony = [_]u32{ 2400, 600, 1200, 600, 600, 600, 1200, 600, 600 };
    const learned = Command.learn(&sony).?;
    try std.testing.expectEqual(9, learned.raw.len);
    try std.testing.expectEqual(38_000, learned.carrierHz());
}

test "random timings never break the decoder, and what it learns can be sent" {
    var prng: std.Random.DefaultPrng = .init(0xdec0);
    const random = prng.random();
    var received: [timings.max_timings]u32 = undefined;
    var out: [timings.max_timings]u32 = undefined;
    var encoded: [nec.frame_len]u32 = undefined;
    for (0..30_000) |round| {
        const len = switch (round % 3) {
            // Near NEC: an encoded frame, damaged in places.
            0 => near: {
                @memcpy(received[0..nec.frame_len], nec.encode(.fromWord(random.int(u32)), &encoded));
                for (0..random.uintAtMost(usize, 3)) |_| received[random.uintLessThan(usize, nec.frame_len)] = random.uintAtMost(u32, 12_000);
                break :near nec.frame_len - random.uintAtMost(usize, 1) * 2;
            },
            1 => nec.repeat_frame.len,
            else => random.uintAtMost(usize, timings.max_timings),
        };
        if (round % 3 != 0) for (received[0..len]) |*value| {
            value.* = if (random.boolean()) random.uintAtMost(u32, 10_000) else random.int(u32);
        };
        const learned = Command.learn(received[0..len]) orelse continue;
        const sent = learned.frame(&out);
        try std.testing.expect(sent.len % 2 == 1 and sent.len <= timings.max_timings);
        try std.testing.expect(timings.duration(sent) <= timings.max_frame_us and std.mem.indexOfScalar(u32, sent, 0) == null);
        _ = learned.repeatFrame(&out);
        _ = learned.periodUs();
    }
}

test "held buttons repeat as their protocol does" {
    var out: [timings.max_timings]u32 = undefined;
    const pressed: Command = .{ .nec = .standard(0x10, 0x03) };
    try std.testing.expectEqual(nec.frame_len, pressed.frame(&out).len);
    try std.testing.expectEqualSlices(u32, &nec.repeat_frame, pressed.repeatFrame(&out));
    try std.testing.expectEqual(108_000, pressed.periodUs());
    const raw: Command = .{ .raw = .fromTimings(&.{ 2400, 600, 1200 }, 40_000) };
    try std.testing.expectEqualSlices(u32, &.{ 2400, 600, 1200 }, raw.repeatFrame(&out));
    try std.testing.expectEqual(4200 + raw_gap_us, raw.periodUs());
    var text: [32]u8 = undefined;
    try std.testing.expectEqualStrings("NEC 10:03", pressed.describe(&text));
    try std.testing.expectEqualStrings("NEC 2D10:05", (Command{ .nec = .extended(0x2D10, 5) }).describe(&text));
    try std.testing.expectEqualStrings("Raw 3 Timings", raw.describe(&text));
}
