//! A text field without the kit's limit of 256 bytes, for a long note or a payload in hexadecimal.
//! The kit's field edits a window of the text around the cursor, and this keeps the rest.
//!
//! What can't be typed shows as an escape: \n for a line break, \x00 for any other control
//! character or a byte that isn't text, and \\ for a backslash that would read as one of these.

const std = @import("std");
const kit = @import("kit");

/// The most bytes of a text. A tag's message at its longest fits, with each byte as an escape.
pub const capacity = 3500;
/// How much of the text the window takes, and how near its ends the cursor may come.
const window_size = 200;
const margin = 40;
/// Cells of a line in a field over the whole width, for the cursor's way up and down.
const line_cells = 36;

/// Writes bytes as text that can be typed. Null when `out` is too small.
pub fn escape(bytes: []const u8, out: []u8) ?[]u8 {
    var writer: std.Io.Writer = .fixed(out);
    var at: usize = 0;
    while (at < bytes.len) {
        const byte = bytes[at];
        const length = std.unicode.utf8ByteSequenceLength(byte) catch 1;
        const is_text = at + length <= bytes.len and std.unicode.utf8ValidateSlice(bytes[at..][0..length]);
        const next = if (at + 1 < bytes.len) bytes[at + 1] else ' ';
        if (byte == '\n') {
            writer.writeAll("\\n") catch return null;
        } else if (!is_text or byte < ' ' or byte == 0x7F) {
            writer.print("\\x{X:0>2}", .{byte}) catch return null;
        } else if (byte == '\\' and (next == 'n' or next == 'x' or next == '\\' or next < ' ' or next >= 0x7F)) {
            writer.writeAll("\\\\") catch return null;
        } else writer.writeAll(bytes[at..][0..length]) catch return null;
        at += if (is_text) length else 1;
    }
    return writer.buffered();
}

/// The bytes that a typed text stands for. A backslash before anything else is itself. Null when
/// `out` is too small.
pub fn unescape(text: []const u8, out: []u8) ?[]u8 {
    var length: usize = 0;
    var at: usize = 0;
    while (at < text.len) : (length += 1) {
        if (length == out.len) return null;
        const next = if (text[at] == '\\' and at + 1 < text.len) text[at + 1] else 0;
        out[length] = switch (next) {
            'n' => '\n',
            '\\' => '\\',
            'x' => if (at + 4 <= text.len) std.fmt.parseInt(u8, text[at + 2 ..][0..2], 16) catch text[at] else text[at],
            else => text[at],
        };
        at += switch (next) {
            'n', '\\' => 2,
            // Without two digits it isn't an escape.
            'x' => if (at + 4 <= text.len and std.ascii.isHex(text[at + 2]) and std.ascii.isHex(text[at + 3])) 4 else 1,
            else => 1,
        };
    }
    return out[0..length];
}

/// The start of the character that is at or before a place in a text.
fn boundary(text: []const u8, index: usize) usize {
    var at = @min(index, text.len);
    while (at > 0 and at < text.len and text[at] & 0xC0 == 0x80) at -= 1;
    return at;
}

pub const Editor = struct {
    bytes: [capacity]u8 = undefined,
    length: usize = 0,
    /// Where the window starts in the text.
    start: usize = 0,
    window: kit.TextField = .{},

    pub fn text(self: *const Editor) []const u8 {
        return self.bytes[0..self.length];
    }

    fn cursor(self: *const Editor) usize {
        return self.start + self.window.cursor;
    }

    /// Puts the cursor at a place in the text, and the window around it.
    fn moveTo(self: *Editor, place: usize) void {
        const at = boundary(self.text(), place);
        self.start = if (at + margin <= window_size) 0 else boundary(self.text(), at - window_size / 2);
        const end = boundary(self.text(), self.start + window_size);
        self.window.limit = kit.TextField.capacity;
        self.window.setText(self.bytes[self.start..end]);
        self.window.cursor = at - self.start;
    }

    /// Replaces the text, cut at the start of a character where it is too long.
    pub fn setText(self: *Editor, value: []const u8) void {
        self.length = boundary(value, capacity);
        @memcpy(self.bytes[0..self.length], value[0..self.length]);
        self.moveTo(0);
    }

    /// The field has the keys now: the cursor goes to the end.
    pub fn enter(self: *Editor, language: kit.InputLanguage) void {
        self.moveTo(self.length);
        self.window.input.language = language;
    }

    /// Another field has the keys now: the text shows from its start.
    pub fn leave(self: *Editor) void {
        self.window.leave();
        self.moveTo(0);
    }

    fn settle(self: *Editor) void {
        if (self.window.isComposing()) return;
        const behind = self.window.length - self.window.cursor;
        const has_start = self.start == 0 or self.window.cursor >= margin;
        const has_end = self.start + self.window.length == self.length or behind >= margin;
        if (!has_start or !has_end or self.window.length > window_size + margin) self.moveTo(self.cursor());
    }

    /// The place a line up or down, or null where there is none.
    fn lineAway(self: *const Editor, is_down: bool) ?usize {
        if (if (is_down) self.cursor() == self.length else self.cursor() == 0) return null;
        var at = self.cursor();
        var cells: usize = 0;
        while (cells < line_cells and if (is_down) at < self.length else at > 0) {
            const other = if (is_down) kit.utf8.next(self.text(), at) else kit.utf8.previous(self.text(), at);
            cells += kit.cellsOf(kit.utf8.decode(self.text(), @min(at, other)).code);
            at = other;
        }
        return at;
    }

    pub fn handleKey(self: *Editor, event: kit.KeyEvent) kit.TextField.Outcome {
        const before = self.window.length;
        self.window.limit = @min(kit.TextField.capacity, before + (capacity - self.length));
        switch (self.window.handleKey(event)) {
            .changed => {
                const after = self.window.text();
                const rest = self.length - self.start - before;
                @memmove(self.bytes[self.start + after.len ..][0..rest], self.bytes[self.start + before ..][0..rest]);
                @memcpy(self.bytes[self.start..][0..after.len], after);
                self.length = self.start + after.len + rest;
                self.settle();
                return .changed;
            },
            .used => {
                if (event.down and !self.window.isComposing()) {
                    if (event.is(.home)) self.moveTo(0) else if (event.is(.end)) self.moveTo(self.length) else self.settle();
                }
                return .used;
            },
            .ignored => {
                if (!event.down or !self.window.wrap or !(event.is(.up) or event.is(.down))) return .ignored;
                self.moveTo(self.lineAway(event.is(.down)) orelse return .ignored);
                return .used;
            },
        }
    }
};

var test_editor: Editor = .{};

fn press(key: @FieldType(kit.KeyEvent, "key")) kit.TextField.Outcome {
    const outcome = test_editor.handleKey(.{ .key = key, .down = true });
    _ = test_editor.handleKey(.{ .key = key, .down = false });
    return outcome;
}

test "any bytes become text that can be typed, and come back" {
    var text_buffer: [2048]u8 = undefined;
    var bytes_buffer: [512]u8 = undefined;
    for ([_]struct { []const u8, []const u8 }{
        .{ "Doors open at 6", "Doors open at 6" },
        .{ "two\nlines", "two\\nlines" },
        .{ "C:\\temp", "C:\\temp" },
        .{ "C:\\new", "C:\\\\new" },
        .{ "\\\n", "\\\\\\n" },
        .{ "\x00\xFF\u{4f60}", "\\x00\\xFF\u{4f60}" },
    }) |case| {
        const text = escape(case[0], &text_buffer).?;
        try std.testing.expectEqualStrings(case[1], text);
        try std.testing.expectEqualStrings(case[0], unescape(text, &bytes_buffer).?);
    }
    // What isn't an escape is taken as it is.
    for ([_][]const u8{ "\\", "\\q", "\\x", "\\x1", "\\xZZ" }) |text| try std.testing.expectEqualStrings(text, unescape(text, &bytes_buffer).?);
    try std.testing.expectEqual(null, escape("abc", text_buffer[0..2]));
    try std.testing.expectEqual(null, unescape("abc", bytes_buffer[0..2]));
    var prng: std.Random.DefaultPrng = .init(0xE5C);
    const random = prng.random();
    for (0..20_000) |_| {
        var bytes: [60]u8 = undefined;
        const length = random.uintAtMost(usize, bytes.len);
        for (bytes[0..length]) |*byte| byte.* = if (random.boolean()) random.int(u8) else "\\nx0A \n"[random.uintLessThan(usize, 7)];
        const text = escape(bytes[0..length], &text_buffer).?;
        try std.testing.expect(std.unicode.utf8ValidateSlice(text));
        try std.testing.expectEqualSlices(u8, bytes[0..length], unescape(text, &bytes_buffer).?);
    }
}

test "a long text is edited at any place, as a short one is" {
    var prng: std.Random.DefaultPrng = .init(0xED1);
    const random = prng.random();
    // The same keys on a plain list of characters say what is right.
    var model: std.ArrayList(u8) = .empty;
    defer model.deinit(std.testing.allocator);
    var place: usize = 0;
    test_editor = .{};
    test_editor.window.wrap = true;
    var typed: [900]u8 = undefined;
    for (&typed, 0..) |*byte, index| byte.* = 'a' + @as(u8, @intCast(index % 26));
    test_editor.setText(&typed);
    try model.appendSlice(std.testing.allocator, &typed);
    for (0..30_000) |_| {
        switch (random.uintLessThan(u8, 16)) {
            0...4 => {
                const letter = random.intRangeAtMost(u8, 'a', 'z');
                try std.testing.expectEqual(.changed, press(.{ .character = letter }));
                try model.insert(std.testing.allocator, place, letter);
                place += 1;
            },
            5...8 => {
                _ = press(.{ .named = .backspace });
                if (place > 0) {
                    place -= 1;
                    _ = model.orderedRemove(place);
                }
            },
            9, 10 => {
                _ = press(.{ .named = .left });
                place -|= 1;
            },
            11, 12 => {
                _ = press(.{ .named = .right });
                place = @min(place + 1, model.items.len);
            },
            13 => {
                const is_down = random.boolean();
                const is_at_end = if (is_down) place == model.items.len else place == 0;
                const outcome = press(.{ .named = if (is_down) .down else .up });
                try std.testing.expectEqual(is_at_end, outcome == .ignored);
                place = if (is_down) @min(place + line_cells, model.items.len) else place -| line_cells;
            },
            14 => if (random.uintLessThan(u8, 8) == 0) {
                _ = press(.{ .named = .home });
                place = 0;
            },
            else => if (random.uintLessThan(u8, 8) == 0) {
                _ = press(.{ .named = .end });
                place = model.items.len;
            },
        }
        try std.testing.expectEqual(place, test_editor.cursor());
        try std.testing.expectEqualStrings(model.items, test_editor.text());
    }
    // At its limit it takes no more.
    test_editor.setText(&@as([capacity]u8, @splat('a')));
    test_editor.enter(.english);
    try std.testing.expectEqual(.used, press(.{ .character = 'b' }));
    try std.testing.expectEqual(capacity, test_editor.length);
}

test "characters of several bytes stay whole at the ends of the window" {
    var text: [300 * 3]u8 = undefined;
    for (0..300) |index| text[index * 3 ..][0..3].* = "\u{4f60}".*;
    test_editor = .{};
    test_editor.setText(&text);
    test_editor.enter(.english);
    for (0..300) |_| {
        try std.testing.expect(std.unicode.utf8ValidateSlice(test_editor.window.text()));
        _ = press(.{ .named = .backspace });
        try std.testing.expect(std.unicode.utf8ValidateSlice(test_editor.text()));
    }
    try std.testing.expectEqual(0, test_editor.length);
}
