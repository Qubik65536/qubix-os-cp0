//! The text about an app on its details screen, broken into lines, which scrolls when it is long. Both catalogues use it.

const std = @import("std");
const kit = @import("kit");

/// Characters of a line of text across the screen.
pub const line_room = 38;
/// Lines in view, alone and above the progress or a message.
const lines_alone = 6;
const lines_above_status = 3;

/// Page up and page down move a screen of rows.
pub fn pageStep(event: kit.KeyEvent, rows: usize) ?isize {
    if (event.is(.pgup)) return -@as(isize, @intCast(rows));
    if (event.is(.pgdn)) return @intCast(rows);
    return null;
}

/// The first line of a text that fits, and the text after it. A line ends at its last space
/// that fits; a word longer than the line is cut.
fn nextLine(text: []const u8) struct { []const u8, []const u8 } {
    var index: usize = 0;
    var cells: usize = 0;
    var space: usize = 0;
    while (index < text.len) {
        const decoded = kit.utf8.decode(text, index);
        if (decoded.code == ' ') space = index;
        cells += kit.cellsOf(decoded.code);
        if (cells > line_room) {
            const end = if (space > 0) space else index;
            return .{ text[0..end], std.mem.trimStart(u8, text[end..], " ") };
        }
        index += decoded.length;
    }
    return .{ text, "" };
}

/// A text of at most so many bytes and lines. What is more is cut.
pub fn Page(comptime max_bytes: usize, comptime max_lines: usize) type {
    return struct {
        const Self = @This();

        text: [max_bytes]u8 = undefined,
        lines: [max_lines][]const u8 = undefined,
        count: usize = 0,

        /// Breaks the first `len` bytes of `text`, which the caller has written, into lines.
        pub fn wrap(self: *Self, len: usize) void {
            self.count = 0;
            var paragraphs = std.mem.splitScalar(u8, self.text[0..len], '\n');
            while (paragraphs.next()) |paragraph| {
                var rest = paragraph;
                while (true) {
                    if (self.count == self.lines.len) return;
                    self.lines[self.count], rest = nextLine(rest);
                    self.count += 1;
                    if (rest.len == 0) break;
                }
            }
        }

        pub fn list(self: *const Self) []const []const u8 {
            return self.lines[0..self.count];
        }
    };
}

/// Which lines are in view.
pub const Scroll = struct {
    top: usize = 0,

    pub fn visible(has_status: bool) usize {
        return if (has_status) lines_above_status else lines_alone;
    }

    fn move(self: *Scroll, count: usize, rows: usize, lines: isize) void {
        self.top = @intCast(std.math.clamp(@as(isize, @intCast(self.top)) + lines, 0, @as(isize, @intCast(count -| rows))));
    }

    /// Returns true when the key is one that scrolls, also at an end of the text.
    pub fn handleKey(self: *Scroll, event: kit.KeyEvent, count: usize, rows: usize) bool {
        if (pageStep(event, rows - 1)) |lines| {
            self.move(count, rows, lines);
            return true;
        }
        const way = kit.nav(event);
        if (way != .up and way != .down) return false;
        self.move(count, rows, if (way == .up) -1 else 1);
        return true;
    }

    /// The lines in view, with a scroll bar when there are more.
    pub fn view(self: Scroll, ui: *kit.Ui, lines: []const []const u8, rows: usize) *kit.ui.Element {
        // It may be past the end after the room or the text changed.
        const first = @min(self.top, lines.len -| rows);
        const column = ui.column().grow().clip();
        for (lines[first..@min(first + rows, lines.len)]) |line| _ = column.child(ui.text(ui.keepBytes(line)).height(kit.mono.lineHeight()));
        if (lines.len > rows) _ = column.child(ui.scrollBar(first, rows, lines.len).at(.top_right, .none, .none).height(@as(i32, @intCast(rows)) * kit.mono.lineHeight()));
        return column;
    }
};

/// The keys for the help, which the hint bar doesn't show.
pub fn help(ui: *kit.Ui, count: usize, rows: usize) void {
    if (count > rows) ui.help(&.{ .{ .key = "F/X", .action = "Read On" }, .{ .key = "Fn+L/M", .action = "Page" } });
}

test "text breaks at spaces, and between Chinese characters" {
    const first = nextLine("The quick brown fox jumps over the lazy dog");
    try std.testing.expectEqualStrings("The quick brown fox jumps over the", first[0]);
    try std.testing.expectEqualStrings("lazy dog", first[1]);
    const twenty: [20][3]u8 = @splat("旗".*);
    const chinese = nextLine(std.mem.asBytes(&twenty));
    try std.testing.expectEqual(19 * 3, chinese[0].len);
    try std.testing.expectEqual(3, chinese[1].len);
    try std.testing.expectEqualStrings("", nextLine("")[0]);
}

test "a text scrolls to its last line and no further" {
    var page: Page(64, 8) = .{};
    @memcpy(page.text[0..15], "a\nb\nc\nd\ne\nf\ng\nh");
    page.wrap(15);
    var scroll: Scroll = .{};
    const down: kit.KeyEvent = .{ .key = .{ .character = 'x' }, .down = true };
    for (0..20) |_| try std.testing.expect(scroll.handleKey(down, page.count, Scroll.visible(true)));
    try std.testing.expectEqual(8 - Scroll.visible(true), scroll.top);
    try std.testing.expect(!scroll.handleKey(.{ .key = .{ .named = .enter }, .down = true }, page.count, Scroll.visible(true)));
}
