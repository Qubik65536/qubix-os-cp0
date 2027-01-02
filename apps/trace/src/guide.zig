//! The guide for the first time: cards over a board for practice. The player tries each thing on the board, and the next card
//! comes when it worked. The game says when it did. Trace and Bank Shot have the same file.

const std = @import("std");
const kit = @import("kit");

const margin = 6;
const line_height = 14;
/// The widest line of a card, and the most of them.
const room = kit.width - 4 * margin;
const most_lines = 5;

/// One thing to learn.
pub const Lesson = struct {
    /// The sentences on the card, line by line.
    text: []const []const u8,
    /// What to do, for the bar below the board. A card without it is only read.
    task: ?[]const u8 = null,
};

/// The last card of both games.
pub const last: Lesson = .{ .text = &.{
    "Esc opens the menu, and Esc closes",
    "it again. Only Quit there leaves.",
    "How to Play there has this guide.",
} };

pub const Guide = struct {
    lessons: []const Lesson,
    at: usize = 0,
    state: enum { card, trying, done } = .card,

    /// What the game has to do after a key. `begin` is another lesson, and `play` gives the key to the board.
    pub const Answer = enum { stay, play, begin, leave };

    fn open(self: *Guide, at: usize) Answer {
        if (at == self.lessons.len) return .leave;
        self.at = at;
        self.state = .card;
        return .begin;
    }

    /// Takes a key that went down.
    pub fn handleKey(self: *Guide, event: kit.KeyEvent) Answer {
        const goes_on = event.is(.enter) or event.is(.space);
        switch (self.state) {
            .card => {
                if (event.repeat) return .stay;
                if (event.is(.esc)) return .leave;
                if (goes_on) {
                    if (self.lessons[self.at].task == null) return self.open(self.at + 1);
                    self.state = .trying;
                    return .stay;
                }
                const key: u8 = switch (event.key) {
                    .character => |character| std.ascii.toLower(character),
                    .named => |named| switch (named) {
                        .left => 'z',
                        .right => 'c',
                        else => return .stay,
                    },
                };
                return switch (key) {
                    'z', 'a' => if (self.at > 0) self.open(self.at - 1) else .stay,
                    'c', 'd' => if (self.at + 1 < self.lessons.len) self.open(self.at + 1) else .stay,
                    else => .stay,
                };
            },
            .trying => {
                if (!event.is(.esc)) return .play;
                if (!event.repeat) self.state = .card;
                return .stay;
            },
            .done => return if (!event.repeat and (goes_on or event.is(.esc))) self.open(self.at + 1) else .stay,
        }
    }

    /// The player has done what the lesson asks for.
    pub fn finish(self: *Guide) void {
        if (self.state == .trying) self.state = .done;
    }

    fn hints(self: *const Guide) []const kit.widgets.Hint {
        if (self.at + 1 == self.lessons.len) return &.{ .{ .key = "Ent", .action = "Done" }, .{ .key = "Z/C", .action = "Page" }, .{ .key = "Esc", .action = "Close" } };
        if (self.lessons[self.at].task == null) return &.{ .{ .key = "Ent", .action = "Next" }, .{ .key = "Z/C", .action = "Page" }, .{ .key = "Esc", .action = "Skip Guide" } };
        return &.{ .{ .key = "Ent", .action = "Try It" }, .{ .key = "Z/C", .action = "Page" }, .{ .key = "Esc", .action = "Skip Guide" } };
    }

    /// Draws the card over the board, and the bar below.
    pub fn draw(self: *const Guide, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const lesson = &self.lessons[self.at];
        const bottom = kit.widgets.content.y + kit.widgets.content.h;
        if (self.state != .card) {
            const text = if (self.state == .done) "Well done. Enter goes on." else lesson.task.?;
            kit.widgets.drawHintBar(canvas, theme, &.{}, null);
            const color = if (self.state == .done) theme.highlight else theme.name;
            return kit.mono.draw(canvas, @divTrunc(kit.width - kit.mono.measure(text), 2), bottom + 4, text, color);
        }
        const height = @as(i32, @intCast(lesson.text.len)) * line_height + 25;
        const card: kit.Rect = .{ .x = margin, .y = bottom - height - 4, .w = kit.width - 2 * margin, .h = height };
        canvas.fill(.{ .x = card.x - 2, .y = card.y - 2, .w = card.w + 4, .h = card.h + 4 }, theme.background);
        canvas.fill(card, theme.tile);
        canvas.stroke(card, 1, theme.highlight);
        kit.mono.draw(canvas, card.x + margin, card.y + 6, "How to Play", theme.highlight);
        var buffer: [16]u8 = undefined;
        const count = std.fmt.bufPrint(&buffer, "{d} of {d}", .{ self.at + 1, self.lessons.len }) catch unreachable;
        kit.mono.drawRightAligned(canvas, card.x + card.w - margin, card.y + 6, count, theme.text);
        for (lesson.text, 0..) |line, index| kit.mono.draw(canvas, card.x + margin, card.y + 22 + @as(i32, @intCast(index)) * line_height, line, theme.name);
        kit.widgets.drawHintBar(canvas, theme, self.hints(), null);
    }
};

/// Checks that the texts of a guide fit, for the tests of the games.
pub fn check(lessons: []const Lesson) !void {
    for (lessons) |lesson| {
        try std.testing.expect(lesson.text.len > 0 and lesson.text.len <= most_lines);
        for (lesson.text) |line| try std.testing.expect(kit.mono.measure(line) <= room);
        try std.testing.expect(std.mem.endsWith(u8, lesson.text[lesson.text.len - 1], "."));
        if (lesson.task) |task| try std.testing.expect(kit.mono.measure(task) <= room);
    }
    try std.testing.expectEqual(null, lessons[lessons.len - 1].task);
}

test "the guide goes from card to card, and back, and Esc leaves it" {
    const lessons = [_]Lesson{ .{ .text = &.{"Read this."} }, .{ .text = &.{"Try this."}, .task = "Try it." }, last };
    try check(&lessons);
    var guide: Guide = .{ .lessons = &lessons };
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    const esc: kit.KeyEvent = .{ .key = .{ .named = .esc }, .down = true };
    try std.testing.expectEqual(.begin, guide.handleKey(enter));
    try std.testing.expectEqual(.stay, guide.handleKey(enter));
    // Now the keys are for the board, and Esc brings the card back.
    try std.testing.expectEqual(.play, guide.handleKey(enter));
    try std.testing.expectEqual(.stay, guide.handleKey(esc));
    try std.testing.expectEqual(.card, guide.state);
    _ = guide.handleKey(enter);
    guide.finish();
    try std.testing.expectEqual(.stay, guide.handleKey(.{ .key = .{ .character = 'f' }, .down = true }));
    try std.testing.expectEqual(.begin, guide.handleKey(enter));
    for ("adz") |letter| _ = guide.handleKey(.{ .key = .{ .character = letter }, .down = true });
    try std.testing.expectEqual(1, guide.at);
    _ = guide.handleKey(.{ .key = .{ .named = .right }, .down = true });
    try std.testing.expectEqual(.leave, guide.handleKey(enter));
    try std.testing.expectEqual(.leave, guide.handleKey(esc));
}
