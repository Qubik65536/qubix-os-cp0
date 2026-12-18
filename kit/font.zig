//! Text rendering with pre-rasterised bitmap fonts, one for each render scale.
//! scripts/font.py makes the files and documents their format.

const std = @import("std");
const canvases = @import("canvas.zig");

const Canvas = canvases.Canvas;
const Color = canvases.Color;

const first_character = ' ';
const last_character = '~';
const header_size = 8;

/// The glyphs for one render scale. All measures are real pixels.
const Face = struct {
    advance: i32,
    cell_width: usize,
    cell_height: usize,
    left_bearing: i32,
    cap_height: i32,
    coverage: []const u8,

    fn load(data: []const u8) !Face {
        if (data.len < header_size or !std.mem.eql(u8, data[0..3], "QF1")) return error.InvalidFont;
        const face: Face = .{
            .advance = data[3],
            .cell_width = data[4],
            .cell_height = data[5],
            .left_bearing = data[6],
            .cap_height = data[7],
            .coverage = data[header_size..],
        };
        const glyphs = last_character - first_character + 1;
        if (face.coverage.len != glyphs * face.cell_width * face.cell_height) return error.InvalidFont;
        return face;
    }

    fn draw(self: Face, canvas: *Canvas, left: i32, top: i32, character: u8, color: Color) void {
        const known = if (character >= first_character and character <= last_character) character else '?';
        const size = self.cell_width * self.cell_height;
        const cell = self.coverage[(known - first_character) * size ..][0..size];
        for (cell, 0..) |coverage, index| {
            if (coverage == 0) continue;
            const x: i32 = @intCast(index % self.cell_width);
            const y: i32 = @intCast(index / self.cell_width);
            canvas.blendPixel(left + x, top + y, color, coverage);
        }
    }
};

/// A monospaced font. Its measures are logical pixels, the same at every render scale.
pub const Font = struct {
    advance: i32,
    cap_height: i32,
    faces: [canvases.max_scale]Face,

    /// Room above the cap height in a cell, in logical pixels: ABOVE in font.py.
    const above = 3;

    pub fn measure(self: Font, text: []const u8) i32 {
        return self.advance * @as(i32, @intCast(text.len));
    }

    /// Draws text. `x` is its left edge and `y` the top of its capital letters.
    pub fn draw(self: Font, canvas: *Canvas, x: i32, y: i32, text: []const u8, color: Color) void {
        const face = self.faces[canvas.scale - 1];
        const scale: i32 = @intCast(canvas.scale);
        for (text, 0..) |character, position| {
            const left = x * scale + face.advance * @as(i32, @intCast(position)) - face.left_bearing;
            face.draw(canvas, left, (y - above) * scale, character, color);
        }
    }

    /// Draws text that ends at `right`.
    pub fn drawRightAligned(self: Font, canvas: *Canvas, right: i32, y: i32, text: []const u8, color: Color) void {
        self.draw(canvas, right - self.measure(text), y, text, color);
    }
};

/// The system font, derived from Monaspace Krypton.
pub const mono: Font = font: {
    var faces: [canvases.max_scale]Face = undefined;
    for (&faces, 1..) |*face, scale| {
        const name = std.fmt.comptimePrint("assets/fonts/qubix-mono-8@{d}x.font", .{scale});
        face.* = Face.load(@embedFile(name)) catch unreachable;
    }
    break :font .{ .advance = faces[0].advance, .cap_height = faces[0].cap_height, .faces = faces };
};

test "a glyph takes the same logical space at every scale" {
    try std.testing.expectEqual(8, mono.advance);
    try std.testing.expectEqual(40, mono.measure("12345"));
    for (mono.faces, 1..) |face, scale| {
        try std.testing.expectEqual(mono.advance * @as(i32, @intCast(scale)), face.advance);
    }
}

test "a file that is not a font is refused" {
    try std.testing.expectError(error.InvalidFont, Face.load("not a font at all"));
}
