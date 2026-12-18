//! Text. The letters come ready-made from a font file that scripts/font.py writes; its
//! comment says what is in the file.

const std = @import("std");
const screens = @import("screen.zig");

const Color = screens.Color;
const Screen = screens.Screen;

const first_letter = ' ';
const last_letter = '~';
const header_size = 8;

pub const Font = struct {
    /// Width of every letter, in pixels.
    advance: i32,
    /// Height of a capital letter, in pixels.
    capital: i32,
    box_width: usize,
    box_height: usize,
    left: i32,
    boxes: []const u8,

    /// Room above the capitals in a letter's box. The same number as ABOVE in font.py.
    const above = 3;

    pub fn load(data: []const u8) !Font {
        if (data.len < header_size or !std.mem.eql(u8, data[0..3], "QF1")) return error.NotAFont;
        const font: Font = .{
            .advance = data[3],
            .box_width = data[4],
            .box_height = data[5],
            .left = data[6],
            .capital = data[7],
            .boxes = data[header_size..],
        };
        const letters = last_letter - first_letter + 1;
        if (font.boxes.len != letters * font.box_width * font.box_height) return error.NotAFont;
        return font;
    }

    pub fn widthOf(self: Font, words: []const u8) i32 {
        return self.advance * @as(i32, @intCast(words.len));
    }

    /// Writes text. `x` is the left edge, `y` the top of the capital letters.
    pub fn write(self: Font, screen: *Screen, x: i32, y: i32, words: []const u8, color: Color) void {
        for (words, 0..) |letter, position| {
            const known = if (letter >= first_letter and letter <= last_letter) letter else '?';
            const size = self.box_width * self.box_height;
            const box = self.boxes[(known - first_letter) * size ..][0..size];
            const left = x + self.advance * @as(i32, @intCast(position)) - self.left;
            for (box, 0..) |amount, index| {
                const column: i32 = @intCast(index % self.box_width);
                const row: i32 = @intCast(index / self.box_width);
                screen.dot(left + column, y - above + row, color, amount);
            }
        }
    }

    /// Writes text that ends at `right`.
    pub fn writeEndingAt(self: Font, screen: *Screen, right: i32, y: i32, words: []const u8, color: Color) void {
        self.write(screen, right - self.widthOf(words), y, words, color);
    }
};

/// The one font of the system.
pub const text: Font = Font.load(@embedFile("assets/fonts/qubix-mono-8.font")) catch unreachable;

test "letters are sharp: every pixel is full or empty" {
    for (text.boxes) |amount| try std.testing.expect(amount == 0 or amount == 255);
}

test "the font has its size and refuses other files" {
    try std.testing.expectEqual(8, text.advance);
    try std.testing.expectEqual(40, text.widthOf("12345"));
    try std.testing.expectError(error.NotAFont, Font.load("not a font at all"));
}
