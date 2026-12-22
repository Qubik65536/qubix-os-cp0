//! PNG files, read row by row without a library, and the parts of writing one. A file is untrusted
//! input: every length is checked before it is used, and no more is unpacked than the rows that the
//! header promises, so a small file can't grow without end.

const std = @import("std");

const flate = std.compress.flate;
const signature = "\x89PNG\r\n\x1a\n";

/// What a pixel is made of, with the numbers of the file format.
pub const Kind = enum(u8) {
    grey = 0,
    rgb = 2,
    palette = 3,
    grey_alpha = 4,
    rgba = 6,

    fn channels(self: Kind) usize {
        return switch (self) {
            .grey, .palette => 1,
            .grey_alpha => 2,
            .rgb => 3,
            .rgba => 4,
        };
    }
};

pub const Header = struct {
    width: u32,
    height: u32,
    /// Bits of a channel, or of an index into the palette.
    depth: u8 = 8,
    kind: Kind = .rgba,

    fn bitsPerPixel(self: Header) usize {
        return self.kind.channels() * self.depth;
    }

    /// The bytes of a row, without its filter.
    fn rowSize(self: Header) usize {
        return (self.width * self.bitsPerPixel() + 7) / 8;
    }
};

/// What a reader takes. It has room for a row of the widest picture.
pub const Options = struct {
    max_width: usize,
    max_height: usize = std.math.maxInt(u31),
    /// 8, or 16 for pictures with 16 bits a channel too, of which the first 8 count.
    max_depth: u8 = 8,
};

pub fn writeSignature(writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.writeAll(signature);
}

pub fn writeChunk(writer: *std.Io.Writer, kind: *const [4]u8, data: []const u8) std.Io.Writer.Error!void {
    try writer.writeInt(u32, @intCast(data.len), .big);
    try writer.writeAll(kind);
    try writer.writeAll(data);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(data);
    try writer.writeInt(u32, crc.final(), .big);
}

/// The signature and the header, which start every file.
pub fn writeStart(writer: *std.Io.Writer, header: Header) std.Io.Writer.Error!void {
    try writeSignature(writer);
    var data: [13]u8 = undefined;
    std.mem.writeInt(u32, data[0..4], header.width, .big);
    std.mem.writeInt(u32, data[4..8], header.height, .big);
    // Then the only compression, the only set of filters, and no interlacing.
    data[8..13].* = .{ header.depth, @backingInt(header.kind), 0, 0, 0 };
    try writeChunk(writer, "IHDR", &data);
}

/// The rows, each after the byte of its filter, as data that isn't compressed: enough for the small
/// pictures of tests and samples. At most 65535 bytes, one block of deflate.
pub fn writeStored(writer: *std.Io.Writer, rows: []const u8) std.Io.Writer.Error!void {
    const length: u16 = @intCast(rows.len);
    var start: [7]u8 = .{ 0x78, 0x01, 1, 0, 0, 0, 0 };
    std.mem.writeInt(u16, start[3..5], length, .little);
    std.mem.writeInt(u16, start[5..7], ~length, .little);
    var sum: [4]u8 = undefined;
    std.mem.writeInt(u32, &sum, std.hash.Adler32.hash(rows), .big);
    try writer.writeInt(u32, @intCast(start.len + rows.len + sum.len), .big);
    var crc = std.hash.Crc32.init();
    for ([_][]const u8{ "IDAT", &start, rows, &sum }) |part| {
        try writer.writeAll(part);
        crc.update(part);
    }
    try writer.writeInt(u32, crc.final(), .big);
}

/// The most bytes a picture of this size can take from an Encoder: the rows, the blocks of deflate
/// that store data as it is, and the chunks around them.
pub fn maxEncodedSize(width: usize, height: usize) usize {
    const rows = (width * 3 + 1) * height;
    return rows + rows / 1000 + 1024;
}

/// Writes pictures as 8-bit RGB, compressed at the fastest level: the device saves one while you
/// wait. Too large for the stack.
pub fn Encoder(comptime max_width: usize) type {
    return struct {
        const Self = @This();

        deflate: std.compress.flate.Compress = undefined,
        window: [std.compress.flate.max_window_len]u8 = undefined,
        rgb: [max_width * 3]u8 = undefined,
        line: [max_width * 3 + 1]u8 = undefined,

        /// Encodes a picture into `out`, and returns the bytes of the file. `source.row(y, rgb)` fills in
        /// each row.
        pub fn encode(self: *Self, width: usize, height: usize, source: anytype, out: []u8) ![]const u8 {
            if (width == 0 or height == 0 or width > max_width) return error.TooLarge;
            var writer: std.Io.Writer = .fixed(out);
            try writeStart(&writer, .{ .width = @intCast(width), .height = @intCast(height), .kind = .rgb });
            // The data's length comes first, so it is filled in once the data is there.
            const start = writer.end;
            try writer.writeAll("\x00\x00\x00\x00IDAT");
            self.deflate = try .init(&writer, &self.window, .zlib, .fastest);
            const pixels = self.rgb[0 .. width * 3];
            const line = self.line[0 .. width * 3 + 1];
            for (0..height) |y| {
                source.row(y, pixels);
                // Filter Sub: each byte less the one a pixel to its left, which suits photos and areas
                // of one colour.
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
}

fn paeth(left: u8, above: u8, corner: u8) u8 {
    const estimate = @as(i16, left) + above - corner;
    const to_left = @abs(estimate - left);
    const to_above = @abs(estimate - above);
    const to_corner = @abs(estimate - corner);
    if (to_left <= to_above and to_left <= to_corner) return left;
    if (to_above <= to_corner) return above;
    return corner;
}

/// Undoes the filter of one row, given the row above it, already undone. `step` is the bytes of a
/// pixel, at least 1.
fn unfilter(filter: u8, line: []u8, above: []const u8, step: usize) error{BadFilter}!void {
    switch (filter) {
        0 => {},
        // A row of a narrow picture can be shorter than a step.
        1 => for (@min(step, line.len)..line.len) |index| {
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

fn readHeader(data: *const [13]u8, options: Options) !Header {
    const kind = std.enums.fromInt(Kind, data[9]) orelse return error.Unsupported;
    const header: Header = .{
        .width = std.mem.readInt(u32, data[0..4], .big),
        .height = std.mem.readInt(u32, data[4..8], .big),
        .depth = data[8],
        .kind = kind,
    };
    if (header.width == 0 or header.height == 0) return error.BadHeader;
    if (header.width > options.max_width or header.height > options.max_height) return error.TooLarge;
    const is_known = switch (header.depth) {
        8 => true,
        1, 2, 4 => kind == .palette,
        16 => kind != .palette and options.max_depth == 16,
        else => false,
    };
    // The last byte is 1 for an interlaced picture.
    if (!is_known or data[10] != 0 or data[11] != 0 or data[12] != 0) return error.Unsupported;
    return header;
}

/// Reads PNG files: grey, RGB or a palette, with or without transparency, not interlaced. Too large
/// for the stack.
pub fn Reader(comptime options: Options) type {
    return struct {
        const Self = @This();

        inflate: flate.Decompress = undefined,
        window: [flate.max_window_len]u8 = undefined,
        /// The row being read and the one above it, each after its filter.
        lines: [2][options.max_width * 4 * (options.max_depth / 8) + 1]u8 = undefined,
        pixels: [options.max_width][4]u8 = undefined,
        palette: [256][4]u8 = undefined,

        /// Turns a row into pixels of red, green, blue and opacity.
        fn convert(self: *Self, header: Header, line: []const u8, colours: usize, transparent: ?[6]u8) error{BadPalette}!void {
            const sample: usize = header.depth / 8;
            const step = header.kind.channels() * sample;
            for (self.pixels[0..header.width], 0..) |*pixel, x| {
                if (header.kind == .palette) {
                    const bit = x * header.depth;
                    const shift: u3 = @intCast(8 - header.depth - bit % 8);
                    const mask = @as(u16, 1) << @intCast(header.depth);
                    const index = (line[bit / 8] >> shift) & @as(u8, @intCast(mask - 1));
                    if (index >= colours) return error.BadPalette;
                    pixel.* = self.palette[index];
                    continue;
                }
                const bytes = line[x * step ..][0..step];
                pixel.* = switch (header.kind) {
                    .grey => .{ bytes[0], bytes[0], bytes[0], 255 },
                    .grey_alpha => .{ bytes[0], bytes[0], bytes[0], bytes[sample] },
                    .rgb => .{ bytes[0], bytes[sample], bytes[2 * sample], 255 },
                    .rgba => .{ bytes[0], bytes[sample], bytes[2 * sample], bytes[3 * sample] },
                    .palette => unreachable,
                };
                if (transparent) |key| if (std.mem.eql(u8, bytes, key[0..step])) {
                    pixel[3] = 0;
                };
            }
        }

        /// Reads a file and hands it to `sink`: `sink.begin(width, height)` first, which may return an
        /// error, then `sink.row(y, pixels)` for each row, as red, green, blue and opacity. The data is
        /// moved together within `bytes`, which changes. After an error the rows so far don't count.
        pub fn read(self: *Self, bytes: []u8, sink: anytype) !void {
            if (!std.mem.startsWith(u8, bytes, signature)) return error.NotPng;
            var at: usize = signature.len;
            var found: ?Header = null;
            var colours: usize = 0;
            var transparent: ?[6]u8 = null;
            var data_end: usize = 0;
            // The data may be in many chunks, but nothing comes between them.
            var data_state: enum { before, inside, after } = .before;
            while (true) {
                if (bytes.len - at < 12) return error.Truncated;
                const length = std.mem.readInt(u32, bytes[at..][0..4], .big);
                if (length > bytes.len - at - 12) return error.Truncated;
                const name = bytes[at + 4 ..][0..4];
                const data = bytes[at + 8 ..][0..length];
                if (std.hash.Crc32.hash(bytes[at + 4 .. at + 8 + length]) != std.mem.readInt(u32, bytes[at + 8 + length ..][0..4], .big)) return error.BadChecksum;
                const is_first = at == signature.len;
                at += 12 + length;
                if (is_first != std.mem.eql(u8, name, "IHDR")) return error.BadHeader;
                if (is_first) {
                    if (length != 13) return error.BadHeader;
                    found = try readHeader(data[0..13], options);
                    continue;
                }
                const header = found.?;
                if (std.mem.eql(u8, name, "IDAT")) {
                    if (data_state == .after) return error.Misplaced;
                    data_state = .inside;
                    // Earlier chunks have been read, so their bytes can be written over.
                    std.mem.copyForwards(u8, bytes[data_end..][0..length], data);
                    data_end += length;
                    continue;
                }
                if (data_state == .inside) data_state = .after;
                if (std.mem.eql(u8, name, "IEND")) break;
                if (std.mem.eql(u8, name, "PLTE")) {
                    if (data_state != .before or colours > 0) return error.Misplaced;
                    if (length == 0 or length % 3 != 0 or length / 3 > self.palette.len) return error.BadPalette;
                    colours = length / 3;
                    for (self.palette[0..colours], 0..) |*colour, index| colour.* = data[index * 3 ..][0..3].* ++ [_]u8{255};
                } else if (std.mem.eql(u8, name, "tRNS")) {
                    if (data_state != .before) return error.Misplaced;
                    switch (header.kind) {
                        // An opacity for each of the first colours.
                        .palette => {
                            if (length > colours) return error.BadTransparency;
                            for (self.palette[0..length], data) |*colour, opacity| colour[3] = opacity;
                        },
                        // The one colour that is transparent, 2 bytes a channel whatever the depth.
                        .grey, .rgb => {
                            const count = header.kind.channels();
                            if (length != count * 2) return error.BadTransparency;
                            var key: [6]u8 = @splat(0);
                            for (0..count) |channel| {
                                if (header.depth == 16) key[channel * 2 ..][0..2].* = data[channel * 2 ..][0..2].* else key[channel] = data[channel * 2 + 1];
                            }
                            transparent = key;
                        },
                        .grey_alpha, .rgba => return error.BadTransparency,
                    }
                } else if (std.ascii.isUpper(name[0])) return error.Unsupported; // needed to show the picture
            }

            const header = found orelse return error.BadHeader;
            try sink.begin(header.width, header.height);
            const row_size = header.rowSize();
            const step = @max(1, header.bitsPerPixel() / 8);
            var input: std.Io.Reader = .fixed(bytes[0..data_end]);
            self.inflate = .init(&input, .zlib, &self.window);
            const inflated = &self.inflate.reader;
            var sum: std.hash.Adler32 = .{};
            var current: usize = 0;
            @memset(self.lines[1][0 .. row_size + 1], 0);
            for (0..header.height) |y| {
                const line = self.lines[current][0 .. row_size + 1];
                inflated.readSliceAll(line) catch return error.BadData;
                sum.update(line);
                try unfilter(line[0], line[1..], self.lines[1 - current][1 .. row_size + 1], step);
                try self.convert(header, line[1..], colours, transparent);
                sink.row(y, self.pixels[0..header.width]);
                current = 1 - current;
            }
            // The data must end with the last row, and its checksum must match.
            if (inflated.takeByte()) |_| return error.BadData else |err| if (err != error.EndOfStream) return error.BadData;
            if (self.inflate.container_metadata.zlib.adler != sum.adler) return error.BadChecksum;
        }
    };
}

/// Keeps the pixels of a small picture.
const Copy = struct {
    width: usize = 0,
    height: usize = 0,
    pixels: [64][4]u8 = undefined,

    pub fn begin(self: *Copy, width: usize, height: usize) !void {
        if (width * height > self.pixels.len) return error.TooLarge;
        self.width = width;
        self.height = height;
    }

    pub fn row(self: *Copy, y: usize, pixels: []const [4]u8) void {
        @memcpy(self.pixels[y * self.width ..][0..self.width], pixels);
    }
};

/// Takes any picture and keeps nothing.
const Discard = struct {
    pub fn begin(_: *Discard, _: usize, _: usize) !void {}
    pub fn row(_: *Discard, _: usize, _: []const [4]u8) void {}
};

// Too large for the stack.
var test_reader: Reader(.{ .max_width = 512, .max_height = 512 }) = .{};
var deep_reader: Reader(.{ .max_width = 8, .max_depth = 16 }) = .{};
var test_file: [4096]u8 = undefined;

const Chunk = struct { *const [4]u8, []const u8 };

/// A file with these chunks between its header and its rows.
fn testFile(header: Header, chunks: []const Chunk, rows: []const u8) ![]u8 {
    var writer: std.Io.Writer = .fixed(&test_file);
    try writeStart(&writer, header);
    for (chunks) |chunk| try writeChunk(&writer, chunk[0], chunk[1]);
    try writeStored(&writer, rows);
    try writeChunk(&writer, "IEND", "");
    return writer.buffered();
}

fn expectPixels(expected: []const [4]u8, file: []u8) !void {
    var copy: Copy = .{};
    try test_reader.read(file, &copy);
    try std.testing.expectEqualSlices([4]u8, expected, copy.pixels[0 .. copy.width * copy.height]);
}

fn expectRefused(expected: anyerror, file: []u8) !void {
    var copy: Copy = .{};
    try std.testing.expectError(expected, test_reader.read(file, &copy));
}

const red: [4]u8 = .{ 255, 0, 0, 255 };
const blue: [4]u8 = .{ 0, 0, 255, 255 };
const clear_blue: [4]u8 = .{ 0, 0, 255, 0 };

test "every kind of picture gives its pixels" {
    try expectPixels(&.{ .{ 7, 7, 7, 255 }, .{ 200, 200, 200, 255 } }, try testFile(.{ .width = 2, .height = 1, .kind = .grey }, &.{}, &.{ 0, 7, 200 }));
    try expectPixels(&.{ .{ 7, 7, 7, 9 }, .{ 200, 200, 200, 0 } }, try testFile(.{ .width = 1, .height = 2, .kind = .grey_alpha }, &.{}, &.{ 0, 7, 9, 0, 200, 0 }));
    try expectPixels(&.{ red, blue }, try testFile(.{ .width = 2, .height = 1, .kind = .rgb }, &.{}, &.{ 0, 255, 0, 0, 0, 0, 255 }));
    try expectPixels(&.{.{ 1, 2, 3, 4 }}, try testFile(.{ .width = 1, .height = 1 }, &.{}, &.{ 0, 1, 2, 3, 4 }));
}

test "a palette has 1, 2, 4 or 8 bits a pixel, and may be transparent" {
    const palette = [_]Chunk{ .{ "PLTE", &.{ 255, 0, 0, 0, 0, 255 } }, .{ "tRNS", &.{ 255, 0 } } };
    // Nine pixels, the last two blue: one more than a byte holds with 1 bit.
    const expected: [9][4]u8 = @as([7][4]u8, @splat(red)) ++ [_][4]u8{ clear_blue, clear_blue };
    for ([_]struct { u8, []const u8 }{
        .{ 1, &.{ 0, 0b0000_0001, 0b1000_0000 } },
        .{ 2, &.{ 0, 0, 0b0000_0001, 0b0100_0000 } },
        .{ 4, &.{ 0, 0, 0, 0, 0x01, 0x10 } },
        .{ 8, &.{ 0, 0, 0, 0, 0, 0, 0, 0, 1, 1 } },
    }) |case| try expectPixels(&expected, try testFile(.{ .width = 9, .height = 1, .depth = case[0], .kind = .palette }, &palette, case[1]));
    const header: Header = .{ .width = 1, .height = 1, .kind = .palette };
    try expectRefused(error.BadPalette, try testFile(header, &palette, &.{ 0, 2 }));
    try expectRefused(error.BadPalette, try testFile(header, &.{}, &.{ 0, 0 }));
    try expectRefused(error.BadPalette, try testFile(header, &.{.{ "PLTE", &.{ 1, 2 } }}, &.{ 0, 0 }));
    try expectRefused(error.BadPalette, try testFile(header, &.{.{ "PLTE", &@as([257 * 3]u8, @splat(0)) }}, &.{ 0, 0 }));
    try expectRefused(error.BadTransparency, try testFile(header, &.{ palette[1], palette[0] }, &.{ 0, 0 }));
    try expectRefused(error.BadTransparency, try testFile(header, &.{ palette[0], .{ "tRNS", &.{ 1, 2, 3 } } }, &.{ 0, 0 }));
}

test "one colour of a picture without opacity may be transparent" {
    try expectPixels(&.{ .{ 7, 7, 7, 0 }, .{ 8, 8, 8, 255 } }, try testFile(.{ .width = 2, .height = 1, .kind = .grey }, &.{.{ "tRNS", &.{ 0, 7 } }}, &.{ 0, 7, 8 }));
    try expectPixels(&.{ red, clear_blue }, try testFile(.{ .width = 2, .height = 1, .kind = .rgb }, &.{.{ "tRNS", &.{ 0, 0, 0, 0, 0, 255 } }}, &.{ 0, 255, 0, 0, 0, 0, 255 }));
    try expectRefused(error.BadTransparency, try testFile(.{ .width = 1, .height = 1, .kind = .rgb }, &.{.{ "tRNS", &.{ 0, 0 } }}, &.{ 0, 1, 2, 3 }));
    try expectRefused(error.BadTransparency, try testFile(.{ .width = 1, .height = 1 }, &.{.{ "tRNS", &.{ 0, 0 } }}, &.{ 0, 1, 2, 3, 4 }));
}

/// The other way round from unfilter, for a test.
fn filtered(filter: u8, row: []const u8, above: []const u8, step: usize, out: []u8) void {
    out[0] = filter;
    for (row, above, out[1..], 0..) |byte, up, *to, index| {
        const left = if (index >= step) row[index - step] else 0;
        const corner = if (index >= step) above[index - step] else 0;
        to.* = byte -% switch (filter) {
            0 => 0,
            1 => left,
            2 => up,
            3 => @as(u8, @intCast((@as(u16, left) + up) / 2)),
            else => paeth(left, up, corner),
        };
    }
}

test "each filter is undone, on the first row and after any other" {
    const size = 5;
    const stride = size * 4;
    var prng: std.Random.DefaultPrng = .init(0x9f1);
    var pixels: [2 * size][4]u8 = undefined;
    prng.random().bytes(std.mem.asBytes(&pixels));
    const bytes = std.mem.asBytes(&pixels);
    const nothing: [stride]u8 = @splat(0);
    for (0..5) |first| for (0..5) |second| {
        var rows: [2 * (stride + 1)]u8 = undefined;
        filtered(@intCast(first), bytes[0..stride], &nothing, 4, rows[0 .. stride + 1]);
        filtered(@intCast(second), bytes[stride..], bytes[0..stride], 4, rows[stride + 1 ..]);
        try expectPixels(&pixels, try testFile(.{ .width = size, .height = 2 }, &.{}, &rows));
    };
    try expectRefused(error.BadFilter, try testFile(.{ .width = 1, .height = 1, .kind = .grey }, &.{}, &.{ 5, 0 }));
    // A filter works on whole bytes also where a pixel is smaller.
    try expectPixels(&.{ red, red, red, red, red, red, red, blue, red, red, red, red, red, red, red, blue }, try testFile(
        .{ .width = 16, .height = 1, .depth = 1, .kind = .palette },
        &.{.{ "PLTE", &.{ 255, 0, 0, 0, 0, 255 } }},
        &.{ 1, 1, 0 },
    ));
}

test "the Paeth predictor picks the nearest neighbour" {
    try std.testing.expectEqual(10, paeth(10, 20, 20));
    try std.testing.expectEqual(20, paeth(10, 20, 10));
    try std.testing.expectEqual(15, paeth(10, 20, 15));
}

test "16 bits a channel are read only where they are asked for" {
    const header: Header = .{ .width = 2, .height = 1, .depth = 16, .kind = .rgb };
    const rows = [_]u8{ 0, 255, 1, 0, 2, 0, 3, 0, 4, 0, 5, 255, 6 };
    const chunks = [_]Chunk{.{ "tRNS", &.{ 0, 4, 0, 5, 255, 6 } }};
    try expectRefused(error.Unsupported, try testFile(header, &chunks, &rows));
    var copy: Copy = .{};
    try deep_reader.read(try testFile(header, &chunks, &rows), &copy);
    try std.testing.expectEqualSlices([4]u8, &.{ red, clear_blue }, copy.pixels[0..2]);
}

/// Writes other values into the header of a file, and its checksum.
fn changeHeader(file: []u8, offset: usize, value: u8) []u8 {
    file[16 + offset] = value;
    std.mem.writeInt(u32, file[29..33], std.hash.Crc32.hash(file[12..29]), .big);
    return file;
}

test "pictures of other kinds and sizes are refused" {
    const header: Header = .{ .width = 1, .height = 1 };
    const row = [_]u8{ 0, 1, 2, 3, 4 };
    try expectPixels(&.{.{ 1, 2, 3, 4 }}, changeHeader(try testFile(header, &.{}, &row), 12, 0));
    try expectRefused(error.Unsupported, changeHeader(try testFile(header, &.{}, &row), 12, 1)); // interlaced
    try expectRefused(error.Unsupported, changeHeader(try testFile(header, &.{}, &row), 10, 1));
    try expectRefused(error.Unsupported, changeHeader(try testFile(header, &.{}, &row), 11, 1));
    for ([_]u8{ 0, 1, 2, 4, 7, 32, 255 }) |depth| try expectRefused(error.Unsupported, changeHeader(try testFile(header, &.{}, &row), 8, depth));
    for ([_]u8{ 1, 5, 7, 255 }) |kind| try expectRefused(error.Unsupported, changeHeader(try testFile(header, &.{}, &row), 9, kind));
    try expectRefused(error.BadHeader, try testFile(.{ .width = 0, .height = 1 }, &.{}, &row));
    try expectRefused(error.BadHeader, try testFile(.{ .width = 1, .height = 0 }, &.{}, &row));
    for ([_]u32{ 513, 0x4000_0001, 0xffff_ffff }) |side| {
        try expectRefused(error.TooLarge, try testFile(.{ .width = side, .height = 1 }, &.{}, &row));
        try expectRefused(error.TooLarge, try testFile(.{ .width = 1, .height = side }, &.{}, &row));
    }
    // A chunk without which the picture can't be shown.
    try expectRefused(error.Unsupported, try testFile(header, &.{.{ "ABCD", "" }}, &row));
    try expectPixels(&.{.{ 1, 2, 3, 4 }}, try testFile(header, &.{.{ "tEXt", "made up" }}, &row));
}

test "rows that are missing, or go on, are refused" {
    const header: Header = .{ .width = 1, .height = 2, .kind = .grey };
    try expectPixels(&.{ .{ 7, 7, 7, 255 }, .{ 8, 8, 8, 255 } }, try testFile(header, &.{}, &.{ 0, 7, 0, 8 }));
    try expectRefused(error.BadData, try testFile(header, &.{}, &.{ 0, 7, 0 }));
    try expectRefused(error.BadData, try testFile(header, &.{}, &.{}));
    try expectRefused(error.BadData, try testFile(header, &.{}, &.{ 0, 7, 0, 8, 0 }));
}

test "the order of the chunks counts, and the data may be in many" {
    const header: Header = .{ .width = 1, .height = 1, .kind = .grey };
    var stored: [64]u8 = undefined;
    var data_writer: std.Io.Writer = .fixed(&stored);
    try writeStored(&data_writer, &.{ 0, 7 });
    const data = data_writer.buffered()[8 .. data_writer.end - 4];
    const Case = struct { []const Chunk, ?anyerror };
    for ([_]Case{
        .{ &.{ .{ "IDAT", data[0..1] }, .{ "IDAT", "" }, .{ "IDAT", data[1..5] }, .{ "IDAT", data[5..] } }, null },
        .{ &.{ .{ "IDAT", data[0..5] }, .{ "tEXt", "" }, .{ "IDAT", data[5..] } }, error.Misplaced },
        .{ &.{ .{ "IDAT", data }, .{ "PLTE", &.{ 1, 2, 3 } } }, error.Misplaced },
        .{ &.{ .{ "IDAT", data }, .{ "tRNS", &.{ 0, 7 } } }, error.Misplaced },
        .{ &.{ .{ "IHDR", &@as([13]u8, @splat(1)) }, .{ "IDAT", data } }, error.BadHeader },
        .{ &.{.{ "IDAT", data[0 .. data.len - 1] }}, error.BadData },
        .{ &.{ .{ "IDAT", data[0 .. data.len - 1] }, .{ "IDAT", "x" } }, error.BadChecksum },
        .{ &.{}, error.BadData },
    }) |case| {
        var writer: std.Io.Writer = .fixed(&test_file);
        try writeStart(&writer, header);
        for (case[0]) |chunk| try writeChunk(&writer, chunk[0], chunk[1]);
        try writeChunk(&writer, "IEND", "");
        if (case[1]) |expected| try expectRefused(expected, writer.buffered()) else try expectPixels(&.{.{ 7, 7, 7, 255 }}, writer.buffered());
    }
    var writer: std.Io.Writer = .fixed(&test_file);
    try writeSignature(&writer);
    try writeChunk(&writer, "IDAT", data);
    try writeChunk(&writer, "IEND", "");
    try expectRefused(error.BadHeader, writer.buffered());
}

test "a file cut anywhere, or with a wrong byte, is refused" {
    var whole: [256]u8 = undefined;
    const made = try testFile(.{ .width = 3, .height = 2, .kind = .rgb }, &.{}, &@as([20]u8, @splat(0)));
    @memcpy(whole[0..made.len], made);
    var copy: Copy = .{};
    for (0..made.len) |length| {
        @memcpy(test_file[0..length], whole[0..length]);
        try std.testing.expect(std.meta.isError(test_reader.read(test_file[0..length], &copy)));
    }
    for (0..made.len) |index| {
        @memcpy(test_file[0..made.len], whole[0..made.len]);
        test_file[index] ^= 0x10;
        try std.testing.expect(std.meta.isError(test_reader.read(test_file[0..made.len], &copy)));
    }
    // A chunk that says it is longer than any file.
    @memcpy(test_file[0..made.len], whole[0..made.len]);
    @memset(test_file[33..37], 0xff);
    try expectRefused(error.Truncated, test_file[0..made.len]);
}

test "data that would unpack to far more than the picture is refused at its last row" {
    var data: [64 * 1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&data);
    var compress: flate.Compress = try .init(&writer, &test_reader.window, .zlib, .default);
    const zeros: [4096]u8 = @splat(0);
    for (0..4096) |_| try compress.writer.writeAll(&zeros); // 16 MB
    try compress.finish();
    var file: [72 * 1024]u8 = undefined;
    var file_writer: std.Io.Writer = .fixed(&file);
    try writeStart(&file_writer, .{ .width = 8, .height = 8 });
    try writeChunk(&file_writer, "IDAT", writer.buffered());
    try writeChunk(&file_writer, "IEND", "");
    try expectRefused(error.BadData, file_writer.buffered());
}

test "random data never breaks the reader" {
    var prng: std.Random.DefaultPrng = .init(0x506e47);
    const random = prng.random();
    var discard: Discard = .{};
    var rows: [600]u8 = undefined;
    for (&rows, 0..) |*byte, index| byte.* = @intCast(index % 7);
    for (0..20_000) |round| {
        const header: Header = .{
            .width = random.intRangeAtMost(u32, 1, if (round % 16 == 0) 512 else 12),
            .height = random.intRangeAtMost(u32, 1, 12),
            .depth = if (random.boolean()) 8 else @as(u8, 1) << random.int(u2),
            .kind = random.enumValue(Kind),
        };
        // Broken data behind right checksums, so that it gets as far as the decompressor.
        var data: [1024]u8 = undefined;
        var data_writer: std.Io.Writer = .fixed(&data);
        var compress: flate.Compress = try .init(&data_writer, &test_reader.window, .zlib, .default);
        try compress.writer.writeAll(rows[0..random.uintAtMost(usize, rows.len)]);
        try compress.finish();
        const written = data_writer.buffered();
        for (0..random.uintLessThan(usize, 6)) |_| written[random.uintLessThan(usize, written.len)] = random.int(u8);
        if (random.uintLessThan(u8, 4) == 0) random.bytes(written[2..]);
        var chunk_data: [40]u8 = undefined;
        random.bytes(&chunk_data);
        var writer: std.Io.Writer = .fixed(&test_file);
        try writeStart(&writer, header);
        if (random.boolean()) try writeChunk(&writer, "PLTE", chunk_data[0..random.uintAtMost(usize, 13)]);
        if (random.boolean()) try writeChunk(&writer, "tRNS", chunk_data[0..random.uintAtMost(usize, 7)]);
        try writeChunk(&writer, "IDAT", written[0..random.intRangeAtMost(usize, written.len / 2, written.len)]);
        try writeChunk(&writer, "IEND", "");
        test_reader.read(writer.buffered(), &discard) catch {};
        // And now without right checksums.
        test_file[random.uintLessThan(usize, writer.end)] = random.int(u8);
        test_reader.read(writer.buffered(), &discard) catch {};
    }
}
