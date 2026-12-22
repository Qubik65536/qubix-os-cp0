//! The places of the time zone database, for OS setup and Settings: each zone of Linux's zoneinfo, named
//! after its city, with its offset from UTC now.
//!
//! The list is zone.tab in /usr/share/zoneinfo, under QUBIX_LINUX_ROOT in tests: one zone of
//! the database on each line, after a country code and coordinates. UTC comes first. The offset
//! of a place is read from its zone file with the kit's time module, so summer time counts.

const std = @import("std");
const builtin = @import("builtin");
const time = @import("time.zig");

pub const max_places = 512;
/// zone.tab is about 19 KB.
const max_list = 32 * 1024;
const folder = "/usr/share/zoneinfo";

/// A place: the name people know, and the zone of the database, such as Europe/Paris.
pub const Place = struct {
    name: []const u8,
    zone: []const u8,

    /// A place matches where a word of its name, or its zone, starts with the text, as names
    /// match in Search.
    pub fn matches(self: Place, query: []const u8) bool {
        const wanted = std.mem.trim(u8, query, " ");
        if (wanted.len == 0) return true;
        if (std.ascii.startsWithIgnoreCase(self.zone, wanted)) return true;
        var words = std.mem.tokenizeScalar(u8, self.name, ' ');
        while (words.next()) |word| if (std.ascii.startsWithIgnoreCase(word, wanted)) return true;
        return false;
    }
};

/// The offset as UTC+1 or UTC+5:45.
pub fn printOffset(minutes: i16, buffer: *[16]u8) []const u8 {
    const size = @abs(minutes);
    const sign: u8 = if (minutes < 0) '-' else '+';
    if (size % 60 == 0) return std.fmt.bufPrint(buffer, "UTC{c}{d}", .{ sign, size / 60 }) catch unreachable;
    return std.fmt.bufPrint(buffer, "UTC{c}{d}:{d:0>2}", .{ sign, size / 60, size % 60 }) catch unreachable;
}

/// The city of a zone, as people write it: the last part, with spaces for underscores.
fn cityOf(zone: []const u8, buffer: []u8) []const u8 {
    const city = std.fs.path.basenamePosix(zone);
    const length = @min(city.len, buffer.len);
    for (city[0..length], buffer[0..length]) |character, *out| out.* = if (character == '_') ' ' else character;
    return buffer[0..length];
}

fn byName(_: void, a: Place, b: Place) bool {
    return std.ascii.lessThanIgnoreCase(a.name, b.name);
}

pub const Database = struct {
    io: std.Io,
    /// The folder of zone files, under the root of Linux.
    folder: []const u8,
    places: [max_places]Place = undefined,
    count: usize = 0,
    /// The text of zone.tab, which the zones point into.
    list: [max_list]u8 = undefined,
    /// The cities, with spaces.
    names: [max_list / 2]u8 = undefined,
    /// The moment for the offsets, in seconds since 1970 in UTC. Null for now.
    now: ?i64 = null,

    /// Reads the list of zones. Returns false when there is no database, and setup uses its
    /// samples.
    pub fn load(self: *Database, io: std.Io, root: []const u8, path_buffer: []u8) bool {
        self.io = io;
        self.folder = std.fmt.bufPrint(path_buffer, "{s}" ++ folder, .{root}) catch return false;
        var list_path: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const path = std.fmt.bufPrint(&list_path, "{s}/zone.tab", .{self.folder}) catch return false;
        const text = std.Io.Dir.cwd().readFile(io, path, &self.list) catch return false;
        self.parse(text);
        return self.count > 1;
    }

    /// Takes the zones of zone.tab, UTC first and the rest by name.
    pub fn parse(self: *Database, text: []const u8) void {
        self.places[0] = .{ .name = "UTC", .zone = "Etc/UTC" };
        self.count = 1;
        var used: usize = 0;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == '#' or self.count == max_places) continue;
            var columns = std.mem.tokenizeScalar(u8, line, '\t');
            _ = columns.next() orelse continue; // the country
            _ = columns.next() orelse continue; // the coordinates
            const zone = std.mem.trimEnd(u8, columns.next() orelse continue, "\r ");
            const name = cityOf(zone, self.names[used..]);
            if (name.len == 0) continue;
            used += name.len;
            self.places[self.count] = .{ .name = name, .zone = zone };
            self.count += 1;
        }
        std.mem.sort(Place, self.places[1..self.count], {}, byName);
    }

    pub fn all(self: *const Database) []const Place {
        return self.places[0..self.count];
    }

    /// The offset of a zone from UTC now, in minutes, from its file. Null when it can't be
    /// read.
    pub fn offsetMinutes(self: *const Database, zone: []const u8) ?i16 {
        // The browser catalogue has no files, and never a database.
        if (builtin.os.tag == .freestanding) return null;
        // Large, and used for one zone at a time.
        const parsed = struct {
            var zone_data: time.Zone = .{};
            var file: [16 * 1024]u8 = undefined;
        };
        var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buffer, "{s}/{s}", .{ self.folder, zone }) catch return null;
        const bytes = std.Io.Dir.cwd().readFile(self.io, path, &parsed.file) catch return null;
        parsed.zone_data = time.Zone.parse(bytes) catch return null;
        const now = self.now orelse std.Io.Clock.real.now(self.io).toSeconds();
        return @intCast(@divTrunc(parsed.zone_data.offsetAt(now), 60));
    }
};

test "zone.tab gives places named after their city, UTC first" {
    var database: Database = undefined;
    database.parse("# comment\n" ++
        "FR\t+4852+00220\tEurope/Paris\n" ++
        "AR\t-3436-05827\tAmerica/Argentina/Buenos_Aires\tBuenos Aires (BA, CF)\n" ++
        "NP\t+2743+08519\tAsia/Kathmandu\n");
    try std.testing.expectEqual(4, database.count);
    try std.testing.expectEqualStrings("UTC", database.places[0].name);
    try std.testing.expectEqualStrings("Buenos Aires", database.places[1].name);
    try std.testing.expectEqualStrings("America/Argentina/Buenos_Aires", database.places[1].zone);
    try std.testing.expectEqualStrings("Kathmandu", database.places[2].name);
    try std.testing.expectEqualStrings("Paris", database.places[3].name);
}

test "the database of this computer, where it has one, with the offset of a moment" {
    const io = std.testing.io;
    var database: Database = undefined;
    var path: [256]u8 = undefined;
    if (!database.load(io, "", &path)) return error.SkipZigTest;
    try std.testing.expect(database.count > 100);
    // Dec 20, 2026 and Jul 1, 2026: Paris in winter and in summer, Kathmandu all year.
    database.now = 1_797_768_420;
    try std.testing.expectEqual(60, database.offsetMinutes("Europe/Paris").?);
    try std.testing.expectEqual(345, database.offsetMinutes("Asia/Kathmandu").?);
    database.now = 1_782_864_000;
    try std.testing.expectEqual(120, database.offsetMinutes("Europe/Paris").?);
    try std.testing.expectEqual(null, database.offsetMinutes("Nowhere/Atlantis"));
    // Under another root there is none.
    try std.testing.expect(!database.load(io, "/no/such/root", &path));
}
