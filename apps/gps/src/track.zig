//! A recorded track: its points in metres from the first one, and the trip's statistics.
//! A lost fix ends a segment and counts one gap. The gap adds nothing to the distance, the
//! moving time or the changes in elevation.

const std = @import("std");

pub const max_points = 4096;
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

const Last = struct { latitude: f64, longitude: f64, altitude: ?f64, seconds: f64 };

pub const Track = struct {
    points: [max_points]Point = undefined,
    fixes: [max_points]Fix = undefined,
    count: usize = 0,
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

    /// Metres east and north of the first point.
    fn local(self: *const Track, latitude: f64, longitude: f64) [2]f64 {
        const origin = self.origin.?;
        const east = (longitude - origin.longitude) * metres_per_degree * @cos(origin.latitude * std.math.pi / 180);
        return .{ east, (latitude - origin.latitude) * metres_per_degree };
    }

    /// Adds a point with a fix. `seconds` is the time of day in seconds, from the receiver, and
    /// `utc_s` the whole time when the receiver has sent the date.
    pub fn add(self: *Track, latitude: f64, longitude: f64, altitude: ?f64, speed_kmh: ?f64, seconds: f64, utc_s: ?i64) void {
        if (self.origin == null) self.origin = .{ .latitude = latitude, .longitude = longitude };
        const here = self.local(latitude, longitude);
        if (self.last) |last| {
            const before = self.local(last.latitude, last.longitude);
            self.distance += std.math.hypot(here[0] - before[0], here[1] - before[1]);
            var elapsed = seconds - last.seconds;
            if (elapsed < 0) elapsed += 86_400; // past midnight
            self.moving += elapsed;
            if (altitude != null and last.altitude != null) {
                const change = altitude.? - last.altitude.?;
                if (change > 0) self.gain += change else self.loss -= change;
            }
        }
        if (speed_kmh) |speed| self.peak_kmh = @max(self.peak_kmh, speed);
        if (self.count < max_points) {
            self.points[self.count] = .{ .east = @floatCast(here[0]), .north = @floatCast(here[1]), .starts_segment = self.last == null };
            self.fixes[self.count] = .{ .latitude = latitude, .longitude = longitude, .altitude = altitude, .utc_s = utc_s };
            self.count += 1;
        }
        self.last = .{ .latitude = latitude, .longitude = longitude, .altitude = altitude, .seconds = seconds };
    }

    /// The fix is gone: count one gap, and start a new segment at the next point.
    pub fn lose(self: *Track) void {
        if (self.last == null) return;
        self.last = null;
        self.gaps += 1;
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

test "a track that crosses midnight keeps counting" {
    var track: Track = .{};
    track.add(0, 0, null, null, 86_399, null);
    track.add(0, 0.0001, null, null, 1, null);
    try std.testing.expectEqual(2, track.moving);
    try std.testing.expectEqual(null, (Track{}).averageKmh());
}
