//! GPX 1.1, the XML format that map and fitness programs read tracks from. A recorded track
//! is one trk, with a trkseg for each stretch with a fix and each point's position, altitude
//! and UTC time. Saved tracks go to ~/tracks, named by the local time the recording started.
//! Only the user can read them, as they show where someone lives and goes.
//!
//! A draft is the same file in the state folder of the app, for a track that isn't in ~/tracks yet.
//! What a crash, or a folder that couldn't be written, leaves there is moved by the next start.
//! The app that still needs a draft has it locked, and the lock ends with the program.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const tracks = @import("track.zig");

const Track = tracks.Track;

pub const folder_name = "tracks";
/// The user alone reads and writes a track.
const private: std.Io.File.Permissions = if (builtin.os.tag == .windows) .default_file else .fromMode(0o600);
/// Windows can't rename a file that is still open, and GPS has no receiver there.
const has_locks = builtin.os.tag != .windows;
/// The name of a track without the number of a second one.
const name_length = "track-20261219-120000.gpx".len;
const Name = [name_length]u8;
/// The longest name: up to 99 tracks can start in the same second.
pub const max_name = name_length + "-99".len;
/// The most drafts that one start moves. More than one is rare.
const max_drafts = 8;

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

/// The name of a track that started at this local time.
fn nameAt(started: kit.time.DateTime) Name {
    const t = started;
    var name: Name = undefined;
    _ = std.fmt.bufPrint(&name, "track-{d:0>4}{d:0>2}{d:0>2}-{d:0>2}{d:0>2}{d:0>2}.gpx", .{ t.year, t.month, t.day, t.hour, t.minute, t.second }) catch unreachable;
    return name;
}

/// Writes `subject` with `content` to a new file in ~/tracks and returns its name. A second one
/// with the same name gets a number.
fn saveWith(comptime content: anytype, io: std.Io, home: []const u8, wanted: *const Name, subject: anytype, name_buffer: *[48]u8) ![]const u8 {
    if (home.len == 0) return error.NoHomeFolder;
    var home_folder = try std.Io.Dir.cwd().openDir(io, home, .{});
    defer home_folder.close(io);
    try home_folder.createDirPath(io, folder_name);
    var folder = try home_folder.openDir(io, folder_name, .{});
    defer folder.close(io);
    for (1..100) |number| {
        const name = try numbered(wanted, number, name_buffer);
        const file = folder.createFile(io, name, .{ .exclusive = true, .permissions = private }) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
        // A file that stops part way, as on a full disk, is no track.
        errdefer folder.deleteFile(io, name) catch {};
        defer file.close(io);
        var buffer: [4096]u8 = undefined;
        var writer = file.writer(io, &buffer);
        content(&writer.interface, subject) catch return writer.err orelse error.WriteFailed;
        writer.interface.flush() catch return writer.err orelse error.WriteFailed;
        // The draft goes after this, so the track has to be on the disk.
        try file.sync(io);
        return name;
    }
    return error.PathAlreadyExists;
}

pub fn save(io: std.Io, home: []const u8, started: kit.time.DateTime, track: *const Track, name_buffer: *[48]u8) ![]const u8 {
    return saveWith(write, io, home, &nameAt(started), track, name_buffer);
}

/// The name of the `number`th track that started in the same second.
fn numbered(wanted: *const Name, number: usize, buffer: []u8) ![]const u8 {
    if (number == 1) return std.fmt.bufPrint(buffer, "{s}", .{wanted});
    return std.fmt.bufPrint(buffer, "{s}-{d}.gpx", .{ wanted[0 .. wanted.len - ".gpx".len], number });
}

/// The start time in the name of a draft, or null for a file that is no draft.
fn wantedOf(name: []const u8) ?Name {
    if (name.len < name_length or name.len > max_name) return null;
    const stem = name_length - ".gpx".len;
    if (!std.mem.endsWith(u8, name, ".gpx")) return null;
    for (name[0..stem], "track-00000000-000000") |character, wanted| {
        if (if (wanted == '0') !std.ascii.isDigit(character) else character != wanted) return null;
    }
    if (name.len > name_length) {
        const number = name[stem .. name.len - ".gpx".len];
        if (number.len < 2 or number[0] != '-' or std.mem.indexOfNone(u8, number[1..], "0123456789") != null) return null;
    }
    return (name[0..stem] ++ ".gpx").*;
}

/// The draft of one recording. Its name is its own: a clock that goes back can start two
/// recordings in the same second, and the first may still wait in its draft.
pub const Draft = struct {
    name: [max_name]u8 = undefined,
    /// 0 until the recording has a draft.
    length: usize = 0,
    /// The newest draft, open and locked, so that no other start takes it for one that a crash left.
    file: ?std.Io.File = null,

    /// Writes the track to the file `name`. Its first draft takes no name that is in use.
    fn writeTo(self: *Draft, io: std.Io, folder: std.Io.Dir, name: []const u8, track: *const Track) !void {
        const is_first = self.length == 0;
        // With a name of its own until it is whole, also the first one: linking would close it, and that ends its lock.
        var file = try folder.createFileAtomic(io, name, .{ .permissions = private, .replace = true });
        defer file.deinit(io);
        var buffer: [4096]u8 = undefined;
        var writer = file.file.writer(io, &buffer);
        write(&writer.interface, track) catch return writer.err orelse error.WriteFailed;
        writer.interface.flush() catch return writer.err orelse error.WriteFailed;
        try file.file.sync(io);
        // Before it gets its name, so that nobody sees it without its lock.
        if (has_locks) {
            _ = file.file.tryLock(io, .exclusive) catch false;
            file.file_open = false;
        }
        const whole = file.file;
        errdefer if (has_locks) whole.close(io);
        if (is_first) file.link(io) catch |err| switch (err) {
            // The file system can't do that in one step. `keep` has looked whether the name is free.
            error.OperationUnsupported => try file.replace(io),
            else => return err,
        } else try file.replace(io);
        self.letGo(io);
        if (has_locks) self.file = whole;
    }

    /// Ends the lock. A draft that is still there is moved by the next start.
    pub fn letGo(self: *Draft, io: std.Io) void {
        if (self.file) |file| file.close(io);
        self.file = null;
    }

    /// Keeps a track in the folder of the drafts, in place of its last draft once the new one is whole.
    pub fn keep(self: *Draft, io: std.Io, drafts: []const u8, started: kit.time.DateTime, track: *const Track) !void {
        var folder = try std.Io.Dir.cwd().createDirPathOpen(io, drafts, .{});
        defer folder.close(io);
        if (self.length > 0) return self.writeTo(io, folder, self.name[0..self.length], track);
        const wanted = nameAt(started);
        for (1..100) |number| {
            const name = try numbered(&wanted, number, &self.name);
            // A look first, as the track can have half a megabyte. Only the write decides.
            if (folder.access(io, name, .{})) continue else |_| {}
            self.writeTo(io, folder, name, track) catch |err| switch (err) {
                error.PathAlreadyExists => continue,
                else => return err,
            };
            self.length = name.len;
            return;
        }
        return error.PathAlreadyExists;
    }

    /// Deletes the draft of a track that is saved or discarded, and no other one.
    pub fn delete(self: *Draft, io: std.Io, drafts: []const u8) void {
        // The lock goes last, so that no other start saves the draft meanwhile.
        defer self.letGo(io);
        if (self.length == 0) return;
        defer self.length = 0;
        var folder = std.Io.Dir.cwd().openDir(io, drafts, .{}) catch return;
        defer folder.close(io);
        folder.deleteFile(io, self.name[0..self.length]) catch {};
    }
};

fn copyBytes(writer: *std.Io.Writer, draft: *std.Io.Reader) std.Io.Writer.Error!void {
    _ = draft.streamRemaining(writer) catch return error.WriteFailed;
}

/// What became of the drafts that an earlier run left.
pub const Recovered = struct {
    saved: usize = 0,
    /// Why one of them is still a draft.
    problem: ?anyerror = null,
};

/// Whether nobody needs the draft `name` any more, which is open as `draft`. It then is locked until it is closed.
fn isLeft(io: std.Io, folder: std.Io.Dir, name: []const u8, draft: std.Io.File) !bool {
    if (!has_locks) return true;
    if (!try draft.tryLock(io, .exclusive)) return false;
    // Whoever had the lock may have replaced or deleted the draft before letting go.
    const named = folder.statFile(io, name, .{ .follow_symlinks = false }) catch return false;
    return (try draft.stat(io)).inode == named.inode;
}

/// Moves the drafts that nobody needs any more to ~/tracks. One that can't go there stays a draft. The
/// name of the last one that was saved is at the start of the buffer.
pub fn recover(io: std.Io, drafts: []const u8, home: []const u8, name_buffer: *[48]u8) Recovered {
    var result: Recovered = .{};
    var folder = std.Io.Dir.cwd().openDir(io, drafts, .{ .iterate = true }) catch return result;
    defer folder.close(io);
    // Deleting while it looks could skip entries, so it collects them first.
    var names: [max_drafts][max_name]u8 = undefined;
    var lengths: [max_drafts]usize = undefined;
    var count: usize = 0;
    var entries = folder.iterate();
    while (entries.next(io) catch null) |entry| {
        if (count == names.len or wantedOf(entry.name) == null) continue;
        // Something else with such a name needs no place.
        if (entry.kind != .file and entry.kind != .unknown) continue;
        @memcpy(names[count][0..entry.name.len], entry.name);
        lengths[count] = entry.name.len;
        count += 1;
    }
    for (names[0..count], lengths[0..count]) |*buffer_of_name, length| {
        const name = buffer_of_name[0..length];
        const wanted = wantedOf(name).?;
        const draft = kit.paths.openFile(io, folder, name, .{ .follow_symlinks = false }) catch continue;
        defer draft.close(io);
        const is_left = isLeft(io, folder, name, draft) catch |err| {
            result.problem = err;
            continue;
        };
        if (!is_left) continue;
        // A draft that can't be deleted would become one more track at each start.
        if (has_locks) folder.access(io, ".", .{ .write = true }) catch {
            result.problem = error.DraftStays;
            continue;
        };
        var buffer: [4096]u8 = undefined;
        var reader = draft.reader(io, &buffer);
        _ = saveWith(copyBytes, io, home, &wanted, &reader.interface, name_buffer) catch |err| {
            result.problem = err;
            continue;
        };
        folder.deleteFile(io, name) catch {};
        result.saved += 1;
    }
    return result;
}

/// Why a track wasn't saved, in plain words for the notification.
pub fn reason(err: anyerror) []const u8 {
    return switch (err) {
        error.NoHomeFolder => "There is no home folder.",
        error.AccessDenied, error.PermissionDenied, error.ReadOnlyFileSystem => "~/tracks is read-only.",
        error.NoSpaceLeft, error.DiskQuota => "The disk is full.",
        error.PathAlreadyExists => "All its names are taken.",
        error.NotDir => "~/tracks is no folder.",
        error.DraftStays => "Its draft can't be deleted.",
        error.FileLocksUnsupported => "It is in ~/.local/state/qubix/gps.",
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
    // Nobody else may read where the user went.
    if (builtin.os.tag != .windows) try std.testing.expectEqual(0o600, (try home.dir.statFile(io, "tracks/track-20261219-130000.gpx", .{})).permissions.toMode() & 0o777);
}

test "a draft goes to the tracks at the next start, or stays a draft" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const home_path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var drafts_buffer: [1100]u8 = undefined;
    const drafts = try std.fmt.bufPrint(&drafts_buffer, "{s}/state/gps", .{home_path});
    var name_buffer: [48]u8 = undefined;
    try std.testing.expectEqual(Recovered{}, recover(io, drafts, home_path, &name_buffer));
    const started: kit.time.DateTime = .{ .year = 2026, .month = 12, .day = 19, .hour = 13, .minute = 0, .second = 0 };
    test_track = .{};
    test_track.add(0.0001, 0.0001, 120, 5, 43_200, null);
    var own: Draft = .{};
    try own.keep(io, drafts, started, &test_track);
    test_track.add(0.0002, 0.0001, 120, 5, 43_201, null);
    try own.keep(io, drafts, started, &test_track);
    own.letGo(io);
    const draft_path = "state/gps/track-20261219-130000.gpx";
    if (builtin.os.tag != .windows) try std.testing.expectEqual(0o600, (try home.dir.statFile(io, draft_path, .{})).permissions.toMode() & 0o777);
    // A file has the name of the folder, so there is nowhere to put the track.
    try home.dir.writeFile(io, .{ .sub_path = folder_name, .data = "mine" });
    const failed = recover(io, drafts, home_path, &name_buffer);
    try std.testing.expectEqual(0, failed.saved);
    try std.testing.expectEqualStrings("~/tracks is no folder.", reason(failed.problem.?));
    _ = try home.dir.statFile(io, draft_path, .{});
    try home.dir.deleteFile(io, folder_name);
    try std.testing.expectEqual(Recovered{ .saved = 1 }, recover(io, drafts, home_path, &name_buffer));
    var points: [8]ReadPoint = undefined;
    try std.testing.expectEqual(2, try readBack(try home.dir.readFile(io, "tracks/track-20261219-130000.gpx", &test_text), &points));
    try std.testing.expectError(error.FileNotFound, home.dir.statFile(io, draft_path, .{}));
    own = .{};
    try own.keep(io, drafts, started, &test_track);
    own.delete(io, drafts);
    try std.testing.expectEqual(Recovered{}, recover(io, drafts, home_path, &name_buffer));
}

test "two recordings of the same second have two drafts, and both become tracks" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const home_path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var drafts_buffer: [1100]u8 = undefined;
    const drafts = try std.fmt.bufPrint(&drafts_buffer, "{s}/state/gps", .{home_path});
    const started: kit.time.DateTime = .{ .year = 2026, .month = 12, .day = 19, .hour = 13, .minute = 0, .second = 0 };
    test_track = .{};
    test_track.add(0.0001, 0.0001, 120, 5, 43_200, null);
    test_track.add(0.0002, 0.0001, 120, 5, 43_201, null);
    var first: Draft = .{};
    try first.keep(io, drafts, started, &test_track);
    test_track = .{};
    test_track.add(0.0003, 0.0001, 120, 5, 43_200, null);
    var second: Draft = .{};
    try second.keep(io, drafts, started, &test_track);
    try second.keep(io, drafts, started, &test_track);
    var points: [8]ReadPoint = undefined;
    const first_path = "state/gps/track-20261219-130000.gpx";
    try std.testing.expectEqual(2, try readBack(try home.dir.readFile(io, first_path, &test_text), &points));
    try std.testing.expectEqual(1, try readBack(try home.dir.readFile(io, "state/gps/track-20261219-130000-2.gpx", &test_text), &points));
    // The second one goes, and the first stays.
    second.delete(io, drafts);
    _ = try home.dir.statFile(io, first_path, .{});
    second = .{};
    try second.keep(io, drafts, started, &test_track);
    try home.dir.writeFile(io, .{ .sub_path = "state/gps/track-of-another-kind-here.gpx", .data = "mine" });
    first.letGo(io);
    second.letGo(io);
    var name_buffer: [48]u8 = undefined;
    try std.testing.expectEqual(Recovered{ .saved = 2 }, recover(io, drafts, home_path, &name_buffer));
    var total: usize = 0;
    for ([_][]const u8{ "tracks/track-20261219-130000.gpx", "tracks/track-20261219-130000-2.gpx" }) |path| total += try readBack(try home.dir.readFile(io, path, &test_text), &points);
    try std.testing.expectEqual(3, total);
}

test "a draft that another GPS still writes is no crash" {
    if (!has_locks) return error.SkipZigTest;
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const home_path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var drafts_buffer: [1100]u8 = undefined;
    const drafts = try std.fmt.bufPrint(&drafts_buffer, "{s}/state/gps", .{home_path});
    const started: kit.time.DateTime = .{ .year = 2026, .month = 12, .day = 19, .hour = 13, .minute = 0, .second = 0 };
    const draft_path = "state/gps/track-20261219-130000.gpx";
    var name_buffer: [48]u8 = undefined;
    var live: Draft = .{};
    test_track = .{};
    // From its first draft on, and after each new one.
    for (0..3) |second| {
        test_track.add(0.0001, 0.0001, 120, 5, 43_200 + @as(f64, @floatFromInt(second)), null);
        try live.keep(io, drafts, started, &test_track);
        try std.testing.expectEqual(Recovered{}, recover(io, drafts, home_path, &name_buffer));
        _ = try home.dir.statFile(io, draft_path, .{});
    }
    // Another recording of the same second doesn't get its name either.
    var second: Draft = .{};
    try second.keep(io, drafts, started, &test_track);
    try std.testing.expectEqualStrings("track-20261219-130000-2.gpx", second.name[0..second.length]);
    live.delete(io, drafts);
    try std.testing.expectError(error.FileNotFound, home.dir.statFile(io, draft_path, .{}));
    try std.testing.expectEqual(Recovered{}, recover(io, drafts, home_path, &name_buffer));
    try std.testing.expectError(error.FileNotFound, home.dir.statFile(io, "tracks", .{}));
    // Its program is gone, and the lock with it.
    second.letGo(io);
    try std.testing.expectEqual(Recovered{ .saved = 1 }, recover(io, drafts, home_path, &name_buffer));
    try std.testing.expectEqual(Recovered{}, recover(io, drafts, home_path, &name_buffer));
}

test "a pipe with the name of a draft holds nothing up, and the drafts beside it are saved" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const home_path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var drafts_buffer: [1100]u8 = undefined;
    const drafts = try std.fmt.bufPrint(&drafts_buffer, "{s}/state", .{home_path});
    try home.dir.createDirPath(io, "state");
    // As many as one start saves drafts, so that they could take all the places.
    var paths: [max_drafts][1200]u8 = undefined;
    var names: [max_drafts][]const u8 = undefined;
    for (&paths, &names, 0..) |*path, *name, number| name.* = try std.fmt.bufPrint(path, "{s}/track-20261219-12000{d}.gpx", .{ drafts, number });
    var pipes: kit.paths.TestPipes = try .make(io, &names);
    try home.dir.symLink(io, "track-20261219-120000.gpx", "state/track-20261219-125959.gpx", .{});
    try home.dir.writeFile(io, .{ .sub_path = "state/track-20261219-130000.gpx", .data = "a track" });
    var name_buffer: [48]u8 = undefined;
    const recovered = recover(io, drafts, home_path, &name_buffer);
    try pipes.expectNoWait();
    try std.testing.expectEqual(Recovered{ .saved = 1 }, recovered);
    try std.testing.expectEqualStrings("a track", try home.dir.readFile(io, "tracks/track-20261219-130000.gpx", &test_text));
    try std.testing.expectEqual(.named_pipe, (try home.dir.statFile(io, "state/track-20261219-120000.gpx", .{})).kind);
}

test "a draft that can't be deleted isn't saved again at each start" {
    if (!has_locks) return error.SkipZigTest;
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const home_path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var drafts_buffer: [1100]u8 = undefined;
    const drafts = try std.fmt.bufPrint(&drafts_buffer, "{s}/state", .{home_path});
    try home.dir.createDirPath(io, "state");
    try home.dir.writeFile(io, .{ .sub_path = "state/track-20261219-130000.gpx", .data = "a track" });
    // Files of others in the same folder stay as they are.
    for ([_][]const u8{ "track-2026121x-130000.gpx", "track-20261219-130000-.gpx", "track-20261219-130000-x.gpx" }) |name| {
        try std.testing.expectEqual(null, wantedOf(name));
    }
    try home.dir.setFilePermissions(io, "state", @fromBackingInt(0o555), .{});
    defer home.dir.setFilePermissions(io, "state", .default_dir, .{}) catch {};
    // Root writes anyway, so the test means nothing there.
    if (home.dir.createFile(io, "state/probe", .{})) |probe| {
        probe.close(io);
        return error.SkipZigTest;
    } else |_| {}
    var name_buffer: [48]u8 = undefined;
    for (0..2) |_| {
        const stays = recover(io, drafts, home_path, &name_buffer);
        try std.testing.expectEqual(0, stays.saved);
        try std.testing.expectEqualStrings("Its draft can't be deleted.", reason(stays.problem.?));
    }
    try std.testing.expectError(error.FileNotFound, home.dir.statFile(io, "tracks", .{}));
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
    try std.testing.expectError(error.WriteFailed, saveWith(writeHalf, io, home_path, &nameAt(started), &test_track, &name_buffer));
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
