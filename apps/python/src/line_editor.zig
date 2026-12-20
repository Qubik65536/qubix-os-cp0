//! A small line editor for the Rust prompt: typing, moving, deleting and recalling earlier
//! lines with Up and Down (Fn+F and Fn+X on the device). It reads the bytes that a
//! terminal sends in raw mode, and writes what redraws the line.

const builtin = @import("builtin");
const std = @import("std");

pub const max_line = 1024;
const max_history = 64;

/// What a byte did to the line.
pub const Event = enum { none, redraw, done, cancel, end };

pub const LineEditor = struct {
    text: [max_line]u8 = undefined,
    len: usize = 0,
    cursor: usize = 0,
    history: [max_history][max_line]u8 = undefined,
    history_lens: [max_history]usize = @splat(0),
    history_count: usize = 0,
    /// The history line shown, while Up and Down browse it.
    browsing: ?usize = null,
    /// The line being typed when browsing started, to come back to.
    draft: [max_line]u8 = undefined,
    draft_len: usize = 0,
    /// Where an escape sequence such as ESC [ A has got to.
    escape: enum { none, started, bracket } = .none,
    parameter: u8 = 0,

    pub fn line(self: *const LineEditor) []const u8 {
        return self.text[0..self.len];
    }

    /// Starts an empty line.
    pub fn clear(self: *LineEditor) void {
        self.len = 0;
        self.cursor = 0;
        self.browsing = null;
        self.escape = .none;
    }

    /// Keeps a line for Up to recall. The oldest goes when the history is full.
    pub fn remember(self: *LineEditor, entered: []const u8) void {
        if (entered.len == 0 or entered.len > max_line) return;
        if (self.history_count > 0) {
            const last = self.history_count - 1;
            if (std.mem.eql(u8, self.history[last][0..self.history_lens[last]], entered)) return;
        }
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

    fn recall(self: *LineEditor, older: bool) Event {
        if (self.history_count == 0) return .none;
        if (older) {
            const index = if (self.browsing) |current| current -| 1 else self.history_count - 1;
            if (self.browsing == null) {
                @memcpy(self.draft[0..self.len], self.line());
                self.draft_len = self.len;
            }
            self.browsing = index;
            self.show(self.history[index][0..self.history_lens[index]]);
        } else {
            const current = self.browsing orelse return .none;
            if (current + 1 < self.history_count) {
                self.browsing = current + 1;
                self.show(self.history[current + 1][0..self.history_lens[current + 1]]);
            } else {
                self.browsing = null;
                self.show(self.draft[0..self.draft_len]);
            }
        }
        return .redraw;
    }

    fn insert(self: *LineEditor, bytes: []const u8) Event {
        if (self.len + bytes.len > max_line) return .none;
        std.mem.copyBackwards(u8, self.text[self.cursor + bytes.len .. self.len + bytes.len], self.text[self.cursor..self.len]);
        @memcpy(self.text[self.cursor..][0..bytes.len], bytes);
        self.len += bytes.len;
        self.cursor += bytes.len;
        return .redraw;
    }

    fn deleteAt(self: *LineEditor, position: usize) Event {
        if (position >= self.len) return .none;
        std.mem.copyForwards(u8, self.text[position .. self.len - 1], self.text[position + 1 .. self.len]);
        self.len -= 1;
        if (self.cursor > position) self.cursor -= 1;
        return .redraw;
    }

    fn moveTo(self: *LineEditor, position: usize) Event {
        self.cursor = position;
        return .redraw;
    }

    /// The end of ESC [ or ESC O: the arrows, Home, End and Delete.
    fn finishEscape(self: *LineEditor, byte: u8) Event {
        self.escape = .none;
        return switch (byte) {
            'A' => self.recall(true),
            'B' => self.recall(false),
            'C' => self.moveTo(@min(self.cursor + 1, self.len)),
            'D' => self.moveTo(self.cursor -| 1),
            'H' => self.moveTo(0),
            'F' => self.moveTo(self.len),
            '~' => if (self.parameter == 3) self.deleteAt(self.cursor) else .none,
            else => .none,
        };
    }

    pub fn feed(self: *LineEditor, byte: u8) Event {
        switch (self.escape) {
            .started => {
                self.escape = if (byte == '[' or byte == 'O') .bracket else .none;
                self.parameter = 0;
                return .none;
            },
            .bracket => {
                if (byte >= '0' and byte <= '9') {
                    self.parameter = self.parameter *% 10 +% (byte - '0');
                    return .none;
                }
                return self.finishEscape(byte);
            },
            .none => {},
        }
        return switch (byte) {
            0x1b => {
                self.escape = .started;
                return .none;
            },
            '\r', '\n' => .done,
            0x03 => .cancel,
            // Ctrl+D ends the prompt on an empty line, as in a shell.
            0x04 => if (self.len == 0) .end else self.deleteAt(self.cursor),
            0x7f, 0x08 => if (self.cursor == 0) .none else self.deleteAt(self.cursor - 1),
            0x01 => self.moveTo(0),
            0x05 => self.moveTo(self.len),
            0x15 => {
                self.len = 0;
                self.cursor = 0;
                return .redraw;
            },
            '\t' => self.insert("    "),
            else => if (byte >= 0x20) self.insert(&.{byte}) else .none,
        };
    }

    /// What redraws the line after the prompt: back to the start of the row, the prompt and
    /// the text, the rest of the row cleared, and the cursor moved back to its place.
    pub fn render(self: *const LineEditor, prompt: []const u8, buffer: []u8) []const u8 {
        var length = (std.fmt.bufPrint(buffer, "\r{s}{s}\x1b[K", .{ prompt, self.line() }) catch return "").len;
        if (self.cursor < self.len) length += (std.fmt.bufPrint(buffer[length..], "\x1b[{d}D", .{self.len - self.cursor}) catch return buffer[0..length]).len;
        return buffer[0..length];
    }
};

/// Whether raw mode exists here. Windows has no termios; there the prompt reads whole lines.
pub const has_raw_mode = builtin.os.tag == .linux or builtin.os.tag.isDarwin();

/// The terminal's settings before raw mode, to put back.
pub const RawMode = struct {
    saved: if (has_raw_mode) std.posix.termios else void,

    /// Turns off line editing, echo and signals on standard input, so that each key arrives
    /// at once. Null when standard input isn't a terminal, as in tests.
    pub fn enter() ?RawMode {
        if (comptime !has_raw_mode) return null else return enterRaw();
    }

    fn enterRaw() ?RawMode {
        const saved = std.posix.tcgetattr(std.posix.STDIN_FILENO) catch return null;
        var raw = saved;
        raw.lflag.ICANON = false;
        raw.lflag.ECHO = false;
        raw.lflag.ISIG = false;
        raw.lflag.IEXTEN = false;
        raw.cc[@backingInt(std.posix.V.MIN)] = 1;
        raw.cc[@backingInt(std.posix.V.TIME)] = 0;
        std.posix.tcsetattr(std.posix.STDIN_FILENO, .FLUSH, raw) catch return null;
        return .{ .saved = saved };
    }

    pub fn leave(self: RawMode) void {
        if (comptime has_raw_mode) std.posix.tcsetattr(std.posix.STDIN_FILENO, .FLUSH, self.saved) catch {};
    }
};

// Too large for the stack, with its history.
var test_editor: LineEditor = .{};

fn feedAll(editor: *LineEditor, bytes: []const u8) Event {
    var last: Event = .none;
    for (bytes) |byte| last = editor.feed(byte);
    return last;
}

test "typing, moving and deleting edit the line" {
    const editor = &test_editor;
    editor.* = .{};
    try std.testing.expectEqual(Event.redraw, feedAll(editor, "abc"));
    _ = feedAll(editor, "\x1b[D\x1b[DX");
    try std.testing.expectEqualStrings("aXbc", editor.line());
    _ = feedAll(editor, "\x7f\x1b[3~");
    try std.testing.expectEqualStrings("ac", editor.line());
    _ = feedAll(editor, "\x1bOH>\x1b[F<");
    try std.testing.expectEqualStrings(">ac<", editor.line());
    try std.testing.expectEqual(Event.done, editor.feed('\r'));
    var buffer: [64]u8 = undefined;
    _ = feedAll(editor, "\x1b[D");
    try std.testing.expectEqualStrings("\rrs> >ac<\x1b[K\x1b[1D", editor.render("rs> ", &buffer));
}

test "Up and Down recall earlier lines and come back to the draft" {
    const editor = &test_editor;
    editor.* = .{};
    editor.remember("let x = 21;");
    editor.remember("x * 2");
    editor.remember("x * 2");
    _ = feedAll(editor, "dra");
    _ = feedAll(editor, "\x1b[A");
    try std.testing.expectEqualStrings("x * 2", editor.line());
    _ = feedAll(editor, "\x1bOA\x1b[A");
    try std.testing.expectEqualStrings("let x = 21;", editor.line());
    _ = feedAll(editor, "\x1b[B");
    try std.testing.expectEqualStrings("x * 2", editor.line());
    _ = feedAll(editor, "\x1b[B");
    try std.testing.expectEqualStrings("dra", editor.line());
    try std.testing.expectEqual(Event.none, editor.feed(0x1b));
}

test "Ctrl+D ends on an empty line, and Ctrl+C cancels the line" {
    const editor = &test_editor;
    editor.* = .{};
    try std.testing.expectEqual(Event.end, editor.feed(0x04));
    _ = feedAll(editor, "ab\x1b[D");
    // On a line with text, Ctrl+D deletes the character under the cursor.
    try std.testing.expectEqual(Event.redraw, editor.feed(0x04));
    try std.testing.expectEqualStrings("a", editor.line());
    try std.testing.expectEqual(Event.cancel, editor.feed(0x03));
    editor.clear();
    try std.testing.expectEqualStrings("", editor.line());
}

test "the history keeps the newest lines" {
    const editor = &test_editor;
    editor.* = .{};
    var buffer: [8]u8 = undefined;
    for (0..max_history + 5) |number| editor.remember(std.fmt.bufPrint(&buffer, "{d}", .{number}) catch unreachable);
    try std.testing.expectEqual(max_history, editor.history_count);
    try std.testing.expectEqualStrings("5", editor.history[0][0..editor.history_lens[0]]);
}
