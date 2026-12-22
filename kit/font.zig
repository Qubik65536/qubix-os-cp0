//! Text rendering with pre-rasterised bitmap fonts, one for each render scale.
//! scripts/font.py makes the files and documents their format.
//!
//! Text is UTF-8. A Chinese character or punctuation mark takes two cells and comes from a
//! pixel font that every font falls back to; scripts/pinyin.ml makes it. A character that no
//! font has is drawn as a box.

const std = @import("std");
const canvases = @import("canvas.zig");
const utf8 = @import("utf8.zig");

const Canvas = canvases.Canvas;
const Color = canvases.Color;

const header_size = 10;

/// The glyphs for one render scale. All measures are real pixels.
const Face = struct {
    advance: i32,
    cell_width: usize,
    cell_height: usize,
    left_bearing: i32,
    cap_height: i32,
    first: u8,
    last: u8,
    coverage: []const u8,

    fn load(data: []const u8) !Face {
        if (data.len < header_size or !std.mem.eql(u8, data[0..3], "QF2")) return error.InvalidFont;
        const face: Face = .{
            .advance = data[3],
            .cell_width = data[4],
            .cell_height = data[5],
            .left_bearing = data[6],
            .cap_height = data[7],
            .first = data[8],
            .last = data[9],
            .coverage = data[header_size..],
        };
        if (face.last < face.first) return error.InvalidFont;
        const glyphs = @as(usize, face.last - face.first) + 1;
        if (face.coverage.len != glyphs * face.cell_width * face.cell_height) return error.InvalidFont;
        return face;
    }

    fn draw(self: Face, canvas: *Canvas, left: i32, top: i32, character: u8, color: Color) void {
        if (character < self.first or character > self.last) return;
        const size = self.cell_width * self.cell_height;
        const cell = self.coverage[@as(usize, character - self.first) * size ..][0..size];
        for (cell, 0..) |coverage, index| {
            if (coverage == 0) continue;
            const x: i32 = @intCast(index % self.cell_width);
            const y: i32 = @intCast(index / self.cell_width);
            canvas.blendPixel(left + x, top + y, color, coverage);
        }
    }
};

/// Chinese characters and punctuation, 12 pixels, in one bit per pixel. Pixel art scales by
/// repeating pixels, so one file serves every render scale.
const Han = struct {
    cell: usize,
    ascent: i32,
    codes: []const u8,
    bitmaps: []const u8,

    const header = 8;

    fn load(data: []const u8) !Han {
        if (data.len < header or !std.mem.eql(u8, data[0..3], "QH1")) return error.InvalidFont;
        const cell: usize = data[3];
        if (data[4] != cell) return error.InvalidFont;
        const count: usize = std.mem.readInt(u16, data[6..8], .little);
        const bits = cell * cell;
        if (bits % 8 != 0 or data.len != header + count * 3 + count * bits / 8) return error.InvalidFont;
        return .{
            .cell = cell,
            .ascent = data[5],
            .codes = data[header..][0 .. count * 3],
            .bitmaps = data[header + count * 3 ..],
        };
    }

    fn codeAt(self: Han, index: usize) u21 {
        return @intCast(std.mem.readInt(u24, self.codes[index * 3 ..][0..3], .little));
    }

    /// The index of a glyph, found by binary search.
    fn find(self: Han, code: u21) ?usize {
        var low: usize = 0;
        var high: usize = self.codes.len / 3;
        while (low < high) {
            const middle = (low + high) / 2;
            const found = self.codeAt(middle);
            if (found == code) return middle;
            if (found < code) low = middle + 1 else high = middle;
        }
        return null;
    }

    fn isSet(self: Han, index: usize, x: usize, y: usize) bool {
        const bit = y * self.cell + x;
        const glyph = self.bitmaps[index * self.cell * self.cell / 8 ..];
        return glyph[bit / 8] & (@as(u8, 0x80) >> @intCast(bit % 8)) != 0;
    }

    /// Draws a glyph with its baseline at `baseline`, in logical pixels.
    fn draw(self: Han, canvas: *Canvas, left: i32, baseline: i32, index: usize, color: Color) void {
        const top = baseline - self.ascent;
        for (0..self.cell) |y| for (0..self.cell) |x| {
            if (!self.isSet(index, x, y)) continue;
            canvas.fill(.{ .x = left + @as(i32, @intCast(x)), .y = top + @as(i32, @intCast(y)), .w = 1, .h = 1 }, color);
        };
    }
};

const han = Han.load(@embedFile("assets/fonts/qubix-han-12.font")) catch unreachable;

/// Whether a code point takes two cells: those of the Chinese font, and the wide blocks of East
/// Asian scripts, so that a character without a glyph still takes its room.
pub fn isWide(code: u21) bool {
    if (code < 0x1100) return false;
    if (han.find(code) != null) return true;
    const ranges = [_][2]u21{
        .{ 0x1100, 0x115F },   .{ 0x2E80, 0x303E },   .{ 0x3041, 0x33FF }, .{ 0x3400, 0x4DBF },
        .{ 0x4E00, 0x9FFF },   .{ 0xA000, 0xA4CF },   .{ 0xAC00, 0xD7A3 }, .{ 0xF900, 0xFAFF },
        .{ 0xFE30, 0xFE4F },   .{ 0xFF00, 0xFF60 },   .{ 0xFFE0, 0xFFE6 }, .{ 0x1F300, 0x1F64F },
        .{ 0x1F900, 0x1F9FF }, .{ 0x20000, 0x3FFFD },
    };
    for (ranges) |range| if (code >= range[0] and code <= range[1]) return true;
    return false;
}

/// How many cells a code point takes.
pub fn cellsOf(code: u21) u2 {
    return if (isWide(code)) 2 else 1;
}

/// How many cells text takes: one for each character, two for a wide one.
pub fn cells(text: []const u8) usize {
    var count: usize = 0;
    var index: usize = 0;
    while (index < text.len) {
        const decoded = utf8.decode(text, index);
        count += cellsOf(decoded.code);
        index += decoded.length;
    }
    return count;
}

/// Whether the fonts have every character of a text. One they don't have shows as a box.
pub fn canDraw(text: []const u8) bool {
    var index: usize = 0;
    while (index < text.len) {
        const decoded = utf8.decode(text, index);
        const face = mono.faces[0];
        const has_glyph = decoded.code >= face.first and decoded.code <= face.last;
        if (!has_glyph and han.find(decoded.code) == null) return false;
        index += decoded.length;
    }
    return true;
}

/// Room above the capitals and below the baseline in a line of text. See Font.lineHeight.
pub const line_room = 2;

/// A monospaced font. Its measures are logical pixels, the same at every render scale.
pub const Font = struct {
    advance: i32,
    cap_height: i32,
    faces: [canvases.max_scale]Face,

    /// Room above the cap height in a cell, in logical pixels: ABOVE in font.py.
    const above = 3;

    /// The height of a line of text: the capitals, with 2 pixels above them and 2 below the
    /// baseline. Centring this box centres the capitals, so text lines up in rows, bars and
    /// buttons alike. Wrapped lines are this far apart. Accents and Chinese characters reach
    /// into the room above, and descenders into the room below.
    pub fn lineHeight(self: Font) i32 {
        return self.cap_height + 2 * line_room;
    }

    pub fn measure(self: Font, text: []const u8) i32 {
        return self.advance * @as(i32, @intCast(cells(text)));
    }

    /// Draws one character in `count` cells at `x`. Control characters draw nothing, and a
    /// character without a glyph is a box.
    fn drawCode(self: Font, canvas: *Canvas, x: i32, y: i32, code: u21, count: u2, color: Color) void {
        const face = self.faces[canvas.scale - 1];
        const scale: i32 = @intCast(canvas.scale);
        const width = self.advance * count;
        if (code < ' ' or code == 0x7F or code == ' ') return;
        if (code >= face.first and code <= face.last) {
            return face.draw(canvas, x * scale - face.left_bearing, (y - above) * scale, @intCast(code), color);
        }
        if (han.find(code)) |index| {
            const left = x + @divTrunc(width - @as(i32, @intCast(han.cell)), 2);
            return han.draw(canvas, left, y + self.cap_height, index, color);
        }
        canvas.stroke(.{ .x = x + 1, .y = y, .w = width - 2, .h = self.cap_height }, 1, color);
    }

    /// Draws text. `x` is its left edge and `y` the top of its capital letters.
    pub fn draw(self: Font, canvas: *Canvas, x: i32, y: i32, text: []const u8, color: Color) void {
        var left = x;
        var index: usize = 0;
        while (index < text.len) {
            const decoded = utf8.decode(text, index);
            const count = cellsOf(decoded.code);
            self.drawCode(canvas, left, y, decoded.code, count, color);
            left += self.advance * count;
            index += decoded.length;
        }
    }

    /// Draws text that ends at `right`.
    pub fn drawRightAligned(self: Font, canvas: *Canvas, right: i32, y: i32, text: []const u8, color: Color) void {
        self.draw(canvas, right - self.measure(text), y, text, color);
    }
};

fn loadFont(comptime name: []const u8) Font {
    var faces: [canvases.max_scale]Face = undefined;
    for (&faces, 1..) |*face, scale| {
        const path = std.fmt.comptimePrint("assets/fonts/{s}@{d}x.font", .{ name, scale });
        face.* = Face.load(@embedFile(path)) catch unreachable;
    }
    return .{ .advance = faces[0].advance, .cap_height = faces[0].cap_height, .faces = faces };
}

/// The system font, derived from Monaspace Krypton.
pub const mono: Font = loadFont("qubix-mono-8");
/// A smaller size, for the date on the lock screen.
pub const small: Font = loadFont("qubix-mono-7");
/// Twice the size of the system font. It has only digits and the colon, for clocks.
pub const clock: Font = loadFont("qubix-mono-16");
/// The same size with every printable ASCII character, for large text such as the prompt of
/// the keyboard guide. A font of its own, so that an app that only shows a clock doesn't carry it.
pub const large: Font = loadFont("qubix-mono-16-ascii");

test "a glyph takes the same logical space at every scale" {
    try std.testing.expectEqual(8, mono.advance);
    try std.testing.expectEqual(40, mono.measure("12345"));
    for ([_]Font{ mono, small, clock, large }) |font| {
        for (font.faces, 1..) |face, scale| {
            try std.testing.expectEqual(font.advance * @as(i32, @intCast(scale)), face.advance);
        }
    }
}

test "a file that is not a font is refused" {
    try std.testing.expectError(error.InvalidFont, Face.load("not a font at all"));
    try std.testing.expectError(error.InvalidFont, Han.load("not a font at all"));
}

test "Chinese characters take two cells, and others one" {
    try std.testing.expectEqual(8 * 6, mono.measure("A\u{4f60}\u{597d}B"));
    try std.testing.expectEqual(3, cells("\u{e9}t\u{e9}"));
    try std.testing.expectEqual(2, cells("\u{ff0c}")); // a full-width comma
    try std.testing.expectEqual(2, cells("\u{4e02}")); // wide without a glyph
    try std.testing.expectEqual(1, cells("\xff")); // a broken byte is one character
}

test "the Chinese font has every character of a common phrase, in order" {
    for ([_]u21{ 0x4f60, 0x597d, 0x4e16, 0x754c, 0x3002, 0xff0c }) |code| try std.testing.expect(han.find(code) != null);
    try std.testing.expect(han.find('A') == null);
    for (1..han.codes.len / 3) |index| try std.testing.expect(han.codeAt(index - 1) < han.codeAt(index));
}

var test_canvas: Canvas = .{};

/// How many pixels in a rectangle differ from the background.
fn inked(canvas: *const Canvas, area: canvases.Rect, background: Color) usize {
    var count: usize = 0;
    var y = area.y;
    while (y < area.y + area.h) : (y += 1) {
        var x = area.x;
        while (x < area.x + area.w) : (x += 1) {
            const pixel = canvas.pixels[@intCast(y * canvases.width + x)];
            if (!std.meta.eql(pixel, background)) count += 1;
        }
    }
    return count;
}

test "a Chinese character is drawn in two cells, a missing one as a box" {
    const black: Color = .{ .r = 0, .g = 0, .b = 0 };
    const white: Color = .{ .r = 255, .g = 255, .b = 255 };
    test_canvas.setScale(1);
    test_canvas.clear(black);
    mono.draw(&test_canvas, 10, 10, "\u{4f60}", white);
    try std.testing.expect(inked(&test_canvas, .{ .x = 10, .y = 8, .w = 16, .h = 14 }, black) > 20);
    try std.testing.expectEqual(0, inked(&test_canvas, .{ .x = 26, .y = 0, .w = 50, .h = 30 }, black));
    test_canvas.clear(black);
    mono.draw(&test_canvas, 10, 10, "\u{2603}", white); // a snowman: no font has it
    const box = inked(&test_canvas, .{ .x = 10, .y = 10, .w = 8, .h = mono.cap_height }, black);
    try std.testing.expectEqual(2 * 6 + 2 * (mono.cap_height - 2), box);
    test_canvas.clear(black);
    mono.draw(&test_canvas, 10, 10, " \t", white); // spaces and control characters draw nothing
    try std.testing.expectEqual(0, inked(&test_canvas, .{ .x = 0, .y = 0, .w = 60, .h = 30 }, black));
}
