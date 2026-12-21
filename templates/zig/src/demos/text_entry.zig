//! Text entry: a field where plain letters type, with Backspace and a line to commit.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const limit = 30;

const TextEntry = struct {
    line: kit.TextField = .init(limit),
    /// The committed lines, newest first.
    committed: [3][limit]u8 = undefined,
    committed_length: [3]usize = @splat(0),
    count: usize = 0,

    fn commit(self: *TextEntry) void {
        const text = self.line.text();
        if (text.len == 0) return;
        var index: usize = @min(self.count, self.committed.len - 1);
        while (index > 0) : (index -= 1) {
            self.committed[index] = self.committed[index - 1];
            self.committed_length[index] = self.committed_length[index - 1];
        }
        @memcpy(self.committed[0][0..text.len], text);
        self.committed_length[0] = text.len;
        self.count = @min(self.count + 1, self.committed.len);
        self.line.setText("");
    }

    /// The field gets every key first, releases too: while a word is spelled in Pinyin, Enter
    /// and Esc are its own. The keys it leaves act once for each press.
    pub fn handleKey(self: *TextEntry, event: kit.KeyEvent) Reply {
        if (self.line.handleKey(event) != .ignored or event.phase() != .press) return .stay;
        if (event.is(.esc)) return .leave;
        if (event.is(.enter)) {
            self.commit();
        } else if (event.ctrl and event.key == .character and event.key.character == 'u') {
            self.line.setText("");
        }
        return .stay;
    }

    pub fn view(self: *const TextEntry, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "ent", .action = "commit" },
            .{ .key = "bksp", .action = "delete" },
            .{ .key = "ctrl+u", .action = "clear" },
        });
        const lines = ui.column().gap(.small);
        for (0..self.count) |index| {
            _ = lines.child(ui.text(self.committed[index][0..self.committed_length[index]]).color(if (index == 0) .name else .text));
        }
        ui.add(.{
            ui.input(&self.line, "~$"),
            ui.column().padding(.small).gap(.medium).children(.{
                ui.textf("{d} of {d} bytes", .{ self.line.text().len, limit }),
                lines,
            }),
        });
    }
};

/// A press and its release, as the keyboard sends them.
fn tap(entry: *TextEntry, event: kit.KeyEvent) void {
    _ = entry.handleKey(event);
    var release = event;
    release.down = false;
    _ = entry.handleKey(release);
}

test "Enter keeps the Pinyin letters first, and commits the line at the next press" {
    var entry: TextEntry = .{};
    tap(&entry, .{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    for ("ni") |letter| tap(&entry, .{ .key = .{ .character = letter }, .down = true });
    tap(&entry, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("ni", entry.line.text());
    try std.testing.expectEqual(0, entry.count);
    tap(&entry, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqual(1, entry.count);
}

test "A你好B is 8 bytes of the 30, as the count says" {
    var entry: TextEntry = .{};
    tap(&entry, .{ .key = .{ .character = 'A' }, .down = true });
    tap(&entry, .{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    for ("nihao1") |letter| tap(&entry, .{ .key = .{ .character = letter }, .down = true });
    tap(&entry, .{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    tap(&entry, .{ .key = .{ .character = 'B' }, .down = true });
    try std.testing.expectEqualStrings("A你好B", entry.line.text());
    try std.testing.expectEqual(8, entry.line.text().len);
    try std.testing.expectEqual(6, kit.cells(entry.line.text()));
}

pub const demo = Demo.of(TextEntry, .{
    .info = .{
        .name = "Text entry",
        .category = .input,
        .kind = .component,
        .api = &.{ "ui.input", "TextField", "drawTextField" },
        .terms = &.{ "typing", "field" },
        .use = "Typing into a field. Plain letters type, so they cannot move.",
        .keys = "Type fxzc: it is text. Ctrl+Space: Pinyin. Ctrl+U clears, Enter commits.",
        .result = "The field stops at 30 bytes: a Chinese character takes 3. Committed lines list below.",
    },
    .file = "text_entry",
});
