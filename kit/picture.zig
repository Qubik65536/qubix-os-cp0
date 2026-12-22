//! A small picture in the colours of the theme, such as the one an official app brings. Only the
//! brightness and the opacity of its pixels are kept. They get their colours while it is drawn, so
//! another theme shows at once.

const std = @import("std");
const canvases = @import("canvas.zig");
const png = @import("png.zig");
const themes = @import("theme.zig");

const Canvas = canvases.Canvas;
const Color = canvases.Color;
const Theme = themes.Theme;

/// The width and height of a picture, in logical pixels.
pub const size = 28;
/// The largest picture that is read, in pixels and in bytes.
pub const max_side = 512;
pub const max_file = 256 * 1024;

const cells = size * size;

/// What a picture is drawn on.
pub const Surface = enum { background, tile, selected };

/// A colour between two others, `part` thousandths of the way.
fn mix(from: Color, to: Color, part: i32) Color {
    var mixed: Color = undefined;
    inline for (.{ "r", "g", "b" }) |channel| {
        const start: i32 = @field(from, channel);
        const way = (@as(i32, @field(to, channel)) - start) * part;
        @field(mixed, channel) = @intCast(std.math.clamp(start + @divTrunc(way, 1000), 0, 255));
    }
    return mixed;
}

/// The colours of the dark, the middle and the bright parts of a picture.
pub const Tones = struct {
    dark: Color,
    middle: Color,
    light: Color,

    /// The dark parts stay near the background, but clear of it.
    pub fn over(background: Color, middle: Color, light: Color) Tones {
        return .{ .dark = mix(background, middle, 300), .middle = middle, .light = light };
    }

    pub fn on(theme: *const Theme, surface: Surface) Tones {
        const background = switch (surface) {
            .background => theme.background,
            .tile => theme.tile,
            .selected => theme.selected_tile,
        };
        if (surface != .selected or theme.selected == .frame) return over(background, theme.icon, theme.name);
        // A filled tile may have the colour of the icons, so the tones lead to its text colour. None is
        // on the other side of the tile's colour: the parts between would have that colour and vanish.
        return over(background, mix(background, theme.text_on_main, 650), theme.text_on_main);
    }

    fn at(self: Tones, brightness: u8) Color {
        const part = @divTrunc(@as(i32, brightness) * 2000, 255);
        return if (part < 1000) mix(self.dark, self.middle, part) else mix(self.middle, self.light, part - 1000);
    }
};

pub const Picture = struct {
    /// 0 for the darkest part of the picture, 255 for the brightest.
    brightness: [cells]u8,
    opacity: [cells]u8,

    /// Draws the picture with its top left corner here, in logical pixels.
    pub fn draw(self: *const Picture, canvas: *Canvas, left: i32, top: i32, tones: Tones) void {
        const scale: i32 = @intCast(canvas.scale);
        for (self.brightness, self.opacity, 0..) |brightness, opacity, index| {
            if (opacity == 0) continue;
            const color = tones.at(brightness);
            const x = left + @as(i32, @intCast(index % size));
            const y = top + @as(i32, @intCast(index / size));
            for (0..canvas.scale) |down| for (0..canvas.scale) |right| {
                canvas.blendPixel(x * scale + @as(i32, @intCast(right)), y * scale + @as(i32, @intCast(down)), color, opacity);
            };
        }
    }
};

/// Spreads the brightness over the whole range, so that a picture that is dark or pale all over
/// uses every tone. The darkest and the brightest 2 percent don't count, as a few pixels say little.
/// Each pixel counts by its opacity.
fn stretch(picture: *Picture) void {
    var weights: [256]u32 = @splat(0);
    var total: u32 = 0;
    for (picture.brightness, picture.opacity) |brightness, opacity| {
        weights[brightness] += opacity;
        total += opacity;
    }
    const ignored = total / 50;
    var low: i32 = 0;
    var below: u32 = weights[0];
    while (low < 255 and below <= ignored) {
        low += 1;
        below += weights[@intCast(low)];
    }
    var high: i32 = 255;
    var above: u32 = weights[255];
    while (high > low and above <= ignored) {
        high -= 1;
        above += weights[@intCast(high)];
    }
    // Small differences aren't blown up. A picture of one colour gets the middle tone, which is that
    // of Qubix's own icons.
    const least = 48;
    const range = @max(least, high - low);
    const start = low - @divTrunc(range - (high - low), 2);
    for (&picture.brightness) |*brightness| {
        brightness.* = @intCast(std.math.clamp(@divTrunc((brightness.* - start) * 255, range), 0, 255));
    }
}

/// Shrinks a picture as its rows arrive. Each cell is the average of the pixels it covers, by how
/// much of each. A pixel counts by its opacity, so the colour of a transparent one doesn't show.
const Shrink = struct {
    /// The picture lies in the middle of a square with this side.
    side: usize = 1,
    /// The room left of the picture and above it, in half pixels.
    left: usize = 0,
    top: usize = 0,
    light: [cells]u64 = @splat(0),
    opacity: [cells]u64 = @splat(0),

    /// The cells that a pixel covers along one side, and how much of each. The unit makes a pixel
    /// 2 * size long and a cell 2 * side, so that all lengths are whole numbers.
    const Covered = struct {
        start: usize,
        end: usize,
        side: usize,
        cell: usize,

        fn next(self: *Covered) ?struct { usize, u64 } {
            const cell = self.cell;
            const from = @max(self.start, cell * 2 * self.side);
            const to = @min(self.end, (cell + 1) * 2 * self.side);
            if (from >= to) return null;
            self.cell += 1;
            return .{ cell, to - from };
        }
    };

    fn covered(self: *const Shrink, pixel: usize, margin: usize) Covered {
        const start = (2 * pixel + margin) * size;
        return .{ .start = start, .end = start + 2 * size, .side = self.side, .cell = start / (2 * self.side) };
    }

    pub fn begin(self: *Shrink, width: usize, height: usize) !void {
        const side = @max(width, height);
        self.* = .{ .side = side, .left = side - width, .top = side - height };
    }

    pub fn row(self: *Shrink, y: usize, pixels: []const [4]u8) void {
        var down = self.covered(y, self.top);
        while (down.next()) |vertical| {
            const cell_y, const height = vertical;
            for (pixels, 0..) |pixel, x| {
                if (pixel[3] == 0) continue;
                const light = @as(u64, pixel[0]) * 30 + @as(u64, pixel[1]) * 59 + @as(u64, pixel[2]) * 11;
                var across = self.covered(x, self.left);
                while (across.next()) |horizontal| {
                    const cell_x, const width = horizontal;
                    const weight = height * width * pixel[3];
                    self.opacity[cell_y * size + cell_x] += weight;
                    self.light[cell_y * size + cell_x] += weight * light;
                }
            }
        }
    }

    fn picture(self: *const Shrink) !Picture {
        var result: Picture = undefined;
        var is_empty = true;
        const area = 4 * self.side * self.side;
        for (self.light, self.opacity, &result.brightness, &result.opacity) |light, weight, *brightness, *opacity| {
            opacity.* = @intCast((weight + area / 2) / area);
            brightness.* = if (weight == 0) 0 else @intCast(light / weight / 100);
            // Fainter than this it couldn't be seen.
            if (opacity.* >= 32) is_empty = false;
        }
        if (is_empty) return error.Empty;
        stretch(&result);
        return result;
    }
};

/// Reads pictures from PNG files. Too large for the stack.
pub const Loader = struct {
    /// Room for a file, and a byte more to see that one is too large.
    file: [max_file + 1]u8 = undefined,
    reader: png.Reader(.{ .max_width = max_side, .max_height = max_side, .max_depth = 16 }) = .{},
    shrink: Shrink = .{},

    /// The picture in the bytes of a file, which change.
    pub fn parse(self: *Loader, bytes: []u8) !Picture {
        if (bytes.len > max_file) return error.FileTooBig;
        try self.reader.read(bytes, &self.shrink);
        return self.shrink.picture();
    }

    pub fn load(self: *Loader, io: std.Io, path: []const u8) !Picture {
        const folder = std.Io.Dir.cwd();
        // Reading a pipe would wait for ever.
        const stat = try folder.statFile(io, path, .{});
        if (stat.kind != .file) return error.NotAFile;
        if (stat.size > max_file) return error.FileTooBig;
        return self.parse(try folder.readFile(io, path, &self.file));
    }
};

// Too large for the stack.
var loader: Loader = .{};
var test_canvas: Canvas = .{};
var test_file: [64 * 1024]u8 = undefined;

/// Reads a picture whose pixels a function gives.
fn testPicture(width: u32, height: u32, comptime pixelAt: fn (x: usize, y: usize) [4]u8) !Picture {
    var rows: [48 * 1024]u8 = undefined;
    var length: usize = 0;
    for (0..height) |y| {
        rows[length] = 0;
        length += 1;
        for (0..width) |x| {
            rows[length..][0..4].* = pixelAt(x, y);
            length += 4;
        }
    }
    var writer: std.Io.Writer = .fixed(&test_file);
    try png.writeStart(&writer, .{ .width = width, .height = height });
    try png.writeStored(&writer, rows[0..length]);
    try png.writeChunk(&writer, "IEND", "");
    return loader.parse(writer.buffered());
}

fn grey(value: u8) [4]u8 {
    return .{ value, value, value, 255 };
}

test "a dark and a pale picture both use the whole range" {
    const pictures = struct {
        fn dark(x: usize, _: usize) [4]u8 {
            return grey(if (x < 50) 10 else 70);
        }
        fn pale(x: usize, _: usize) [4]u8 {
            return grey(if (x < 50) 180 else 250);
        }
    };
    for ([_]Picture{ try testPicture(100, 100, pictures.dark), try testPicture(100, 100, pictures.pale) }) |picture| {
        try std.testing.expectEqual(0, picture.brightness[0]);
        try std.testing.expectEqual(255, picture.brightness[size - 1]);
        for (picture.opacity) |opacity| try std.testing.expectEqual(255, opacity);
    }
}

test "a picture of one colour gets the middle tone, and small differences stay small" {
    const pictures = struct {
        fn flat(_: usize, _: usize) [4]u8 {
            return .{ 255, 255, 255, 255 };
        }
        fn nearlyFlat(x: usize, _: usize) [4]u8 {
            return grey(if (x < 14) 100 else 106);
        }
    };
    const flat = try testPicture(28, 28, pictures.flat);
    for (flat.brightness) |brightness| try std.testing.expectEqual(127, brightness);
    const theme = themes.BuiltIn.default.load();
    try std.testing.expect(@abs(@as(i32, Tones.on(&theme, .tile).at(127).r) - theme.icon.r) <= 1);
    const nearly = try testPicture(28, 28, pictures.nearlyFlat);
    try std.testing.expect(nearly.brightness[size - 1] - nearly.brightness[0] < 40);
}

test "a few pixels don't decide the range, nor do faint ones" {
    const pictures = struct {
        fn specks(x: usize, y: usize) [4]u8 {
            if (y == 0 and x < 6) return grey(if (x < 3) 0 else 255);
            if (y == 27) return .{ 255, 255, 255, 3 };
            return grey(if (x < 14) 90 else 150);
        }
    };
    const picture = try testPicture(28, 28, pictures.specks);
    try std.testing.expectEqual(0, picture.brightness[5 * size]);
    try std.testing.expectEqual(255, picture.brightness[5 * size + size - 1]);
}

test "shrinking keeps transparency, and hidden colours don't show" {
    const pictures = struct {
        // Every other column is transparent white.
        fn columns(x: usize, _: usize) [4]u8 {
            return if (x % 2 == 0) grey(0) else .{ 255, 255, 255, 0 };
        }
        fn clear(_: usize, _: usize) [4]u8 {
            return .{ 255, 255, 255, 0 };
        }
    };
    const picture = try testPicture(56, 56, pictures.columns);
    for (picture.brightness, picture.opacity) |brightness, opacity| {
        try std.testing.expectEqual(127, brightness);
        try std.testing.expect(opacity == 127 or opacity == 128);
    }
    try std.testing.expectError(error.Empty, testPicture(56, 56, pictures.clear));
}

test "a picture with 16 bits a channel is read as well" {
    var writer: std.Io.Writer = .fixed(&test_file);
    try png.writeStart(&writer, .{ .width = 2, .height = 1, .depth = 16, .kind = .grey });
    try png.writeStored(&writer, &.{ 0, 0, 255, 255, 0 });
    try png.writeChunk(&writer, "IEND", "");
    const picture = try loader.parse(writer.buffered());
    const middle = size / 2 * size;
    try std.testing.expectEqual(0, picture.brightness[middle]);
    try std.testing.expectEqual(255, picture.brightness[middle + size - 1]);
}

test "a picture that isn't square lies in the middle, and a small one grows" {
    const pictures = struct {
        fn any(x: usize, _: usize) [4]u8 {
            return grey(if (x % 2 == 0) 0 else 255);
        }
    };
    const wide = try testPicture(56, 28, pictures.any);
    const tall = try testPicture(14, 28, pictures.any);
    for (0..size) |y| for (0..size) |x| {
        try std.testing.expectEqual(@as(u8, if (y >= 7 and y < 21) 255 else 0), wide.opacity[y * size + x]);
        try std.testing.expectEqual(@as(u8, if (x >= 7 and x < 21) 255 else 0), tall.opacity[y * size + x]);
    };
    const small = try testPicture(2, 2, pictures.any);
    for (0..size) |y| for (0..size) |x| {
        try std.testing.expectEqual(255, small.opacity[y * size + x]);
        try std.testing.expectEqual(@as(u8, if (x < 14) 0 else 255), small.brightness[y * size + x]);
    };
    // Sides that 28 doesn't divide, and the longest.
    for ([_][2]u32{ .{ 1, 1 }, .{ 93, 77 }, .{ 100, 99 }, .{ 512, 20 }, .{ 20, 512 } }) |sides| {
        const picture = try testPicture(sides[0], sides[1], pictures.any);
        try std.testing.expect(picture.opacity[14 * size + 14] > 128);
    }
    // A line this thin would hardly show.
    try std.testing.expectError(error.Empty, testPicture(512, 1, pictures.any));
    try std.testing.expectError(error.Empty, testPicture(1, 512, pictures.any));
}

test "a picture has the colours of either theme on every surface, and draws nothing around it" {
    const pictures = struct {
        fn halves(x: usize, y: usize) [4]u8 {
            if (y >= 14) return .{ 0, 0, 0, 0 };
            return grey(if (x < 14) 20 else 220);
        }
    };
    const picture = try testPicture(28, 28, pictures.halves);
    for ([_]themes.BuiltIn{ .default, .orange }) |name| for ([_]Surface{ .background, .tile, .selected }) |surface| {
        const theme = name.load();
        const tones: Tones = .on(&theme, surface);
        test_canvas.clear(theme.tile);
        picture.draw(&test_canvas, 10, 20, tones);
        const scale = test_canvas.scale;
        const Look = struct {
            fn at(x: usize, y: usize, by: usize) Color {
                return test_canvas.pixels[y * by * canvases.width * by + x * by];
            }
        };
        try std.testing.expectEqual(tones.dark, Look.at(10, 20, scale));
        try std.testing.expectEqual(tones.light, Look.at(37, 33, scale));
        try std.testing.expectEqual(theme.tile, Look.at(10, 34, scale));
        try std.testing.expectEqual(theme.tile, Look.at(9, 20, scale));
        try std.testing.expectEqual(theme.tile, Look.at(38, 20, scale));
        try std.testing.expectEqual(if (surface == .selected and theme.selected == .fill) theme.text_on_main else theme.name, tones.light);
        // Reaching over the edge of the screen is fine too.
        picture.draw(&test_canvas, -10, canvases.height - 5, tones);
    };
}

test "no part of a picture has the colour of what it is drawn on" {
    for ([_]themes.BuiltIn{ .default, .orange }) |name| for ([_]Surface{ .background, .tile, .selected }) |surface| {
        const theme = name.load();
        const background = switch (surface) {
            .background => theme.background,
            .tile => theme.tile,
            .selected => theme.selected_tile,
        };
        const tones: Tones = .on(&theme, surface);
        for (0..256) |brightness| {
            const color = tones.at(@intCast(brightness));
            var difference: u32 = 0;
            inline for (.{ "r", "g", "b" }) |channel| difference += @abs(@as(i32, @field(color, channel)) - @field(background, channel));
            try std.testing.expect(difference >= 60);
        }
    };
}

test "a file that is too large, or isn't one, is refused" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    try std.testing.expectError(error.NotAFile, loader.load(io, folder));
    try directory.dir.writeFile(io, .{ .sub_path = "large.png", .data = &@as([max_file + 1]u8, @splat(0)) });
    var path_buffer: [1100]u8 = undefined;
    try std.testing.expectError(error.FileTooBig, loader.load(io, try std.fmt.bufPrint(&path_buffer, "{s}/large.png", .{folder})));
    try std.testing.expectError(error.FileNotFound, loader.load(io, try std.fmt.bufPrint(&path_buffer, "{s}/missing.png", .{folder})));
}
