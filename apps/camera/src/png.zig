//! Photos as PNG files, written and read by the kit. The kit's reader also takes the kinds that other programs write, 16 bits too. Opacity is dropped.

const std = @import("std");
const kit = @import("kit");
const image = @import("image.zig");

const png = kit.png;

pub const maxEncodedSize = png.maxEncodedSize;

/// Part of a picture, row by row.
const Area = struct {
    picture: image.Image,
    area: image.Crop,

    pub fn row(self: Area, y: usize, rgb: []u8) void {
        @memcpy(rgb, self.picture.rgb[((self.area.y + y) * self.picture.width + self.area.x) * 3 ..][0..rgb.len]);
    }
};

pub const Encoder = struct {
    encoder: png.Encoder(image.max_width) = .{},

    /// Encodes part of a picture into `out`, and returns the bytes of the file.
    pub fn encode(self: *Encoder, picture: image.Image, area: image.Crop, out: []u8) ![]const u8 {
        return self.encoder.encode(area.w, area.h, Area{ .picture = picture, .area = area }, out);
    }
};

/// Hands rows on as RGB.
fn WithoutOpacity(comptime Sink: type) type {
    return struct {
        sink: Sink,
        rgb: *[image.max_width * 3]u8,

        pub fn begin(self: @This(), width: usize, height: usize) !void {
            try self.sink.begin(width, height);
        }

        pub fn row(self: @This(), y: usize, pixels: []const [4]u8) void {
            for (pixels, 0..) |pixel, x| self.rgb[x * 3 ..][0..3].* = pixel[0..3].*;
            self.sink.row(y, self.rgb[0 .. pixels.len * 3]);
        }
    };
}

pub const Decoder = struct {
    reader: png.Reader(.{ .max_width = image.max_width, .max_depth = 16 }) = .{},
    rgb: [image.max_width * 3]u8 = undefined,
    /// Pieces of a file.
    pieces: [64 * 1024]u8 = undefined,

    /// Reads a PNG and hands each row to `sink` as RGB: `sink.begin(width, height)` first, then
    /// `sink.row(y, rgb)` for each.
    pub fn decode(self: *Decoder, bytes: []const u8, sink: anytype) !void {
        try self.reader.read(bytes, WithoutOpacity(@TypeOf(sink)){ .sink = sink, .rgb = &self.rgb });
    }

    /// Reads a file the same way, a piece at a time.
    pub fn decodeFile(self: *Decoder, io: std.Io, file: std.Io.File, sink: anytype) !void {
        var input = file.reader(io, &self.pieces);
        try self.reader.readFrom(&input.interface, WithoutOpacity(@TypeOf(sink)){ .sink = sink, .rgb = &self.rgb });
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
        try test_decoder.decode(encoded, &sink);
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
    try std.testing.expectError(error.NotPng, test_decoder.decode("GIF89a", &sink));
    try std.testing.expectError(error.Truncated, test_decoder.decode(test_file[0 .. encoded.len / 2], &sink));
    test_file[40] ^= 0xFF;
    try std.testing.expectError(error.BadChecksum, test_decoder.decode(test_file[0..encoded.len], &sink));
    var tiny: [4]u8 = undefined;
    var too_small: image.Copy = .{ .out = &tiny };
    const again = try test_encoder.encode(picture, .{ .x = 0, .y = 0, .w = 64, .h = 48 }, &test_file);
    try std.testing.expectError(error.TooLarge, test_decoder.decode(again, &too_small));
}
