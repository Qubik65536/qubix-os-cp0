//! The photos folder: ~/photos, or photos in QUBIX_HOME. Each photo is a PNG named by the local
//! time it was taken, such as photo-20261220-141502.png. A second photo in the same second
//! gets a number: photo-20261220-141502-2.png. A photo gets its name only when it is
//! whole, so that one cut short never shows, and it never replaces another file.

const std = @import("std");
const kit = @import("kit");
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

/// The name of the `number`th photo taken in the same second, counting from 1.
pub fn makeName(buffer: *[max_name]u8, time: kit.time.DateTime, number: usize) []const u8 {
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

    pub fn has(self: *const List, name: []const u8) bool {
        for (self.names[0..self.count]) |*listed| if (std.mem.eql(u8, listed.slice(), name)) return true;
        return false;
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

/// Saves part of a picture as a new photo in `home`, named by the local time it was taken, and
/// returns its name in `name`.
pub fn save(io: std.Io, home: []const u8, time: kit.time.DateTime, picture: image.Image, area: image.Crop, work: *Work, name: *Name) !void {
    var home_folder = try std.Io.Dir.cwd().openDir(io, home, .{});
    defer home_folder.close(io);
    try home_folder.createDirPath(io, folder_name);
    var folder = try home_folder.openDir(io, folder_name, .{});
    defer folder.close(io);
    const bytes = try work.encoder.encode(picture, area, &work.file);
    var buffer: [max_name]u8 = undefined;
    for (1..100) |number| {
        const wanted = makeName(&buffer, time, number);
        if (folder.access(io, wanted, .{})) |_| continue else |err| switch (err) {
            error.FileNotFound => {},
            else => return err,
        }
        // Until it is whole it has a random name or none, and it never takes the place of another file.
        var file = try folder.createFileAtomic(io, wanted, .{});
        defer file.deinit(io);
        try file.file.writeStreamingAll(io, bytes);
        file.link(io) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
        name.* = .init(wanted);
        return;
    }
    return error.PathAlreadyExists;
}

/// Saves one photo at a time beside the app: compressing a large one takes the device seconds.
/// Too large for the stack: the app keeps one.
pub const Saver = struct {
    work: Work = .{},
    io: std.Io = undefined,
    home: []const u8 = "",
    time: kit.time.DateTime = undefined,
    picture: image.Image = undefined,
    area: image.Crop = undefined,
    /// Once `finished` says true: the photo's name, or why it wasn't saved.
    name: Name = .{},
    result: anyerror!void = {},
    done: std.atomic.Value(bool) = .init(false),
    future: ?std.Io.Future(void) = null,

    fn run(self: *Saver) void {
        defer self.done.store(true, .release);
        self.result = save(self.io, self.home, self.time, self.picture, self.area, &self.work, &self.name);
    }

    /// Starts saving. The picture must stay as it is until the end. Without room for a second task it
    /// fails, as `finished` finds out: compressing it here would stop the app for seconds.
    pub fn start(self: *Saver, io: std.Io, home: []const u8, time: kit.time.DateTime, picture: image.Image, area: image.Crop) void {
        std.debug.assert(self.future == null);
        self.io = io;
        self.home = home;
        self.time = time;
        self.picture = picture;
        self.area = area;
        self.done.store(false, .release);
        self.future = io.concurrent(run, .{self}) catch |err| blk: {
            self.result = err;
            self.done.store(true, .release);
            break :blk .{ .any_future = null, .result = {} };
        };
    }

    /// True once, when the photo is saved or can't be.
    pub fn finished(self: *Saver) bool {
        var future = self.future orelse return false;
        if (!self.done.load(.acquire)) return false;
        future.await(self.io);
        self.future = null;
        return true;
    }
};

/// Whether a photo of the folder in `home` is still there. Files may have removed it.
pub fn exists(io: std.Io, home: []const u8, name: []const u8) bool {
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = std.fmt.bufPrint(&buffer, "{s}/" ++ folder_name ++ "/{s}", .{ home, name }) catch return false;
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

/// Reads a picture file at `path` and hands its rows to `sink`.
pub fn readPicture(io: std.Io, dir: std.Io.Dir, path: []const u8, work: *Work, sink: anytype) !void {
    const stat = try dir.statFile(io, path, .{});
    if (stat.size > work.file.len) return error.TooLarge;
    const bytes = try kit.paths.readFile(io, dir, path, &work.file);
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
    // 2026-12-20 14:15:02 UTC.
    const time = kit.time.Zone.utc.local(1_797_776_102);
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
    // The user's own files, with names that a save could want.
    const draft_names = [_][]const u8{ "photos/photo-20261220-141502.png.part", "photos/photo-20261220-141502-2.png.part" };
    try home.dir.createDirPath(io, folder_name);
    for (draft_names) |draft| try home.dir.writeFile(io, .{ .sub_path = draft, .data = "mine" });
    try save(io, path, .fromSeconds(1_797_776_102), picture, .{ .x = 0, .y = 0, .w = 40, .h = 30 }, &test_work, &names[0]);
    try save(io, path, .fromSeconds(1_797_776_102), picture, .{ .x = 4, .y = 3, .w = 20, .h = 15 }, &test_work, &names[1]);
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
    var draft_buffer: [16]u8 = undefined;
    // They are as before, and nothing is left under a temporary name.
    for (draft_names) |draft| try std.testing.expectEqualStrings("mine", try home.dir.readFile(io, draft, &draft_buffer));
    var folder = try home.dir.openDir(io, folder_name, .{ .iterate = true });
    defer folder.close(io);
    var entries = folder.iterate();
    var count: usize = 0;
    while (try entries.next(io)) |_| count += 1;
    try std.testing.expectEqual(4, count);
    try std.testing.expectError(error.FileNotFound, save(io, "/no/such/home", .{}, picture, .{ .x = 0, .y = 0, .w = 40, .h = 30 }, &test_work, &names[0]));
}

test "a pipe that took the name of a photo isn't waited for" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.createDirPath(io, folder_name);
    var paths: [2][256]u8 = undefined;
    const path = try std.fmt.bufPrint(&paths[0], ".zig-cache/tmp/{s}", .{home.sub_path});
    var pipes: kit.paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&paths[1], "{s}/" ++ folder_name ++ "/photo-20261220-141502.png", .{path})});
    var copied: [3]u8 = undefined;
    var sink: image.Copy = .{ .out = &copied };
    const loaded = load(io, path, "photo-20261220-141502.png", &test_work, &sink);
    try pipes.expectNoWait();
    try std.testing.expectError(error.NotAFile, loaded);
}

var test_saver: Saver = .{};

test "without room for a second task no photo is saved or left, and the next one is" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    @memset(&test_pixels, 7);
    const picture: image.Image = .{ .width = 40, .height = 30, .rgb = &test_pixels };
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    test_saver.start(threaded.io(), path, .fromSeconds(1_797_776_102), picture, .{ .x = 0, .y = 0, .w = 40, .h = 30 });
    try std.testing.expect(test_saver.finished() and !test_saver.finished());
    try std.testing.expectError(error.ConcurrencyUnavailable, test_saver.result);
    try std.testing.expectError(error.FileNotFound, home.dir.access(io, folder_name, .{}));
    test_saver.start(io, path, .fromSeconds(1_797_776_102), picture, .{ .x = 0, .y = 0, .w = 40, .h = 30 });
    while (!test_saver.finished()) try io.sleep(.fromMilliseconds(1), .awake);
    try test_saver.result;
    try std.testing.expect(exists(io, path, test_saver.name.slice()));
}
