//! A short packet as light: how a game for two sends its bytes over infrared.
//!
//!     leader    a pulse of 3600 us and a space of 1800 us, unlike the leader of any remote that the app knows
//!     bytes     length:1 payload checksum:2, each from its lowest bit
//!     bit       a pulse of 450 us, then a space of 450 us for 0 and of 1350 us for 1
//!     end       a pulse of 450 us
//!
//! There is no answer in it, and light gets lost easily: whoever sends has to send again. The checksum is CRC-16/CCITT.
//! It finds every single error of up to 16 bits in a row, so half a packet, or two that met, count as none.

const std = @import("std");
const timings = @import("timings.zig");

pub const carrier_hz = 38_000;
const leader_pulse_us = 3600;
const leader_space_us = 1800;
const unit_us = 450;
const one_space_us = 3 * unit_us;

pub const max_payload = 18;
/// The length and the checksum.
const around = 3;
const leader_len = 2;
pub const max_len = leader_len + (max_payload + around) * 16 + 1;

comptime {
    std.debug.assert(max_len <= timings.max_timings);
    // The longest packet, all ones. Linux refuses more than half a second.
    std.debug.assert(leader_pulse_us + leader_space_us + (max_payload + around) * 8 * (unit_us + one_space_us) + unit_us < timings.max_frame_us);
}

fn checksum(bytes: []const u8) u16 {
    var sum: u16 = 0xFFFF;
    for (bytes) |byte| {
        sum ^= @as(u16, byte) << 8;
        for (0..8) |_| sum = if (sum & 0x8000 != 0) sum << 1 ^ 0x1021 else sum << 1;
    }
    return sum;
}

/// The pulses and spaces of a packet, starting and ending with a pulse.
pub fn encode(payload: []const u8, out: *[max_len]u32) []const u32 {
    var bytes: [max_payload + around]u8 = undefined;
    bytes[0] = @intCast(payload.len);
    @memcpy(bytes[1..][0..payload.len], payload);
    const checked = 1 + payload.len;
    std.mem.writeInt(u16, bytes[checked..][0..2], checksum(bytes[0..checked]), .little);
    out[0] = leader_pulse_us;
    out[1] = leader_space_us;
    const count = (checked + 2) * 8;
    for (0..count) |bit| {
        const is_one = bytes[bit / 8] >> @intCast(bit % 8) & 1 == 1;
        out[leader_len + bit * 2] = unit_us;
        out[leader_len + bit * 2 + 1] = if (is_one) one_space_us else unit_us;
    }
    out[leader_len + count * 2] = unit_us;
    return out[0 .. leader_len + count * 2 + 1];
}

/// Receivers make pulses longer and spaces shorter by up to about 150 us, or the other way round.
fn near(value: u32, nominal: u32) bool {
    const allowed = nominal / 8 + 150;
    return value + allowed >= nominal and value <= nominal + allowed;
}

/// The payload of a packet. Null for a remote, or when something is wrong with it.
pub fn decode(frame: []const u32, buffer: *[max_payload]u8) ?[]const u8 {
    if (frame.len < leader_len + (1 + around) * 16 + 1 or frame.len > max_len or (frame.len - leader_len - 1) % 16 != 0) return null;
    if (!near(frame[0], leader_pulse_us) or !near(frame[1], leader_space_us)) return null;
    var bytes: [max_payload + around]u8 = @splat(0);
    const count = (frame.len - leader_len - 1) / 16;
    for (0..count * 8) |bit| {
        // A pulse and its space together keep their length, whatever the receiver does to the border between them.
        const whole = frame[leader_len + bit * 2] + frame[leader_len + bit * 2 + 1];
        if (frame[leader_len + bit * 2] > 2 * unit_us) return null;
        if (near(whole, unit_us + one_space_us)) bytes[bit / 8] |= @as(u8, 1) << @intCast(bit % 8) else if (!near(whole, 2 * unit_us)) return null;
    }
    const payload_len = bytes[0];
    if (payload_len != count - around) return null;
    if (std.mem.readInt(u16, bytes[count - 2 ..][0..2], .little) != checksum(bytes[0 .. count - 2])) return null;
    @memcpy(buffer[0..payload_len], bytes[1..][0..payload_len]);
    return buffer[0..payload_len];
}

test "a packet comes back, also as a receiver bends it" {
    var frame: [max_len]u32 = undefined;
    var bent: [max_len]u32 = undefined;
    var payload: [max_payload]u8 = undefined;
    var prng: std.Random.DefaultPrng = .init(5);
    const random = prng.random();
    for (0..400) |_| {
        var bytes: [max_payload]u8 = undefined;
        random.bytes(&bytes);
        const sent = bytes[0..random.intRangeAtMost(usize, 1, max_payload)];
        const pulses = encode(sent, &frame);
        try std.testing.expect(pulses.len % 2 == 1);
        // Pulses become longer or shorter by the same, and the clocks differ by up to 2 %.
        const stretch = random.intRangeAtMost(i32, -120, 120);
        const drift = random.intRangeAtMost(i32, 980, 1020);
        for (pulses, bent[0..pulses.len], 0..) |value, *out, index| {
            const moved = @divTrunc(@as(i32, @intCast(value)) * drift, 1000) + if (index % 2 == 0) stretch else -stretch;
            out.* = @intCast(moved);
        }
        try std.testing.expectEqualSlices(u8, sent, decode(bent[0..pulses.len], &payload) orelse return error.TestUnexpectedResult);
    }
}

test "a damaged packet, half of one and a remote are none" {
    var frame: [max_len]u32 = undefined;
    var payload: [max_payload]u8 = undefined;
    const pulses = encode(&.{ 1, 2, 3, 4, 5, 6 }, &frame);
    const len = pulses.len;
    // Every single bit that turns over.
    for (0..(len - leader_len - 1) / 2) |bit| {
        const space = &frame[leader_len + bit * 2 + 1];
        const before = space.*;
        space.* = if (before == unit_us) one_space_us else unit_us;
        try std.testing.expectEqual(null, decode(frame[0..len], &payload));
        space.* = before;
    }
    for (0..len) |cut| try std.testing.expectEqual(null, decode(frame[0..cut], &payload));
    var remote: [@import("nec.zig").frame_len]u32 = undefined;
    try std.testing.expectEqual(null, decode(@import("nec.zig").encode(.standard(4, 8), &remote), &payload));
    var prng: std.Random.DefaultPrng = .init(6);
    for (0..2000) |_| {
        for (&frame) |*value| value.* = prng.random().uintLessThan(u32, 4000);
        try std.testing.expectEqual(null, decode(frame[0..len], &payload));
    }
}
