//! Photos as PNG files. They are saved as 8-bit RGB, compressed with the standard library's deflate.
//! The kit's reader also takes the kinds that other programs write, 16 bits too. Opacity is dropped.

const std = @import("std");
const kit = @import("kit");
const image = @import("image.zig");

const flate = std.compress.flate;
const png = kit.png;

/// The most bytes a PNG of this size can take: the rows, the blocks of deflate that store data
/// as it is, and the chunks around them.
pub fn maxEncodedSize(width: usize, height: usize) usize {
    const rows = (width * 3 + 1) * height;
    return rows + rows / 1000 + 1024;
}

pub const Encoder = struct {
    deflate: flate.Compress = undefined,
    window: [flate.max_window_len]u8 = undefined,
    line: [image.max_width * 3 + 1]u8 = undefined,

    /// Encodes part of a picture into `out`, and returns the bytes of the file.
    pub fn encode(self: *Encoder, picture: image.Image, area: image.Crop, out: []u8) ![]const u8 {
        if (area.w == 0 or area.h == 0 or area.w > image.max_width) return error.TooLarge;
        var writer: std.Io.Writer = .fixed(out);
        try png.writeStart(&writer, .{ .width = @intCast(area.w), .height = @intCast(area.h), .kind = .rgb });
        // The data's length comes first, so it is filled in once the data is there.
        const start = writer.end;
        try writer.writeAll("\x00\x00\x00\x00IDAT");
        // The fastest level: a photo on the device is saved while you wait.
        self.deflate = try .init(&writer, &self.window, .zlib, .fastest);
        const line = self.line[0 .. area.w * 3 + 1];
        for (0..area.h) |y| {
            const pixels = picture.rgb[((area.y + y) * picture.width + area.x) * 3 ..][0 .. area.w * 3];
            // Filter Sub: each byte less the one a pixel to its left, which suits photos.
            line[0] = 1;
            for (pixels, 0..) |byte, index| line[1 + index] = if (index < 3) byte else byte -% pixels[index - 3];
            try self.deflate.writer.writeAll(line);
        }
        try self.deflate.finish();
        const data = writer.buffered()[start + 8 ..];
        std.mem.writeInt(u32, out[start..][0..4], @intCast(data.len), .big);
        try writer.writeInt(u32, std.hash.Crc32.hash(writer.buffered()[start + 4 ..]), .big);
        try png.writeChunk(&writer, "IEND", "");
        return writer.buffered();
    }
};

/// Hands rows on as RGB.
fn WithoutOpacity(comptime Sink: type) type {
    return struct {
        sink: Sink,
        rgb: *[image.max_width * 3]u8,

        pub fn begin(self: *@This(), width: usize, height: usize) !void {
            try self.sink.begin(width, height);
        }

        pub fn row(self: *@This(), y: usize, pixels: []const [4]u8) void {
            for (pixels, 0..) |pixel, x| self.rgb[x * 3 ..][0..3].* = pixel[0..3].*;
            self.sink.row(y, self.rgb[0 .. pixels.len * 3]);
        }
    };
}

pub const Decoder = struct {
    reader: png.Reader(.{ .max_width = image.max_width, .max_depth = 16 }) = .{},
    rgb: [image.max_width * 3]u8 = undefined,

    /// Reads a PNG and hands each row to `sink` as RGB: `sink.begin(width, height)` first, then
    /// `sink.row(y, rgb)` for each. `bytes` changes.
    pub fn decode(self: *Decoder, bytes: []u8, sink: anytype) !void {
        var rows: WithoutOpacity(@TypeOf(sink)) = .{ .sink = sink, .rgb = &self.rgb };
        try self.reader.read(bytes, &rows);
    }
};

// Too large for the stack.
var test_encoder: Encoder = .{};
var test_decoder: Decoder = .{};
var test_file: [64 * 1024]u8 = undefined;
var test_pixels: [64 * 48 * 3]u8 = undefined;

fn testPicture() image.Image {
    for (0..48) |y| for (0..64) |x| {
        test_pixels[(y * 64 + x) * 3 ..][0..3].* = .{ @intCast(x * 4), @intCast(y * 5), @intCast((x * y) % 256) };
    };
    return .{ .width = 64, .height = 48, .rgb = &test_pixels };
}

test "a PNG that is written reads back the same, whole or cropped" {
    const picture = testPicture();
    var copied: [64 * 48 * 3]u8 = undefined;
    for ([_]image.Crop{ .{ .x = 0, .y = 0, .w = 64, .h = 48 }, .{ .x = 10, .y = 7, .w = 21, .h = 13 } }) |area| {
        const encoded = try test_encoder.encode(picture, area, &test_file);
        try std.testing.expect(encoded.len <= maxEncodedSize(area.w, area.h));
        var sink: image.Copy = .{ .out = &copied };
        try test_decoder.decode(@constCast(encoded), &sink);
        const read = sink.image();
        try std.testing.expectEqual(area.w, read.width);
        try std.testing.expectEqual(area.h, read.height);
        for (0..area.h) |y| for (0..area.w) |x| {
            try std.testing.expectEqual(picture.at(area.x + x, area.y + y), read.at(x, y));
        };
    }
}

test "a file too small to hold the picture is an error, not a broken file" {
    const picture = testPicture();
    var small: [200]u8 = undefined;
    try std.testing.expectError(error.WriteFailed, test_encoder.encode(picture, .{ .x = 0, .y = 0, .w = 64, .h = 48 }, &small));
}

test "damaged files are refused" {
    const picture = testPicture();
    var copied: [64 * 48 * 3]u8 = undefined;
    var sink: image.Copy = .{ .out = &copied };
    const encoded = try test_encoder.encode(picture, .{ .x = 0, .y = 0, .w = 64, .h = 48 }, &test_file);
    try std.testing.expectError(error.NotPng, test_decoder.decode(@constCast("GIF89a"), &sink));
    try std.testing.expectError(error.Truncated, test_decoder.decode(test_file[0 .. encoded.len / 2], &sink));
    test_file[40] ^= 0xFF;
    try std.testing.expectError(error.BadChecksum, test_decoder.decode(test_file[0..encoded.len], &sink));
    var tiny: [4]u8 = undefined;
    var too_small: image.Copy = .{ .out = &tiny };
    const again = try test_encoder.encode(picture, .{ .x = 0, .y = 0, .w = 64, .h = 48 }, &test_file);
    try std.testing.expectError(error.TooLarge, test_decoder.decode(@constCast(again), &too_small));
}
