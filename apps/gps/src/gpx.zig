//! GPX 1.1, the XML format that map and fitness programs read tracks from. A recorded track
//! is one trk, with a trkseg for each stretch with a fix and each point's position, altitude
//! and UTC time. Saved tracks go to ~/tracks, named by the local time the recording started.

const std = @import("std");
const kit = @import("kit");
const tracks = @import("track.zig");

const Track = tracks.Track;

pub const folder_name = "tracks";

/// Days from Jan 1, 1970 to a date, for the dates receivers send.
fn daysFromCivil(year: i64, month: i64, day: i64) i64 {
    // March starts the year, so that February's leap day is its last.
    const shifted = if (month <= 2) year - 1 else year;
    const era = @divFloor(shifted, 400);
    const year_of_era = shifted - era * 400;
    const day_of_year = @divFloor(153 * (if (month > 2) month - 3 else month + 9) + 2, 5) + day - 1;
    const day_of_era = year_of_era * 365 + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100) + day_of_year;
    return era * 146_097 + day_of_era - 719_468;
}

/// Seconds since 1970 of a UTC date and time of day.
pub fn utcSeconds(date: [3]u16, time: [3]u8) i64 {
    const days = daysFromCivil(date[0], date[1], date[2]);
    return days * 86_400 + @as(i64, time[0]) * 3600 + @as(i64, time[1]) * 60 + time[2];
}

/// The whole file.
pub fn write(writer: *std.Io.Writer, track: *const Track) std.Io.Writer.Error!void {
    try writer.writeAll(
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<gpx version="1.1" creator="Qubix OS GPS" xmlns="http://www.topografix.com/GPX/1/1">
        \\  <trk>
        \\    <trkseg>
        \\
    );
    for (track.points[0..track.count], track.fixes[0..track.count], 0..) |point, fix, index| {
        if (point.starts_segment and index > 0) try writer.writeAll("    </trkseg>\n    <trkseg>\n");
        try writer.print("      <trkpt lat=\"{d:.7}\" lon=\"{d:.7}\">", .{ fix.latitude, fix.longitude });
        if (fix.altitude) |metres| try writer.print("<ele>{d:.1}</ele>", .{metres});
        if (fix.utc_s) |seconds| {
            const at: kit.time.DateTime = .fromSeconds(seconds);
            try writer.print("<time>{d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z</time>", .{ at.year, at.month, at.day, at.hour, at.minute, at.second });
        }
        try writer.writeAll("</trkpt>\n");
    }
    try writer.writeAll(
        \\    </trkseg>
        \\  </trk>
        \\</gpx>
        \\
    );
}

const Content = fn (*std.Io.Writer, *const Track) std.Io.Writer.Error!void;

/// Writes the track with `content` to a new file in ~/tracks and returns its name. Two in the
/// same second get a number.
fn saveWith(comptime content: Content, io: std.Io, home: []const u8, started: kit.time.DateTime, track: *const Track, name_buffer: *[48]u8) ![]const u8 {
    if (home.len == 0) return error.NoHomeFolder;
    var home_folder = try std.Io.Dir.cwd().openDir(io, home, .{});
    defer home_folder.close(io);
    try home_folder.createDirPath(io, folder_name);
    var folder = try home_folder.openDir(io, folder_name, .{});
    defer folder.close(io);
    const t = started;
    for (1..100) |number| {
        const name = if (number == 1)
            try std.fmt.bufPrint(name_buffer, "track-{d:0>4}{d:0>2}{d:0>2}-{d:0>2}{d:0>2}{d:0>2}.gpx", .{ t.year, t.month, t.day, t.hour, t.minute, t.second })
        else
            try std.fmt.bufPrint(name_buffer, "track-{d:0>4}{d:0>2}{d:0>2}-{d:0>2}{d:0>2}{d:0>2}-{d}.gpx", .{ t.year, t.month, t.day, t.hour, t.minute, t.second, number });
        const file = folder.createFile(io, name, .{ .exclusive = true }) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
        // A file that stops part way, as on a full disk, is no track.
        errdefer folder.deleteFile(io, name) catch {};
        defer file.close(io);
        var buffer: [4096]u8 = undefined;
        var writer = file.writer(io, &buffer);
        content(&writer.interface, track) catch return writer.err orelse error.WriteFailed;
        writer.interface.flush() catch return writer.err orelse error.WriteFailed;
        return name;
    }
    return error.PathAlreadyExists;
}

pub fn save(io: std.Io, home: []const u8, started: kit.time.DateTime, track: *const Track, name_buffer: *[48]u8) ![]const u8 {
    return saveWith(write, io, home, started, track, name_buffer);
}

/// Why a track wasn't saved, in plain words for the notification.
pub fn reason(err: anyerror) []const u8 {
    return switch (err) {
        error.NoHomeFolder => "There is no home folder.",
        error.AccessDenied, error.PermissionDenied, error.ReadOnlyFileSystem => "~/tracks is read-only.",
        error.NoSpaceLeft, error.DiskQuota => "The disk is full.",
        error.PathAlreadyExists => "All its names are taken.",
        else => "~/tracks can't be written.",
    };
}

// The tests read a file back as a map program would: its segments, and each point's
// attributes and elements.

const ReadPoint = struct { latitude: f64, longitude: f64, altitude: ?f64, time: ?[]const u8, segment: usize };

fn between(text: []const u8, start: []const u8, end: []const u8) ?[]const u8 {
    const from = (std.mem.indexOf(u8, text, start) orelse return null) + start.len;
    const to = std.mem.indexOfPos(u8, text, from, end) orelse return null;
    return text[from..to];
}

fn readBack(text: []const u8, out: []ReadPoint) !usize {
    if (!std.mem.startsWith(u8, text, "<?xml") or std.mem.indexOf(u8, text, "<gpx version=\"1.1\"") == null) return error.NotGpx;
    if (!std.mem.endsWith(u8, text, "</gpx>\n")) return error.Unfinished;
    var count: usize = 0;
    var segment: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (std.mem.indexOf(u8, line, "<trkseg>") != null) segment += 1;
        if (std.mem.indexOf(u8, line, "<trkpt ") == null) continue;
        out[count] = .{
            .latitude = try std.fmt.parseFloat(f64, between(line, "lat=\"", "\"") orelse return error.NoLatitude),
            .longitude = try std.fmt.parseFloat(f64, between(line, "lon=\"", "\"") orelse return error.NoLongitude),
            .altitude = if (between(line, "<ele>", "</ele>")) |value| try std.fmt.parseFloat(f64, value) else null,
            .time = between(line, "<time>", "</time>"),
            .segment = segment,
        };
        count += 1;
    }
    return count;
}

test "dates become seconds since 1970" {
    try std.testing.expectEqual(0, utcSeconds(.{ 1970, 1, 1 }, .{ 0, 0, 0 }));
    // Dec 19, 2026, 12:00 UTC, the day of the recorded walk.
    try std.testing.expectEqual(1_797_681_600, utcSeconds(.{ 2026, 12, 19 }, .{ 12, 0, 0 }));
    try std.testing.expectEqual(951_782_400, utcSeconds(.{ 2000, 2, 29 }, .{ 0, 0, 0 }));
}

var test_track: Track = .{};
var test_text: [64 * 1024]u8 = undefined;

test "a track with a gap is saved as GPX with two segments, and reads back" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const home_path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    test_track = .{};
    const noon = utcSeconds(.{ 2026, 12, 19 }, .{ 12, 0, 0 });
    test_track.add(0.0001, 0.0001, 120, 5, 43_200, noon);
    test_track.add(0.0002, -0.0001, null, 5, 43_201, noon + 1);
    test_track.lose();
    test_track.add(-0.0003, 0.0002, 118.5, 5, 43_210, null);
    var name_buffer: [48]u8 = undefined;
    const started: kit.time.DateTime = .{ .year = 2026, .month = 12, .day = 19, .hour = 13, .minute = 0, .second = 0 };
    const name = try save(io, home_path, started, &test_track, &name_buffer);
    try std.testing.expectEqualStrings("track-20261219-130000.gpx", name);
    var second_buffer: [48]u8 = undefined;
    try std.testing.expectEqualStrings("track-20261219-130000-2.gpx", try save(io, home_path, started, &test_track, &second_buffer));

    var path: [64]u8 = undefined;
    const text = try home.dir.readFile(io, try std.fmt.bufPrint(&path, "tracks/{s}", .{name}), &test_text);
    var points: [8]ReadPoint = undefined;
    const count = try readBack(text, &points);
    try std.testing.expectEqual(3, count);
    try std.testing.expectApproxEqAbs(0.0001, points[0].latitude, 1e-9);
    try std.testing.expectApproxEqAbs(-0.0001, points[1].longitude, 1e-9);
    try std.testing.expectEqual(120, points[0].altitude.?);
    try std.testing.expectEqual(null, points[1].altitude);
    try std.testing.expectEqualStrings("2026-12-19T12:00:00Z", points[0].time.?);
    try std.testing.expectEqualStrings("2026-12-19T12:00:01Z", points[1].time.?);
    try std.testing.expectEqual(null, points[2].time);
    try std.testing.expectEqual(1, points[1].segment);
    try std.testing.expectEqual(2, points[2].segment);
    try std.testing.expectError(error.NoHomeFolder, save(io, "", started, &test_track, &name_buffer));
}

fn writeHalf(writer: *std.Io.Writer, track: *const Track) std.Io.Writer.Error!void {
    _ = track;
    // More than the buffer, so part of it reaches the file.
    try writer.splatByteAll('x', 10_000);
    return error.WriteFailed;
}

test "a file that fails part way is removed, and the reasons are plain words" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const home_path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    test_track = .{};
    test_track.add(0.0001, 0.0001, 120, 5, 43_200, null);
    var name_buffer: [48]u8 = undefined;
    const started: kit.time.DateTime = .{ .year = 2026, .month = 12, .day = 19, .hour = 13, .minute = 0, .second = 0 };
    try std.testing.expectError(error.WriteFailed, saveWith(writeHalf, io, home_path, started, &test_track, &name_buffer));
    try std.testing.expectError(error.FileNotFound, home.dir.access(io, "tracks/track-20261219-130000.gpx", .{}));
    try std.testing.expectEqualStrings("The disk is full.", reason(error.NoSpaceLeft));
    try std.testing.expectEqualStrings("~/tracks is read-only.", reason(error.AccessDenied));
    try std.testing.expectEqualStrings("There is no home folder.", reason(error.NoHomeFolder));
}

var long_track: Track = .{};
var long_text: [1 << 20]u8 = undefined;
var long_points: [tracks.max_points]ReadPoint = undefined;

test "a track longer than the points it keeps is saved from its first fix to its last" {
    long_track = .{};
    const noon = utcSeconds(.{ 2026, 12, 19 }, .{ 12, 0, 0 });
    // Three hours at one fix a second: more than twice the points a track keeps.
    const fixes = 3 * 3600;
    for (0..fixes) |second| {
        const seconds: i64 = @intCast(second);
        long_track.add(@as(f64, @floatFromInt(second)) * 0.00001, 0, null, null, @floatFromInt(43_200 + second), noon + seconds);
    }
    var writer: std.Io.Writer = .fixed(&long_text);
    try write(&writer, &long_track);
    const count = try readBack(writer.buffered(), &long_points);
    try std.testing.expect(count > tracks.max_points / 4);
    try std.testing.expectEqualStrings("2026-12-19T12:00:00Z", long_points[0].time.?);
    try std.testing.expectEqualStrings("2026-12-19T14:59:59Z", long_points[count - 1].time.?);
    try std.testing.expectApproxEqAbs(0.10799, long_points[count - 1].latitude, 1e-7);
}
