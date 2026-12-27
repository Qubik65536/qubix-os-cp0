//! Covers: the picture in the file of a song, or the one beside it. A cover keeps its own colours and
//! its whole picture. It is only scaled down, and one that isn't square has the background of the
//! theme in the rest of its box. A song without a cover shows a note on a tile.
//!
//! A small PNG is read here. Everything else goes through ffmpeg, which starts slowly, so it runs
//! beside the app and one cover is loaded at a time: that of the song that plays, then those of the
//! list. The small covers of the list stay in memory, the last used ones.
//!
//! A cover that a phone has sent is a file with a whole path: see phone_cover.zig.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const library = @import("library.zig");
const sample_art = @import("sample_art.zig");

const Entry = library.Entry;

/// The size of the cover in the list.
pub const small = 32;
/// The largest size that a look shows.
pub const large = 134;
/// The cover of the song that plays is kept twice as large, and scaled for the look.
const master = 2 * large;
/// A PNG with at most so many pixels a side and bytes is read here, in the time of a frame.
const max_png_side = 1200;
const max_png_bytes = 3 << 20;
/// Pictures larger than this aren't opened.
const max_pixels = "50000000";
const load_ms = 20_000;
const max_small = 48;

pub const Size = struct { w: usize = 0, h: usize = 0 };

/// The largest size with the shape of a picture that fits a square box. Never larger than the
/// picture.
fn fit(picture: Size, box: usize) Size {
    const longest = @max(picture.w, picture.h, 1);
    if (longest <= box) return picture;
    return .{ .w = @max(1, (picture.w * box + longest / 2) / longest), .h = @max(1, (picture.h * box + longest / 2) / longest) };
}

/// Scales a picture down as its rows arrive. Each pixel is the average of all that it covers, also
/// of those that it covers in part.
const Shrink = struct {
    box: usize,
    from: Size = .{},
    size: Size = .{},
    sums: [master * master][3]u64 = undefined,

    pub fn begin(self: *Shrink, width: usize, height: usize) !void {
        if (width == 0 or height == 0 or width > 20_000 or height > 20_000) return error.BadSize;
        self.from = .{ .w = width, .h = height };
        self.size = fit(self.from, self.box);
        @memset(self.sums[0 .. self.size.w * self.size.h], .{ 0, 0, 0 });
    }

    /// Adds a row of pixels, each with at least red, green and blue.
    pub fn row(self: *Shrink, y: usize, pixels: anytype) void {
        // In units where a pixel of the picture is size wide, and one of the result is from wide.
        var top = y * self.size.h;
        while (top < (y + 1) * self.size.h) {
            const oy = top / self.from.h;
            const bottom = @min((y + 1) * self.size.h, (oy + 1) * self.from.h);
            const line = self.sums[oy * self.size.w ..][0..self.size.w];
            for (pixels, 0..) |pixel, x| {
                var left = x * self.size.w;
                while (left < (x + 1) * self.size.w) {
                    const ox = left / self.from.w;
                    const right = @min((x + 1) * self.size.w, (ox + 1) * self.from.w);
                    for (&line[ox], pixel[0..3]) |*sum, channel| sum.* += channel * (right - left) * (bottom - top);
                    left = right;
                }
            }
            top = bottom;
        }
    }

    /// Writes the result as RGB triples.
    fn write(self: *const Shrink, out: []u8) void {
        const whole = self.from.w * self.from.h;
        for (self.sums[0 .. self.size.w * self.size.h], 0..) |sums, index| {
            for (out[index * 3 ..][0..3], sums) |*channel, sum| channel.* = @intCast((sum + whole / 2) / whole);
        }
    }
};

/// Pixels of a PNG over black, where they let light through.
const OverBlack = struct {
    shrink: *Shrink,
    line: [max_png_side][3]u8 = undefined,

    pub fn begin(self: *OverBlack, width: usize, height: usize) !void {
        try self.shrink.begin(width, height);
    }

    pub fn row(self: *OverBlack, y: usize, pixels: []const [4]u8) void {
        for (self.line[0..pixels.len], pixels) |*to, from| {
            for (to, from[0..3]) |*channel, value| channel.* = @intCast(@as(u32, value) * from[3] / 255);
        }
        self.shrink.row(y, self.line[0..pixels.len]);
    }
};

/// A note on a tile: clearly no cover.
fn drawNote(canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
    canvas.fill(box, theme.tile);
    const bitmap = kit.Icon.music.bitmap();
    const side: i32 = bitmap.rows.len;
    const times = @max(1, @divTrunc(box.w * 3, side * 4));
    const x = box.x + @divTrunc(box.w - side * times, 2);
    const y = box.y + @divTrunc(box.h - side * times, 2);
    for (bitmap.rows, 0..) |bits, row| for (0..bitmap.rows.len) |column| {
        if (bits >> @intCast(column) & 1 == 0) continue;
        canvas.fill(.{ .x = x + @as(i32, @intCast(column)) * times, .y = y + @as(i32, @intCast(row)) * times, .w = times, .h = times }, theme.main);
    };
}

/// A cover ready to be drawn in a box, or none.
pub const Art = struct {
    size: Size = .{},
    rgb: []const u8 = "",

    pub fn draw(self: Art, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        if (self.size.w == 0) return drawNote(canvas, box, theme);
        canvas.fill(box, theme.background);
        const w: i32 = @intCast(self.size.w);
        const h: i32 = @intCast(self.size.h);
        canvas.image(.{ .x = box.x + @divTrunc(box.w - w, 2), .y = box.y + @divTrunc(box.h - h, 2), .w = w, .h = h }, self.rgb);
    }
};

/// Tells covers apart. Songs of one album share theirs. 0 for a song that has none.
fn keyOf(entry: *const Entry) u64 {
    if (entry.cover == .none and entry.beside.len == 0) return 0;
    var hash: std.hash.Wyhash = .init(0);
    if (entry.cover == .drawn) {
        hash.update(std.mem.asBytes(&entry.cover_offset));
    } else if (entry.cover == .none) {
        hash.update(entry.beside);
    } else if (entry.album.len > 0) {
        for ([_][]const u8{ entry.artist, "\x00", entry.album }) |part| hash.update(part);
    } else hash.update(entry.path);
    return @max(1, hash.final());
}

const State = enum { empty, ready, missing };

const Small = struct {
    key: u64 = 0,
    state: State = .empty,
    /// When it was last on the screen.
    used: u32 = 0,
    size: Size = .{},
    rgb: [small * small * 3]u8 = undefined,
};

/// What covers are worked on in. Large, so keep it in static memory, and undefined: then it adds
/// nothing to the program, and memory only once it is used.
pub const Storage = struct {
    shrink: Shrink,
    over: OverBlack,
    png: kit.png.Reader(.{ .max_width = max_png_side, .max_height = max_png_side }),
    file: [max_png_bytes]u8,
    output: [master * master * 3 + 64]u8,
    big: [master * master * 3]u8,
    scaled: [large * large * 3]u8,
};

pub const Covers = struct {
    io: std.Io,
    storage: *Storage,
    /// The Music folder.
    root: []const u8,
    small: [max_small]Small = @splat(.{}),
    clock: u32 = 0,
    /// The cover of the song that plays, at the size of the master.
    big_key: u64 = 0,
    big_state: State = .empty,
    big_size: Size = .{},
    /// The size that scaled was made for, and what it is.
    scaled_key: u64 = 0,
    scaled_box: usize = 0,
    scaled_size: Size = .{},
    job: ?kit.Job = null,
    job_key: u64 = 0,
    job_box: usize = 0,
    has_ffmpeg: bool = true,

    fn findSmall(self: *Covers, key: u64) ?*Small {
        for (&self.small) |*each| if (each.key == key and key != 0) return each;
        return null;
    }

    /// The place of a new small cover: that of the one that wasn't seen for longest.
    fn placeSmall(self: *Covers, key: u64) *Small {
        var oldest = &self.small[0];
        for (&self.small) |*each| {
            if (each.key == key) return each;
            if (each.used < oldest.used) oldest = each;
        }
        self.clock += 1;
        oldest.* = .{ .key = key, .used = self.clock };
        return oldest;
    }

    /// The cover of a song in the list. A note until it is loaded.
    pub fn ofList(self: *Covers, entry: *const Entry) Art {
        const found = self.findSmall(keyOf(entry)) orelse return .{};
        self.clock += 1;
        found.used = self.clock;
        return if (found.state == .ready) .{ .size = found.size, .rgb = &found.rgb } else .{};
    }

    /// The cover of the song that plays, for a box of this size.
    pub fn ofPlayer(self: *Covers, entry: *const Entry, box: usize) Art {
        const key = keyOf(entry);
        if (key == 0 or key != self.big_key or self.big_state != .ready) return .{};
        if (self.scaled_key != key or self.scaled_box != box) {
            const shrink = &self.storage.shrink;
            shrink.box = box;
            shrink.begin(self.big_size.w, self.big_size.h) catch return .{};
            var line: [master][3]u8 = undefined;
            for (0..self.big_size.h) |y| {
                for (line[0..self.big_size.w], 0..) |*pixel, x| pixel.* = self.storage.big[(y * self.big_size.w + x) * 3 ..][0..3].*;
                shrink.row(y, line[0..self.big_size.w]);
            }
            shrink.write(&self.storage.scaled);
            self.scaled_key = key;
            self.scaled_box = box;
            self.scaled_size = shrink.size;
        }
        return .{ .size = self.scaled_size, .rgb = &self.storage.scaled };
    }

    /// Keeps what the shrink has, or that there is no such cover.
    fn keep(self: *Covers, key: u64, box: usize, is_there: bool) void {
        const shrink = &self.storage.shrink;
        const state: State = if (is_there) .ready else .missing;
        if (box == master) {
            self.big_state = state;
            self.scaled_key = 0;
            if (is_there) {
                self.big_size = shrink.size;
                shrink.write(&self.storage.big);
            }
            return;
        }
        const place = self.placeSmall(key);
        place.state = state;
        if (is_there) {
            place.size = shrink.size;
            shrink.write(&place.rgb);
        }
    }

    /// The file with a cover: in the Music folder, or anywhere for a whole path.
    fn pathOf(self: *const Covers, entry: *const Entry, comptime before: []const u8, buffer: []u8) ?[]const u8 {
        const name = if (entry.cover != .none) entry.path else entry.beside;
        if (std.fs.path.isAbsolute(name)) return std.fmt.bufPrint(buffer, before ++ "{s}", .{name}) catch null;
        return std.fmt.bufPrint(buffer, before ++ "{s}/{s}", .{ self.root, name }) catch null;
    }

    /// The bytes of a PNG in the song or beside it, or null when it isn't one or is too large.
    fn readPng(self: *Covers, entry: *const Entry) ?[]u8 {
        const is_inside = entry.cover != .none;
        if (is_inside and entry.cover != .png) return null;
        if (!is_inside and !std.ascii.endsWithIgnoreCase(entry.beside, ".png")) return null;
        var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const path = self.pathOf(entry, "", &buffer) orelse return null;
        const bytes = &self.storage.file;
        if (!is_inside) {
            const read = kit.paths.readFile(self.io, .cwd(), path, bytes) catch return null;
            return if (read.len == bytes.len) null else bytes[0..read.len];
        }
        if (entry.cover_length > bytes.len) return null;
        const file = kit.paths.openFile(self.io, .cwd(), path, .{}) catch return null;
        defer file.close(self.io);
        const count = file.readPositionalAll(self.io, bytes[0..entry.cover_length], entry.cover_offset) catch return null;
        return bytes[0..count];
    }

    /// Reads a PNG or draws a sample. False when ffmpeg has to do it.
    fn loadHere(self: *Covers, entry: *const Entry, box: usize) bool {
        const storage = self.storage;
        storage.shrink.box = box;
        if (entry.cover == .drawn) {
            const size: usize = @min(box, master);
            sample_art.draw(@intCast(entry.cover_offset), size, &storage.output);
            storage.shrink.begin(size, size) catch return false;
            for (0..size) |y| storage.shrink.row(y, std.mem.bytesAsSlice([3]u8, storage.output[y * size * 3 ..][0 .. size * 3]));
            return true;
        }
        const bytes = self.readPng(entry) orelse return false;
        storage.over.shrink = &storage.shrink;
        storage.png.read(bytes, &storage.over) catch return false;
        return true;
    }

    fn startFfmpeg(self: *Covers, entry: *const Entry, box: usize) void {
        const is_inside = entry.cover != .none;
        var path_buffer: [std.Io.Dir.max_path_bytes + 8]u8 = undefined;
        const path = self.pathOf(entry, "file:", &path_buffer) orelse return;
        // Scaled down by averaging, never up, and with its own shape.
        var filter_buffer: [128]u8 = undefined;
        const filter = std.fmt.bufPrint(&filter_buffer, "scale=w='min({d},iw)':h='min({d},ih)':force_original_aspect_ratio=decrease:flags=area", .{ box, box }) catch unreachable;
        self.job = .init(self.io, &self.storage.output);
        self.job_key = keyOf(entry);
        self.job_box = box;
        _ = self.job.?.start(&.{
            "ffmpeg",                                                                                               "-nostdin",    "-v",       "error", "-protocol_whitelist", "file",       "-format_whitelist",
            if (is_inside) library.safe_formats else "image2,jpeg_pipe,png_pipe,mjpeg,webp_pipe,bmp_pipe,gif_pipe", "-max_pixels", max_pixels, "-i",    path,                  "-map",       "0:v:0",
            "-frames:v",                                                                                            "1",           "-vf",      filter,  "-f",                  "image2pipe", "-c:v",
            "ppm",                                                                                                  "-",
        }, load_ms);
    }

    fn load(self: *Covers, entry: *const Entry, box: usize) void {
        const key = keyOf(entry);
        if (self.loadHere(entry, box)) return self.keep(key, box, true);
        if (!self.has_ffmpeg) return self.keep(key, box, false);
        self.startFfmpeg(entry, box);
    }

    /// The picture that ffmpeg wrote: "P6", its size, 255 and the bytes.
    fn readPpm(self: *Covers, bytes: []const u8, box: usize) !void {
        var words = std.mem.tokenizeAny(u8, bytes[0..@min(bytes.len, 32)], " \n");
        if (!std.mem.eql(u8, words.next() orelse return error.Short, "P6")) return error.NoPicture;
        const w = try std.fmt.parseInt(usize, words.next() orelse return error.Short, 10);
        const h = try std.fmt.parseInt(usize, words.next() orelse return error.Short, 10);
        if (!std.mem.eql(u8, words.next() orelse return error.Short, "255")) return error.NoPicture;
        const start = words.index + 1;
        if (w == 0 or h == 0 or w > box or h > box or bytes.len < start + w * h * 3) return error.Short;
        const shrink = &self.storage.shrink;
        shrink.box = box;
        try shrink.begin(w, h);
        for (0..h) |y| shrink.row(y, std.mem.bytesAsSlice([3]u8, bytes[start + y * w * 3 ..][0 .. w * 3]));
    }

    /// Collects a cover that ffmpeg has made, and loads the next one that is missing: that of the
    /// song that plays, then those of the rows on the screen. True when a picture has changed.
    pub fn work(self: *Covers, playing: ?*const Entry, rows: []const Entry) bool {
        if (self.job) |*job| {
            if (!job.finished()) return false;
            if (job.outcome == .missing) self.has_ffmpeg = false;
            const is_there = job.outcome == .exited and job.code == 0 and if (self.readPpm(job.output(), self.job_box)) true else |_| false;
            if (!is_there) std.log.info("no cover: {t}, {s}", .{ job.outcome, job.reason() });
            self.job = null;
            // Another song may play by now.
            if (self.job_box != master or self.job_key == self.big_key) self.keep(self.job_key, self.job_box, is_there);
            return true;
        }
        if (playing) |entry| {
            const key = keyOf(entry);
            if (key != self.big_key) {
                self.big_key = key;
                self.big_state = .empty;
            }
            if (key != 0 and self.big_state == .empty) {
                self.load(entry, master);
                return true;
            }
        }
        for (rows) |*entry| {
            const key = keyOf(entry);
            if (key == 0) continue;
            if (self.findSmall(key)) |known| if (known.state != .empty) continue;
            self.load(entry, small);
            return true;
        }
        return false;
    }

    pub fn isBusy(self: *const Covers) bool {
        return self.job != null;
    }

    pub fn close(self: *Covers) void {
        if (self.job) |*job| job.cancel();
        self.job = null;
    }
};

var test_storage: Storage = undefined;
var test_canvas: kit.Canvas = .{};

test "a picture is fitted whole and never made larger" {
    try std.testing.expectEqual(Size{ .w = 134, .h = 134 }, fit(.{ .w = 1000, .h = 1000 }, 134));
    try std.testing.expectEqual(Size{ .w = 134, .h = 67 }, fit(.{ .w = 600, .h = 300 }, 134));
    try std.testing.expectEqual(Size{ .w = 1, .h = 25 }, fit(.{ .w = 3, .h = 3000 }, 25));
    try std.testing.expectEqual(Size{ .w = 40, .h = 30 }, fit(.{ .w = 40, .h = 30 }, 134));
}

test "scaling averages all that a pixel covers" {
    const shrink = &test_storage.shrink;
    shrink.box = 2;
    try shrink.begin(3, 3);
    // Three columns to two: the middle one is half in each.
    for (0..3) |y| shrink.row(y, &[_][3]u8{ .{ 0, 30, 9 }, .{ 90, 30, 9 }, .{ 240, 30, 9 } });
    var out: [12]u8 = undefined;
    shrink.write(&out);
    try std.testing.expectEqualSlices(u8, &.{ 30, 30, 9, 190, 30, 9, 30, 30, 9, 190, 30, 9 }, &out);
    // One colour stays exactly that.
    shrink.box = small;
    try shrink.begin(611, 402);
    const line: [611][3]u8 = @splat(.{ 201, 17, 99 });
    for (0..402) |y| shrink.row(y, &line);
    var picture: [small * small * 3]u8 = undefined;
    shrink.write(&picture);
    try std.testing.expectEqual(Size{ .w = 32, .h = 21 }, shrink.size);
    for (0..32 * 21) |index| try std.testing.expectEqualSlices(u8, &.{ 201, 17, 99 }, picture[index * 3 ..][0..3]);
}

fn testEntry(path: []const u8, beside: []const u8) Entry {
    return .{ .path = path, .title = "Low Tide", .artist = "The Quiet Rooms", .album = "Shoreline", .beside = beside, .seconds = 1, .cover = .none, .cover_offset = 0, .cover_length = 0 };
}

/// A PNG of two columns and one row, red and half transparent blue.
fn testPng(writer: *std.Io.Writer) !void {
    try kit.png.writeSignature(writer);
    var header: [13]u8 = undefined;
    std.mem.writeInt(u32, header[0..4], 2, .big);
    std.mem.writeInt(u32, header[4..8], 1, .big);
    header[8..13].* = .{ 8, 6, 0, 0, 0 };
    try kit.png.writeChunk(writer, "IHDR", &header);
    try kit.png.writeStored(writer, "\x00" ++ "\xff\x00\x00\xff" ++ "\x00\x00\xff\x80");
    try kit.png.writeChunk(writer, "IEND", "");
}

test "a PNG in the song and one beside it keep their colours, and a song without one shows a note" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var root_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const root = root_buffer[0..try directory.dir.realPathFile(io, ".", &root_buffer)];
    var bytes: [512]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&bytes);
    try writer.writeAll("song");
    try testPng(&writer);
    try directory.dir.writeFile(io, .{ .sub_path = "song.mp3", .data = writer.buffered() });
    try directory.dir.writeFile(io, .{ .sub_path = "cover.png", .data = writer.buffered()[4..] });
    var covers: Covers = .{ .io = io, .storage = &test_storage, .root = root, .has_ffmpeg = false };
    defer covers.close();
    var inside = testEntry("song.mp3", "");
    inside.cover = .png;
    inside.cover_offset = 4;
    inside.cover_length = @intCast(writer.end - 4);
    for ([_]Entry{ inside, testEntry("song.mp3", "cover.png") }) |entry| {
        try std.testing.expectEqual(0, covers.ofPlayer(&entry, 96).size.w);
        try std.testing.expect(covers.work(&entry, &.{}));
        const art = covers.ofPlayer(&entry, 96);
        try std.testing.expectEqual(Size{ .w = 2, .h = 1 }, art.size);
        try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 0, 0, 128 }, art.rgb[0..6]);
    }
    // In the middle of its box, with the background around it.
    const theme = kit.BuiltInTheme.default.load();
    const entry = testEntry("song.mp3", "cover.png");
    covers.ofPlayer(&entry, 96).draw(&test_canvas, .{ .x = 0, .y = 0, .w = 96, .h = 96 }, &theme);
    try std.testing.expectEqual(kit.Color{ .r = 255, .g = 0, .b = 0 }, test_canvas.pixels[47 * kit.width + 47]);
    try std.testing.expectEqual(theme.background, test_canvas.pixels[46 * kit.width + 47]);

    // Without a cover, with a broken one and with one that only ffmpeg reads: a note.
    try directory.dir.writeFile(io, .{ .sub_path = "broken.png", .data = writer.buffered()[4 .. writer.end - 9] });
    for ([_]Entry{ testEntry("song.mp3", ""), testEntry("song.mp3", "broken.png"), testEntry("song.mp3", "cover.jpg"), testEntry("song.mp3", "gone.png") }) |each| {
        _ = covers.work(&each, &.{});
        try std.testing.expectEqual(0, covers.ofPlayer(&each, 96).size.w);
        // And it isn't tried again.
        try std.testing.expect(!covers.work(&each, &.{}));
    }
    (Art{}).draw(&test_canvas, .{ .x = 0, .y = 0, .w = 96, .h = 96 }, &theme);
    try std.testing.expectEqual(theme.tile, test_canvas.pixels[0]);
}

test "a pipe that took the name of a song or a cover isn't waited for" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var root_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const root = root_buffer[0..try directory.dir.realPathFile(io, ".", &root_buffer)];
    var paths: [2][std.Io.Dir.max_path_bytes]u8 = undefined;
    var pipes: kit.paths.TestPipes = try .make(io, &.{ try std.fmt.bufPrint(&paths[0], "{s}/song.mp3", .{root}), try std.fmt.bufPrint(&paths[1], "{s}/cover.png", .{root}) });
    var covers: Covers = .{ .io = io, .storage = &test_storage, .root = root, .has_ffmpeg = false };
    defer covers.close();
    var inside = testEntry("song.mp3", "");
    inside.cover = .png;
    inside.cover_length = 100;
    const entries = [_]Entry{ inside, testEntry("song.mp3", "cover.png") };
    for (entries) |entry| _ = covers.work(&entry, &.{});
    try pipes.expectNoWait();
    for (entries) |entry| try std.testing.expectEqual(0, covers.ofPlayer(&entry, 96).size.w);
}

test "the list keeps the covers it saw last" {
    var covers: Covers = .{ .io = std.testing.io, .storage = &test_storage, .root = "", .has_ffmpeg = false };
    var rows: [max_small + 2]Entry = undefined;
    for (&rows, 0..) |*entry, number| {
        entry.* = testEntry("", "");
        entry.cover = .drawn;
        entry.cover_offset = number;
    }
    while (covers.work(null, rows[0..max_small])) {}
    try std.testing.expectEqual(small, covers.ofList(&rows[0]).size.w);
    // Two more take the places of those that weren't seen since.
    while (covers.work(null, rows[max_small..])) {}
    try std.testing.expectEqual(small, covers.ofList(&rows[0]).size.w);
    try std.testing.expectEqual(0, covers.ofList(&rows[1]).size.w);
    try std.testing.expectEqual(small, covers.ofList(&rows[max_small + 1]).size.w);
}

test "what ffmpeg writes is checked" {
    var covers: Covers = .{ .io = std.testing.io, .storage = &test_storage, .root = "" };
    try covers.readPpm("P6\n2 1\n255\nabcdef", small);
    try std.testing.expectEqual(Size{ .w = 2, .h = 1 }, test_storage.shrink.size);
    for ([_][]const u8{ "", "P6", "P6\n2 1\n255\nabcde", "P5\n2 1\n255\nabcdef", "P6\n99 1\n255\n", "P6\n0 1\n255\n", "P6\n2 1\n65535\nabcdefabcdef" }) |bytes| {
        if (covers.readPpm(bytes, small)) return error.TestUnexpectedResult else |_| {}
    }
}
