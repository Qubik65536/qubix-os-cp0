//! PNG, written and read without a library. Photos are saved as 8-bit RGB, compressed with the
//! standard library's deflate. Reading also takes the kinds that other programs write: grey,
//! RGB or a palette, with or without alpha, 8 or 16 bits, not interlaced. Alpha is dropped.

const std = @import("std");
const image = @import("image.zig");

const flate = std.compress.flate;
const signature = "\x89PNG\r\n\x1a\n";

/// The most bytes a PNG of this size can take: the rows, the blocks of deflate that store data
/// as it is, and the chunks around them.
pub fn maxEncodedSize(width: usize, height: usize) usize {
    const rows = (width * 3 + 1) * height;
    return rows + rows / 1000 + 1024;
}

fn writeChunk(writer: *std.Io.Writer, kind: *const [4]u8, data: []const u8) !void {
    try writer.writeInt(u32, @intCast(data.len), .big);
    try writer.writeAll(kind);
    try writer.writeAll(data);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(data);
    try writer.writeInt(u32, crc.final(), .big);
}

pub const Encoder = struct {
    deflate: flate.Compress = undefined,
    window: [flate.max_window_len]u8 = undefined,
    line: [image.max_width * 3 + 1]u8 = undefined,

    /// Encodes part of a picture into `out`, and returns the bytes of the file.
    pub fn encode(self: *Encoder, picture: image.Image, area: image.Crop, out: []u8) ![]const u8 {
        if (area.w == 0 or area.h == 0 or area.w > image.max_width) return error.TooLarge;
        var writer: std.Io.Writer = .fixed(out);
        try writer.writeAll(signature);
        var header: [13]u8 = undefined;
        std.mem.writeInt(u32, header[0..4], @intCast(area.w), .big);
        std.mem.writeInt(u32, header[4..8], @intCast(area.h), .big);
        // 8 bits, RGB, then the only compression, filtering and no interlacing.
        header[8..13].* = .{ 8, 2, 0, 0, 0 };
        try writeChunk(&writer, "IHDR", &header);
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
        try writeChunk(&writer, "IEND", "");
        return writer.buffered();
    }
};

fn paeth(left: u8, above: u8, corner: u8) u8 {
    const estimate = @as(i16, left) + above - corner;
    const to_left = @abs(estimate - left);
    const to_above = @abs(estimate - above);
    const to_corner = @abs(estimate - corner);
    if (to_left <= to_above and to_left <= to_corner) return left;
    if (to_above <= to_corner) return above;
    return corner;
}

/// Undoes the filter of one row, given the row above it, already undone.
fn unfilter(filter: u8, line: []u8, above: []const u8, step: usize) !void {
    switch (filter) {
        0 => {},
        1 => for (step..line.len) |index| {
            line[index] +%= line[index - step];
        },
        2 => for (line, above) |*byte, up| {
            byte.* +%= up;
        },
        3 => for (line, above, 0..) |*byte, up, index| {
            const left: u16 = if (index >= step) line[index - step] else 0;
            byte.* +%= @intCast((left + up) / 2);
        },
        4 => for (line, above, 0..) |*byte, up, index| {
            const left = if (index >= step) line[index - step] else 0;
            const corner = if (index >= step) above[index - step] else 0;
            byte.* +%= paeth(left, up, corner);
        },
        else => return error.BadFilter,
    }
}

pub const Decoder = struct {
    inflate: flate.Decompress = undefined,
    window: [flate.max_window_len]u8 = undefined,
    /// The row being read and the one above it. 16-bit RGBA takes 8 bytes a pixel.
    lines: [2][image.max_width * 8 + 1]u8 = undefined,
    rgb: [image.max_width * 3]u8 = undefined,
    palette: [256 * 3]u8 = undefined,

    /// Reads a PNG and hands each row to `sink` as RGB: `sink.begin(width, height)` first, then
    /// `sink.row(y, rgb)` for each. The data of the IDAT chunks is moved together within
    /// `bytes`, which changes.
    pub fn decode(self: *Decoder, bytes: []u8, sink: anytype) !void {
        if (bytes.len < signature.len or !std.mem.eql(u8, bytes[0..signature.len], signature)) return error.NotPng;
        var at: usize = signature.len;
        var data_end: usize = 0;
        var header: ?[13]u8 = null;
        var colours: usize = 0;
        while (true) {
            if (bytes.len - at < 12) return error.Truncated;
            const length = std.mem.readInt(u32, bytes[at..][0..4], .big);
            if (length > bytes.len - at - 12) return error.Truncated;
            const kind = bytes[at + 4 ..][0..4];
            const data = bytes[at + 8 ..][0..length];
            if (std.hash.Crc32.hash(bytes[at + 4 .. at + 8 + length]) != std.mem.readInt(u32, bytes[at + 8 + length ..][0..4], .big)) return error.BadChecksum;
            if (std.mem.eql(u8, kind, "IHDR")) {
                if (length != 13) return error.BadHeader;
                header = data[0..13].*;
            } else if (std.mem.eql(u8, kind, "PLTE")) {
                if (length % 3 != 0 or length > self.palette.len) return error.BadPalette;
                @memcpy(self.palette[0..length], data);
                colours = length / 3;
            } else if (std.mem.eql(u8, kind, "IDAT")) {
                // Earlier chunks have been read, so their bytes can be written over.
                std.mem.copyForwards(u8, bytes[data_end..][0..length], data);
                data_end += length;
            } else if (std.mem.eql(u8, kind, "IEND")) break;
            at += 12 + length;
        }
        const ihdr = header orelse return error.BadHeader;
        const width = std.mem.readInt(u32, ihdr[0..4], .big);
        const height = std.mem.readInt(u32, ihdr[4..8], .big);
        const depth = ihdr[8];
        const kind = ihdr[9];
        if (ihdr[10] != 0 or ihdr[11] != 0 or ihdr[12] != 0) return error.Unsupported;
        if (width == 0 or height == 0) return error.BadHeader;
        if (width > image.max_width) return error.TooLarge;
        const channels: usize = switch (kind) {
            0, 3 => 1,
            4 => 2,
            2 => 3,
            6 => 4,
            else => return error.Unsupported,
        };
        if (depth != 8 and (depth != 16 or kind == 3)) return error.Unsupported;
        const sample: usize = depth / 8;
        const step = channels * sample;
        const stride = width * step;
        try sink.begin(width, height);

        var input: std.Io.Reader = .fixed(bytes[0..data_end]);
        self.inflate = .init(&input, .zlib, &self.window);
        var current: usize = 0;
        @memset(self.lines[1][0 .. stride + 1], 0);
        for (0..height) |y| {
            const line = self.lines[current][0 .. stride + 1];
            const above = self.lines[1 - current][1 .. stride + 1];
            self.inflate.reader.readSliceAll(line) catch return error.Truncated;
            try unfilter(line[0], line[1..], above, step);
            const pixels = line[1..];
            for (0..width) |x| {
                const first = x * step;
                const out = self.rgb[x * 3 ..][0..3];
                switch (kind) {
                    0, 4 => out.* = @splat(pixels[first]),
                    2, 6 => out.* = .{ pixels[first], pixels[first + sample], pixels[first + 2 * sample] },
                    3 => {
                        const index = pixels[first];
                        if (index >= colours) return error.BadPalette;
                        out.* = self.palette[index * 3 ..][0..3].*;
                    },
                    else => unreachable,
                }
            }
            sink.row(y, self.rgb[0 .. width * 3]);
            current = 1 - current;
        }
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

/// A tiny PNG in a kind the app never writes: 2 by 2, a palette of two colours, with every
/// filter that makes sense for it. Made with the encoder's chunk writer.
fn paletteFile(buffer: []u8) ![]u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    try writer.writeAll(signature);
    try writeChunk(&writer, "IHDR", &.{ 0, 0, 0, 2, 0, 0, 0, 2, 8, 3, 0, 0, 0 });
    try writeChunk(&writer, "PLTE", &.{ 255, 0, 0, 0, 0, 255 });
    // Stored zlib data: rows "0 0 1" (no filter) and "2 1 255" (Up, so 1 and 0).
    const rows = [_]u8{ 0, 0, 1, 2, 1, 255 };
    var data: [64]u8 = undefined;
    var data_writer: std.Io.Writer = .fixed(&data);
    try data_writer.writeAll(&.{ 0x78, 0x01, 1, rows.len, 0, ~@as(u8, rows.len), 0xFF });
    try data_writer.writeAll(&rows);
    try data_writer.writeInt(u32, std.hash.Adler32.hash(&rows), .big);
    try writeChunk(&writer, "IDAT", data_writer.buffered());
    try writeChunk(&writer, "IEND", "");
    return writer.buffered();
}

test "a palette PNG with filters is read" {
    var buffer: [256]u8 = undefined;
    var copied: [12]u8 = undefined;
    var sink: image.Copy = .{ .out = &copied };
    try test_decoder.decode(try paletteFile(&buffer), &sink);
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 0, 0, 255, 0, 0, 255, 255, 0, 0 }, &copied);
}

test "the Paeth predictor picks the nearest neighbour" {
    try std.testing.expectEqual(10, paeth(10, 20, 20));
    try std.testing.expectEqual(20, paeth(10, 20, 10));
    try std.testing.expectEqual(15, paeth(10, 20, 15));
}
