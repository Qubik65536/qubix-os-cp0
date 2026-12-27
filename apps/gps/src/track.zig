//! A recorded track: its points in metres from the first one, and the trip's statistics.
//! A lost fix ends a segment and counts one gap. The gap adds nothing to the distance, the
//! moving time or the changes in elevation. A clock that is put right while recording does the
//! same, so that the times in each segment only go forward. A long track is thinned to fit its points, so it
//! keeps its whole shape in bounded memory.

const std = @import("std");

pub const max_points = 4096;
/// The most fixes between two kept ones, about a minute of them. Many short stretches fill the
/// points without being thinned out, and without a limit nothing would be left of the next long one.
const max_step = 64;
/// The longest time between two fixes of a segment. A receiver gives one every second, so more is its clock being set.
const longest_step_s = 600;
/// Metres per degree of latitude.
const metres_per_degree = 111_320.0;

/// Where a point is on the earth and when, as a GPX file keeps it.
pub const Fix = struct {
    latitude: f64,
    longitude: f64,
    altitude: ?f64,
    /// Seconds since 1970 in UTC, when the receiver has sent the date.
    utc_s: ?i64,
};

pub const Point = struct {
    east: f32,
    north: f32,
    /// The first point after a gap, which no line joins to the point before.
    starts_segment: bool,
};

const Last = struct { latitude: f64, longitude: f64, altitude: ?f64, seconds: f64, utc_s: ?i64 };

/// The seconds since the last fix, or null when the clock of the receiver was set in between. With only the
/// time of day, a time before the last one is tomorrow's, and too far away unless it was just before midnight.
fn elapsedSince(last: Last, seconds: f64, utc_s: ?i64) ?f64 {
    const elapsed: f64 = if (last.utc_s != null and utc_s != null)
        @floatFromInt(utc_s.? - last.utc_s.?)
    else if (seconds < last.seconds) seconds - last.seconds + 86_400 else seconds - last.seconds;
    return if (elapsed >= 0 and elapsed <= longest_step_s) elapsed else null;
}

pub const Track = struct {
    points: [max_points]Point = undefined,
    fixes: [max_points]Fix = undefined,
    count: usize = 0,
    /// One fix in this many is kept. It doubles each time the points fill up, up to a limit.
    step: usize = 1,
    /// Fixes since the last kept one.
    since_kept: usize = 0,
    /// The newest point is only held to end the track, until the next fix replaces it.
    held: bool = false,
    origin: ?struct { latitude: f64, longitude: f64 } = null,
    last: ?Last = null,
    distance: f64 = 0,
    /// Seconds between points of a segment.
    moving: f64 = 0,
    peak_kmh: f64 = 0,
    gain: f64 = 0,
    loss: f64 = 0,
    gaps: u32 = 0,

    pub fn averageKmh(self: *const Track) ?f64 {
        return if (self.moving > 0) self.distance / self.moving * 3.6 else null;
    }

    /// Metres east and north of the first point, the short way round where 180 degrees east
    /// meets 180 degrees west.
    fn local(self: *const Track, latitude: f64, longitude: f64) [2]f64 {
        const origin = self.origin.?;
        const degrees_east = @mod(longitude - origin.longitude + 180, 360) - 180;
        const east = degrees_east * metres_per_degree * @cos(origin.latitude * std.math.pi / 180);
        return .{ east, (latitude - origin.latitude) * metres_per_degree };
    }

    /// Keeps every second point. A dropped point that started a segment hands that on to the
    /// next one kept, so no line joins across a gap. Says whether the last point, which is
    /// dropped, started a segment.
    fn halve(self: *Track) bool {
        const dropped_last_start = self.points[self.count - 1].starts_segment;
        var kept: usize = 0;
        var index: usize = 0;
        while (index < self.count) : (index += 2) {
            self.points[kept] = self.points[index];
            self.fixes[kept] = self.fixes[index];
            if (index > 0 and self.points[index - 1].starts_segment) self.points[kept].starts_segment = true;
            kept += 1;
        }
        self.count = kept;
        // The last kept point is now one old step further back.
        self.since_kept += self.step;
        self.step = @min(self.step * 2, max_step);
        return dropped_last_start;
    }

    /// Stores a point. The first of a segment is always kept, and so is the newest, held
    /// until the next fix, so the track ends where it ended.
    fn store(self: *Track, point: Point, fix: Fix) void {
        var new = point;
        if (self.held and !new.starts_segment) self.count -= 1;
        self.held = false;
        if (self.count == max_points and self.halve()) new.starts_segment = true;
        self.points[self.count] = new;
        self.fixes[self.count] = fix;
        self.count += 1;
        self.since_kept += 1;
        if (new.starts_segment or self.since_kept >= self.step) {
            self.since_kept = 0;
        } else {
            self.held = true;
        }
    }

    /// The way stops here: count one gap, and start a new segment at the next point.
    pub fn lose(self: *Track) void {
        if (self.last == null) return;
        self.last = null;
        self.gaps += 1;
    }

    /// Adds a point with a fix. `seconds` is the time of day in seconds, from the receiver, and
    /// `utc_s` the whole time when the receiver has sent the date.
    pub fn add(self: *Track, latitude: f64, longitude: f64, altitude: ?f64, speed_kmh: ?f64, seconds: f64, utc_s: ?i64) void {
        if (self.origin == null) self.origin = .{ .latitude = latitude, .longitude = longitude };
        const here = self.local(latitude, longitude);
        const elapsed: f64 = if (self.last) |last| elapsedSince(last, seconds, utc_s) orelse blk: {
            self.lose();
            break :blk 0;
        } else 0;
        if (self.last) |last| {
            const before = self.local(last.latitude, last.longitude);
            self.distance += std.math.hypot(here[0] - before[0], here[1] - before[1]);
            self.moving += elapsed;
            if (altitude != null and last.altitude != null) {
                const change = altitude.? - last.altitude.?;
                if (change > 0) self.gain += change else self.loss -= change;
            }
        }
        if (speed_kmh) |speed| self.peak_kmh = @max(self.peak_kmh, speed);
        self.store(
            .{ .east = @floatCast(here[0]), .north = @floatCast(here[1]), .starts_segment = self.last == null },
            .{ .latitude = latitude, .longitude = longitude, .altitude = altitude, .utc_s = utc_s },
        );
        self.last = .{ .latitude = latitude, .longitude = longitude, .altitude = altitude, .seconds = seconds, .utc_s = utc_s };
    }
};

test "distance, moving time and average speed" {
    var track: Track = .{};
    track.add(0, 0, 100, 5, 0, null);
    track.add(0.001, 0, 103, 6, 60, null); // about 111 m north in a minute
    try std.testing.expectApproxEqAbs(111.32, track.distance, 0.01);
    try std.testing.expectApproxEqAbs(6.68, track.averageKmh().?, 0.01);
    try std.testing.expectEqual(6, track.peak_kmh);
    try std.testing.expectEqual(3, track.gain);
    try std.testing.expectEqual(2, track.count);
}

test "a gap adds no distance, time or elevation, and starts a segment" {
    var track: Track = .{};
    track.add(0, 0, 100, 5, 0, null);
    track.lose();
    track.lose(); // still the same gap
    track.add(0.01, 0, 90, 5, 600, null); // far away, ten minutes later
    try std.testing.expectEqual(1, track.gaps);
    try std.testing.expectEqual(0, track.distance);
    try std.testing.expectEqual(0, track.moving);
    try std.testing.expectEqual(0, track.loss);
    try std.testing.expect(track.points[1].starts_segment);
    track.add(0.01, 0.0001, 88, 5, 601, null);
    try std.testing.expectEqual(2, track.loss);
    try std.testing.expectApproxEqAbs(11.13, track.distance, 0.01);
}

test "a track that crosses 180 degrees counts the short way" {
    var track: Track = .{};
    track.add(0, 179.9999, null, null, 0, null);
    track.add(0, -179.9999, null, null, 10, null);
    try std.testing.expectApproxEqAbs(22.26, track.distance, 0.01);
    try std.testing.expectApproxEqAbs(22.26, track.points[1].east, 0.01);
}

test "a track that crosses midnight keeps counting" {
    var track: Track = .{};
    track.add(0, 0, null, null, 86_399, null);
    track.add(0, 0.0001, null, null, 1, null);
    try std.testing.expectEqual(2, track.moving);
    try std.testing.expectEqual(null, (Track{}).averageKmh());
}

test "a clock that is put right starts a segment, and adds no time" {
    const noon = 1_797_681_600;
    // The seconds after noon, then what they add up to and how many gaps there are.
    for ([_]struct { []const i64, f64, u32 }{
        .{ &.{ 0, 1, 2, 1, 2, 3 }, 4, 1 },
        .{ &.{ 0, 2, 1, 3 }, 4, 1 }, // one that came late
        .{ &.{ 0, 1, 1, 2 }, 2, 0 },
        .{ &.{ 0, 1, 7200, 7201 }, 2, 1 },
        .{ &.{ 7200, 7201, 0, 1 }, 2, 1 },
    }) |case| for ([_]bool{ true, false }) |is_dated| {
        var track: Track = .{};
        for (case[0], 0..) |second, index| track.add(@as(f64, @floatFromInt(index)) * 0.00001, 0, null, null, @floatFromInt(43_200 + second), if (is_dated) noon + second else null);
        try std.testing.expectEqual(case[1], track.moving);
        try std.testing.expectEqual(case[2], track.gaps);
        try std.testing.expectEqual(case[0].len, track.count);
        for (track.points[1..track.count], track.fixes[1..track.count], track.fixes[0 .. track.count - 1]) |point, fix, before| {
            if (is_dated and !point.starts_segment) try std.testing.expect(fix.utc_s.? >= before.utc_s.?);
        }
    };
}

test "a long track is thinned to fit, keeps its segments, and still counts every metre" {
    const track = try std.testing.allocator.create(Track);
    defer std.testing.allocator.destroy(track);
    track.* = .{};
    // Three hours at one fix a second, about 1.1 m north each, with a gap after two hours.
    const fixes = 3 * 3600;
    for (0..fixes) |second| {
        if (second == 2 * 3600) track.lose();
        track.add(@as(f64, @floatFromInt(second)) * 0.00001, 0, null, null, @floatFromInt(second), @intCast(second));
    }
    try std.testing.expect(track.count <= max_points and track.count > max_points / 4);
    try std.testing.expectEqual(0, track.fixes[0].utc_s.?);
    try std.testing.expectEqual(fixes - 1, track.fixes[track.count - 1].utc_s.?);
    // Two segments, the second from just after the gap.
    var starts: usize = 0;
    for (track.points[0..track.count], track.fixes[0..track.count]) |point, fix| {
        if (!point.starts_segment) continue;
        starts += 1;
        // Thinning may drop the first fix after the gap, but no more than one step of them.
        if (starts == 2) try std.testing.expect(fix.utc_s.? >= 2 * 3600 and fix.utc_s.? < 2 * 3600 + track.step);
    }
    try std.testing.expectEqual(2, starts);
    // The points stay in order, and spread over the whole time.
    for (track.fixes[1..track.count], 0..) |fix, index| try std.testing.expect(fix.utc_s.? > track.fixes[index].utc_s.?);
    try std.testing.expectApproxEqAbs((fixes - 2) * 1.1132, track.distance, 1);
}

test "a track of countless short stretches keeps room for the next one" {
    const track = try std.testing.allocator.create(Track);
    defer std.testing.allocator.destroy(track);
    track.* = .{};
    // More than the interval could double for without a limit: a fix now and then, for 38 hours.
    const stretches = 140_000;
    for (0..stretches) |index| {
        track.add(@as(f64, @floatFromInt(index % 1000)) * 0.00001, 0, null, null, @floatFromInt(index % 86_400), @intCast(index));
        track.lose();
    }
    try std.testing.expect(track.count <= max_points and track.count > max_points / 4);
    try std.testing.expectEqual(stretches, track.gaps);
    try std.testing.expectEqual(0, track.distance);
    try std.testing.expectEqual(stretches - 1, track.fixes[track.count - 1].utc_s.?);
    for (track.points[0..track.count]) |point| try std.testing.expect(point.starts_segment);
    // An hour with a fix each second still has its shape, and its first and last point.
    const start = track.fixes[track.count - 1].utc_s.? + 1;
    for (0..3600) |second| track.add(0.0001 * @as(f64, @floatFromInt(second)), 0, null, null, @floatFromInt(second), start + @as(i64, @intCast(second)));
    try std.testing.expectEqual(start + 3599, track.fixes[track.count - 1].utc_s.?);
    var kept: usize = 0;
    var starts: usize = 0;
    for (track.points[0..track.count], track.fixes[0..track.count]) |point, fix| {
        if (fix.utc_s.? < start) continue;
        kept += 1;
        if (point.starts_segment) starts += 1;
    }
    try std.testing.expect(kept >= 3600 / max_step);
    try std.testing.expectEqual(1, starts);
}
