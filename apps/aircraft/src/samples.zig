//! Invented aircraft for the emulator and the pictures, around the Royal Observatory in Greenwich. They
//! fly straight on or in circles, and are sent as the lines of a receiver, so everything after the
//! radio works as with real ones. Their call signs say that they are samples, and their addresses are
//! in a block that no country has.

const std = @import("std");
const kit = @import("kit");
const cpr = @import("cpr.zig");
const mode_s = @import("mode_s.zig");

const geo = kit.geo;

const Flight = struct {
    call_sign: []const u8,
    category: u3,
    /// Where it starts, from the observatory.
    bearing: f64,
    km: f64,
    track: f64,
    speed_kt: f64,
    altitude_ft: i32,
    climb_fpm: i32 = 0,
    /// Degrees a second to the right.
    turn: f64 = 0,
    is_on_ground: bool = false,
};

const flights = [_]Flight{
    .{ .call_sign = "SAMPLE01", .category = 5, .bearing = 285, .km = 62, .track = 82, .speed_kt = 465, .altitude_ft = 37000 },
    .{ .call_sign = "SAMPLE02", .category = 3, .bearing = 40, .km = 48, .track = 228, .speed_kt = 290, .altitude_ft = 11000, .climb_fpm = -1472 },
    .{ .call_sign = "SAMPLE03", .category = 3, .bearing = 170, .km = 35, .track = 140, .speed_kt = 340, .altitude_ft = 16000, .climb_fpm = 1984 },
    .{ .call_sign = "SAMPLE04", .category = 7, .bearing = 260, .km = 9, .track = 95, .speed_kt = 95, .altitude_ft = 1200, .turn = 1.5 },
    .{ .call_sign = "SAMPLE05", .category = 3, .bearing = 120, .km = 84, .track = 300, .speed_kt = 430, .altitude_ft = 33000 },
    .{ .call_sign = "SAMPLE06", .category = 1, .bearing = 330, .km = 24, .track = 200, .speed_kt = 105, .altitude_ft = 2300, .turn = -0.8 },
    .{ .call_sign = "SAMPLE07", .category = 4, .bearing = 10, .km = 92, .track = 175, .speed_kt = 480, .altitude_ft = 39000 },
    .{ .call_sign = "SAMPLE08", .category = 2, .bearing = 215, .km = 71, .track = 30, .speed_kt = 250, .altitude_ft = 21000, .climb_fpm = 512 },
    .{ .call_sign = "SAMPLE09", .category = 3, .bearing = 268, .km = 38, .track = 270, .speed_kt = 14, .altitude_ft = 0, .is_on_ground = true },
};

pub const first_address = 0xD00001;
/// How often each aircraft sends its position and velocity, and its call sign.
const position_ms = 500;
const call_sign_ms = 5000;
/// After this long the flights start again, before the first has left.
const again_ms = 8 * 60 * 1000;

fn put(data: *u56, comptime T: type, first: u6, value: T) void {
    data.* |= @as(u56, value) << @intCast(57 - @as(u7, first) - @bitSizeOf(T));
}

fn frameOf(address: u24, data: u56) mode_s.Frame {
    var frame: mode_s.Frame = undefined;
    frame[0] = 17 << 3 | 5;
    std.mem.writeInt(u24, frame[1..4], address, .big);
    std.mem.writeInt(u56, frame[4..11], data, .big);
    mode_s.seal(&frame);
    return frame;
}

fn callSign(flight: *const Flight, address: u24) mode_s.Frame {
    var data: u56 = 0;
    put(&data, u5, 1, 4);
    put(&data, u3, 6, flight.category);
    for (0..8) |index| {
        const letter = if (index < flight.call_sign.len) flight.call_sign[index] else ' ';
        put(&data, u6, @intCast(9 + 6 * index), @truncate(if (letter >= 'A') letter - 'A' + 1 else letter));
    }
    return frameOf(address, data);
}

fn position(place: geo.Place, flight: *const Flight, altitude_ft: f64, address: u24, is_odd: bool, track: f64) mode_s.Frame {
    const coordinates = cpr.encode(place, is_odd, flight.is_on_ground);
    var data: u56 = 0;
    if (flight.is_on_ground) {
        put(&data, u5, 1, 7);
        // From 2 kt on in steps of half a knot.
        put(&data, u7, 6, @intFromFloat(13 + (flight.speed_kt - 2) * 2));
        put(&data, u1, 13, 1);
        put(&data, u7, 14, @truncate(@as(u32, @intFromFloat(@round(track * 128 / 360)))));
    } else {
        put(&data, u5, 1, 11);
        const steps: u12 = @intFromFloat(@round((altitude_ft + 1000) / 25));
        put(&data, u12, 9, (steps & 0x7F0) << 1 | 0x10 | (steps & 0xF));
    }
    put(&data, u1, 22, @intFromBool(is_odd));
    put(&data, u17, 23, coordinates.latitude);
    put(&data, u17, 40, coordinates.longitude);
    return frameOf(address, data);
}

fn velocity(flight: *const Flight, address: u24, track: f64) mode_s.Frame {
    const angle = track * std.math.tau / 360;
    const east = @round(flight.speed_kt * @sin(angle));
    const north = @round(flight.speed_kt * @cos(angle));
    var data: u56 = 0;
    put(&data, u5, 1, 19);
    put(&data, u3, 6, 1);
    put(&data, u1, 14, @intFromBool(east < 0));
    put(&data, u10, 15, @intFromFloat(@abs(east) + 1));
    put(&data, u1, 25, @intFromBool(north < 0));
    put(&data, u10, 26, @intFromFloat(@abs(north) + 1));
    put(&data, u1, 37, @intFromBool(flight.climb_fpm < 0));
    put(&data, u9, 38, @intCast(@abs(flight.climb_fpm) / 64 + 1));
    return frameOf(address, data);
}

/// Where a flight is after some seconds, and its track.
fn along(flight: *const Flight, seconds: f64) struct { geo.Place, f64 } {
    const start = geo.moved(kit.place.sample, flight.bearing, flight.km);
    const speed = flight.speed_kt * 1.852 / 3600;
    if (flight.turn == 0) return .{ geo.moved(start, flight.track, speed * seconds), flight.track };
    // A circle: its centre is a quarter turn to the side of the track.
    const radius = speed / (@abs(flight.turn) * std.math.tau / 360);
    const side: f64 = if (flight.turn > 0) 90 else -90;
    const track = @mod(flight.track + flight.turn * seconds, 360);
    return .{ geo.moved(geo.moved(start, flight.track + side, radius), track - side, radius), track };
}

/// Sends the lines of all flights, as rtl_adsb writes them.
pub const Sender = struct {
    now_ms: u64 = 0,

    fn line(frame: mode_s.Frame, writer: *std.Io.Writer) !void {
        try writer.print("*{x};\r\n", .{&frame});
    }

    /// The lines of the next stretch of time. The buffer needs about 100 bytes for each 10 ms.
    pub fn send(self: *Sender, elapsed_ms: u32, writer: *std.Io.Writer) !void {
        const from = self.now_ms;
        self.now_ms += elapsed_ms;
        for (&flights, 0..) |*flight, index| {
            const address: u24 = @intCast(first_address + index);
            // They don't all send at once.
            const offset = index * 53;
            for (from..self.now_ms) |at| {
                const own = at + offset;
                if (own % position_ms != 0) continue;
                const place, const track = along(flight, @as(f64, @floatFromInt(at % again_ms)) / 1000);
                const climbed = @as(f64, @floatFromInt(flight.climb_fpm)) * @as(f64, @floatFromInt(at % again_ms)) / 60_000;
                const altitude = std.math.clamp(@as(f64, @floatFromInt(flight.altitude_ft)) + climbed, 0, 45000);
                try line(position(place, flight, altitude, address, own / position_ms % 2 == 1, track), writer);
                if (!flight.is_on_ground) try line(velocity(flight, address, track), writer);
                if (own % call_sign_ms == 0) try line(callSign(flight, address), writer);
            }
        }
    }
};

const Traffic = @import("traffic.zig").Traffic;
var test_traffic: Traffic = .{};
var test_lines: [64 * 1024]u8 = undefined;

test "the samples are real messages that say what the flights do" {
    var sender: Sender = .{};
    test_traffic = .{};
    for (0..60) |_| {
        var writer: std.Io.Writer = .fixed(&test_lines);
        try sender.send(100, &writer);
        var lines = std.mem.splitScalar(u8, writer.buffered(), '\n');
        while (lines.next()) |text| {
            const frame = mode_s.parseLine(text) orelse continue;
            test_traffic.take(mode_s.decode(&frame).?, kit.place.sample, @intCast(sender.now_ms));
        }
    }
    try std.testing.expectEqual(flights.len, test_traffic.count);
    for (&flights, first_address..) |*flight, address| {
        const aircraft = test_traffic.find(@intCast(address)).?;
        const place, const track = along(flight, 6);
        try std.testing.expect(geo.distanceKm(place, aircraft.place.?) < 0.3);
        try std.testing.expectEqualStrings(flight.call_sign, aircraft.call_sign.get());
        try std.testing.expectEqual(flight.category, aircraft.category);
        try std.testing.expectEqual(flight.is_on_ground, aircraft.is_on_ground);
        try std.testing.expectApproxEqAbs(flight.speed_kt, aircraft.speed_kt.?, 1);
        try std.testing.expectApproxEqAbs(track, aircraft.track.?, 3);
        if (flight.is_on_ground) continue;
        try std.testing.expectApproxEqAbs(@as(f64, @floatFromInt(flight.altitude_ft + @divTrunc(flight.climb_fpm, 10))), @as(f64, @floatFromInt(aircraft.altitude_ft.?)), 30);
        try std.testing.expectEqual(flight.climb_fpm, aircraft.climb_fpm.?);
    }
}
