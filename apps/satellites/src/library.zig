//! The satellites that the app knows: the elements that were fetched, a file of the user's own, or
//! samples. Files stay in ~/.local/share/qubix/satellites, so the app works without a network.

const std = @import("std");
const kit = @import("kit");
const elements = @import("elements.zig");
const sgp4 = @import("sgp4.zig");

/// Where a satellite's elements came from. The first three are groups of CelesTrak.
pub const Group = enum {
    visual,
    amateur,
    weather,
    own,

    pub const fetched = [_]Group{ .visual, .amateur, .weather };

    pub fn title(self: Group) []const u8 {
        return switch (self) {
            .visual => "Brightest",
            .amateur => "Amateur Radio",
            .weather => "Weather",
            .own => "Own File",
        };
    }

    pub fn fileName(self: Group) []const u8 {
        return switch (self) {
            .visual => "visual.csv",
            .amateur => "amateur.csv",
            .weather => "weather.csv",
            .own => "own.txt",
        };
    }
};

pub const max_satellites = 512;
/// The largest file of elements that is read: about 1500 satellites.
pub const max_file = 256 * 1024;

pub const Satellite = struct {
    name: elements.Name,
    number: u32,
    groups: std.EnumSet(Group),
    orbit: sgp4.Satellite,

    /// The two space stations, which outshine the stars.
    pub fn isStation(self: *const Satellite) bool {
        return self.number == 25544 or self.number == 48274;
    }

    /// Bright enough to be seen without binoculars: those of the group, and the stations from any file.
    pub fn isBright(self: *const Satellite) bool {
        return self.groups.contains(.visual) or self.isStation();
    }
};

pub const Library = struct {
    items: [max_satellites]Satellite = undefined,
    count: usize = 0,
    in_group: std.enums.EnumArray(Group, usize) = .initFill(0),
    /// The middle of the epochs of a group, in seconds since 1970.
    epoch: std.enums.EnumArray(Group, f64) = .initFill(0),
    /// Satellites that there was no room for.
    left_out: usize = 0,
    is_sample: bool = false,

    pub fn all(self: *const Library) []const Satellite {
        return self.items[0..self.count];
    }

    fn find(self: *Library, number: u32) ?*Satellite {
        for (self.items[0..self.count]) |*item| if (item.number == number) return item;
        return null;
    }

    pub fn put(self: *Library, entry: elements.Entry, group: Group) void {
        const count = self.in_group.getPtr(group);
        const orbit = sgp4.Satellite.init(entry.elements) catch return;
        if (self.find(entry.number)) |known| {
            known.groups.insert(group);
            // The newer elements are the better ones.
            if (entry.elements.epoch > known.orbit.elements.epoch) known.orbit = orbit;
        } else {
            if (self.count == self.items.len) {
                self.left_out += 1;
                return;
            }
            self.items[self.count] = .{ .name = entry.name, .number = entry.number, .groups = .initOne(group), .orbit = orbit };
            self.count += 1;
        }
        count.* += 1;
        const mean = self.epoch.getPtr(group);
        mean.* += (entry.elements.epoch - mean.*) / @as(f64, @floatFromInt(count.*));
    }

    /// Adds the satellites of a file, in either format. Says how many there were.
    pub fn add(self: *Library, text: []const u8, group: Group) usize {
        const before = self.in_group.get(group);
        var reader: elements.Reader = .init(text);
        while (reader.next()) |entry| self.put(entry, group);
        return self.in_group.get(group) - before;
    }

    /// The middle epoch of the oldest group, which is what the user should fetch again.
    pub fn oldestEpoch(self: *const Library) ?f64 {
        var oldest: ?f64 = null;
        for (std.enums.values(Group)) |group| {
            if (self.in_group.get(group) == 0) continue;
            oldest = @min(oldest orelse std.math.inf(f64), self.epoch.get(group));
        }
        return oldest;
    }
};

/// How many satellites a text has elements for, without keeping them.
pub fn countIn(text: []const u8) usize {
    var reader: elements.Reader = .init(text);
    var count: usize = 0;
    while (reader.next()) |entry| if (sgp4.Satellite.init(entry.elements)) |_| {
        count += 1;
    } else |_| {};
    return count;
}

var test_library: Library = .{};

test "a satellite in two groups is kept once, with the newer elements" {
    const header = "OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,EPHEMERIS_TYPE,CLASSIFICATION_TYPE,NORAD_CAT_ID,ELEMENT_SET_NO,REV_AT_EPOCH,BSTAR,MEAN_MOTION_DOT,MEAN_MOTION_DDOT\n";
    const old = "SAMPLE ONE,2026-001A,2026-12-20T00:00:00,15.5,.0005,51.6,120,80,279,0,U,900001,999,1,.2E-3,0,0\n";
    const new = "SAMPLE ONE,2026-001A,2026-12-22T00:00:00,15.5,.0005,51.6,110,80,279,0,U,900001,999,1,.2E-3,0,0\n" ++
        "SAMPLE TWO,2026-001B,2026-12-22T00:00:00,14.5,.0005,97,110,80,279,0,U,900002,999,1,.2E-3,0,0\n";
    const library = &test_library;
    library.* = .{};
    try std.testing.expectEqual(1, library.add(header ++ old, .visual));
    try std.testing.expectEqual(2, library.add(header ++ new, .amateur));
    try std.testing.expectEqual(2, library.count);
    const first = &library.all()[0];
    try std.testing.expect(first.groups.contains(.visual) and first.groups.contains(.amateur));
    try std.testing.expect(first.isBright() and !library.all()[1].isBright());
    try std.testing.expectEqual(1797897600, first.orbit.elements.epoch);
    try std.testing.expectEqual(1797897600 - 2 * 86400, library.oldestEpoch().?);
    try std.testing.expectEqual(2, countIn(header ++ new));
    try std.testing.expectEqual(0, countIn("<html>Too many requests</html>"));
}
