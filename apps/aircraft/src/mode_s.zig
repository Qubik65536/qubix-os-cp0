//! Decodes the messages that aircraft send on 1090 MHz: the extended squitters of Mode S, known as
//! ADS-B. Each has 112 bits: the format, the 24-bit address of the aircraft, 56 bits of data and a
//! checksum over all of it. Only messages with a right checksum count, and none is repaired: a
//! guessed bit can invent an aircraft.
//!
//! The formats are those of ICAO Doc 9871 and RTCA DO-260B, as "The 1090 Megahertz Riddle" by Junzi
//! Sun explains them. Its example messages are in the tests.

const std = @import("std");

pub const length = 14;
pub const Frame = [length]u8;

/// Half of a position. It takes one with is_odd and one without to know where on Earth it is.
pub const Coordinates = struct { is_odd: bool, latitude: u17, longitude: u17 };

pub const Identification = struct {
    /// Up to 8 letters and digits, with spaces after them.
    call_sign: [8]u8,
    /// The set, A to D, and the number in it, such as A3 for a large aircraft. 0 says nothing.
    set: u8,
    category: u3,
};

pub const Airborne = struct {
    coordinates: Coordinates,
    /// Of the pressure, as every aircraft reports it. Null when it isn't sent, or is that of GNSS.
    altitude_ft: ?i32,
};

pub const Surface = struct {
    coordinates: Coordinates,
    speed_kt: ?f32,
    track: ?f32,
};

pub const Velocity = struct {
    speed_kt: ?f32,
    /// Where it moves over the ground, or where its nose points when is_air says so.
    track: ?f32,
    /// Through the air and not over the ground: from an aircraft that doesn't know where it is.
    is_air: bool,
    climb_fpm: ?i32,
};

pub const Message = struct {
    address: u24,
    data: union(enum) {
        identification: Identification,
        airborne: Airborne,
        surface: Surface,
        velocity: Velocity,
        /// A kind that the app has no use for. The aircraft is there all the same.
        other,
    },
};

/// The remainder of a message for the generator of Mode S.
fn remainder(bytes: []const u8) u24 {
    const generator = 0xFFF409;
    var crc: u24 = 0;
    for (bytes) |byte| {
        crc ^= @as(u24, byte) << 16;
        for (0..8) |_| {
            const carry = crc & 0x800000 != 0;
            crc <<= 1;
            if (carry) crc ^= generator;
        }
    }
    return crc;
}

/// Puts the checksum at the end of a message, for samples.
pub fn seal(frame: *Frame) void {
    std.mem.writeInt(u24, frame[length - 3 ..], remainder(frame[0 .. length - 3]), .big);
}

fn isIntact(frame: *const Frame) bool {
    return remainder(frame[0 .. length - 3]) == std.mem.readInt(u24, frame[length - 3 ..], .big);
}

/// Bits of the 56 data bits, counted from 1 as the standard does.
fn field(comptime T: type, data: u56, first: u6) T {
    return @truncate(data >> @intCast(57 - @as(u7, first) - @bitSizeOf(T)));
}

/// The altitude of the older encoders, in steps of 100 ft, in the Gray code of Gillham. The bits are
/// C1 A1 C2 A2 C4 A4 B1 0 B2 D2 B4 D4.
fn gillham(code: u12) ?i32 {
    const bit = struct {
        fn at(value: u12, place: u4) u32 {
            return (value >> place) & 1;
        }
    }.at;
    const fives_gray = [_]u32{ bit(code, 2), bit(code, 0), bit(code, 10), bit(code, 8), bit(code, 6), bit(code, 5), bit(code, 3), bit(code, 1) };
    const ones_gray = [_]u32{ bit(code, 11), bit(code, 9), bit(code, 7) };
    var fives: u32 = 0;
    var last: u32 = 0;
    for (fives_gray) |gray| {
        last ^= gray;
        fives = fives << 1 | last;
    }
    var ones: u32 = 0;
    last = 0;
    for (ones_gray) |gray| {
        last ^= gray;
        ones = ones << 1 | last;
    }
    if (ones == 0 or ones == 5 or ones == 6) return null;
    if (ones == 7) ones = 5;
    if (fives % 2 == 1) ones = 6 - ones;
    return @as(i32, @intCast(fives * 500 + ones * 100)) - 1300;
}

fn altitude(code: u12) ?i32 {
    if (code == 0) return null;
    // The Q bit says that the rest counts steps of 25 ft.
    if (code & 0x10 == 0) return gillham(code);
    const steps: i32 = (code & 0xFE0) >> 1 | (code & 0xF);
    return steps * 25 - 1000;
}

/// Speeds on the ground, in steps that grow with the speed: the first code, its speed and the step.
fn surfaceSpeed(code: u7) ?f32 {
    const bands = [_][3]f32{ .{ 124, 175, 0 }, .{ 109, 100, 5 }, .{ 94, 70, 2 }, .{ 39, 15, 1 }, .{ 13, 2, 0.5 }, .{ 9, 1, 0.25 }, .{ 2, 0.125, 0.125 }, .{ 1, 0, 0 } };
    if (code > 124) return null;
    const value: f32 = @floatFromInt(code);
    for (bands) |band| if (value >= band[0]) return band[1] + (value - band[0]) * band[2];
    return null;
}

fn coordinatesOf(data: u56) Coordinates {
    return .{ .is_odd = field(u1, data, 22) == 1, .latitude = field(u17, data, 23), .longitude = field(u17, data, 40) };
}

fn velocityOf(data: u56) ?Velocity {
    const subtype = field(u3, data, 6);
    const climb_code = field(u9, data, 38);
    const climb: ?i32 = if (climb_code == 0) null else (@as(i32, climb_code) - 1) * @as(i32, if (field(u1, data, 37) == 1) -64 else 64);
    // Subtypes 2 and 4 are for faster than sound.
    const scale: f32 = switch (subtype) {
        1, 3 => 1,
        2, 4 => 4,
        else => return null,
    };
    if (subtype <= 2) {
        const east_code = field(u10, data, 15);
        const north_code = field(u10, data, 26);
        if (east_code == 0 or north_code == 0) return .{ .speed_kt = null, .track = null, .is_air = false, .climb_fpm = climb };
        const east = (@as(f32, @floatFromInt(east_code)) - 1) * scale * @as(f32, if (field(u1, data, 14) == 1) -1 else 1);
        const north = (@as(f32, @floatFromInt(north_code)) - 1) * scale * @as(f32, if (field(u1, data, 25) == 1) -1 else 1);
        return .{
            .speed_kt = @sqrt(east * east + north * north),
            .track = @mod(std.math.atan2(east, north) * 360 / std.math.tau, 360),
            .is_air = false,
            .climb_fpm = climb,
        };
    }
    const speed_code = field(u10, data, 26);
    return .{
        .speed_kt = if (speed_code == 0) null else (@as(f32, @floatFromInt(speed_code)) - 1) * scale,
        .track = if (field(u1, data, 14) == 1) @as(f32, @floatFromInt(field(u10, data, 15))) * 360 / 1024 else null,
        .is_air = true,
        .climb_fpm = climb,
    };
}

pub fn decode(frame: *const Frame) ?Message {
    // 17 comes from the transponder of an aircraft. 18 comes from other senders: with 0 and 1 the
    // same from a device without a transponder, and with 6 from a ground station that repeats it.
    // The others have addresses or positions of another kind.
    const format: u5 = @intCast(frame[0] >> 3);
    const variant: u3 = @truncate(frame[0]);
    if (format != 17 and !(format == 18 and (variant == 0 or variant == 1 or variant == 6))) return null;
    if (!isIntact(frame)) return null;
    const data = std.mem.readInt(u56, frame[4..11], .big);
    const type_code = field(u5, data, 1);
    return .{
        .address = std.mem.readInt(u24, frame[1..4], .big),
        .data = switch (type_code) {
            1...4 => identification: {
                const letters = "?ABCDEFGHIJKLMNOPQRSTUVWXYZ????? ???????????????0123456789??????";
                var name: [8]u8 = undefined;
                for (&name, 0..) |*letter, index| letter.* = letters[field(u6, data, @intCast(9 + 6 * index))];
                break :identification .{ .identification = .{ .call_sign = name, .set = 'A' + 4 - @as(u8, type_code), .category = field(u3, data, 6) } };
            },
            5...8 => .{ .surface = .{
                .coordinates = coordinatesOf(data),
                .speed_kt = surfaceSpeed(field(u7, data, 6)),
                .track = if (field(u1, data, 13) == 1) @as(f32, @floatFromInt(field(u7, data, 14))) * 360 / 128 else null,
            } },
            // From 20 on the altitude is that of GNSS, which the others can't be compared with.
            9...18, 20...22 => .{ .airborne = .{
                .coordinates = coordinatesOf(data),
                .altitude_ft = if (type_code < 19) altitude(field(u12, data, 9)) else null,
            } },
            19 => if (velocityOf(data)) |velocity| .{ .velocity = velocity } else .other,
            else => .other,
        },
    };
}

/// A line that receivers write for a message: *8D4840D6202CC371C32CE0576098; or the same after @ and
/// 12 digits of time. Null for a short message, which has no checksum of its own.
pub fn parseLine(line: []const u8) ?Frame {
    const text = std.mem.trim(u8, line, " \t\r\n;");
    if (text.len == 0) return null;
    const digits = switch (text[0]) {
        '*' => text[1..],
        '@' => if (text.len > 13) text[13..] else return null,
        else => return null,
    };
    if (digits.len != 2 * length) return null;
    var frame: Frame = undefined;
    _ = std.fmt.hexToBytes(&frame, digits) catch return null;
    return frame;
}

/// What the sets and numbers of a category stand for.
pub fn categoryName(set: u8, category: u3) ?[]const u8 {
    const a = [_]?[]const u8{ null, "Light", "Small", "Large", "Large, Strong Wake", "Heavy", "Fast", "Helicopter" };
    const b = [_]?[]const u8{ null, "Glider", "Balloon or Airship", "Parachutist", "Ultralight", null, "Drone", "Spacecraft" };
    const c = [_]?[]const u8{ null, "Emergency Vehicle", "Service Vehicle", "Obstacle", "Obstacles", "Obstacles", null, null };
    return switch (set) {
        'A' => a[category],
        'B' => b[category],
        'C' => c[category],
        else => null,
    };
}

fn decodeText(text: []const u8) !Message {
    return decode(&(parseLine(text) orelse return error.NoMessage)) orelse error.NoMessage;
}

test "an identification has the call sign and the category" {
    const message = try decodeText("*8D4840D6202CC371C32CE0576098;");
    try std.testing.expectEqual(0x4840D6, message.address);
    try std.testing.expectEqualStrings("KLM1023 ", &message.data.identification.call_sign);
    try std.testing.expectEqual('A', message.data.identification.set);
    try std.testing.expectEqual(0, message.data.identification.category);
}

test "an airborne position has the altitude and half of the place" {
    const even = try decodeText("*8D40621D58C382D690C8AC2863A7;");
    try std.testing.expectEqual(0x40621D, even.address);
    try std.testing.expectEqual(38000, even.data.airborne.altitude_ft.?);
    try std.testing.expectEqual(Coordinates{ .is_odd = false, .latitude = 93000, .longitude = 51372 }, even.data.airborne.coordinates);
    const odd = try decodeText("@0123456789AB8D40621D58C386435CC412692AD6;\r\n");
    try std.testing.expectEqual(Coordinates{ .is_odd = true, .latitude = 74158, .longitude = 50194 }, odd.data.airborne.coordinates);
}

test "a surface position has the speed and the track" {
    const message = try decodeText("*8C4841753A9A153237AEF0F275BE;");
    try std.testing.expectEqual(0x484175, message.address);
    try std.testing.expectEqual(17, message.data.surface.speed_kt.?);
    try std.testing.expectEqual(92.8125, message.data.surface.track.?);
}

test "a velocity is over the ground or through the air" {
    const ground = (try decodeText("*8D485020994409940838175B284F;")).data.velocity;
    try std.testing.expectApproxEqAbs(159.20, ground.speed_kt.?, 0.01);
    try std.testing.expectApproxEqAbs(182.88, ground.track.?, 0.01);
    try std.testing.expectEqual(-832, ground.climb_fpm.?);
    try std.testing.expect(!ground.is_air);
    const air = (try decodeText("*8DA05F219B06B6AF189400CBC33F;")).data.velocity;
    try std.testing.expectEqual(375, air.speed_kt.?);
    try std.testing.expectApproxEqAbs(243.98, air.track.?, 0.01);
    try std.testing.expectEqual(-2304, air.climb_fpm.?);
    try std.testing.expect(air.is_air);
}

test "a message with any one bit wrong is refused, and so is another format" {
    const good = parseLine("*8D40621D58C382D690C8AC2863A7;").?;
    for (0..8 * length) |bit| {
        var bad = good;
        bad[bit / 8] ^= @as(u8, 0x80) >> @intCast(bit % 8);
        try std.testing.expectEqual(null, decode(&bad));
    }
    // A traffic report of a ground station, with a right checksum.
    var report = good;
    report[0] = 18 << 3 | 2;
    seal(&report);
    try std.testing.expectEqual(null, decode(&report));
    report[0] = 18 << 3 | 1;
    seal(&report);
    try std.testing.expect(decode(&report) != null);
    for ([_][]const u8{ "", "*", "@1234", "*02E197B00179C3;", "8D40621D58C382D690C8AC2863A7", "*8D40621D58C382D690C8AC2863XY;", "Found 1 device(s):" }) |line| try std.testing.expectEqual(null, parseLine(line));
}

test "every step of the old altitude code changes one bit" {
    var codes: [1280]?u12 = @splat(null);
    for (0..4096) |value| {
        const code: u12 = @intCast(value);
        if (code & 0x10 != 0) continue;
        const feet = gillham(code) orelse continue;
        try std.testing.expect(@mod(feet, 100) == 0);
        const index: usize = @intCast(@divExact(feet + 1200, 100));
        try std.testing.expectEqual(null, codes[index]);
        codes[index] = code;
    }
    // From -1200 to 126700 ft, each once.
    for (codes[1..], codes[0 .. codes.len - 1]) |code, before| try std.testing.expectEqual(1, @popCount(code.? ^ before.?));
}

test "speeds on the ground follow the steps of the table" {
    try std.testing.expectEqual(null, surfaceSpeed(0));
    try std.testing.expectEqual(0, surfaceSpeed(1).?);
    try std.testing.expectEqual(1, surfaceSpeed(9).?);
    try std.testing.expectEqual(69, surfaceSpeed(93).?);
    try std.testing.expectEqual(170, surfaceSpeed(123).?);
    try std.testing.expectEqual(175, surfaceSpeed(124).?);
    try std.testing.expectEqual(null, surfaceSpeed(125));
}
