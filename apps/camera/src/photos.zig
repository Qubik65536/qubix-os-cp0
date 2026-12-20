//! The photos folder: ~/photos, or photos in QUBIX_HOME. Each photo is a PNG named by the time
//! it was taken, in UTC, such as photo-20261220-141502.png. A second photo in the same second
//! gets a number: photo-20261220-141502-2.png. A photo is written under its name and .part,
//! then renamed, so that a photo cut short never shows.

const std = @import("std");
const image = @import("image.zig");
const png = @import("png.zig");

pub const folder_name = "photos";
/// The newest photos that Gallery lists. Older ones stay in the folder and count.
pub const max_listed = 1000;
pub const max_name = 40;
const prefix = "photo-";
const suffix = ".png";

/// Room for the file of the largest photo.
pub const file_room = png.maxEncodedSize(2048, image.max_pixels / 2048);

/// What reading and writing photos needs. Too large for the stack: the app keeps one.
pub const Work = struct {
    encoder: png.Encoder = .{},
    decoder: png.Decoder = .{},
    file: [file_room]u8 = undefined,
};

pub const Time = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,

    pub fn fromMs(ms: i64) Time {
        const seconds: u64 = @intCast(@max(@divFloor(ms, 1000), 0));
        const epoch: std.time.epoch.EpochSeconds = .{ .secs = seconds };
        const year_day = epoch.getEpochDay().calculateYearDay();
        const month_day = year_day.calculateMonthDay();
        const day_seconds = epoch.getDaySeconds();
        return .{
            .year = year_day.year,
            .month = month_day.month.numeric(),
            .day = @as(u8, month_day.day_index) + 1,
            .hour = day_seconds.getHoursIntoDay(),
            .minute = day_seconds.getMinutesIntoHour(),
            .second = day_seconds.getSecondsIntoMinute(),
        };
    }
};

/// The name of the `number`th photo taken in the same second, counting from 1.
pub fn makeName(buffer: *[max_name]u8, time: Time, number: usize) []const u8 {
    const stamp = .{ time.year, time.month, time.day, time.hour, time.minute, time.second };
    if (number <= 1) return std.fmt.bufPrint(buffer, prefix ++ "{d:0>4}{d:0>2}{d:0>2}-{d:0>2}{d:0>2}{d:0>2}" ++ suffix, stamp) catch unreachable;
    return std.fmt.bufPrint(buffer, prefix ++ "{d:0>4}{d:0>2}{d:0>2}-{d:0>2}{d:0>2}{d:0>2}-{d}" ++ suffix, stamp ++ .{number}) catch unreachable;
}

pub fn isPhoto(name: []const u8) bool {
    return name.len <= max_name and name.len > prefix.len + suffix.len and
        std.mem.startsWith(u8, name, prefix) and std.mem.endsWith(u8, name, suffix);
}

/// A name without its number, and the number: 1 when there is none.
fn split(name: []const u8) struct { stem: []const u8, number: usize } {
    const stem = name[0 .. name.len - suffix.len];
    // photo-YYYYMMDD-HHMMSS is 21 characters; a number follows a dash after it.
    const stamp_length = prefix.len + 15;
    if (stem.len > stamp_length + 1 and stem[stamp_length] == '-') {
        if (std.fmt.parseInt(usize, stem[stamp_length + 1 ..], 10)) |number| return .{ .stem = stem[0..stamp_length], .number = number } else |_| {}
    }
    return .{ .stem = stem, .number = 1 };
}

/// Oldest first: by time, then by the number within the same second.
pub fn isOlder(a: []const u8, b: []const u8) bool {
    const first = split(a);
    const second = split(b);
    return switch (std.mem.order(u8, first.stem, second.stem)) {
        .lt => true,
        .gt => false,
        .eq => first.number < second.number,
    };
}

pub const Name = struct {
    bytes: [max_name]u8 = undefined,
    len: u8 = 0,

    pub fn init(text: []const u8) Name {
        var name: Name = .{ .len = @intCast(text.len) };
        @memcpy(name.bytes[0..text.len], text);
        return name;
    }

    pub fn slice(self: *const Name) []const u8 {
        return self.bytes[0..self.len];
    }
};

/// The photos in the folder, oldest first.
pub const List = struct {
    names: [max_listed]Name = undefined,
    count: usize = 0,
    /// All photos in the folder, listed or not.
    total: usize = 0,

    pub fn latest(self: *const List) ?[]const u8 {
        return if (self.count == 0) null else self.names[self.count - 1].slice();
    }

    /// Adds a name in order. When the list is full, the oldest one leaves it.
    pub fn add(self: *List, name: []const u8) void {
        if (!isPhoto(name)) return;
        self.total += 1;
        if (self.count == max_listed) {
            if (isOlder(name, self.names[0].slice())) return;
            std.mem.copyForwards(Name, self.names[0 .. self.count - 1], self.names[1..self.count]);
            self.count -= 1;
        }
        var at = self.count;
        while (at > 0 and isOlder(name, self.names[at - 1].slice())) : (at -= 1) self.names[at] = self.names[at - 1];
        self.names[at] = .init(name);
        self.count += 1;
    }

    /// Reads the folder in `home`. A folder that doesn't exist yet has no photos.
    pub fn read(self: *List, io: std.Io, home: []const u8) void {
        self.count = 0;
        self.total = 0;
        var home_folder = std.Io.Dir.cwd().openDir(io, home, .{}) catch return;
        defer home_folder.close(io);
        var folder = home_folder.openDir(io, folder_name, .{ .iterate = true }) catch return;
        defer folder.close(io);
        var entries = folder.iterate();
        while (entries.next(io) catch null) |entry| {
            if (entry.kind == .file) self.add(entry.name);
        }
    }
};

/// Saves part of a picture as a new photo in `home`, and returns its name in `name`.
pub fn save(io: std.Io, home: []const u8, now_ms: i64, picture: image.Image, area: image.Crop, work: *Work, name: *Name) !void {
    var home_folder = try std.Io.Dir.cwd().openDir(io, home, .{});
    defer home_folder.close(io);
    try home_folder.createDirPath(io, folder_name);
    var folder = try home_folder.openDir(io, folder_name, .{});
    defer folder.close(io);
    const bytes = try work.encoder.encode(picture, area, &work.file);
    const time: Time = .fromMs(now_ms);
    var buffer: [max_name]u8 = undefined;
    var part_buffer: [max_name + 5]u8 = undefined;
    for (1..100) |number| {
        const wanted = makeName(&buffer, time, number);
        if (folder.access(io, wanted, .{})) |_| continue else |err| switch (err) {
            error.FileNotFound => {},
            else => return err,
        }
        const part = std.fmt.bufPrint(&part_buffer, "{s}.part", .{wanted}) catch unreachable;
        errdefer folder.deleteFile(io, part) catch {};
        try folder.writeFile(io, .{ .sub_path = part, .data = bytes });
        try std.Io.Dir.rename(folder, part, folder, wanted, io);
        name.* = .init(wanted);
        return;
    }
    return error.PathAlreadyExists;
}

/// Reads a picture file at `path` and hands its rows to `sink`.
pub fn readPicture(io: std.Io, dir: std.Io.Dir, path: []const u8, work: *Work, sink: anytype) !void {
    const stat = try dir.statFile(io, path, .{});
    if (stat.size > work.file.len) return error.TooLarge;
    const bytes = try dir.readFile(io, path, &work.file);
    try work.decoder.decode(bytes, sink);
}

/// Reads a photo of the folder in `home`.
pub fn load(io: std.Io, home: []const u8, name: []const u8, work: *Work, sink: anytype) !void {
    var home_folder = try std.Io.Dir.cwd().openDir(io, home, .{});
    defer home_folder.close(io);
    var folder = try home_folder.openDir(io, folder_name, .{});
    defer folder.close(io);
    try readPicture(io, folder, name, work, sink);
}

test "names follow the time, and order by it and by their number" {
    var buffer: [max_name]u8 = undefined;
    const time: Time = .fromMs(1_797_776_102_000);
    try std.testing.expectEqual(Time{ .year = 2026, .month = 12, .day = 20, .hour = 14, .minute = 15, .second = 2 }, time);
    try std.testing.expectEqualStrings("photo-20261220-141502.png", makeName(&buffer, time, 1));
    try std.testing.expectEqualStrings("photo-20261220-141502-12.png", makeName(&buffer, time, 12));
    try std.testing.expect(isOlder("photo-20261220-141502.png", "photo-20261220-141502-2.png"));
    try std.testing.expect(isOlder("photo-20261220-141502-2.png", "photo-20261220-141502-10.png"));
    try std.testing.expect(isOlder("photo-20261220-141502-10.png", "photo-20261220-141503.png"));
    try std.testing.expect(!isOlder("photo-20261221-000000.png", "photo-20261220-235959-3.png"));
    try std.testing.expect(isPhoto("photo-20261220-141502.png"));
    try std.testing.expect(!isPhoto("photo-20261220-141502.png.part"));
    try std.testing.expect(!isPhoto("holiday.png"));
}

test "the list keeps the newest photos in order" {
    var list: List = .{};
    list.add("photo-20261220-141503.png");
    list.add("photo-20261220-141502-2.png");
    list.add("notes.txt");
    list.add("photo-20261220-141502.png");
    try std.testing.expectEqual(3, list.count);
    try std.testing.expectEqualStrings("photo-20261220-141502.png", list.names[0].slice());
    try std.testing.expectEqualStrings("photo-20261220-141503.png", list.latest().?);
}

var test_work: Work = .{};
var test_pixels: [40 * 30 * 3]u8 = undefined;

test "a photo is saved, listed and read back; two in one second get numbers" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    for (&test_pixels, 0..) |*byte, index| byte.* = @intCast(index % 251);
    const picture: image.Image = .{ .width = 40, .height = 30, .rgb = &test_pixels };
    var names: [2]Name = undefined;
    try save(io, path, 1_797_776_102_000, picture, .{ .x = 0, .y = 0, .w = 40, .h = 30 }, &test_work, &names[0]);
    try save(io, path, 1_797_776_102_500, picture, .{ .x = 4, .y = 3, .w = 20, .h = 15 }, &test_work, &names[1]);
    try std.testing.expectEqualStrings("photo-20261220-141502.png", names[0].slice());
    try std.testing.expectEqualStrings("photo-20261220-141502-2.png", names[1].slice());
    var list: List = .{};
    list.read(io, path);
    try std.testing.expectEqual(2, list.count);
    try std.testing.expectEqualStrings(names[1].slice(), list.latest().?);
    var copied: [40 * 30 * 3]u8 = undefined;
    var sink: image.Copy = .{ .out = &copied };
    try load(io, path, names[1].slice(), &test_work, &sink);
    const read = sink.image();
    try std.testing.expectEqual(20, read.width);
    try std.testing.expectEqual(picture.at(4, 3), read.at(0, 0));
    // Nothing is left under a temporary name.
    try std.testing.expectError(error.FileNotFound, home.dir.access(io, "photos/photo-20261220-141502.png.part", .{}));
    try std.testing.expectError(error.FileNotFound, save(io, "/no/such/home", 0, picture, .{ .x = 0, .y = 0, .w = 40, .h = 30 }, &test_work, &names[0]));
}
