//! A text field: a line of UTF-8 text with a byte limit, a cursor, and English and Pinyin
//! input (see input_method.zig). An app keeps one for each field, passes it the keys and draws
//! it. It can also wrap its text over several lines, for a message.
//!
//! Keys: printable characters and Space type, Backspace and Delete remove a character, Fn+Z and
//! Fn+C (left and right) move by a character, Home and End go to the ends. Every other key, such
//! as Enter, Esc or Fn+F and Fn+X (up and down), is the app's.

const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const font = @import("font.zig");
const input_method = @import("input_method.zig");
const themes = @import("theme.zig");
const utf8 = @import("utf8.zig");
const widgets = @import("widgets.zig");

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const InputMethod = input_method.InputMethod;
pub const Language = input_method.Language;
const mono = font.mono;

/// Lines of wrapped text are this far apart.
const line_height = 15;

/// A character, the spelled word or the cursor, at its place in cells.
const Element = struct {
    kind: enum { text, spelling, cursor },
    bytes: []const u8 = "",
    row: usize,
    column: usize,
    cells: usize = 0,
};

/// Whether a key shows or hides a password that is being typed: Ctrl+P. A plain key would type.
pub fn isShowKey(event: events.KeyEvent) bool {
    return event.phase() == .press and event.ctrl and !event.alt and event.key == .character and std.ascii.toLower(event.key.character) == 'p';
}

pub const TextField = struct {
    pub const capacity = 256;

    bytes: [capacity]u8 = undefined,
    length: usize = 0,
    /// The most bytes the text may have, at most `capacity`.
    limit: usize = capacity,
    /// A byte offset, always at the start of a character.
    cursor: usize = 0,
    /// Wraps the text over the lines of the field instead of scrolling it sideways.
    wrap: bool = false,
    input: InputMethod = .{},
    /// Its letters show as stars, until Ctrl+P shows them.
    is_password: bool = false,
    is_shown: bool = false,

    /// What a key did. An app acts on the keys the field ignored.
    pub const Outcome = enum { ignored, used, changed };

    pub fn init(limit: usize) TextField {
        return .{ .limit = @min(limit, capacity) };
    }

    /// A field for a password or another secret: it types English alone, and none of its letters
    /// reaches the input method, which would show, ask for and learn them.
    pub fn initSecret(limit: usize) TextField {
        return .{ .limit = @min(limit, capacity), .input = .{ .is_off = true } };
    }

    /// A secret that shows as stars. Ctrl+P shows and hides it: put `kit.showHint` beside it.
    pub fn initPassword(limit: usize) TextField {
        var field: TextField = .initSecret(limit);
        field.is_password = true;
        return field;
    }

    pub fn text(self: *const TextField) []const u8 {
        return self.bytes[0..self.length];
    }

    /// Replaces the text, cut to the limit on a character boundary, with the cursor at its end.
    pub fn setText(self: *TextField, value: []const u8) void {
        const kept = utf8.cut(value, self.limit);
        @memcpy(self.bytes[0..kept.len], kept);
        self.length = kept.len;
        self.cursor = kept.len;
        self.input.cancel();
    }

    pub fn isComposing(self: *const TextField) bool {
        return self.input.isComposing();
    }

    pub fn language(self: *const TextField) Language {
        return self.input.language;
    }

    /// Drops an unfinished word and lets go of a held key: call it when the field loses focus,
    /// so that the letters can't reach another field and a release that goes elsewhere can't
    /// swallow the next press here.
    pub fn leave(self: *TextField) void {
        self.input.leave();
    }

    /// The title with the input language, such as "find EN".
    pub fn title(self: *const TextField, name: []const u8, buffer: []u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{s} {s}", .{ name, self.language().label() }) catch name;
    }

    /// The hint bar while a word is spelled, or null for the app's own.
    pub fn hints(self: *const TextField) ?[]const widgets.Hint {
        return self.input.hints();
    }

    fn put(self: *TextField, value: []const u8) bool {
        if (value.len > self.limit - self.length) return false;
        std.mem.copyBackwards(u8, self.bytes[self.cursor + value.len .. self.length + value.len], self.bytes[self.cursor..self.length]);
        @memcpy(self.bytes[self.cursor..][0..value.len], value);
        self.length += value.len;
        self.cursor += value.len;
        return true;
    }

    /// Puts text at the cursor, such as a pasted line or a word from a list, and moves the cursor
    /// after it. It drops an unfinished word first, as a key would. All or nothing: text that is
    /// not UTF-8 or doesn't fit changes nothing and gives false.
    pub fn insert(self: *TextField, value: []const u8) bool {
        if (!std.unicode.utf8ValidateSlice(value)) return false;
        self.input.cancel();
        return self.put(value);
    }

    fn remove(self: *TextField, start: usize, end: usize) void {
        std.mem.copyForwards(u8, self.bytes[start..], self.bytes[end..self.length]);
        self.length -= end - start;
        self.cursor = start;
    }

    pub fn handleKey(self: *TextField, event: events.KeyEvent) Outcome {
        if (self.is_password and isShowKey(event)) {
            self.is_shown = !self.is_shown;
            return .used;
        }
        switch (self.input.handleKey(event, self.limit - self.length)) {
            .used => return .used,
            .commit => |value| return if (self.put(value)) .changed else .used,
            .ignored => {},
        }
        if (!event.down or event.ctrl or event.alt) return .ignored;
        const current = self.text();
        switch (event.key) {
            .character => |character| {
                if (character < ' ' or character > '~') return .ignored;
                return if (self.put(&.{character})) .changed else .used;
            },
            .named => |named| switch (named) {
                .space => return if (self.put(" ")) .changed else .used,
                .backspace => {
                    if (self.cursor == 0) return .used;
                    self.remove(utf8.previous(current, self.cursor), self.cursor);
                    return .changed;
                },
                .delete => {
                    if (self.cursor == self.length) return .used;
                    self.remove(self.cursor, utf8.next(current, self.cursor));
                    return .changed;
                },
                .left => self.cursor = utf8.previous(current, self.cursor),
                .right => self.cursor = utf8.next(current, self.cursor),
                .home => self.cursor = 0,
                .end => self.cursor = self.length,
                else => return .ignored,
            },
        }
        return .used;
    }

    /// Places each character, the word being spelled and the cursor, in `columns` cells to a
    /// line when the field wraps, and on one long line when it doesn't.
    fn layOut(self: *const TextField, columns: usize, visitor: anytype) void {
        var row: usize = 0;
        var column: usize = 0;
        const parts = [_]struct { []const u8, @FieldType(Element, "kind") }{
            .{ self.text()[0..self.cursor], .text },
            .{ self.input.spelling(), .spelling },
            .{ "", .cursor },
            .{ self.text()[self.cursor..], .text },
        };
        for (parts) |part| {
            const bytes, const kind = part;
            if (kind == .cursor) {
                // The block cursor needs a cell of its own at the end of a line.
                if (self.wrap and column >= columns) {
                    row += 1;
                    column = 0;
                }
                visitor.visit(.{ .kind = .cursor, .row = row, .column = column });
                continue;
            }
            var index: usize = 0;
            while (index < bytes.len) {
                const decoded = utf8.decode(bytes, index);
                const cells = font.cellsOf(decoded.code);
                if (self.wrap and column + cells > columns and column > 0) {
                    row += 1;
                    column = 0;
                }
                visitor.visit(.{ .kind = kind, .bytes = bytes[index..][0..decoded.length], .row = row, .column = column, .cells = cells });
                column += cells;
                index += decoded.length;
            }
        }
    }

    /// How a field shows besides its text.
    pub const Look = struct {
        /// It has the keys: the cursor shows, and so do the candidates of a word being spelled.
        /// A form shows one active field at a time.
        active: bool = true,
        /// The screen found its text wrong: it is framed in the highlight colour. The screen says
        /// why elsewhere, such as on a line under the form.
        invalid: bool = false,
        /// Where the field may draw, such as a pane that clips it. Its candidates may go past.
        clip: ?Rect = null,
        /// Its text can be read but not changed, such as a name a form shows for reference: no
        /// cursor, quieter text and corners in the disabled colour. The screen gives it no keys.
        read_only: bool = false,
    };

    /// Draws the field in `rect`, and the candidates of a word being spelled over what is
    /// below or above it, so draw it after what it may cover.
    pub fn draw(self: *const TextField, canvas: *Canvas, theme: *const Theme, rect: Rect, prompt: []const u8) void {
        self.drawWith(canvas, theme, rect, prompt, .{});
    }

    /// Draws the field as draw does, active or not, valid or not.
    pub fn drawWith(self: *const TextField, canvas: *Canvas, theme: *const Theme, rect: Rect, prompt: []const u8, look: Look) void {
        const outside = canvas.clip;
        if (look.clip) |bounds| _ = canvas.setClip(bounds.intersect(outside));
        canvas.fill(rect, theme.tile);
        // A whole frame, not corners: the mark shows even where main and highlight look alike.
        if (look.invalid) canvas.stroke(rect, 1, theme.highlight) else canvas.strokeCorners(rect, 4, if (look.read_only) theme.disabled else theme.main);
        const single_top = rect.y + @divTrunc(rect.h - mono.cap_height, 2);
        const top = if (self.wrap) rect.y + 5 else single_top;
        var left = rect.x + 8;
        if (prompt.len > 0) {
            mono.draw(canvas, left, top, prompt, theme.highlight);
            left += mono.measure(prompt) + mono.advance;
        }
        const columns: usize = @intCast(@max(1, @divTrunc(rect.x + rect.w - 8 - left, mono.advance)));
        const rows: usize = if (self.wrap) @intCast(@max(1, @divTrunc(rect.h - 4, line_height))) else 1;

        const Finder = struct {
            cursor_row: usize = 0,
            cursor_column: usize = 0,
            /// The cells that the block cursor covers: those of the character after it.
            under_cursor: ?usize = null,
            is_after_cursor: bool = false,
            spelling: ?Element = null,
            fn visit(finder: *@This(), element: Element) void {
                switch (element.kind) {
                    .cursor => {
                        finder.cursor_row = element.row;
                        finder.cursor_column = element.column;
                        finder.is_after_cursor = true;
                    },
                    .spelling => if (finder.spelling == null) {
                        finder.spelling = element;
                    },
                    .text => if (finder.is_after_cursor and finder.under_cursor == null) {
                        finder.under_cursor = element.cells;
                    },
                }
            }
        };
        var finder: Finder = .{};
        self.layOut(columns, &finder);
        // Scroll so that the cursor and what it covers show.
        const first_row = (finder.cursor_row + 1) -| rows;
        const first_column = if (self.wrap) 0 else (finder.cursor_column + (finder.under_cursor orelse 1)) -| columns;

        const Painter = struct {
            canvas: *Canvas,
            theme: *const Theme,
            field: *const TextField,
            left: i32,
            top: i32,
            columns: usize,
            rows: usize,
            first_row: usize,
            first_column: usize,
            /// The character after the cursor, which the block cursor covers.
            is_under_cursor: bool = false,
            active: bool,
            read_only: bool,

            fn place(painter: *const @This(), element: Element) ?[2]i32 {
                if (element.row < painter.first_row or element.row >= painter.first_row + painter.rows) return null;
                if (element.column < painter.first_column) return null;
                if (element.column + element.cells > painter.first_column + painter.columns) return null;
                return .{
                    painter.left + @as(i32, @intCast(element.column - painter.first_column)) * mono.advance,
                    painter.top + @as(i32, @intCast(element.row - painter.first_row)) * line_height,
                };
            }

            fn visit(painter: *@This(), element: Element) void {
                const roles = painter.theme;
                const at = painter.place(element) orelse {
                    if (element.kind == .text) painter.is_under_cursor = false;
                    return;
                };
                const x, const y = at;
                switch (element.kind) {
                    .text => {
                        const color = if (painter.is_under_cursor) roles.text_on_main else if (painter.read_only) roles.text else roles.name;
                        if (painter.is_under_cursor) {
                            painter.canvas.fill(.{ .x = x + 1, .y = y - 2, .w = @as(i32, @intCast(element.cells)) * mono.advance - 1, .h = mono.cap_height + 4 }, roles.highlight);
                        }
                        painter.is_under_cursor = false;
                        const is_hidden = painter.field.is_password and !painter.field.is_shown;
                        mono.draw(painter.canvas, x, y, if (is_hidden) "*" else element.bytes, color);
                    },
                    .spelling => {
                        mono.draw(painter.canvas, x, y, element.bytes, roles.highlight);
                        painter.canvas.fill(.{ .x = x, .y = y + mono.cap_height + 2, .w = mono.advance, .h = 1 }, roles.highlight);
                    },
                    .cursor => if (!painter.active) {} else if (painter.field.isComposing()) {
                        painter.canvas.fill(.{ .x = x, .y = y - 2, .w = 2, .h = mono.cap_height + 4 }, roles.highlight);
                    } else if (painter.field.cursor == painter.field.length) {
                        painter.canvas.fill(.{ .x = x + 1, .y = y - 2, .w = mono.advance - 1, .h = mono.cap_height + 4 }, roles.highlight);
                    } else {
                        painter.is_under_cursor = true;
                    },
                }
            }
        };
        var painter: Painter = .{
            .canvas = canvas,
            .theme = theme,
            .field = self,
            .left = left,
            .top = top,
            .columns = columns,
            .rows = rows,
            .first_row = first_row,
            .first_column = first_column,
            .active = look.active and !look.read_only,
            .read_only = look.read_only,
        };
        self.layOut(columns, &painter);
        _ = canvas.setClip(outside);
        if (!look.active or look.read_only) return;

        const word = finder.spelling orelse return;
        const x, const y = painter.place(word) orelse .{ left, top };
        const line_top = if (self.wrap) y - 3 else rect.y;
        const line_bottom = if (self.wrap) y + line_height - 3 else rect.y + rect.h;
        self.input.drawCandidates(canvas, theme, x, line_top, line_bottom);
    }
};

fn key(character: u8) events.KeyEvent {
    return .{ .key = .{ .character = character }, .down = true };
}

fn press(name: events.NamedKey) events.KeyEvent {
    return .{ .key = .{ .named = name }, .down = true };
}

fn release(event: events.KeyEvent) events.KeyEvent {
    var up = event;
    up.down = false;
    return up;
}

const switch_key: events.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };

/// Presses and releases each key; fails if the app would see any of them.
fn tapAll(field: *TextField, keys: []const events.KeyEvent) !void {
    for (keys) |event| {
        try std.testing.expect(field.handleKey(event) != .ignored);
        _ = field.handleKey(release(event));
    }
}

fn typeText(field: *TextField, letters: []const u8) !void {
    for (letters) |character| try tapAll(field, &.{key(character)});
}

test "A, then ctrl+space, nihao and 1, then ctrl+space and B make A你好B" {
    var field: TextField = .init(64);
    try typeText(&field, "A");
    try tapAll(&field, &.{switch_key});
    try std.testing.expectEqual(Language.chinese, field.language());
    try typeText(&field, "nihao");
    try std.testing.expectEqualStrings("A", field.text()); // the letters aren't text yet
    try std.testing.expectEqualStrings("nihao", field.input.spelling());
    try tapAll(&field, &.{key('1')});
    try tapAll(&field, &.{switch_key});
    try std.testing.expectEqual(Language.english, field.language());
    try typeText(&field, "B");
    try std.testing.expectEqualSlices(u8, "A\xe4\xbd\xa0\xe5\xa5\xbdB", field.text());
    try std.testing.expectEqual(8, field.cursor);
    try std.testing.expect(!field.isComposing());
}

test "a field that loses focus with Ctrl+Space down switches at the next press" {
    var field: TextField = .init(64);
    _ = field.handleKey(switch_key);
    try std.testing.expectEqual(Language.chinese, field.language());
    // The release goes to the screen that has the focus now.
    field.leave();
    _ = field.handleKey(switch_key);
    try std.testing.expectEqual(Language.english, field.language());
}

test "a held ctrl+space switches once and types no space" {
    var field: TextField = .init(64);
    for (0..5) |_| try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(switch_key));
    // Ctrl comes up before Space: the repeats are plain Space now.
    for (0..5) |_| try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(press(.space)));
    try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(release(press(.space))));
    try std.testing.expectEqual(Language.chinese, field.language());
    try std.testing.expectEqualStrings("", field.text());
}

test "switching mid-word keeps the word, submits nothing and types nothing" {
    var field: TextField = .init(64);
    try tapAll(&field, &.{switch_key});
    try typeText(&field, "shi");
    try tapAll(&field, &.{switch_key});
    try std.testing.expectEqual(Language.chinese, field.language());
    try std.testing.expectEqualStrings("shi", field.input.spelling());
    try std.testing.expectEqualStrings("", field.text());
    try std.testing.expectEqualStrings("letters", field.hints().?[1].action);
    // Enter keeps the letters and doesn't reach the app, even held.
    try std.testing.expectEqual(TextField.Outcome.changed, field.handleKey(press(.enter)));
    try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(press(.enter)));
    try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(release(press(.enter))));
    try std.testing.expectEqualStrings("shi", field.text());
    // Now the switch works, and the next Enter is the app's.
    try tapAll(&field, &.{switch_key});
    try std.testing.expectEqual(Language.english, field.language());
    try std.testing.expectEqual(TextField.Outcome.ignored, field.handleKey(press(.enter)));
}

test "app keys don't touch the letters while a word is spelled" {
    var field: TextField = .init(64);
    try tapAll(&field, &.{switch_key});
    try typeText(&field, "ni");
    for ([_]events.KeyEvent{
        .{ .key = .{ .character = 's' }, .down = true, .ctrl = true },
        .{ .key = .{ .named = .tab }, .down = true, .ctrl = true },
        press(.up),
        press(.down),
        press(.tab),
        press(.pgdn),
        press(.delete),
        key('9'),
        key('.'),
        key('N'),
    }) |event| try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(event));
    try std.testing.expectEqualStrings("ni", field.input.spelling());
    try std.testing.expectEqualStrings("", field.text());
}

test "esc cancels the word first, and the next esc is the app's" {
    var field: TextField = .init(64);
    try typeText(&field, "x");
    try tapAll(&field, &.{switch_key});
    try typeText(&field, "hao");
    try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(press(.esc)));
    try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(press(.esc))); // a repeat
    _ = field.handleKey(release(press(.esc)));
    try std.testing.expectEqualStrings("x", field.text());
    try std.testing.expectEqual(TextField.Outcome.ignored, field.handleKey(press(.esc)));
}

test "a held number chooses once" {
    var field: TextField = .init(64);
    try tapAll(&field, &.{switch_key});
    try typeText(&field, "ni");
    try std.testing.expectEqual(TextField.Outcome.changed, field.handleKey(key('1')));
    for (0..4) |_| try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(key('1')));
    try std.testing.expectEqualStrings("\u{4f60}", field.text());
    _ = field.handleKey(release(key('1')));
    try std.testing.expectEqual(TextField.Outcome.changed, field.handleKey(key('1')));
    try std.testing.expectEqualStrings("\u{4f60}1", field.text());
}

test "each of the six numbers chooses its candidate, on every page" {
    var probe: TextField = .init(256);
    try tapAll(&probe, &.{switch_key});
    try typeText(&probe, "shi");
    const pages = probe.input.pageCount();
    for (0..pages) |page| {
        for (1..7) |number| {
            var field: TextField = .init(256);
            try tapAll(&field, &.{switch_key});
            try typeText(&field, "shi");
            for (0..page) |_| try tapAll(&field, &.{press(.right)});
            const shown = field.input.pageCandidates();
            const outcome = field.handleKey(key(@intCast('0' + number)));
            if (number > shown.len) {
                // Past the end of an incomplete last page: nothing happens.
                try std.testing.expectEqual(TextField.Outcome.used, outcome);
                try std.testing.expect(field.isComposing());
            } else {
                try std.testing.expectEqual(TextField.Outcome.changed, outcome);
                try std.testing.expectEqualStrings(shown[number - 1].text(), field.text());
            }
        }
    }
    try std.testing.expect(probe.input.candidates().len % 6 != 0); // so the last page is incomplete
}

test "space chooses the first of the current page" {
    var field: TextField = .init(64);
    try tapAll(&field, &.{switch_key});
    try typeText(&field, "shi");
    try tapAll(&field, &.{ press(.right), press(.right), press(.left) });
    const first = field.input.pageCandidates()[0].text();
    try tapAll(&field, &.{press(.space)});
    try std.testing.expectEqualStrings(first, field.text());
}

test "the byte limit holds for typed letters and chosen words" {
    var field: TextField = .init(4);
    try typeText(&field, "ab");
    try tapAll(&field, &.{switch_key});
    try typeText(&field, "ni");
    try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(key('1'))); // three bytes don't fit in two
    try std.testing.expect(field.isComposing());
    try std.testing.expectEqual(TextField.Outcome.changed, field.handleKey(press(.enter)));
    try std.testing.expectEqualStrings("abni", field.text());
    try std.testing.expectEqual(TextField.Outcome.used, field.handleKey(key('z'))); // full: no new word
    try std.testing.expect(!field.isComposing());
    field.setText("\u{4f60}\u{597d}");
    try std.testing.expectEqualStrings("\u{4f60}", field.text()); // cut on a boundary
}

test "leaving a field drops its word, so it can't reach the next one" {
    var name: TextField = .init(64);
    var place: TextField = .init(64);
    try tapAll(&name, &.{switch_key});
    try typeText(&name, "shijie");
    name.leave();
    place.input.language = name.language();
    try typeText(&place, "a");
    try std.testing.expectEqualStrings("", name.text());
    try std.testing.expect(!name.isComposing());
    try std.testing.expectEqualStrings("a", place.input.spelling());
    try std.testing.expectEqualStrings("", place.text());
}

test "an app inserts at the cursor, whole or not at all" {
    var field: TextField = .init(8);
    field.setText("ab");
    try tapAll(&field, &.{press(.left)});
    try std.testing.expect(field.insert("\u{4f60}"));
    try std.testing.expectEqualStrings("a\u{4f60}b", field.text());
    try std.testing.expectEqual(4, field.cursor);
    try std.testing.expect(!field.insert("wxyz")); // four bytes don't fit in three
    try std.testing.expect(!field.insert("\xff"));
    try std.testing.expectEqualStrings("a\u{4f60}b", field.text());
    try tapAll(&field, &.{switch_key});
    try typeText(&field, "ni");
    try std.testing.expect(field.insert("c"));
    try std.testing.expect(!field.isComposing());
    try std.testing.expectEqualStrings("a\u{4f60}cb", field.text());
}

test "editing moves by whole characters" {
    var field: TextField = .init(64);
    field.setText("A\u{4f60}\u{597d}B");
    try tapAll(&field, &.{ press(.left), press(.left) });
    try std.testing.expectEqual(4, field.cursor);
    try tapAll(&field, &.{press(.backspace)});
    try std.testing.expectEqualStrings("A\u{597d}B", field.text());
    try tapAll(&field, &.{press(.delete)});
    try std.testing.expectEqualStrings("AB", field.text());
    try tapAll(&field, &.{ press(.home), key('>'), press(.end), press(.space) });
    try std.testing.expectEqualStrings(">AB ", field.text());
    try std.testing.expectEqual(TextField.Outcome.ignored, field.handleKey(press(.up)));
    try std.testing.expectEqual(TextField.Outcome.ignored, field.handleKey(.{ .key = .{ .character = 's' }, .down = true, .ctrl = true }));
}

test "random keys keep the text valid UTF-8 and the cursor on a character" {
    var prng: std.Random.DefaultPrng = .init(0x9e3779b9);
    const random = prng.random();
    const keys = [_]events.KeyEvent{ switch_key, press(.space), press(.enter), press(.esc), press(.backspace), press(.delete), press(.left), press(.right), press(.home), press(.end) };
    for (0..8) |round| {
        var field: TextField = .init(8 + round * 9);
        for (0..5000) |_| {
            var event: events.KeyEvent = switch (random.uintLessThan(u8, 10)) {
                0...4 => key(random.intRangeAtMost(u8, 'a', 'z')),
                5 => key(random.intRangeAtMost(u8, '0', '9')),
                6 => key(random.intRangeAtMost(u8, ' ', '~')),
                else => keys[random.uintLessThan(usize, keys.len)],
            };
            event.down = random.uintLessThan(u8, 5) != 0;
            const before = field.length;
            const outcome = field.handleKey(event);
            try std.testing.expect(std.unicode.utf8ValidateSlice(field.text()));
            try std.testing.expect(field.length <= field.limit);
            try std.testing.expect(field.cursor <= field.length and utf8.isBoundary(field.text(), field.cursor));
            if (outcome != .changed) try std.testing.expectEqual(before, field.length);
        }
    }
}

test "the candidates stay on screen, above the hints, beside the word" {
    var method: InputMethod = .{ .language = .chinese };
    for ("shijie") |letter| _ = method.handleKey(key(letter), 64);
    const area = widgets.content;
    for ([_]i32{ 4, 120, 250, 312 }) |anchor| for ([_][2]i32{ .{ 22, 45 }, .{ 70, 85 }, .{ 120, 135 }, .{ 136, 151 } }) |line| {
        const rect = method.popupRect(anchor, line[0], line[1]);
        try std.testing.expect(rect.x >= area.x + 2 and rect.x + rect.w <= area.x + area.w - 2);
        try std.testing.expect(rect.y > area.y and rect.y + rect.h < area.y + area.h);
        // Below the line when there is room, else above it: never over the word.
        try std.testing.expect(rect.y >= line[1] or rect.y + rect.h <= line[0]);
        if (line[1] < 100) try std.testing.expect(rect.y >= line[1]);
    };
}

var test_canvas: Canvas = .{};

fn countColor(canvas: *const Canvas, area: Rect, color: canvases.Color) usize {
    var count: usize = 0;
    var y = area.y;
    while (y < area.y + area.h) : (y += 1) {
        var x = area.x;
        while (x < area.x + area.w) : (x += 1) {
            if (std.meta.eql(canvas.pixels[@intCast(y * canvases.width + x)], color)) count += 1;
        }
    }
    return count;
}

test "the field draws its word and candidates in both themes, at every edge" {
    test_canvas.setScale(1);
    for ([_]themes.BuiltIn{ .default, .orange }) |built_in| {
        const theme = built_in.load();
        for ([_]Rect{ .{ .x = 4, .y = 22, .w = 312, .h = 23 }, .{ .x = 4, .y = 128, .w = 312, .h = 23 }, .{ .x = 200, .y = 60, .w = 116, .h = 20 } }) |rect| {
            var field: TextField = .init(64);
            field.setText("Hello, \u{4e16}\u{754c}!");
            try tapAll(&field, &.{ press(.left), switch_key });
            try typeText(&field, "shijie");
            test_canvas.clear(theme.background);
            field.draw(&test_canvas, &theme, rect, "~$");
            const popup = field.input.popupRect(0, 0, 0); // only its size matters here
            // The word is underlined in the highlight colour, and the popup has its frame.
            try std.testing.expect(countColor(&test_canvas, rect, theme.highlight) > 20);
            try std.testing.expect(countColor(&test_canvas, .{ .x = 0, .y = 19, .w = 320, .h = 134 }, theme.main) > 2 * popup.w);
            // Nothing is drawn over the hint bar or the title bar.
            try std.testing.expectEqual(0, countColor(&test_canvas, .{ .x = 0, .y = 153, .w = 320, .h = 17 }, theme.tile));
            try std.testing.expectEqual(0, countColor(&test_canvas, .{ .x = 0, .y = 0, .w = 320, .h = 19 }, theme.tile));
        }
    }
}

test "a long line scrolls to keep the cursor, and wrapped text scrolls by lines" {
    const theme = themes.BuiltIn.default.load();
    var field: TextField = .init(256);
    for (0..60) |_| try typeText(&field, "w");
    test_canvas.clear(theme.background);
    field.draw(&test_canvas, &theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$");
    // The cursor is at the right end of the field.
    try std.testing.expect(countColor(&test_canvas, .{ .x = 300, .y = 22, .w = 16, .h = 23 }, theme.highlight) > 20);
    field.wrap = true;
    var long: [240]u8 = undefined;
    for (0..40) |index| @memcpy(long[index * 6 ..][0..6], "\u{4f60}\u{597d}");
    field.setText(&long);
    test_canvas.clear(theme.background);
    field.draw(&test_canvas, &theme, .{ .x = 4, .y = 22, .w = 312, .h = 48 }, ">");
    try std.testing.expect(countColor(&test_canvas, .{ .x = 4, .y = 22, .w = 312, .h = 48 }, theme.highlight) > 20);
}

test "a password shows as stars until Ctrl+P, and keeps its text" {
    const theme = themes.BuiltIn.default.load();
    const rect: Rect = .{ .x = 4, .y = 22, .w = 312, .h = 23 };
    var field: TextField = .initPassword(64);
    try typeText(&field, "secret");
    // The same picture as another password of the same length.
    var counts: [3]usize = undefined;
    for (&counts, 0..) |*count, index| {
        if (index == 1) field.setText("WWWWWW");
        if (index == 2) try std.testing.expectEqual(.used, field.handleKey(.{ .key = .{ .character = 'p' }, .down = true, .ctrl = true }));
        test_canvas.clear(theme.background);
        field.draw(&test_canvas, &theme, rect, "");
        count.* = countColor(&test_canvas, rect, theme.name);
    }
    try std.testing.expectEqual(counts[0], counts[1]);
    try std.testing.expect(counts[2] != counts[1]);
    try std.testing.expectEqualStrings("WWWWWW", field.text());
}
