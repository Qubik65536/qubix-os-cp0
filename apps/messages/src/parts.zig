//! Long packets over Sub-GHz. The CC1101 has room for 61 bytes, and a text of a private channel is longer with its
//! lock, so it travels in parts:
//!
//!     C3 D1 00 00 00   id:1   index and count, 4 bits each   up to 54 bytes
//!
//! The first five bytes are those of a text in the public channel with the number zero, which no text has. So the
//! official app drops a part as damaged, and shows nothing of a private channel. Without that it would show the
//! bytes as a text. If one part is lost, all are, and the link sends the text again.

const std = @import("std");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");

pub const max_size = airtime.Fsk.max_packet;
const mark = [_]u8{ 0xC3, 0xD1, 0, 0, 0 };
const header = airtime.Fsk.part_header;
const room = max_size - header;
pub const max_count = std.math.divCeil(usize, frame.max_packet, room) catch unreachable;
/// The parts of a packet follow each other closely.
const longest_ms = 3000;

comptime {
    std.debug.assert(header == mark.len + 2);
}

pub fn countOf(length: usize) usize {
    return std.math.divCeil(usize, length, room) catch unreachable;
}

pub fn isPart(bytes: []const u8) bool {
    return bytes.len > header and std.mem.startsWith(u8, bytes, &mark);
}

/// Writes one part of a packet.
pub fn write(packet: []const u8, id: u8, index: usize, buffer: *[max_size]u8) []const u8 {
    const piece = packet[index * room .. @min(packet.len, (index + 1) * room)];
    buffer[0..mark.len].* = mark;
    buffer[mark.len] = id;
    buffer[mark.len + 1] = @intCast(index << 4 | countOf(packet.len));
    @memcpy(buffer[header..][0..piece.len], piece);
    return buffer[0 .. header + piece.len];
}

/// Puts the parts together again.
pub const Collector = struct {
    id: u8 = 0,
    count: usize = 0,
    /// One bit for each part that is there.
    present: u8 = 0,
    length: usize = 0,
    started_ms: u64 = 0,
    bytes: [max_count * room]u8 = undefined,

    /// Takes a part. Returns the packet when it is whole.
    pub fn take(self: *Collector, part: []const u8, now_ms: u64) ?[]const u8 {
        const id = part[mark.len];
        const index = part[mark.len + 1] >> 4;
        const count = part[mark.len + 1] & 0x0F;
        const piece = part[header..];
        // Only the last part may be short.
        if (count > max_count or index >= count or piece.len > room or (index + 1 < count and piece.len < room)) return null;
        if (self.present == 0 or id != self.id or count != self.count or now_ms - self.started_ms > longest_ms) {
            self.* = .{ .id = id, .count = count, .started_ms = now_ms };
        }
        @memcpy(self.bytes[index * room ..][0..piece.len], piece);
        self.present |= @as(u8, 1) << @intCast(index);
        if (index + 1 == count) self.length = index * room + piece.len;
        if (self.present != (@as(u16, 1) << @intCast(count)) - 1) return null;
        self.present = 0;
        return if (self.length <= frame.max_packet) self.bytes[0..self.length] else null;
    }
};

test "a packet of any length comes back from its parts, in any order" {
    var packet: [frame.max_packet]u8 = undefined;
    for (&packet, 0..) |*byte, index| byte.* = @truncate(index *% 7);
    for (1..packet.len + 1) |length| for ([_]bool{ false, true }) |is_reversed| {
        var collector: Collector = .{};
        const count = countOf(length);
        for (0..count) |step| {
            var buffer: [max_size]u8 = undefined;
            const part = write(packet[0..length], 9, if (is_reversed) count - 1 - step else step, &buffer);
            try std.testing.expect(isPart(part) and part.len <= max_size);
            // The official app takes it for a damaged text.
            try std.testing.expectEqual(null, @import("public.zig").decode(.sub_ghz, part));
            const whole = collector.take(part, step);
            if (step + 1 < count) try std.testing.expectEqual(null, whole) else try std.testing.expectEqualSlices(u8, packet[0..length], whole.?);
        }
    };
}

test "a lost part loses the packet, and parts of two packets don't mix" {
    const first: [100]u8 = @splat(1);
    const second: [100]u8 = @splat(2);
    var collector: Collector = .{};
    var buffer: [max_size]u8 = undefined;
    try std.testing.expectEqual(null, collector.take(write(&first, 1, 0, &buffer), 0));
    try std.testing.expectEqual(null, collector.take(write(&second, 2, 1, &buffer), 100));
    try std.testing.expectEqualSlices(u8, &second, collector.take(write(&second, 2, 0, &buffer), 200).?);
    // The number may come again much later.
    try std.testing.expectEqual(null, collector.take(write(&first, 1, 0, &buffer), 1000));
    try std.testing.expectEqual(null, collector.take(write(&second, 1, 1, &buffer), 9000));
    var prng: std.Random.DefaultPrng = .init(5);
    for (0..20000) |_| {
        var bytes: [max_size]u8 = undefined;
        prng.random().bytes(&bytes);
        bytes[0..mark.len].* = mark;
        _ = collector.take(bytes[0..prng.random().intRangeAtMost(usize, header + 1, max_size)], 9000);
    }
}
