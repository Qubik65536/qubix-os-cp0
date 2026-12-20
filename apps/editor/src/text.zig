//! The text of one document, with its history of changes for undo and redo, and the helpers
//! that find lines, characters and columns in it.

const std = @import("std");
const kit = @import("kit");

/// The largest file the editor opens. A document never grows past it, so that it can always
/// be opened again.
pub const max_bytes = 256 * 1024;
/// A tab character shows as spaces up to the next multiple of this column.
pub const tab_width = 4;

const max_steps = 1000;
const history_bytes = 64 * 1024;

/// What a change is. Changes of the same kind next to each other merge into one step, so that
/// undo takes back a word and not a letter.
pub const Kind = enum { typing, backspace, delete, other };

pub const Change = struct {
    offset: usize,
    removed: usize = 0,
    inserted: []const u8 = "",
    cursor_before: usize,
    cursor_after: usize,
    kind: Kind = .other,
    /// Undone and redone together with the step before it, as the changes of Replace all are.
    joined: bool = false,
};

const Step = struct {
    offset: u32,
    /// Where its bytes start in the history: first those it removed, then those it inserted.
    start: u32,
    removed: u32,
    inserted: u32,
    cursor_before: u32,
    cursor_after: u32,
    kind: Kind,
    joined: bool,
};

pub const Buffer = struct {
    bytes: [max_bytes]u8 = undefined,
    len: usize = 0,
    steps: [max_steps]Step = undefined,
    step_count: usize = 0,
    /// The steps before it are applied; those from it on can be redone.
    position: usize = 0,
    history: [history_bytes]u8 = undefined,
    history_len: usize = 0,
    /// The position that matches the file on disk, or null when no undo or redo reaches it.
    saved_at: ?usize = 0,
    /// Whether the next change may merge with the last step.
    merging: bool = false,
    /// Whether old steps were forgotten to make room for new ones.
    dropped: bool = false,
    /// Counts every change of the text, undo and redo included, so that the editor can tell
    /// when a draft is out of date.
    changes: u64 = 0,

    pub fn text(self: *const Buffer) []const u8 {
        return self.bytes[0..self.len];
    }

    /// Takes the first len bytes as the text and forgets the history, as after opening a file.
    pub fn reset(self: *Buffer, len: usize) void {
        self.len = len;
        self.step_count = 0;
        self.position = 0;
        self.history_len = 0;
        self.saved_at = 0;
        self.merging = false;
        self.dropped = false;
        self.changes += 1;
    }

    pub fn set(self: *Buffer, content: []const u8) void {
        @memcpy(self.bytes[0..content.len], content);
        self.reset(content.len);
    }

    pub fn isModified(self: *const Buffer) bool {
        return self.saved_at != self.position;
    }

    pub fn markSaved(self: *Buffer) void {
        self.saved_at = self.position;
        self.merging = false;
    }

    /// Ends the current step, such as when the cursor moves away.
    pub fn seal(self: *Buffer) void {
        self.merging = false;
    }

    fn splice(self: *Buffer, offset: usize, removed: usize, inserted: []const u8) void {
        const new_len = self.len - removed + inserted.len;
        const tail = self.bytes[offset + removed .. self.len];
        const moved = self.bytes[offset + inserted.len .. new_len];
        if (inserted.len > removed) std.mem.copyBackwards(u8, moved, tail) else std.mem.copyForwards(u8, moved, tail);
        @memcpy(self.bytes[offset..][0..inserted.len], inserted);
        self.len = new_len;
    }

    fn stepBytes(self: *Buffer, step: Step) []u8 {
        return self.history[step.start..][0 .. step.removed + step.inserted];
    }

    /// Forgets the steps that could be redone: a new change replaces them.
    fn truncateRedo(self: *Buffer) void {
        if (self.position == self.step_count) return;
        self.step_count = self.position;
        self.history_len = if (self.position == 0) 0 else blk: {
            const last = self.steps[self.position - 1];
            break :blk last.start + last.removed + last.inserted;
        };
        if (self.saved_at) |saved| if (saved > self.position) {
            self.saved_at = null;
        };
    }

    fn dropOldest(self: *Buffer) void {
        const oldest = self.steps[0];
        const size = oldest.removed + oldest.inserted;
        std.mem.copyForwards(u8, self.history[0 .. self.history_len - size], self.history[size..self.history_len]);
        self.history_len -= size;
        std.mem.copyForwards(Step, self.steps[0 .. self.step_count - 1], self.steps[1..self.step_count]);
        self.step_count -= 1;
        for (self.steps[0..self.step_count]) |*step| step.start -= size;
        // Half a group can't be undone together with a step that is gone.
        if (self.step_count > 0) self.steps[0].joined = false;
        self.position -= 1;
        self.saved_at = if (self.saved_at) |saved| (if (saved == 0) null else saved - 1) else null;
        self.dropped = true;
    }

    /// Adds the change to the last step when it continues it.
    fn merge(self: *Buffer, change: Change, removed: []const u8) bool {
        if (!self.merging or self.position == 0 or self.saved_at == self.position) return false;
        const last = &self.steps[self.position - 1];
        if (last.kind != change.kind or self.history_len + removed.len + change.inserted.len > history_bytes) return false;
        switch (change.kind) {
            .typing => {
                if (change.removed != 0 or last.removed != 0 or last.offset + last.inserted != change.offset) return false;
                @memcpy(self.history[self.history_len..][0..change.inserted.len], change.inserted);
                last.inserted += @intCast(change.inserted.len);
            },
            .backspace => {
                if (change.inserted.len != 0 or last.inserted != 0 or change.offset + change.removed != last.offset) return false;
                // The new bytes come before those already removed.
                const old = self.history[last.start..][0..last.removed];
                std.mem.copyBackwards(u8, self.history[last.start + removed.len ..][0..old.len], old);
                @memcpy(self.history[last.start..][0..removed.len], removed);
                last.offset = @intCast(change.offset);
                last.removed += @intCast(removed.len);
            },
            .delete => {
                if (change.inserted.len != 0 or last.inserted != 0 or change.offset != last.offset) return false;
                @memcpy(self.history[self.history_len..][0..removed.len], removed);
                last.removed += @intCast(removed.len);
            },
            .other => return false,
        }
        self.history_len += removed.len + change.inserted.len;
        last.cursor_after = @intCast(change.cursor_after);
        return true;
    }

    fn record(self: *Buffer, change: Change) void {
        const removed = self.bytes[change.offset..][0..change.removed];
        self.truncateRedo();
        // A space or a line break ends a word, and with it the step.
        const ends_word = std.mem.findAny(u8, change.inserted, " \n") != null;
        defer self.merging = change.kind != .other and !ends_word;
        if (!change.joined and self.merge(change, removed)) return;
        const size = removed.len + change.inserted.len;
        if (size > history_bytes) {
            self.step_count = 0;
            self.position = 0;
            self.history_len = 0;
            self.saved_at = null;
            self.dropped = true;
            return;
        }
        while (self.step_count == max_steps or self.history_len + size > history_bytes) self.dropOldest();
        const start = self.history_len;
        @memcpy(self.history[start..][0..removed.len], removed);
        @memcpy(self.history[start + removed.len ..][0..change.inserted.len], change.inserted);
        self.history_len += size;
        self.steps[self.step_count] = .{
            .offset = @intCast(change.offset),
            .start = @intCast(start),
            .removed = @intCast(removed.len),
            .inserted = @intCast(change.inserted.len),
            .cursor_before = @intCast(change.cursor_before),
            .cursor_after = @intCast(change.cursor_after),
            .kind = change.kind,
            .joined = change.joined and self.step_count > 0,
        };
        self.step_count += 1;
        self.position = self.step_count;
    }

    /// Makes a change and records it. Fails when the text would grow past max_bytes.
    pub fn replace(self: *Buffer, change: Change) error{Full}!void {
        std.debug.assert(change.offset + change.removed <= self.len);
        if (self.len - change.removed + change.inserted.len > max_bytes) return error.Full;
        self.record(change);
        self.splice(change.offset, change.removed, change.inserted);
        self.changes += 1;
    }

    /// Takes back the last step, with the steps joined to it. Returns where the cursor was
    /// before them, or null with nothing to undo.
    pub fn undo(self: *Buffer) ?usize {
        if (self.position == 0) return null;
        var cursor: usize = 0;
        while (self.position > 0) {
            self.position -= 1;
            const step = self.steps[self.position];
            const bytes = self.stepBytes(step);
            self.splice(step.offset, step.inserted, bytes[0..step.removed]);
            cursor = step.cursor_before;
            if (!step.joined) break;
        }
        self.merging = false;
        self.changes += 1;
        return cursor;
    }

    pub fn redo(self: *Buffer) ?usize {
        if (self.position == self.step_count) return null;
        var cursor: usize = 0;
        while (true) {
            const step = self.steps[self.position];
            self.position += 1;
            const bytes = self.stepBytes(step);
            self.splice(step.offset, step.removed, bytes[step.removed..]);
            cursor = step.cursor_after;
            if (self.position == self.step_count or !self.steps[self.position].joined) break;
        }
        self.merging = false;
        self.changes += 1;
        return cursor;
    }
};

pub fn lineStart(bytes: []const u8, offset: usize) usize {
    return if (std.mem.findScalarLast(u8, bytes[0..offset], '\n')) |index| index + 1 else 0;
}

pub fn lineEnd(bytes: []const u8, offset: usize) usize {
    return std.mem.findScalarPos(u8, bytes, offset, '\n') orelse bytes.len;
}

pub fn lineCount(bytes: []const u8) usize {
    return std.mem.count(u8, bytes, "\n") + 1;
}

/// The number of the line that holds the offset, from 0.
pub fn lineOf(bytes: []const u8, offset: usize) usize {
    return std.mem.count(u8, bytes[0..offset], "\n");
}

/// Where a line starts, counted from 0. A number past the end gives the last line.
pub fn startOfLine(bytes: []const u8, number: usize) usize {
    var offset: usize = 0;
    for (0..number) |_| offset = (std.mem.findScalarPos(u8, bytes, offset, '\n') orelse return offset) + 1;
    return offset;
}

fn isContinuation(byte: u8) bool {
    return byte & 0xC0 == 0x80;
}

/// The bytes of the character at an offset: a whole UTF-8 sequence, or one byte that isn't
/// part of a valid one.
fn sequenceLength(bytes: []const u8, offset: usize) usize {
    const length: usize = switch (bytes[offset]) {
        0xC2...0xDF => 2,
        0xE0...0xEF => 3,
        0xF0...0xF4 => 4,
        else => 1,
    };
    if (offset + length > bytes.len) return 1;
    for (bytes[offset + 1 ..][0 .. length - 1]) |byte| if (!isContinuation(byte)) return 1;
    return length;
}

/// Where the character after the one at the offset starts.
pub fn next(bytes: []const u8, offset: usize) usize {
    return offset + sequenceLength(bytes, offset);
}

/// Where the character before the offset starts.
pub fn previous(bytes: []const u8, offset: usize) usize {
    var back: usize = 2;
    while (back <= 4 and back <= offset) : (back += 1) {
        const start = offset - back;
        if (!isContinuation(bytes[start]) and sequenceLength(bytes, start) == back) return start;
    }
    return offset - 1;
}

/// The code point of the character at an offset, or null for a byte that isn't part of a
/// valid sequence.
pub fn codeAt(bytes: []const u8, offset: usize) ?u21 {
    const length = sequenceLength(bytes, offset);
    if (length == 1) return if (bytes[offset] < 0x80) bytes[offset] else null;
    return std.unicode.utf8Decode(bytes[offset..][0..length]) catch null;
}

/// How many columns the character at an offset takes when it starts at a column: a tab
/// reaches the next tab stop, and a Chinese character takes two, as the font draws it.
pub fn width(line: []const u8, index: usize, at: usize) usize {
    if (line[index] == '\t') return tab_width - at % tab_width;
    return kit.cellsOf(codeAt(line, index) orelse return 1);
}

/// The column on screen of an offset in a line.
pub fn column(line: []const u8, offset: usize) usize {
    var result: usize = 0;
    var index: usize = 0;
    while (index < offset) : (index = next(line, index)) result += width(line, index, result);
    return result;
}

/// The offset in a line of the character at a column, or of the line's end when it is shorter.
pub fn offsetAt(line: []const u8, wanted: usize) usize {
    var at: usize = 0;
    var index: usize = 0;
    while (index < line.len) : (index = next(line, index)) {
        at += width(line, index, at);
        if (at > wanted) break;
    }
    return index;
}

var test_buffer: Buffer = .{};

fn typeText(buffer: *Buffer, cursor: *usize, typed: []const u8) !void {
    for (typed) |character| {
        try buffer.replace(.{ .offset = cursor.*, .inserted = &.{character}, .cursor_before = cursor.*, .cursor_after = cursor.* + 1, .kind = .typing });
        cursor.* += 1;
    }
}

test "insert, delete, split and join" {
    const buffer = &test_buffer;
    buffer.set("ab\ncd");
    try buffer.replace(.{ .offset = 1, .inserted = "X", .cursor_before = 1, .cursor_after = 2 });
    try std.testing.expectEqualStrings("aXb\ncd", buffer.text());
    try buffer.replace(.{ .offset = 0, .removed = 2, .cursor_before = 2, .cursor_after = 0 });
    try std.testing.expectEqualStrings("b\ncd", buffer.text());
    // Split a line, then join it again.
    try buffer.replace(.{ .offset = 3, .inserted = "\n", .cursor_before = 3, .cursor_after = 4 });
    try std.testing.expectEqualStrings("b\nc\nd", buffer.text());
    try std.testing.expectEqual(3, lineCount(buffer.text()));
    try buffer.replace(.{ .offset = 1, .removed = 1, .cursor_before = 2, .cursor_after = 1 });
    try std.testing.expectEqualStrings("bc\nd", buffer.text());
    try std.testing.expect(buffer.isModified());
}

test "undo and redo walk the history, and a word is one step" {
    const buffer = &test_buffer;
    buffer.set("x");
    var cursor: usize = 1;
    try typeText(buffer, &cursor, " hello world");
    try std.testing.expectEqualStrings("x hello world", buffer.text());
    try std.testing.expectEqual(8, buffer.undo().?);
    try std.testing.expectEqualStrings("x hello ", buffer.text());
    try std.testing.expectEqual(2, buffer.undo().?);
    try std.testing.expectEqual(1, buffer.undo().?);
    try std.testing.expectEqualStrings("x", buffer.text());
    try std.testing.expect(!buffer.isModified());
    try std.testing.expectEqual(null, buffer.undo());
    try std.testing.expectEqual(2, buffer.redo().?);
    try std.testing.expectEqualStrings("x ", buffer.text());
    // A new change forgets what could be redone.
    try buffer.replace(.{ .offset = 0, .removed = 1, .cursor_before = 1, .cursor_after = 0, .kind = .backspace });
    try std.testing.expectEqual(null, buffer.redo());
    try std.testing.expectEqualStrings(" ", buffer.text());
}

test "backspaces and deletes in a row are one step" {
    const buffer = &test_buffer;
    buffer.set("abcdef");
    for (0..3) |index| {
        const at = 5 - index;
        try buffer.replace(.{ .offset = at, .removed = 1, .cursor_before = at + 1, .cursor_after = at, .kind = .backspace });
    }
    try std.testing.expectEqualStrings("abc", buffer.text());
    buffer.seal();
    try buffer.replace(.{ .offset = 0, .removed = 1, .cursor_before = 0, .cursor_after = 0, .kind = .delete });
    try buffer.replace(.{ .offset = 0, .removed = 1, .cursor_before = 0, .cursor_after = 0, .kind = .delete });
    try std.testing.expectEqualStrings("c", buffer.text());
    _ = buffer.undo();
    try std.testing.expectEqualStrings("abc", buffer.text());
    try std.testing.expectEqual(6, buffer.undo().?);
    try std.testing.expectEqualStrings("abcdef", buffer.text());
}

test "saving marks the place that undo returns to" {
    const buffer = &test_buffer;
    buffer.set("");
    var cursor: usize = 0;
    try typeText(buffer, &cursor, "ab");
    buffer.markSaved();
    try std.testing.expect(!buffer.isModified());
    try typeText(buffer, &cursor, "c");
    try std.testing.expect(buffer.isModified());
    _ = buffer.undo();
    try std.testing.expectEqualStrings("ab", buffer.text());
    try std.testing.expect(!buffer.isModified());
    _ = buffer.undo();
    try std.testing.expect(buffer.isModified());
}

test "the history is bounded and forgets the oldest steps" {
    const buffer = &test_buffer;
    buffer.set("");
    for (0..max_steps + 10) |index| {
        try buffer.replace(.{ .offset = index, .inserted = "a", .cursor_before = index, .cursor_after = index + 1 });
    }
    try std.testing.expect(buffer.dropped);
    try std.testing.expectEqual(max_steps, buffer.step_count);
    while (buffer.undo()) |_| {}
    try std.testing.expectEqual(10, buffer.len);
    try std.testing.expect(buffer.isModified());
}

test "the text never grows past the limit" {
    const buffer = &test_buffer;
    buffer.reset(max_bytes - 1);
    try buffer.replace(.{ .offset = 0, .inserted = "a", .cursor_before = 0, .cursor_after = 1 });
    try std.testing.expectError(error.Full, buffer.replace(.{ .offset = 0, .inserted = "a", .cursor_before = 0, .cursor_after = 1 }));
}

test "lines and columns" {
    const bytes = "one\n\ttwo\nthree";
    try std.testing.expectEqual(3, lineCount(bytes));
    try std.testing.expectEqual(4, lineStart(bytes, 6));
    try std.testing.expectEqual(8, lineEnd(bytes, 6));
    try std.testing.expectEqual(1, lineOf(bytes, 6));
    try std.testing.expectEqual(9, startOfLine(bytes, 2));
    try std.testing.expectEqual(9, startOfLine(bytes, 7));
    const line = bytes[4..8];
    try std.testing.expectEqual(4, column(line, 1));
    try std.testing.expectEqual(0, offsetAt(line, 2));
    try std.testing.expectEqual(2, offsetAt(line, 5));
    try std.testing.expectEqual(4, offsetAt(line, 40));
}

test "characters of several bytes move as one" {
    const bytes = "a\xC3\xA9b\xE2\x82\xAC\xFFc";
    try std.testing.expectEqual(3, next(bytes, 1));
    try std.testing.expectEqual(1, previous(bytes, 3));
    try std.testing.expectEqual(7, next(bytes, 4));
    try std.testing.expectEqual(4, previous(bytes, 7));
    try std.testing.expectEqual(8, next(bytes, 7));
    try std.testing.expectEqual(7, previous(bytes, 8));
    try std.testing.expectEqual(5, column(bytes, 8));
    // A lone continuation byte is a character of its own, even after a line break.
    try std.testing.expectEqual(1, previous("\n\x80", 2));
}

test "a Chinese character takes two columns, and moving by columns keeps it whole" {
    const line = "A\u{4f60}\u{597d}B";
    try std.testing.expectEqual(1, column(line, 1));
    try std.testing.expectEqual(3, column(line, 4));
    try std.testing.expectEqual(5, column(line, 7));
    try std.testing.expectEqual(1, offsetAt(line, 1));
    try std.testing.expectEqual(1, offsetAt(line, 2)); // the middle of a character is its start
    try std.testing.expectEqual(7, offsetAt(line, 5));
    try std.testing.expectEqual(null, codeAt("\xFF", 0));
    try std.testing.expectEqual(1, width("\xFF", 0, 0));
}

test "joined steps are undone and redone together" {
    const buffer = &test_buffer;
    buffer.set("a-b-c");
    var cursor: usize = 5;
    try typeText(buffer, &cursor, "!");
    // Replace each - with +, as Replace all does: one group of steps.
    try buffer.replace(.{ .offset = 1, .removed = 1, .inserted = "+", .cursor_before = 6, .cursor_after = 2 });
    try buffer.replace(.{ .offset = 3, .removed = 1, .inserted = "+", .cursor_before = 6, .cursor_after = 4, .joined = true });
    try std.testing.expectEqualStrings("a+b+c!", buffer.text());
    try std.testing.expectEqual(6, buffer.undo().?);
    try std.testing.expectEqualStrings("a-b-c!", buffer.text());
    try std.testing.expectEqual(4, buffer.redo().?);
    try std.testing.expectEqualStrings("a+b+c!", buffer.text());
    _ = buffer.undo();
    _ = buffer.undo();
    try std.testing.expectEqualStrings("a-b-c", buffer.text());
    try std.testing.expectEqual(null, buffer.undo());
    // Every change counts, so that a draft can tell it is out of date.
    const before = buffer.changes;
    _ = buffer.redo();
    try std.testing.expect(buffer.changes > before);
}
