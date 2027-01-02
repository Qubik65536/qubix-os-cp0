//! A picture file, such as a photo, read beside the app and scaled down to fit a box. The keys never wait for it, and its rows can be drawn
//! as they arrive. A large picture needs no more memory than a small one.
//!
//! The first bytes of a file say what it is, whatever its name. The kit reads PNG itself, row by row. Other kinds, and the rare kinds of
//! PNG, go through ffmpeg, which scales them too. A file is untrusted input.

const builtin = @import("builtin");
const std = @import("std");
const canvases = @import("canvas.zig");
const commands = @import("command.zig");
const paths = @import("paths.zig");
const png = @import("png.zig");

const Canvas = canvases.Canvas;

pub const Kind = enum {
    png,
    jpeg,
    gif,
    webp,
    bmp,

    /// The part of ffmpeg that reads it. Named, so that ffmpeg doesn't take a name such as photo-%d.jpg for many files.
    fn demuxer(self: Kind) []const u8 {
        return switch (self) {
            .png => "png_pipe",
            .jpeg => "jpeg_pipe",
            .gif => "gif",
            .webp => "webp_pipe",
            .bmp => "bmp_pipe",
        };
    }
};

/// How many bytes `kindOf` wants to see.
pub const start_length = 16;

/// What kind of picture a file is, by its first bytes, or null when it is none.
pub fn kindOf(start: []const u8) ?Kind {
    const has = std.mem.startsWith;
    if (has(u8, start, "\x89PNG\r\n\x1a\n")) return .png;
    if (has(u8, start, "\xff\xd8\xff")) return .jpeg;
    if (has(u8, start, "GIF87a") or has(u8, start, "GIF89a")) return .gif;
    if (start.len < 12) return null;
    if (has(u8, start, "RIFF") and std.mem.eql(u8, start[8..12], "WEBP")) return .webp;
    // A text may begin with these letters too, but not with these zeros.
    if (has(u8, start, "BM") and std.mem.allEqual(u8, start[6..10], 0)) return .bmp;
    return null;
}

/// The kind of the file at `path`, or null when it is no picture or can't be read. This reads only its start.
pub fn kindOfFile(io: std.Io, folder: std.Io.Dir, path: []const u8) ?Kind {
    const file = paths.openFile(io, folder, path, .{}) catch return null;
    defer file.close(io);
    var start: [start_length]u8 = undefined;
    return kindOf(start[0 .. file.readPositionalAll(io, &start, 0) catch return null]);
}

/// The most pixels of a picture that the kit reads. It needs no more memory for them, but time: the device reads 6 million in a second.
const max_pixels = 50_000_000;
/// ffmpeg holds the whole picture, and needs about 100 MB of the device's memory for one of this size.
const max_pixels_ffmpeg = 25_000_000;
const ffmpeg_ms = 20_000;
const max_width = 4096;

pub const Size = struct { w: usize = 0, h: usize = 0 };

/// The largest size with the proportions of a picture that fits in the box. One that is smaller than the box keeps its size.
fn fit(picture: Size, box: Size) Size {
    if (picture.w <= box.w and picture.h <= box.h) return picture;
    if (picture.w * box.h >= picture.h * box.w) return .{ .w = box.w, .h = @max(1, (picture.h * box.w + picture.w / 2) / picture.w) };
    return .{ .w = @max(1, (picture.w * box.h + picture.h / 2) / picture.h), .h = box.h };
}

/// Scales a picture down as its rows arrive. Each pixel is the average of the block of pixels that it covers, where a clear one counts
/// less for the colour.
fn Shrink(comptime box: Size) type {
    return struct {
        const Self = @This();

        from: Size = .{},
        size: Size = .{},
        /// The sums of the row of blocks that is arriving: red, green, blue and 255, each times the opacity.
        sums: [box.w]@Vector(4, u64) = undefined,
        /// Where each block begins, and the last one ends.
        edges: [box.w + 1]u32 = undefined,
        /// Red, green, blue and opacity.
        pixels: [box.w * box.h][4]u8 = undefined,
        /// How many rows of the result are there. Another thread may read those.
        rows: std.atomic.Value(usize) = .init(0),
        /// The row of the picture where the current row of blocks began.
        top: usize = 0,
        /// Set by the other thread, to end this.
        is_cancelled: std.atomic.Value(bool) = .init(false),

        fn clear(self: *Self) void {
            self.rows.store(0, .release);
            self.size = .{};
        }

        pub fn begin(self: *Self, width: usize, height: usize) !void {
            if (width == 0 or height == 0) return error.BadSize;
            if (@as(u64, width) * height > max_pixels) return error.TooManyPixels;
            self.from = .{ .w = width, .h = height };
            self.size = fit(self.from, box);
            for (self.edges[0 .. self.size.w + 1], 0..) |*edge, x| edge.* = @intCast(x * width / self.size.w);
            @memset(self.sums[0..self.size.w], @splat(0));
            self.top = 0;
        }

        pub fn row(self: *Self, y: usize, pixels: []const [4]u8) !void {
            if (self.is_cancelled.load(.monotonic)) return error.Cancelled;
            for (self.sums[0..self.size.w], self.edges[0..self.size.w], self.edges[1..][0..self.size.w]) |*sum, from, to| {
                // At most 4096 pixels, so 32 bits hold them.
                var part: @Vector(4, u32) = @splat(0);
                for (pixels[from..to]) |pixel| {
                    const values: @Vector(4, u32) = @as(@Vector(4, u8), .{ pixel[0], pixel[1], pixel[2], 255 });
                    part += values * @as(@Vector(4, u32), @splat(pixel[3]));
                }
                sum.* += part;
            }
            const done = self.rows.load(.monotonic);
            if (y + 1 < (done + 1) * self.from.h / self.size.h) return;
            for (self.pixels[done * self.size.w ..][0..self.size.w], self.sums[0..self.size.w], 0..) |*to, *sum, x| {
                const count = (self.edges[x + 1] - self.edges[x]) * (y + 1 - self.top);
                const weight = sum[3];
                for (to[0..3], 0..) |*channel, index| {
                    const values: [4]u64 = sum.*;
                    channel.* = if (weight == 0) 0 else @intCast((values[index] * 255 + weight / 2) / weight);
                }
                to[3] = @intCast((weight / 255 + count / 2) / count);
                sum.* = @splat(0);
            }
            self.top = y + 1;
            self.rows.store(done + 1, .release);
        }
    };
}

pub const State = enum {
    /// Nothing was opened.
    empty,
    /// It is being read. Some rows may be there.
    reading,
    ready,
    /// `problem` says why there is no picture.
    failed,
};

/// Reads pictures for a box of this size in logical pixels, one at a time. Too large for the stack: keep it in static memory and undefined,
/// and set it to `.init(io)`, which leaves the large parts alone. Then it takes memory only once a picture is read.
pub fn PictureReader(comptime box_width: usize, comptime box_height: usize) type {
    return struct {
        const Self = @This();

        pub const box: Size = .{ .w = box_width, .h = box_height };

        io: std.Io,
        state: State,
        /// Why it failed.
        cause: anyerror,
        path_buffer: [std.Io.Dir.max_path_bytes]u8,
        path_length: usize,
        /// The file that the task reads, which may be one from before.
        task_path_buffer: [std.Io.Dir.max_path_bytes]u8,
        task_path: []const u8,
        /// The task that reads, and whether it has come to its end.
        task: ?std.Io.Future(void),
        is_done: std.atomic.Value(bool),
        /// The task reads a picture that nobody wants any more. The one that is wanted starts after it.
        is_old: bool,
        result: anyerror!void,
        kind: Kind,
        /// ffmpeg, while it reads.
        job: ?commands.Job,
        /// For tests: another program in place of ffmpeg.
        ffmpeg: []const u8,
        shrink: Shrink(box),
        reader: png.Reader(.{ .max_width = max_width, .max_depth = 16 }),
        /// Pieces of the file.
        pieces: [64 * 1024]u8,
        /// What ffmpeg writes: a header and the pixels.
        output: [box_width * box_height * 4 + 256]u8,

        /// Makes it ready without touching the large parts.
        pub fn init(self: *Self, io: std.Io) void {
            self.io = io;
            self.state = .empty;
            self.cause = error.NoPicture;
            self.path_length = 0;
            self.task_path = "";
            self.task = null;
            self.is_done = .init(false);
            self.is_old = false;
            self.result = {};
            self.kind = .png;
            self.job = null;
            self.ffmpeg = "ffmpeg";
            self.shrink.clear();
            self.shrink.is_cancelled = .init(false);
        }

        fn path(self: *const Self) []const u8 {
            return self.path_buffer[0..self.path_length];
        }

        /// Reads the PNG here, or finds out which other kind it is.
        fn readFile(self: *Self) !void {
            const file = try paths.openFile(self.io, .cwd(), self.task_path, .{});
            defer file.close(self.io);
            var start: [start_length]u8 = undefined;
            self.kind = kindOf(start[0..try file.readPositionalAll(self.io, &start, 0)]) orelse return error.NoPicture;
            if (self.kind != .png) return error.NeedsFfmpeg;
            var input = file.reader(self.io, &self.pieces);
            self.reader.readFrom(&input.interface, &self.shrink) catch |err| return switch (err) {
                error.ReadFailed => input.err orelse err,
                // Interlaced, with another number of bits, or wider than a row here.
                error.Unsupported, error.TooLarge => error.NeedsFfmpeg,
                else => err,
            };
        }

        fn run(self: *Self) void {
            self.result = self.readFile();
            self.is_done.store(true, .release);
        }

        fn startTask(self: *Self) void {
            self.is_old = false;
            self.is_done.store(false, .release);
            self.shrink.is_cancelled.store(false, .release);
            self.shrink.clear();
            self.task_path = self.task_path_buffer[0..self.path_length];
            @memcpy(self.task_path_buffer[0..self.path_length], self.path());
            self.task = self.io.concurrent(run, .{self}) catch blk: {
                // Without a second task it is read here, and the screen waits.
                self.run();
                break :blk .{ .any_future = null, .result = {} };
            };
        }

        /// Lets go of the picture. What still reads it ends by itself, and a program is ended.
        pub fn clear(self: *Self) void {
            self.state = .empty;
            if (self.job) |*job| {
                // It has nothing to put back, and the key that came shouldn't wait for it.
                if (job.command) |*command| command.kill();
                job.cancel();
                self.job = null;
            }
            if (self.task == null) return self.shrink.clear();
            self.is_old = true;
            self.shrink.is_cancelled.store(true, .release);
        }

        /// Starts reading the picture at a whole path, in place of the one before. Ask `poll` on each tick then.
        pub fn open(self: *Self, whole_path: []const u8) void {
            self.clear();
            if (whole_path.len > self.path_buffer.len) return self.fail(error.NameTooLong);
            self.state = .reading;
            @memcpy(self.path_buffer[0..whole_path.len], whole_path);
            self.path_length = whole_path.len;
            // Otherwise `poll` starts it, once the old task has seen that it should end.
            if (self.task == null) self.startTask();
        }

        /// Shows a picture of RGB triples that is in memory, such as a drawn one for a picture of the app.
        pub fn show(self: *Self, width: usize, height: usize, rgb: []const u8) void {
            self.close();
            self.shrink.is_cancelled.store(false, .release);
            var line: [max_width][4]u8 = undefined;
            self.shrink.begin(width, height) catch |err| return self.fail(err);
            for (0..height) |y| {
                for (line[0..width], 0..) |*pixel, x| pixel.* = rgb[(y * width + x) * 3 ..][0..3].* ++ [_]u8{255};
                self.shrink.row(y, line[0..width]) catch unreachable;
            }
            self.state = .ready;
        }

        fn finishTask(self: *Self) void {
            if (self.task) |*task| task.await(self.io);
            self.task = null;
        }

        fn fail(self: *Self, cause: anyerror) void {
            self.state = .failed;
            self.cause = cause;
            self.shrink.clear();
        }

        fn startFfmpeg(self: *Self) void {
            self.shrink.clear();
            var input_buffer: [std.Io.Dir.max_path_bytes + 5]u8 = undefined;
            const input = std.fmt.bufPrint(&input_buffer, "file:{s}", .{self.path()}) catch unreachable;
            const filter = std.fmt.comptimePrint("scale=w='min({d},iw)':h='min({d},ih)':force_original_aspect_ratio=decrease:flags=area", .{ box.w, box.h });
            self.job = .init(self.io, &self.output);
            _ = self.job.?.start(&.{
                self.ffmpeg,   "-nostdin",                                         "-v",        "error",             "-protocol_whitelist", "file",
                "-max_pixels", std.fmt.comptimePrint("{d}", .{max_pixels_ffmpeg}), "-f",        self.kind.demuxer(), "-i",                  input,
                "-map",        "0:v:0",                                            "-frames:v", "1",                 "-vf",                 filter,
                "-pix_fmt",    "rgba",                                             "-f",        "image2pipe",        "-c:v",                "pam",
                "-",
            }, ffmpeg_ms);
        }

        /// The picture that ffmpeg wrote: lines such as WIDTH 178, then ENDHDR and the pixels.
        fn readOutput(self: *Self, bytes: []const u8) !void {
            const end = "ENDHDR\n";
            const start = (std.mem.indexOf(u8, bytes[0..@min(bytes.len, 200)], end) orelse return error.Damaged) + end.len;
            var found: Size = .{};
            var lines = std.mem.tokenizeScalar(u8, bytes[0..start], '\n');
            while (lines.next()) |line| {
                if (std.mem.cutPrefix(u8, line, "WIDTH ")) |text| found.w = try std.fmt.parseInt(usize, text, 10);
                if (std.mem.cutPrefix(u8, line, "HEIGHT ")) |text| found.h = try std.fmt.parseInt(usize, text, 10);
            }
            if (found.w > box.w or found.h > box.h or bytes.len < start + found.w * found.h * 4) return error.Damaged;
            try self.shrink.begin(found.w, found.h);
            for (0..found.h) |y| try self.shrink.row(y, std.mem.bytesAsSlice([4]u8, bytes[start + y * found.w * 4 ..][0 .. found.w * 4]));
        }

        fn finishJob(self: *Self) void {
            const job = &self.job.?;
            defer self.job = null;
            if (job.outcome == .missing) return self.fail(error.NoFfmpeg);
            if (job.outcome != .exited or job.code != 0) {
                std.log.info("no picture: {t}, {s}", .{ job.outcome, job.reason() });
                const is_large = std.mem.indexOf(u8, job.reason(), "max pixel") != null;
                return self.fail(if (job.outcome == .timed_out) error.Timeout else if (is_large) error.TooManyPixels else error.Damaged);
            }
            self.readOutput(job.output()) catch |err| return self.fail(err);
            self.state = .ready;
        }

        /// Call it on each tick while `isBusy`. Returns whether there is something new to draw.
        pub fn poll(self: *Self) bool {
            if (self.job) |*job| {
                if (!job.finished()) return false;
                self.finishJob();
                return true;
            }
            if (self.task == null) return false;
            if (!self.is_done.load(.acquire)) return self.rows() > 0;
            self.finishTask();
            if (self.is_old) {
                self.is_old = false;
                self.shrink.clear();
                if (self.state == .reading) self.startTask();
                return false;
            }
            self.result catch |err| {
                if (err == error.NeedsFfmpeg) self.startFfmpeg() else self.fail(err);
                return true;
            };
            self.state = .ready;
            return true;
        }

        /// Whether `poll` has something to wait for.
        pub fn isBusy(self: *const Self) bool {
            return self.task != null or self.job != null;
        }

        /// Ends what still reads. Call it before the app ends.
        pub fn close(self: *Self) void {
            self.clear();
            self.finishTask();
            self.is_old = false;
            self.shrink.clear();
        }

        fn rows(self: *const Self) usize {
            return if (self.is_old) 0 else self.shrink.rows.load(.acquire);
        }

        /// The size on the screen, once it is known.
        pub fn size(self: *const Self) ?Size {
            return if (self.rows() == 0) null else self.shrink.size;
        }

        /// A pixel of the result: red, green, blue and opacity.
        pub fn at(self: *const Self, x: usize, y: usize) [4]u8 {
            return self.shrink.pixels[y * self.shrink.size.w + x];
        }

        /// Draws the rows that are there, in the middle of a place, which is at least as large as the box. What is clear shows `behind`.
        pub fn draw(self: *const Self, canvas: *Canvas, place: canvases.Rect, behind: canvases.Color) void {
            const shown = self.size() orelse return;
            const w: i32 = @intCast(shown.w);
            const left = place.x + @divTrunc(place.w - w, 2);
            const top = place.y + @divTrunc(place.h - @as(i32, @intCast(shown.h)), 2);
            var line: [box.w * 3]u8 = undefined;
            for (0..self.rows()) |y| {
                for (self.shrink.pixels[y * shown.w ..][0..shown.w], 0..) |pixel, x| {
                    const colour = canvases.blend(behind, .{ .r = pixel[0], .g = pixel[1], .b = pixel[2] }, pixel[3]);
                    line[x * 3 ..][0..3].* = .{ colour.r, colour.g, colour.b };
                }
                canvas.image(.{ .x = left, .y = top + @as(i32, @intCast(y)), .w = w, .h = 1 }, line[0 .. shown.w * 3]);
            }
        }

        /// Why there is no picture, as a sentence for the screen.
        pub fn problem(self: *const Self) []const u8 {
            return switch (self.cause) {
                error.NoPicture => "This file is no picture.",
                error.NoFfmpeg => "This kind of picture needs ffmpeg.",
                error.TooManyPixels => "This picture is too large to show.",
                error.Timeout => "This picture took too long to read.",
                error.FileNotFound => "This picture is gone.",
                error.AccessDenied, error.PermissionDenied, error.NotAFile => "Can't read this file.",
                else => "This picture is damaged.",
            };
        }
    };
}

var test_reader: PictureReader(32, 24) = undefined;
var other_reader: PictureReader(32, 24) = undefined;
var test_canvas: Canvas = .{};
var test_encoder: png.Encoder(2048) = .{};
var test_file: [png.maxEncodedSize(2048, 1536)]u8 = undefined;

/// A folder for the files of a test, and whole paths in it.
const TestFolder = struct {
    dir: std.testing.TmpDir,
    buffer: [1024]u8 = undefined,
    length: usize = 0,
    name_buffer: [1100]u8 = undefined,

    fn make(self: *TestFolder) !void {
        self.* = .{ .dir = std.testing.tmpDir(.{}) };
        self.length = try self.dir.dir.realPathFile(std.testing.io, ".", &self.buffer);
    }

    fn path(self: *TestFolder, name: []const u8) []const u8 {
        return std.fmt.bufPrint(&self.name_buffer, "{s}/{s}", .{ self.buffer[0..self.length], name }) catch unreachable;
    }

    fn write(self: *TestFolder, name: []const u8, bytes: []const u8) ![]const u8 {
        try self.dir.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = bytes });
        return self.path(name);
    }
};

/// A slope from the left to the right and from the top to the bottom.
const Slope = struct {
    w: usize,
    h: usize,

    fn colour(self: Slope, x: usize, y: usize) [3]u8 {
        return .{ @intCast(x * 255 / self.w), @intCast(y * 255 / self.h), 90 };
    }

    pub fn row(self: Slope, y: usize, rgb: []u8) void {
        for (0..self.w) |x| rgb[x * 3 ..][0..3].* = self.colour(x, y);
    }
};

fn settle(reader: anytype) void {
    while (reader.isBusy()) {
        _ = reader.poll();
        std.testing.io.sleep(.fromMicroseconds(200), .awake) catch {};
    }
}

test "the first bytes say what a file is" {
    const zeros: [16]u8 = @splat(0);
    try std.testing.expectEqual(.png, kindOf("\x89PNG\r\n\x1a\n"));
    try std.testing.expectEqual(.jpeg, kindOf("\xff\xd8\xff\xe0" ++ zeros));
    try std.testing.expectEqual(.gif, kindOf("GIF89a" ++ zeros));
    try std.testing.expectEqual(.webp, kindOf("RIFF\x10\x00\x00\x00WEBPVP8 "));
    try std.testing.expectEqual(.bmp, kindOf("BM\x36\x10\x00\x00" ++ zeros));
    for ([_][]const u8{ "", "B", "BM", "BMW and other cars, a list", "RIFF\x10\x00\x00\x00WAVEfmt ", "# Notes for the trip", "\x89PNG" }) |text| try std.testing.expectEqual(null, kindOf(text));
}

test "a picture of any size fits the box with its proportions, and every pixel counts" {
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    test_reader.init(std.testing.io);
    defer test_reader.close();
    for ([_]struct { Slope, Size }{
        .{ .{ .w = 1640, .h = 1232 }, .{ .w = 32, .h = 24 } },
        .{ .{ .w = 2048, .h = 100 }, .{ .w = 32, .h = 2 } },
        .{ .{ .w = 3, .h = 1500 }, .{ .w = 1, .h = 24 } },
        .{ .{ .w = 33, .h = 25 }, .{ .w = 32, .h = 24 } },
        .{ .{ .w = 10, .h = 7 }, .{ .w = 10, .h = 7 } },
        .{ .{ .w = 1, .h = 1 }, .{ .w = 1, .h = 1 } },
    }) |case| {
        const slope, const size = case;
        const path = try folder.write("a picture", try test_encoder.encode(slope.w, slope.h, slope, &test_file));
        try std.testing.expectEqual(.png, kindOfFile(std.testing.io, .cwd(), path));
        test_reader.open(path);
        settle(&test_reader);
        try std.testing.expectEqual(.ready, test_reader.state);
        try std.testing.expectEqual(size, test_reader.size().?);
        for (0..size.h) |y| for (0..size.w) |x| {
            var sums: [3]u64 = @splat(0);
            var count: u64 = 0;
            for (y * slope.h / size.h..(y + 1) * slope.h / size.h) |from_y| for (x * slope.w / size.w..(x + 1) * slope.w / size.w) |from_x| {
                for (&sums, slope.colour(from_x, from_y)) |*sum, channel| sum.* += channel;
                count += 1;
            };
            const pixel = test_reader.at(x, y);
            for (pixel[0..3], sums) |channel, sum| try std.testing.expectEqual((sum + count / 2) / count, channel);
            try std.testing.expectEqual(255, pixel[3]);
        };
    }
}

test "pictures of 1 to 16 bits a channel are read, and what is clear shows what is behind" {
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    test_reader.init(std.testing.io);
    defer test_reader.close();
    const Case = struct { header: png.Header, rows: []const u8, pixel: [4]u8 };
    for ([_]Case{
        .{ .header = .{ .width = 2, .height = 1, .kind = .grey }, .rows = &.{ 0, 200, 9 }, .pixel = .{ 200, 200, 200, 255 } },
        .{ .header = .{ .width = 2, .height = 1, .kind = .rgba }, .rows = &.{ 0, 1, 2, 3, 0, 9, 9, 9, 9 }, .pixel = .{ 0, 0, 0, 0 } },
        .{ .header = .{ .width = 1, .height = 1, .kind = .rgba }, .rows = &.{ 0, 10, 20, 30, 40 }, .pixel = .{ 10, 20, 30, 40 } },
        .{ .header = .{ .width = 1, .height = 1, .kind = .rgb, .depth = 16 }, .rows = &.{ 0, 10, 99, 20, 99, 30, 99 }, .pixel = .{ 10, 20, 30, 255 } },
        .{ .header = .{ .width = 8, .height = 1, .kind = .palette, .depth = 1 }, .rows = &.{ 0, 0x80 }, .pixel = .{ 4, 5, 6, 255 } },
    }) |case| {
        var writer: std.Io.Writer = .fixed(&test_file);
        try png.writeStart(&writer, case.header);
        if (case.header.kind == .palette) try png.writeChunk(&writer, "PLTE", &.{ 1, 2, 3, 4, 5, 6 });
        try png.writeStored(&writer, case.rows);
        try png.writeChunk(&writer, "IEND", "");
        test_reader.open(try folder.write("small.png", writer.buffered()));
        settle(&test_reader);
        try std.testing.expectEqual(.ready, test_reader.state);
        try std.testing.expectEqual(case.pixel, test_reader.at(0, 0));
    }
    // The clear pixel shows the colour behind it, in the middle of its place.
    var writer: std.Io.Writer = .fixed(&test_file);
    try png.writeStart(&writer, .{ .width = 2, .height = 1 });
    try png.writeStored(&writer, &.{ 0, 255, 0, 0, 0, 0, 0, 255, 255 });
    try png.writeChunk(&writer, "IEND", "");
    test_reader.open(try folder.write("clear.png", writer.buffered()));
    settle(&test_reader);
    const behind: canvases.Color = .{ .r = 7, .g = 8, .b = 9 };
    test_canvas.setScale(1);
    test_reader.draw(&test_canvas, .{ .x = 10, .y = 20, .w = 32, .h = 25 }, behind);
    try std.testing.expectEqual(behind, test_canvas.pixels[32 * canvases.width + 25]);
    try std.testing.expectEqual(canvases.Color{ .r = 0, .g = 0, .b = 255 }, test_canvas.pixels[32 * canvases.width + 26]);
}

test "a file that is damaged, no picture, gone or a pipe says so, and the next one is read" {
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    test_reader.init(std.testing.io);
    defer test_reader.close();
    const slope: Slope = .{ .w = 300, .h = 200 };
    const good = try test_encoder.encode(slope.w, slope.h, slope, &test_file);
    for ([_]struct { []const u8, []const u8 }{
        .{ good[0 .. good.len / 2], "This picture is damaged." },
        .{ good[0..8], "This picture is damaged." },
        .{ "", "This file is no picture." },
        .{ "# Notes", "This file is no picture." },
    }) |case| {
        test_reader.open(try folder.write("broken.png", case[0]));
        settle(&test_reader);
        try std.testing.expectEqual(.failed, test_reader.state);
        try std.testing.expectEqualStrings(case[1], test_reader.problem());
        try std.testing.expectEqual(null, test_reader.size());
    }
    test_reader.open(folder.path("nothing.png"));
    settle(&test_reader);
    try std.testing.expectEqualStrings("This picture is gone.", test_reader.problem());
    if (builtin.os.tag != .windows) {
        var pipe_buffer: [1100]u8 = undefined;
        const pipe = try std.fmt.bufPrint(&pipe_buffer, "{s}", .{folder.path("pipe.png")});
        var pipes: paths.TestPipes = try .make(std.testing.io, &.{pipe});
        test_reader.open(pipe);
        settle(&test_reader);
        try pipes.expectNoWait();
        try std.testing.expectEqualStrings("Can't read this file.", test_reader.problem());
    }
    test_reader.open(try folder.write("good.png", good));
    settle(&test_reader);
    try std.testing.expectEqual(.ready, test_reader.state);
}

test "a picture that would take forever is refused by its header" {
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    test_reader.init(std.testing.io);
    defer test_reader.close();
    var writer: std.Io.Writer = .fixed(&test_file);
    try png.writeStart(&writer, .{ .width = 4096, .height = 2_000_000, .kind = .grey });
    try png.writeStored(&writer, &.{ 0, 0 });
    try png.writeChunk(&writer, "IEND", "");
    test_reader.open(try folder.write("endless.png", writer.buffered()));
    settle(&test_reader);
    try std.testing.expectEqualStrings("This picture is too large to show.", test_reader.problem());
}

test "a picture that nobody wants any more ends at once, and never shows in place of the next" {
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    test_reader.init(std.testing.io);
    defer test_reader.close();
    const large: Slope = .{ .w = 2048, .h = 1536 };
    const small: Slope = .{ .w = 5, .h = 4 };
    _ = try folder.write("large.png", try test_encoder.encode(large.w, large.h, large, &test_file));
    _ = try folder.write("small.png", try test_encoder.encode(small.w, small.h, small, &test_file));
    var prng: std.Random.DefaultPrng = .init(0x9ec);
    const random = prng.random();
    for (0..60) |_| {
        const is_large = random.boolean();
        test_reader.open(folder.path(if (is_large) "large.png" else "small.png"));
        try std.testing.expectEqual(null, if (test_reader.is_old) test_reader.size() else null);
        for (0..random.uintLessThan(usize, 20)) |_| {
            _ = test_reader.poll();
            if (test_reader.size()) |size| try std.testing.expectEqual(if (is_large) Size{ .w = 32, .h = 24 } else Size{ .w = 5, .h = 4 }, size);
            std.testing.io.sleep(.fromMicroseconds(random.uintLessThan(u32, 400)), .awake) catch {};
        }
        if (random.uintLessThan(u8, 4) == 0) {
            test_reader.clear();
            try std.testing.expectEqual(null, test_reader.size());
        }
    }
    test_reader.open(folder.path("large.png"));
    test_reader.close();
    try std.testing.expect(!test_reader.isBusy() and test_reader.size() == null);
    test_reader.open(folder.path("small.png"));
    settle(&test_reader);
    try std.testing.expectEqual(Size{ .w = 5, .h = 4 }, test_reader.size().?);
}

test "without a second task a picture is read at once" {
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    other_reader.init(threaded.io());
    defer other_reader.close();
    const slope: Slope = .{ .w = 64, .h = 48 };
    other_reader.open(try folder.write("a.png", try test_encoder.encode(slope.w, slope.h, slope, &test_file)));
    try std.testing.expect(other_reader.poll() and other_reader.state == .ready);
}

test "another kind of picture comes from ffmpeg, and without it the reason is clear" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    test_reader.init(std.testing.io);
    defer test_reader.close();
    var photo_buffer: [1100]u8 = undefined;
    const photo = try std.fmt.bufPrint(&photo_buffer, "{s}", .{try folder.write("photo-%d", "\xff\xd8\xff made up")});
    test_reader.ffmpeg = "qubix-no-such-program";
    test_reader.open(photo);
    settle(&test_reader);
    try std.testing.expectEqualStrings("This kind of picture needs ffmpeg.", test_reader.problem());
    // Scripts stand in for it: one that works, and others that fail, write too little or a wrong size.
    const header = "P7\\nWIDTH 2\\nHEIGHT 1\\nDEPTH 4\\nMAXVAL 255\\nTUPLTYPE RGB_ALPHA\\nENDHDR\\n";
    for ([_]struct { []const u8, ?[]const u8 }{
        .{ "printf '" ++ header ++ "abcd123\\377'", null },
        .{ "printf '" ++ header ++ "abcd12'", "This picture is damaged." },
        .{ "printf 'P7\\nWIDTH 33\\nHEIGHT 1\\nENDHDR\\n'; head -c 200 /dev/zero", "This picture is damaged." },
        .{ "printf 'P7\\nWIDTH 0\\nHEIGHT 1\\nENDHDR\\n'", "This picture is damaged." },
        .{ "echo nothing", "This picture is damaged." },
        .{ "head -c 100000 /dev/zero", "This picture is damaged." },
        .{ "echo 'Picture size 9000x9000 exceeds specified max pixel count 25000000' >&2; exit 1", "This picture is too large to show." },
    }, 0..) |case, number| {
        // Another name for each: a program that still runs can't be written.
        var script_buffer: [600]u8 = undefined;
        var name_buffer: [32]u8 = undefined;
        const name = try std.fmt.bufPrint(&name_buffer, "ffmpeg-{d}", .{number});
        try folder.dir.dir.writeFile(std.testing.io, .{
            .sub_path = name,
            .data = try std.fmt.bufPrint(&script_buffer, "#!/bin/sh\n{s}\n", .{case[0]}),
            .flags = .{ .permissions = .executable_file },
        });
        var program_buffer: [1100]u8 = undefined;
        test_reader.ffmpeg = try std.fmt.bufPrint(&program_buffer, "{s}", .{folder.path(name)});
        test_reader.open(photo);
        settle(&test_reader);
        errdefer std.debug.print("{s}\n", .{case[0]});
        if (case[1]) |problem| {
            try std.testing.expectEqual(.failed, test_reader.state);
            try std.testing.expectEqualStrings(problem, test_reader.problem());
            continue;
        }
        try std.testing.expectEqual(.ready, test_reader.state);
        try std.testing.expectEqual([4]u8{ 'a', 'b', 'c', 'd' }, test_reader.at(0, 0));
    }
}

test "ffmpeg, where it is installed, reads the kinds that the kit doesn't" {
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    test_reader.init(std.testing.io);
    defer test_reader.close();
    // A GIF of one red pixel, and the smallest interlaced PNG.
    const gif = "GIF89a\x01\x00\x01\x00\x80\x00\x00\xff\x00\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;";
    var writer: std.Io.Writer = .fixed(&test_file);
    try png.writeStart(&writer, .{ .width = 1, .height = 1, .kind = .rgb });
    try png.writeStored(&writer, &.{ 0, 255, 0, 0 });
    try png.writeChunk(&writer, "IEND", "");
    test_file[28] = 1;
    std.mem.writeInt(u32, test_file[29..33], std.hash.Crc32.hash(test_file[12..29]), .big);
    for ([_][]const u8{ gif, writer.buffered() }) |bytes| {
        test_reader.open(try folder.write("red %03d", bytes));
        settle(&test_reader);
        if (test_reader.cause == error.NoFfmpeg) return error.SkipZigTest;
        try std.testing.expectEqual(.ready, test_reader.state);
        try std.testing.expectEqual(Size{ .w = 1, .h = 1 }, test_reader.size().?);
        try std.testing.expectEqual([4]u8{ 255, 0, 0, 255 }, test_reader.at(0, 0));
    }
}

test "files with wrong bytes never break it" {
    var folder: TestFolder = undefined;
    try folder.make();
    defer folder.dir.cleanup();
    test_reader.init(std.testing.io);
    defer test_reader.close();
    // Nothing goes to the real one, which would take its time for each file.
    test_reader.ffmpeg = "qubix-no-such-program";
    const slope: Slope = .{ .w = 60, .h = 40 };
    var prng: std.Random.DefaultPrng = .init(0xf122);
    const random = prng.random();
    var failed: usize = 0;
    for (0..1500) |_| {
        const good = try test_encoder.encode(slope.w, slope.h, slope, &test_file);
        for (0..random.intRangeAtMost(usize, 1, 4)) |_| test_file[random.intRangeLessThan(usize, 8, good.len)] = random.int(u8);
        test_reader.open(try folder.write("a.png", test_file[0..if (random.boolean()) good.len else random.uintAtMost(usize, good.len)]));
        settle(&test_reader);
        try std.testing.expect(test_reader.state == .ready or test_reader.state == .failed);
        if (test_reader.state == .failed) failed += 1;
    }
    try std.testing.expect(failed > 1400);
}
