//! Screenshots: what the display shows, saved as a PNG in screenshots, in QUBIX_HOME or else in HOME.
//!
//! The system takes them with Fn+J, whatever is in front: it reads the display itself, so an app
//! needs no code for it, and an official app can be pictured too. A file is named by the local time,
//! such as screenshot-20261222-141502.png, and a second one in the same second gets a number.

const std = @import("std");
const canvases = @import("canvas.zig");
const paths = @import("paths.zig");
const png = @import("png.zig");
const time = @import("time.zig");

pub const folder_name = "screenshots";
const max_width = canvases.width * canvases.max_scale;
const max_name = 48;

// Too large for the stack.
var encoder: png.Encoder(max_width) = .{};
var file: [png.maxEncodedSize(max_width, canvases.height * canvases.max_scale)]u8 = undefined;

/// A frame in RGB565 at a render scale, row by row.
const Frame = struct {
    pixels: []const u8,
    width: usize,

    pub fn row(self: Frame, y: usize, rgb: []u8) void {
        for (0..self.width) |x| {
            const value = std.mem.readInt(u16, self.pixels[(y * self.width + x) * 2 ..][0..2], .little);
            const red: u8 = @intCast(value >> 11);
            const green: u8 = @intCast((value >> 5) & 0x3F);
            const blue: u8 = @intCast(value & 0x1F);
            rgb[x * 3 ..][0..3].* = .{ red << 3 | red >> 2, green << 2 | green >> 4, blue << 3 | blue >> 2 };
        }
    }
};

/// The name of the `number`th screenshot of the same second, counting from 1.
fn makeName(buffer: *[max_name]u8, at: time.DateTime, number: usize) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    writer.print("screenshot-{d:0>4}{d:0>2}{d:0>2}-{d:0>2}{d:0>2}{d:0>2}", .{ at.year, at.month, at.day, at.hour, at.minute, at.second }) catch unreachable;
    if (number > 1) writer.print("-{d}", .{number}) catch unreachable;
    writer.writeAll(".png") catch unreachable;
    return writer.buffered();
}

/// Saves a frame at a render scale in the folder of screenshots in `home`.
fn saveIn(io: std.Io, home: []const u8, at: time.DateTime, pixels: []const u8, scale: usize) !void {
    var home_folder = try std.Io.Dir.cwd().openDir(io, home, .{});
    defer home_folder.close(io);
    try home_folder.createDirPath(io, folder_name);
    var folder = try home_folder.openDir(io, folder_name, .{});
    defer folder.close(io);
    const width = canvases.width * scale;
    const bytes = try encoder.encode(width, canvases.height * scale, Frame{ .pixels = pixels, .width = width }, &file);
    var buffer: [max_name]u8 = undefined;
    for (1..100) |number| {
        const name = makeName(&buffer, at, number);
        const saved = folder.createFile(io, name, .{ .exclusive = true }) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
        defer saved.close(io);
        // Half a picture is worse than none, as on a full disk.
        errdefer folder.deleteFile(io, name) catch {};
        return saved.writeStreamingAll(io, bytes);
    }
    return error.PathAlreadyExists;
}

/// Saves a frame at a render scale as a new screenshot. Returns whether that worked.
pub fn save(io: std.Io, environment: *const std.process.Environ.Map, pixels: []const u8, scale: usize) bool {
    const home = paths.home(environment) orelse return false;
    const now = std.Io.Clock.real.now(io).toSeconds();
    saveIn(io, home, time.Zone.load(io, environment).local(now), pixels, scale) catch |err| {
        std.log.info("can't save a screenshot: {t}", .{err});
        return false;
    };
    return true;
}

test "a screenshot is a PNG of the frame, and a second one gets a number" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const home = home_buffer[0..try directory.dir.realPathFile(io, ".", &home_buffer)];
    // Red, with one green pixel.
    var pixels: [canvases.width * canvases.height * 2]u8 = undefined;
    for (0..pixels.len / 2) |index| std.mem.writeInt(u16, pixels[index * 2 ..][0..2], if (index == canvases.width + 2) 0x07E0 else 0xF800, .little);
    const at: time.DateTime = .{ .year = 2026, .month = 12, .day = 22, .hour = 14, .minute = 15, .second = 2 };
    for (0..2) |_| try saveIn(io, home, at, &pixels, 1);
    try directory.dir.access(io, "screenshots/screenshot-20261222-141502.png", .{});

    const Rows = struct {
        seen: usize = 0,
        green: usize = 0,

        pub fn begin(_: *@This(), width: usize, height: usize) !void {
            try std.testing.expectEqual(.{ canvases.width, canvases.height }, .{ width, height });
        }

        pub fn row(self: *@This(), y: usize, line: []const [4]u8) void {
            self.seen += 1;
            for (line, 0..) |pixel, x| if (std.mem.eql(u8, pixel[0..3], &.{ 0, 255, 0 })) {
                self.green = y * canvases.width + x;
            };
        }
    };
    var rows: Rows = .{};
    var reader: png.Reader(.{ .max_width = canvases.width }) = .{};
    var saved: [16 * 1024]u8 = undefined;
    const bytes = try directory.dir.readFile(io, "screenshots/screenshot-20261222-141502-2.png", &saved);
    try reader.read(bytes, &rows);
    try std.testing.expectEqual(Rows{ .seen = canvases.height, .green = canvases.width + 2 }, rows);
}

test "without a home nothing is saved" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expect(!save(std.testing.io, &environment, &.{}, 1));
}
