//! The aircraft that have been heard: what each last said, where it is and where it was. One that is
//! silent for a minute is gone.

const std = @import("std");
const kit = @import("kit");
const cpr = @import("cpr.zig");
const mode_s = @import("mode_s.zig");

const geo = kit.geo;

pub const max_aircraft = 128;
/// How long an aircraft stays after its last message.
pub const gone_ms = 60_000;
/// The two halves of a position belong together for this long. Aircraft on the ground move less.
const pair_ms = 10_000;
const surface_pair_ms = 25_000;
/// A place is near enough for the next message of a position for this long.
const place_ms = 60_000;
/// Faster than this no aircraft that sends ADS-B goes, in km a second. It is 3600 km/h.
const fastest = 1.0;
pub const trail_points = 24;
const trail_every_ms = 4000;

const Half = struct { coordinates: mode_s.Coordinates, at: i64, is_surface: bool };

pub const Aircraft = struct {
    address: u24,
    call_sign: kit.Text(8) = .{},
    set: u8 = 0,
    category: u3 = 0,
    altitude_ft: ?i32 = null,
    speed_kt: ?f32 = null,
    track: ?f32 = null,
    /// The speed is that through the air, and the track where the nose points.
    is_air_speed: bool = false,
    climb_fpm: ?i32 = null,
    is_on_ground: bool = false,
    place: ?geo.Place = null,
    /// When that was heard, and when anything was, on the clock of the app.
    place_at: i64 = 0,
    heard_at: i64,
    messages: u32 = 0,
    halves: [2]?Half = .{ null, null },
    /// Where it was, the newest last.
    trail: [trail_points]geo.Place = undefined,
    trail_count: usize = 0,
    trail_at: i64 = 0,

    /// The call sign, or the address while that isn't known.
    pub fn name(self: *const Aircraft, buffer: *[8]u8) []const u8 {
        if (self.call_sign.length > 0) return std.fmt.bufPrint(buffer, "{s}", .{self.call_sign.get()}) catch "";
        return std.fmt.bufPrint(buffer, "{X:0>6}", .{self.address}) catch "";
    }

    fn move(self: *Aircraft, place: geo.Place, now: i64) void {
        if (self.place) |last| {
            const seconds = @as(f64, @floatFromInt(now - self.place_at)) / 1000;
            if (geo.distanceKm(last, place) > 2 + fastest * seconds) {
                // One of the two places is wrong, and which one can't be told: start over.
                self.place = null;
                self.halves = .{ null, null };
                self.trail_count = 0;
                return;
            }
        }
        self.place = place;
        self.place_at = now;
        if (self.trail_count > 0 and now - self.trail_at < trail_every_ms) return;
        if (self.trail_count == trail_points) {
            std.mem.copyForwards(geo.Place, self.trail[0 .. trail_points - 1], self.trail[1..]);
            self.trail_count -= 1;
        }
        self.trail[self.trail_count] = place;
        self.trail_count += 1;
        self.trail_at = now;
    }

    fn locate(self: *Aircraft, coordinates: mode_s.Coordinates, is_surface: bool, here: ?geo.Place, now: i64) void {
        const which = @intFromBool(coordinates.is_odd);
        self.halves[which] = .{ .coordinates = coordinates, .at = now, .is_surface = is_surface };
        const known = if (now - self.place_at <= place_ms) self.place else null;
        if (known) |near| {
            if (cpr.local(coordinates, is_surface, near)) |place| self.move(place, now);
            return;
        }
        const even = self.halves[0] orelse return;
        const odd = self.halves[1] orelse return;
        if (even.is_surface != is_surface or odd.is_surface != is_surface) return;
        const limit: i64 = if (is_surface) surface_pair_ms else pair_ms;
        if (@abs(even.at - odd.at) > limit) return;
        // On the ground the pair fits several places, and the user is near one of them.
        self.place = null;
        if (cpr.global(even.coordinates, odd.coordinates, coordinates.is_odd, is_surface, here)) |place| self.move(place, now);
    }
};

pub const Traffic = struct {
    items: [max_aircraft]Aircraft = undefined,
    count: usize = 0,
    /// Messages with a right checksum.
    messages: u64 = 0,

    pub fn all(self: *const Traffic) []const Aircraft {
        return self.items[0..self.count];
    }

    pub fn find(self: *const Traffic, address: u24) ?*const Aircraft {
        for (self.items[0..self.count]) |*item| if (item.address == address) return item;
        return null;
    }

    fn entry(self: *Traffic, address: u24, now: i64) *Aircraft {
        for (self.items[0..self.count]) |*item| if (item.address == address) return item;
        var slot = self.count;
        if (slot == max_aircraft) {
            // Full: the one that was silent longest makes room.
            slot = 0;
            for (self.items, 0..) |item, index| if (item.heard_at < self.items[slot].heard_at) {
                slot = index;
            };
        } else self.count += 1;
        self.items[slot] = .{ .address = address, .heard_at = now };
        return &self.items[slot];
    }

    pub fn take(self: *Traffic, message: mode_s.Message, here: ?geo.Place, now: i64) void {
        self.messages += 1;
        const aircraft = self.entry(message.address, now);
        aircraft.heard_at = now;
        aircraft.messages +|= 1;
        switch (message.data) {
            .identification => |identification| {
                aircraft.call_sign = .init(std.mem.trim(u8, &identification.call_sign, " ?"));
                aircraft.set = identification.set;
                aircraft.category = identification.category;
            },
            .airborne => |airborne| {
                aircraft.is_on_ground = false;
                aircraft.altitude_ft = airborne.altitude_ft orelse aircraft.altitude_ft;
                aircraft.locate(airborne.coordinates, false, here, now);
            },
            .surface => |surface| {
                aircraft.is_on_ground = true;
                aircraft.is_air_speed = false;
                aircraft.altitude_ft = null;
                aircraft.climb_fpm = null;
                aircraft.speed_kt = surface.speed_kt;
                aircraft.track = surface.track orelse aircraft.track;
                aircraft.locate(surface.coordinates, true, here, now);
            },
            .velocity => |velocity| {
                aircraft.speed_kt = velocity.speed_kt;
                aircraft.track = velocity.track;
                aircraft.is_air_speed = velocity.is_air;
                aircraft.climb_fpm = velocity.climb_fpm;
            },
            .other => {},
        }
    }

    /// Takes out those that are gone. True when there were any.
    pub fn expire(self: *Traffic, now: i64) bool {
        var kept: usize = 0;
        for (0..self.count) |index| {
            if (now - self.items[index].heard_at > gone_ms) continue;
            if (kept != index) self.items[kept] = self.items[index];
            kept += 1;
        }
        defer self.count = kept;
        return kept != self.count;
    }
};

// Too large for the stack.
var test_traffic: Traffic = .{};

fn hear(line: []const u8, here: ?geo.Place, now: i64) void {
    test_traffic.take(mode_s.decode(&mode_s.parseLine(line).?).?, here, now);
}

test "a pair of messages gives the place, a single one doesn't, nor does an old pair" {
    const traffic = &test_traffic;
    traffic.* = .{};
    const even = "*8D40621D58C382D690C8AC2863A7;";
    const odd = "*8D40621D58C386435CC412692AD6;";
    hear(odd, null, 0);
    const aircraft = traffic.find(0x40621D).?;
    try std.testing.expectEqual(null, aircraft.place);
    try std.testing.expectEqual(38000, aircraft.altitude_ft.?);
    hear(even, null, pair_ms + 1);
    try std.testing.expectEqual(null, aircraft.place);
    hear(odd, null, pair_ms + 500);
    try std.testing.expectApproxEqAbs(52.2657, aircraft.place.?.latitude, 1e-3);
    // From then on one is enough. The published pair is 1 km apart, two seconds of flight.
    hear(even, null, pair_ms + 2500);
    try std.testing.expectApproxEqAbs(52.25720, aircraft.place.?.latitude, 1e-4);
    try std.testing.expectEqual(1, aircraft.trail_count);
    try std.testing.expectEqual(4, aircraft.messages);
}

test "a jump that no aircraft makes loses the place until the next pair" {
    const traffic = &test_traffic;
    traffic.* = .{};
    var aircraft: Aircraft = .{ .address = 1, .heard_at = 0 };
    const from = kit.place.sample;
    const far = geo.moved(from, 45, 120);
    aircraft.locate(cpr.encode(from, false, false), false, null, 0);
    aircraft.locate(cpr.encode(from, true, false), false, null, 500);
    try std.testing.expect(geo.distanceKm(from, aircraft.place.?) < 0.01);
    aircraft.locate(cpr.encode(far, false, false), false, null, 1000);
    try std.testing.expectEqual(null, aircraft.place);
    aircraft.locate(cpr.encode(far, false, false), false, null, 1500);
    aircraft.locate(cpr.encode(far, true, false), false, null, 2000);
    try std.testing.expect(geo.distanceKm(far, aircraft.place.?) < 0.01);
}

test "on the ground the place needs that of the user" {
    const traffic = &test_traffic;
    const even = "*8C4841753AAB238733C8CD4020B1;";
    const odd = "*8C4841753A8A35323FAEBDAC702D;";
    for ([_]?geo.Place{ null, .{ .latitude = 51.990, .longitude = 4.375 } }) |here| {
        traffic.* = .{};
        hear(even, here, 0);
        hear(odd, here, 1000);
        const aircraft = traffic.find(0x484175).?;
        try std.testing.expect(aircraft.is_on_ground);
        if (here == null) {
            try std.testing.expectEqual(null, aircraft.place);
        } else try std.testing.expectApproxEqAbs(52.32061, aircraft.place.?.latitude, 1e-4);
    }
}

test "a silent aircraft goes, and a full table makes room" {
    const traffic = &test_traffic;
    traffic.* = .{};
    var frame = mode_s.parseLine("*8D4840D6202CC371C32CE0576098;").?;
    for (0..max_aircraft + 1) |index| {
        std.mem.writeInt(u24, frame[1..4], @intCast(index + 1), .big);
        mode_s.seal(&frame);
        traffic.take(mode_s.decode(&frame).?, null, @intCast(index * 100));
    }
    try std.testing.expectEqual(max_aircraft, traffic.count);
    try std.testing.expectEqual(null, traffic.find(1));
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("KLM1023", traffic.find(2).?.name(&buffer));
    try std.testing.expect(!traffic.expire(gone_ms));
    try std.testing.expect(traffic.expire(gone_ms + 300));
    try std.testing.expectEqual(null, traffic.find(3));
    try std.testing.expect(traffic.find(4) != null);
}
