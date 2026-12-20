//! The line being typed at the interactive prompt: typing, moving, deleting, and recalling
//! earlier entries with Up and Down (Fn+F and Fn+X on the device). The text is UTF-8, and
//! the cursor moves and deletes a whole character at a time.

const std = @import("std");
const kit = @import("kit");

pub const max_line = 1024;
const max_history = 64;

pub const LineEditor = struct {
    text: [max_line]u8 = undefined,
    len: usize = 0,
    cursor: usize = 0,
    history: [max_history][max_line]u8 = undefined,
    history_lens: [max_history]usize = @splat(0),
    history_count: usize = 0,
    /// The history entry shown, while Up and Down browse it.
    browsing: ?usize = null,
    /// The line being typed when browsing started, to come back to.
    draft: [max_line]u8 = undefined,
    draft_len: usize = 0,

    pub fn line(self: *const LineEditor) []const u8 {
        return self.text[0..self.len];
    }

    pub fn historyEntry(self: *const LineEditor, index: usize) []const u8 {
        return self.history[index][0..self.history_lens[index]];
    }

    /// Starts an empty line. The history stays.
    pub fn clear(self: *LineEditor) void {
        self.len = 0;
        self.cursor = 0;
        self.browsing = null;
    }

    /// Keeps a line for Up to recall, unless it repeats the last one. The oldest goes when
    /// the history is full.
    pub fn remember(self: *LineEditor, entered: []const u8) void {
        if (std.mem.trim(u8, entered, " ").len == 0 or entered.len > max_line) return;
        if (self.history_count > 0 and std.mem.eql(u8, self.historyEntry(self.history_count - 1), entered)) return;
        if (self.history_count == max_history) {
            for (1..max_history) |index| {
                self.history[index - 1] = self.history[index];
                self.history_lens[index - 1] = self.history_lens[index];
            }
            self.history_count -= 1;
        }
        @memcpy(self.history[self.history_count][0..entered.len], entered);
        self.history_lens[self.history_count] = entered.len;
        self.history_count += 1;
    }

    fn show(self: *LineEditor, shown: []const u8) void {
        @memcpy(self.text[0..shown.len], shown);
        self.len = shown.len;
        self.cursor = shown.len;
    }

    /// Up shows the entry before the one shown, and Down the one after it, then the draft.
    pub fn recall(self: *LineEditor, older: bool) void {
        if (self.history_count == 0) return;
        if (older) {
            const index = if (self.browsing) |current| current -| 1 else self.history_count - 1;
            if (self.browsing == null) {
                @memcpy(self.draft[0..self.len], self.line());
                self.draft_len = self.len;
            }
            self.browsing = index;
            self.show(self.historyEntry(index));
        } else {
            const current = self.browsing orelse return;
            if (current + 1 < self.history_count) {
                self.browsing = current + 1;
                self.show(self.historyEntry(current + 1));
            } else {
                self.browsing = null;
                self.show(self.draft[0..self.draft_len]);
            }
        }
    }

    pub fn insert(self: *LineEditor, bytes: []const u8) void {
        if (self.len + bytes.len > max_line) return;
        std.mem.copyBackwards(u8, self.text[self.cursor + bytes.len .. self.len + bytes.len], self.text[self.cursor..self.len]);
        @memcpy(self.text[self.cursor..][0..bytes.len], bytes);
        self.len += bytes.len;
        self.cursor += bytes.len;
    }

    /// Removes the character that starts at `position`.
    fn deleteAt(self: *LineEditor, position: usize) void {
        if (position >= self.len) return;
        const end = kit.utf8.next(self.line(), position);
        const length = end - position;
        std.mem.copyForwards(u8, self.text[position .. self.len - length], self.text[end..self.len]);
        self.len -= length;
        if (self.cursor > position) self.cursor -= length;
    }

    /// Backspace: the character before the cursor.
    pub fn deleteBefore(self: *LineEditor) void {
        if (self.cursor > 0) self.deleteAt(kit.utf8.previous(self.line(), self.cursor));
    }

    /// Delete: the character under the cursor.
    pub fn deleteUnder(self: *LineEditor) void {
        self.deleteAt(self.cursor);
    }

    pub fn moveLeft(self: *LineEditor) void {
        self.cursor = kit.utf8.previous(self.line(), self.cursor);
    }

    pub fn moveRight(self: *LineEditor) void {
        self.cursor = kit.utf8.next(self.line(), self.cursor);
    }

    pub fn moveHome(self: *LineEditor) void {
        self.cursor = 0;
    }

    pub fn moveEnd(self: *LineEditor) void {
        self.cursor = self.len;
    }
};

// Too large for the stack, with its history.
var test_editor: LineEditor = .{};

test "typing, moving and deleting edit the line" {
    const editor = &test_editor;
    editor.* = .{};
    editor.insert("abc");
    editor.moveLeft();
    editor.moveLeft();
    editor.insert("X");
    try std.testing.expectEqualStrings("aXbc", editor.line());
    editor.deleteBefore();
    editor.deleteUnder();
    try std.testing.expectEqualStrings("ac", editor.line());
    editor.moveHome();
    editor.insert(">");
    editor.moveEnd();
    editor.insert("<");
    try std.testing.expectEqualStrings(">ac<", editor.line());
    editor.moveRight();
    try std.testing.expectEqual(editor.len, editor.cursor);
    editor.moveHome();
    editor.moveLeft();
    editor.deleteBefore();
    try std.testing.expectEqual(0, editor.cursor);
    try std.testing.expectEqualStrings(">ac<", editor.line());
}

test "the cursor moves over and deletes whole characters" {
    const editor = &test_editor;
    editor.* = .{};
    editor.insert("a你好b");
    editor.moveLeft();
    editor.moveLeft();
    try std.testing.expectEqual(4, editor.cursor);
    editor.deleteBefore();
    try std.testing.expectEqualStrings("a好b", editor.line());
    editor.deleteUnder();
    try std.testing.expectEqualStrings("ab", editor.line());
    editor.moveHome();
    editor.insert("世");
    editor.moveRight();
    try std.testing.expectEqual(4, editor.cursor);
    try std.testing.expect(std.unicode.utf8ValidateSlice(editor.line()));
}

test "Up and Down recall earlier entries and come back to the draft" {
    const editor = &test_editor;
    editor.* = .{};
    editor.remember("let x = 21;");
    editor.remember("x * 2");
    editor.remember("x * 2");
    editor.remember("   ");
    editor.insert("dra");
    editor.recall(true);
    try std.testing.expectEqualStrings("x * 2", editor.line());
    editor.recall(true);
    editor.recall(true);
    try std.testing.expectEqualStrings("let x = 21;", editor.line());
    editor.recall(false);
    try std.testing.expectEqualStrings("x * 2", editor.line());
    editor.recall(false);
    try std.testing.expectEqualStrings("dra", editor.line());
    try std.testing.expectEqual(3, editor.cursor);
    editor.recall(false);
    try std.testing.expectEqualStrings("dra", editor.line());
}

test "the history keeps the newest entries" {
    const editor = &test_editor;
    editor.* = .{};
    var buffer: [8]u8 = undefined;
    for (0..max_history + 5) |number| editor.remember(std.fmt.bufPrint(&buffer, "{d}", .{number}) catch unreachable);
    try std.testing.expectEqual(max_history, editor.history_count);
    try std.testing.expectEqualStrings("5", editor.historyEntry(0));
}

test "a full line takes no more" {
    const editor = &test_editor;
    editor.* = .{};
    for (0..max_line) |_| editor.insert("a");
    editor.insert("b");
    try std.testing.expectEqual(max_line, editor.len);
    try std.testing.expect(std.mem.indexOfScalar(u8, editor.line(), 'b') == null);
}
