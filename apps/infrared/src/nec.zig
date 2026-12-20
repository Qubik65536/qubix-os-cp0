//! NEC, the infrared protocol of many TV and audio remotes: a 9 ms leader, 32 bits sent
//! least significant first, and a short repeat code while the button is held.
//!
//! A bit is a 560 us pulse followed by a space: 560 us for a 0 and 1690 us for a 1. The four
//! bytes are the address, its inverse, the command and its inverse. Extended NEC uses the
//! second byte for a 16-bit address. Some remotes use all 32 bits freely. A Code keeps the
//! four bytes as sent, so every form survives decoding and encoding unchanged.

const std = @import("std");

pub const carrier_hz = 38_000;
pub const leader_pulse_us = 9000;
pub const leader_space_us = 4500;
pub const repeat_space_us = 2250;
pub const bit_pulse_us = 560;
pub const zero_space_us = 560;
pub const one_space_us = 1690;
/// From the start of one frame to the start of the next, while a button is held.
pub const period_us = 108_000;

/// Leader pulse and space, 32 bits of pulse and space, and the final pulse.
pub const frame_len = 2 + 32 * 2 + 1;

/// Sent every period after the first frame, for as long as the button is held.
pub const repeat_frame = [_]u32{ leader_pulse_us, repeat_space_us, bit_pulse_us };

pub const Kind = enum { nec, necx, nec32 };

pub const Code = struct {
    /// In the order they are sent.
    bytes: [4]u8,

    pub fn standard(device: u8, button: u8) Code {
        return .{ .bytes = .{ device, ~device, button, ~button } };
    }

    pub fn extended(device: u16, button: u8) Code {
        return .{ .bytes = .{ @truncate(device), @truncate(device >> 8), button, ~button } };
    }

    /// 32 bits as sent: the first byte in the lowest bits.
    pub fn fromWord(value: u32) Code {
        return .{ .bytes = .{ @truncate(value), @truncate(value >> 8), @truncate(value >> 16), @truncate(value >> 24) } };
    }

    pub fn word(self: Code) u32 {
        return @as(u32, self.bytes[3]) << 24 | @as(u32, self.bytes[2]) << 16 | @as(u32, self.bytes[1]) << 8 | self.bytes[0];
    }

    pub fn kind(self: Code) Kind {
        if (self.bytes[3] != ~self.bytes[2]) return .nec32;
        if (self.bytes[1] != ~self.bytes[0]) return .necx;
        return .nec;
    }

    pub fn address(self: Code) u16 {
        return if (self.kind() == .nec) self.bytes[0] else @as(u16, self.bytes[1]) << 8 | self.bytes[0];
    }

    pub fn command(self: Code) u8 {
        return self.bytes[2];
    }
};

pub const Decoded = union(enum) {
    code: Code,
    /// The button is still held. It carries no code of its own.
    repeat,
};

/// The frame of a code, in microseconds: pulses at even places, spaces at odd ones.
pub fn encode(code: Code, out: *[frame_len]u32) []const u32 {
    out[0] = leader_pulse_us;
    out[1] = leader_space_us;
    for (0..32) |bit| {
        const one = (code.bytes[bit / 8] >> @intCast(bit % 8)) & 1 == 1;
        out[2 + bit * 2] = bit_pulse_us;
        out[3 + bit * 2] = if (one) one_space_us else zero_space_us;
    }
    out[frame_len - 1] = bit_pulse_us;
    return out;
}

/// Receivers stretch pulses and shorten spaces by up to about 100 us, and remotes drift by a
/// few per cent. A quarter of the length plus 100 us takes both, and still keeps the repeat
/// space (2250 us) apart from the leader space (4500 us).
fn near(value: u32, nominal: u32) bool {
    const allowed = nominal / 4 + 100;
    return value + allowed >= nominal and value <= nominal + allowed;
}

/// Reads a frame whose pulses are at even places. Anything that isn't NEC gives null.
pub fn decode(timings: []const u32) ?Decoded {
    if (timings.len < 3 or !near(timings[0], leader_pulse_us)) return null;
    if (timings.len == repeat_frame.len) {
        if (near(timings[1], repeat_space_us) and near(timings[2], bit_pulse_us)) return .repeat;
        return null;
    }
    if (timings.len != frame_len or !near(timings[1], leader_space_us)) return null;
    var bytes: [4]u8 = .{ 0, 0, 0, 0 };
    for (0..32) |bit| {
        if (!near(timings[2 + bit * 2], bit_pulse_us)) return null;
        const space = timings[3 + bit * 2];
        if (near(space, one_space_us)) {
            bytes[bit / 8] |= @as(u8, 1) << @intCast(bit % 8);
        } else if (!near(space, zero_space_us)) return null;
    }
    if (!near(timings[frame_len - 1], bit_pulse_us)) return null;
    return .{ .code = .{ .bytes = bytes } };
}

/// A random change of up to the given microseconds either way, as a real receiver gives.
fn jitter(random: std.Random, value: u32, most: u32) u32 {
    return value - most + random.uintAtMost(u32, 2 * most);
}

test "the three forms of a code are told apart" {
    try std.testing.expectEqual(Kind.nec, Code.standard(0x10, 0x03).kind());
    try std.testing.expectEqual(0x10, Code.standard(0x10, 0x03).address());
    const extended = Code.extended(0x2D10, 0x05);
    try std.testing.expectEqual(Kind.necx, extended.kind());
    try std.testing.expectEqual(0x2D10, extended.address());
    try std.testing.expectEqual(0x05, extended.command());
    const free = Code.fromWord(0xA1B2C3D4);
    try std.testing.expectEqual(Kind.nec32, free.kind());
    try std.testing.expectEqual(0xD4, free.bytes[0]);
    try std.testing.expectEqual(0xA1B2C3D4, free.word());
}

test "a frame has the leader, 32 bits and the final pulse" {
    var buffer: [frame_len]u32 = undefined;
    const frame = encode(.standard(0x00, 0xFF), &buffer);
    try std.testing.expectEqual(67, frame.len);
    try std.testing.expectEqualSlices(u32, &.{ 9000, 4500, 560, 560 }, frame[0..4]);
    // Command 0xFF: the bits of the third byte are ones.
    try std.testing.expectEqual(one_space_us, frame[3 + 16 * 2]);
    try std.testing.expectEqual(zero_space_us, frame[3 + 24 * 2]);
    try std.testing.expectEqual(560, frame[66]);
}

test "codes survive encoding, receiver jitter and decoding" {
    var prng: std.Random.DefaultPrng = .init(0x1ec);
    const random = prng.random();
    var buffer: [frame_len]u32 = undefined;
    for (0..2000) |_| {
        const code: Code = switch (random.uintLessThan(u8, 3)) {
            0 => .standard(random.int(u8), random.int(u8)),
            1 => .extended(random.int(u16), random.int(u8)),
            else => .fromWord(random.int(u32)),
        };
        _ = encode(code, &buffer);
        for (&buffer, 0..) |*value, index| {
            // Pulses come out longer from a receiver, spaces shorter.
            const shift: u32 = if (index % 2 == 0) 80 else 0;
            value.* = jitter(random, value.* + shift, value.* / 10);
        }
        const decoded = decode(&buffer) orelse return error.NotDecoded;
        try std.testing.expectEqual(code, decoded.code);
    }
}

test "the repeat code, and frames that are not NEC" {
    try std.testing.expectEqual(Decoded.repeat, decode(&.{ 9100, 2200, 600 }).?);
    try std.testing.expectEqual(null, decode(&.{ 9100, 4500, 600 }));
    try std.testing.expectEqual(null, decode(&.{ 2400, 600, 1200 }));
    var buffer: [frame_len]u32 = undefined;
    const frame = encode(.standard(1, 2), &buffer);
    try std.testing.expectEqual(null, decode(frame[0 .. frame_len - 2]));
    buffer[10] = 3000; // a space that is neither 0 nor 1
    try std.testing.expectEqual(null, decode(&buffer));
    // Outside the tolerance, both ways.
    try std.testing.expect(!near(400, 1690) and !near(2300, 1690) and near(1300, 1690));
}
