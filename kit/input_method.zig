//! The input method of text fields: English, or Simplified Chinese typed as Pinyin.
//!
//! Ctrl+Space switches between them. In Chinese, lowercase letters spell a word or a sentence,
//! which is called composing: the letters are underlined at the cursor and numbered candidates
//! show beside them, up to six on a page. 1 to 6 choose one and Space the first of the page; Fn+Z
//! and Fn+C (left and right) change pages. An apostrophe ends a syllable, as in xi'an. A
//! candidate for a part of the letters leaves the rest to go on with. Enter keeps the letters,
//! Esc drops them and Backspace takes the last one back. While a word is spelled, every key
//! belongs to it, so no app shortcut can act on the letters, and Ctrl+Space says how to finish
//! instead of switching.
//!
//! The candidates come from the Pinyin program of the system (pinyin_client.zig), or from the
//! small dictionary of the kit (pinyin.zig) until it answers and where there is none. A field
//! for a password has no input method: see is_off.
//!
//! A key that ends a composition or switches the language also owns its repeats and its
//! release. Holding Enter keeps the letters once, and doesn't submit the field after.

const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const font = @import("font.zig");
const pinyin = @import("pinyin.zig");
const client = &@import("pinyin_client.zig").shared;
const protocol = @import("pinyin_protocol.zig");
const themes = @import("theme.zig");
const utf8 = @import("utf8.zig");
const widgets = @import("widgets.zig");

const Canvas = canvases.Canvas;
const Theme = themes.Theme;
const mono = font.mono;

pub const Language = enum {
    english,
    chinese,

    /// As titles show it, such as "find EN".
    pub fn label(self: Language) []const u8 {
        return switch (self) {
            .english => "EN",
            .chinese => "CN",
        };
    }
};

pub const max_spelling = protocol.max_letters;
pub const max_candidates = protocol.max_words;
/// The most candidates on a page. A page with long ones can have fewer.
pub const page_size = 6;

const popup_padding = 3;
const row_height = 18;
const column_gap = 10;
/// Rows are closer in a popup with a sentence, which needs more of them.
const tight_row_height = 16;
/// The number of a candidate and the room after it.
const label_width = mono.advance + 3;
/// The cells of a long candidate in a row. It goes on in the next row.
const row_cells = 34;
/// The widest popup, with 2 pixels free on each side.
const max_width = widgets.content.w - 4;
/// The room between two candidates in a row.
const row_gap = 5;
/// The most rows that fit between the bars.
const max_rows = @divTrunc(widgets.content.h - 2 - 2 * popup_padding, tight_row_height);
/// The room that decides what fits on a page: that of the longest page number.
const indicator_room = 7 * mono.advance;

/// How the candidates of a page lie in the popup.
const Layout = struct {
    const Place = struct { x: i32, row: i32, rows: i32, width: i32 };

    places: [page_size]Place = undefined,
    count: usize = 0,
    rows: i32 = 2,
    row_height: i32 = row_height,
    width: i32,

    /// The rows that a candidate fills when each row has room for row_cells.
    fn rowsOf(text: []const u8) i32 {
        var rows: i32 = 1;
        var used: usize = 0;
        var index: usize = 0;
        while (index < text.len) {
            const decoded = utf8.decode(text, index);
            const cells = font.cellsOf(decoded.code);
            if (used + cells > row_cells) {
                rows += 1;
                used = 0;
            }
            used += cells;
            index += decoded.length;
        }
        return rows;
    }

    /// Two rows of three, when they are narrow enough.
    fn inColumns(shown: []const pinyin.Candidate, indicator: i32) ?Layout {
        var widest: i32 = mono.advance * 2;
        for (shown) |candidate| widest = @max(widest, mono.measure(candidate.text()));
        const column = popup_padding + label_width + widest + column_gap;
        var layout: Layout = .{ .count = shown.len, .width = 2 * popup_padding + 3 * column + indicator + 2 };
        if (layout.width > max_width) return null;
        for (layout.places[0..shown.len], 0..) |*place, index| place.* = .{
            .x = @as(i32, @intCast(index % 3)) * column,
            .row = @intCast(index / 3),
            .rows = 1,
            .width = column - column_gap + 2,
        };
        return layout;
    }

    /// The first candidate on a line of its own, and the others one after the other below it. A
    /// page ends before a candidate that has no room, so none is ever cut.
    fn inRows(shown: []const pinyin.Candidate, indicator: i32) Layout {
        const room = max_width - 2 * popup_padding;
        var layout: Layout = .{ .rows = 0, .row_height = tight_row_height, .width = 0 };
        var x: i32 = 0;
        var row: i32 = 0;
        var is_indicator_below = false;
        for (shown, 0..) |candidate, index| {
            const rows = rowsOf(candidate.text());
            const width = popup_padding + label_width + @min(row_cells * mono.advance, mono.measure(candidate.text())) + popup_padding;
            if (index > 0 and (index == 1 or rows > 1 or x + width > room or layout.rows > row + 1)) {
                row = layout.rows;
                x = 0;
            }
            // The page number stands at the end of the last row, or below it.
            const has_room = rows == 1 and x + width + row_gap + indicator <= room;
            if (index > 0 and row + rows + @intFromBool(!has_room) > max_rows) break;
            layout.places[index] = .{ .x = x, .row = row, .rows = rows, .width = width };
            layout.count = index + 1;
            layout.rows = row + rows;
            layout.width = @max(layout.width, x + width);
            x += width + row_gap;
            if (has_room) layout.width = @max(layout.width, x + indicator);
            is_indicator_below = !has_room;
        }
        layout.rows += @intFromBool(is_indicator_below);
        layout.width += 2 * popup_padding;
        return layout;
    }

    /// Lays out the first candidates, as many as a page takes.
    fn of(candidates: []const pinyin.Candidate, indicator: i32) Layout {
        const shown = candidates[0..@min(page_size, candidates.len)];
        return inColumns(shown, indicator) orelse inRows(shown, indicator);
    }

    fn height(self: *const Layout) i32 {
        return 2 * popup_padding + self.rows * self.row_height;
    }
};

fn isPlainLetter(event: events.KeyEvent) bool {
    return event.key == .character and event.key.character >= 'a' and event.key.character <= 'z' and !event.ctrl and !event.alt;
}

fn isSameKey(a: events.Key, b: events.Key) bool {
    return std.meta.eql(a, b);
}

pub const InputMethod = struct {
    language: Language = .english,
    spelling_buffer: [max_spelling]u8 = undefined,
    spelling_length: u8 = 0,
    candidate_buffer: [max_candidates]pinyin.Candidate = undefined,
    candidate_count: u8 = 0,
    page: u8 = 0,
    /// The key whose repeats and release still belong to the input method.
    held: ?events.Key = null,
    /// Ctrl+Space came while a word was spelled: the hints say how to finish it first.
    asked_to_finish: bool = false,
    /// The question to the Pinyin program about this spelling, or 0.
    asked: u32 = 0,
    /// The words chosen since the first letter, as the program learns them, once the spelling is
    /// used up. Room for a word for each letter.
    chosen_buffer: [6 * max_spelling + 32]u8 = undefined,
    chosen_length: u16 = 0,
    /// For a password: every key is ignored, so the field types English, and no letter is shown,
    /// asked for or learned.
    is_off: bool = false,

    pub const Outcome = union(enum) {
        /// Not a key of the input method: the field or the app has it.
        ignored,
        used,
        /// Text to insert at the cursor. It stays valid until the next key.
        commit: []const u8,
    };

    pub fn spelling(self: *const InputMethod) []const u8 {
        return self.spelling_buffer[0..self.spelling_length];
    }

    pub fn isComposing(self: *const InputMethod) bool {
        return self.spelling_length > 0;
    }

    pub fn candidates(self: *const InputMethod) []const pinyin.Candidate {
        return client.answer(self.asked) orelse self.candidate_buffer[0..self.candidate_count];
    }

    /// The first candidate of a page, and how many pages there are.
    fn findPage(self: *const InputMethod, page: usize) struct { usize, usize } {
        const all = self.candidates();
        var start: usize = 0;
        var first: usize = 0;
        var count: usize = 0;
        while (first < all.len) : (count += 1) {
            if (count == page) start = first;
            first += Layout.of(all[first..], indicator_room).count;
        }
        return .{ if (count > page) start else all.len, @max(1, count) };
    }

    pub fn pageCount(self: *const InputMethod) usize {
        return self.findPage(0)[1];
    }

    /// The candidates of the current page. The last page can have fewer than six.
    pub fn pageCandidates(self: *const InputMethod) []const pinyin.Candidate {
        const rest = self.candidates()[self.findPage(self.page)[0]..];
        return rest[0..Layout.of(rest, indicator_room).count];
    }

    /// The end of the spelling that fits in this many cells, for a line that can't scroll or wrap.
    pub fn spellingEnd(self: *const InputMethod, cells: usize) []const u8 {
        const all = self.spelling();
        return all[all.len -| cells..];
    }

    /// Makes the repeats and the release of a key that is down belong to the input method,
    /// such as those of the Space that opened Search.
    pub fn holdKey(self: *InputMethod, key: events.Key) void {
        self.held = key;
    }

    /// Drops an unfinished word and lets go of a held key, when the field loses focus: the
    /// key's release goes elsewhere, and must not swallow the next press here.
    pub fn leave(self: *InputMethod) void {
        self.cancel();
        self.held = null;
    }

    /// Shows words for letters as if they had just been typed, for a picture of the screen.
    pub fn showWords(self: *InputMethod, letters: []const u8, words: []const []const u8) void {
        self.* = .{ .language = .chinese, .spelling_length = @intCast(letters.len), .candidate_count = @intCast(words.len) };
        @memcpy(self.spelling_buffer[0..letters.len], letters);
        for (self.candidate_buffer[0..words.len], words) |*candidate, word| candidate.* = .{ .word = word, .letters = @intCast(letters.len) };
    }

    fn indicator(self: *const InputMethod, buffer: *[12]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d}/{d}", .{ self.page + 1, self.pageCount() }) catch unreachable;
    }

    /// Drops an unfinished word. The words chosen before it are learned.
    pub fn cancel(self: *InputMethod) void {
        if (self.chosen_length > 0) client.learn(self.chosen_buffer[0..self.chosen_length]);
        self.chosen_length = 0;
        if (self.asked != 0) client.forget(self.asked);
        self.asked = 0;
        self.spelling_length = 0;
        self.candidate_count = 0;
        self.page = 0;
        self.asked_to_finish = false;
    }

    fn lookUp(self: *InputMethod) void {
        self.candidate_count = @intCast(pinyin.lookup(self.spelling(), &self.candidate_buffer).len);
        self.page = 0;
        self.asked = client.ask(self.spelling());
    }

    /// Notes a word and the letters it was chosen for. When there is no room, nothing is learned.
    fn noteChosen(self: *InputMethod, letters: []const u8, word: []const u8) void {
        const part = std.fmt.bufPrint(self.chosen_buffer[self.chosen_length..], "\t{s} {s}", .{ letters, word }) catch return;
        self.chosen_length += @intCast(part.len);
    }

    /// Inserts the candidate at `index` of the page, if there is one and it fits.
    fn choose(self: *InputMethod, index: usize, room: usize, key: events.Key) Outcome {
        const shown = self.pageCandidates();
        if (index >= shown.len) return .used;
        const chosen = shown[index];
        if (chosen.text().len > room) return .used;
        self.held = key;
        // The apostrophe after the word is done with, too.
        var used: usize = chosen.letters;
        while (used < self.spelling_length and self.spelling_buffer[used] == '\'') used += 1;
        self.noteChosen(self.spelling()[0..used], chosen.text());
        const rest = self.spelling()[used..];
        std.mem.copyForwards(u8, &self.spelling_buffer, rest);
        self.spelling_length = @intCast(rest.len);
        if (self.isComposing()) self.lookUp() else self.cancel();
        return .{ .commit = chosen.text() };
    }

    /// `room` is how many bytes the field can still take: a word that doesn't fit stays.
    pub fn handleKey(self: *InputMethod, event: events.KeyEvent, room: usize) Outcome {
        if (self.is_off) return .ignored;
        if (self.held) |held| {
            if (isSameKey(held, event.key)) {
                if (!event.down) self.held = null;
                return .used;
            }
            // Another key went down, so the held one repeats no more.
            if (event.down) self.held = null;
        }
        if (!event.down) return .ignored;
        if (event.ctrl and event.is(.space)) {
            self.held = event.key;
            if (self.isComposing()) {
                self.asked_to_finish = true;
            } else {
                self.language = if (self.language == .english) .chinese else .english;
                // So that the program is there by the first letter.
                if (self.language == .chinese) client.wake();
            }
            return .used;
        }
        self.asked_to_finish = false;
        if (!self.isComposing()) {
            if (self.language == .english or !isPlainLetter(event) or room == 0) return .ignored;
            self.spelling_buffer[0] = event.key.character;
            self.spelling_length = 1;
            self.lookUp();
            return .used;
        }
        if (event.ctrl or event.alt) return .used;
        switch (event.key) {
            .character => |character| switch (character) {
                'a'...'z', '\'' => if (self.spelling_length < max_spelling) {
                    self.spelling_buffer[self.spelling_length] = character;
                    self.spelling_length += 1;
                    self.lookUp();
                },
                '1'...'6' => return self.choose(character - '1', room, event.key),
                else => {},
            },
            .named => |named| switch (named) {
                .space => return self.choose(0, room, event.key),
                .enter => {
                    if (self.spelling_length > room) return .used;
                    const letters = self.spelling();
                    self.cancel();
                    self.held = event.key;
                    return .{ .commit = letters };
                },
                .esc => {
                    self.cancel();
                    self.held = event.key;
                },
                .backspace => {
                    self.spelling_length -= 1;
                    if (self.isComposing()) self.lookUp() else {
                        // Holding Backspace stops at the end of the word, before the text.
                        self.cancel();
                        self.held = event.key;
                    }
                },
                .left => self.page -|= 1,
                .right => if (self.page + 1 < self.pageCount()) {
                    // An answer that is still to come must not change the pages being looked at.
                    if (client.answer(self.asked) == null) self.asked = 0;
                    self.page += 1;
                },
                else => {},
            },
        }
        return .used;
    }

    /// The hint bar while a word is spelled.
    pub fn hints(self: *const InputMethod) ?[]const widgets.Hint {
        if (!self.isComposing()) return null;
        if (self.asked_to_finish) return &.{
            .{ .key = "1-6", .action = "pick" },
            .{ .key = "ent", .action = "letters" },
            .{ .key = "esc", .action = "cancel" },
        };
        return &.{
            .{ .key = "1-6", .action = "pick" },
            .{ .key = "fn z/c", .action = "page" },
            .{ .key = "esc", .action = "cancel" },
        };
    }

    /// Where a popup of this size goes: beside the word, inside the screen and above the hints,
    /// below the line if there is room and above it if not. It never moves the text. When there
    /// is room on neither side it covers the line.
    fn place(width: i32, height: i32, anchor_x: i32, line_top: i32, line_bottom: i32) canvases.Rect {
        const area = widgets.content;
        const x = std.math.clamp(anchor_x - popup_padding - 3, area.x + 2, area.x + area.w - 2 - width);
        const last = area.y + area.h - 1 - height;
        const below = line_bottom + 1;
        const above = line_top - 1 - height;
        const y = if (below <= last) below else if (above > area.y) above else last;
        return .{ .x = x, .y = @max(area.y + 1, y), .w = width, .h = height };
    }

    /// Where the popup of the current page goes. See place.
    pub fn popupRect(self: *const InputMethod, anchor_x: i32, line_top: i32, line_bottom: i32) canvases.Rect {
        var buffer: [12]u8 = undefined;
        const layout: Layout = .of(self.pageCandidates(), mono.measure(self.indicator(&buffer)));
        return place(layout.width, layout.height(), anchor_x, line_top, line_bottom);
    }

    /// Draws a candidate, over as many rows as it needs.
    fn drawWord(canvas: *Canvas, x: i32, y: i32, row: i32, word: []const u8, color: canvases.Color) void {
        var top = y;
        var used: usize = 0;
        var index: usize = 0;
        while (index < word.len) {
            const decoded = utf8.decode(word, index);
            const cells = font.cellsOf(decoded.code);
            if (used + cells > row_cells) {
                top += row;
                used = 0;
            }
            mono.draw(canvas, x + @as(i32, @intCast(used)) * mono.advance, top, word[index..][0..decoded.length], color);
            used += cells;
            index += decoded.length;
        }
    }

    /// Draws the candidates of the page for a word that starts at `anchor_x` on a line.
    pub fn drawCandidates(self: *const InputMethod, canvas: *Canvas, theme: *const Theme, anchor_x: i32, line_top: i32, line_bottom: i32) void {
        if (!self.isComposing()) return;
        const shown = self.pageCandidates();
        var buffer: [12]u8 = undefined;
        const page_number = self.indicator(&buffer);
        const layout: Layout = .of(shown, mono.measure(page_number));
        const rect = place(layout.width, layout.height(), anchor_x, line_top, line_bottom);
        canvas.fill(rect, theme.tile);
        canvas.stroke(rect, 1, theme.main);
        const row = layout.row_height;
        const inset = @divTrunc(row - mono.cap_height, 2);
        for (shown, layout.places[0..shown.len], 0..) |candidate, spot, index| {
            const left = rect.x + popup_padding + spot.x;
            const top = rect.y + popup_padding + spot.row * row;
            const is_first = index == 0;
            if (is_first) canvas.fill(.{ .x = left, .y = top, .w = spot.width, .h = spot.rows * row }, theme.main);
            const digit = [_]u8{@intCast('1' + index)};
            mono.draw(canvas, left + popup_padding, top + inset, &digit, if (is_first) theme.text_on_main else theme.highlight);
            drawWord(canvas, left + popup_padding + label_width, top + inset, row, candidate.text(), if (is_first) theme.text_on_main else theme.name);
        }
        const last = if (row == row_height) 0 else layout.rows - 1;
        mono.drawRightAligned(canvas, rect.x + rect.w - popup_padding - 2, rect.y + popup_padding + last * row + inset, page_number, theme.text);
    }
};

fn typeKeys(method: *InputMethod, keys: []const u8) ?[]const u8 {
    var committed: ?[]const u8 = null;
    for (keys) |character| switch (method.handleKey(.{ .key = .{ .character = character }, .down = true }, 64)) {
        .commit => |text| committed = text,
        else => {},
    };
    return committed;
}

fn pressKey(method: *InputMethod, named: events.NamedKey) InputMethod.Outcome {
    return method.handleKey(.{ .key = .{ .named = named }, .down = true }, 64);
}

test "English ignores letters, and ctrl+space switches once for a held key" {
    var method: InputMethod = .{};
    try std.testing.expectEqual(InputMethod.Outcome.ignored, method.handleKey(.{ .key = .{ .character = 'n' }, .down = true }, 64));
    const toggle: events.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };
    try std.testing.expectEqual(InputMethod.Outcome.used, method.handleKey(toggle, 64));
    try std.testing.expectEqual(Language.chinese, method.language);
    // Repeats, with or without Ctrl, and the release, change nothing more.
    _ = method.handleKey(toggle, 64);
    try std.testing.expectEqual(InputMethod.Outcome.used, pressKey(&method, .space));
    try std.testing.expectEqual(InputMethod.Outcome.used, method.handleKey(.{ .key = .{ .named = .space }, .down = false }, 64));
    try std.testing.expectEqual(Language.chinese, method.language);
    // A space after the release is the field's again.
    try std.testing.expectEqual(InputMethod.Outcome.ignored, pressKey(&method, .space));
}

test "letters compose, and pages change with fn+z and fn+c" {
    var method: InputMethod = .{ .language = .chinese };
    _ = typeKeys(&method, "shi");
    try std.testing.expectEqualStrings("shi", method.spelling());
    try std.testing.expect(method.pageCount() > 2);
    try std.testing.expectEqual(6, method.pageCandidates().len);
    _ = pressKey(&method, .left); // already on the first page
    try std.testing.expectEqual(0, method.page);
    for (0..100) |_| _ = pressKey(&method, .right);
    try std.testing.expectEqual(method.pageCount() - 1, method.page);
    // The last page can be incomplete, and a number past its end chooses nothing.
    const last = method.pageCandidates().len;
    try std.testing.expect(last >= 1 and last < 6);
    try std.testing.expectEqual(InputMethod.Outcome.used, method.handleKey(.{ .key = .{ .character = '6' }, .down = true }, 64));
    try std.testing.expectEqualStrings("shi", method.spelling());
}

test "a number chooses, and a word that uses part of the spelling leaves the rest" {
    var method: InputMethod = .{ .language = .chinese };
    _ = typeKeys(&method, "nihaoshijie");
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", typeKeys(&method, "1").?);
    try std.testing.expectEqualStrings("shijie", method.spelling());
    try std.testing.expectEqualStrings("\u{4e16}\u{754c}", pressKey(&method, .space).commit);
    try std.testing.expect(!method.isComposing());
}

test "enter keeps the letters, esc drops them, and neither reaches the app while held" {
    var method: InputMethod = .{ .language = .chinese };
    _ = typeKeys(&method, "abc");
    try std.testing.expectEqualStrings("abc", pressKey(&method, .enter).commit);
    try std.testing.expectEqual(InputMethod.Outcome.used, pressKey(&method, .enter)); // a repeat
    _ = method.handleKey(.{ .key = .{ .named = .enter }, .down = false }, 64);
    try std.testing.expectEqual(InputMethod.Outcome.ignored, pressKey(&method, .enter));
    _ = typeKeys(&method, "ni");
    try std.testing.expectEqual(InputMethod.Outcome.used, pressKey(&method, .esc));
    try std.testing.expect(!method.isComposing());
    try std.testing.expectEqual(InputMethod.Outcome.used, pressKey(&method, .esc)); // a repeat
}

test "ctrl+space mid-word keeps the word and says how to finish" {
    var method: InputMethod = .{ .language = .chinese };
    _ = typeKeys(&method, "ni");
    _ = method.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true }, 64);
    try std.testing.expectEqual(Language.chinese, method.language);
    try std.testing.expectEqualStrings("ni", method.spelling());
    try std.testing.expectEqualStrings("letters", method.hints().?[1].action);
}

test "backspace takes letters back and stops at the end of the word" {
    var method: InputMethod = .{ .language = .chinese };
    _ = typeKeys(&method, "ni");
    _ = pressKey(&method, .backspace);
    try std.testing.expectEqualStrings("n", method.spelling());
    _ = pressKey(&method, .backspace);
    try std.testing.expect(!method.isComposing());
    try std.testing.expectEqual(InputMethod.Outcome.used, pressKey(&method, .backspace)); // held
}

test "a word that doesn't fit stays" {
    var method: InputMethod = .{ .language = .chinese };
    _ = typeKeys(&method, "ni");
    try std.testing.expectEqual(InputMethod.Outcome.used, method.handleKey(.{ .key = .{ .character = '1' }, .down = true }, 2));
    try std.testing.expectEqualStrings("ni", method.spelling());
    // A full field takes no new word.
    var full: InputMethod = .{ .language = .chinese };
    try std.testing.expectEqual(InputMethod.Outcome.ignored, full.handleKey(.{ .key = .{ .character = 'a' }, .down = true }, 0));
}

const TestProgram = @import("pinyin_client.zig").TestProgram;
var test_program: TestProgram = undefined;

/// Answers the questions of the input method: the last with these words, the others with none.
fn answerLast(method: *const InputMethod, parts: []const u8) !void {
    while (client.sent != 0) {
        _ = try test_program.read();
        try test_program.answer(client.sent, if (client.sent == method.asked) parts else "");
        _ = client.poll();
    }
}

test "the words of the program take the place of the small dictionary's, and are learned" {
    try test_program.init(client);
    defer test_program.deinit();
    defer client.close();
    var method: InputMethod = .{ .language = .chinese };
    _ = typeKeys(&method, "zhangyu");
    // The small dictionary shows until the answer is there.
    try std.testing.expect(method.candidates().len > 0);
    try answerLast(&method, "\t7 \u{7ae0}\u{9c7c}\t5 \u{5f20}");
    try std.testing.expectEqual(2, method.candidates().len);
    try std.testing.expectEqualStrings("\u{5f20}", typeKeys(&method, "2").?);
    try std.testing.expectEqualStrings("yu", method.spelling());
    try answerLast(&method, "\t2 \u{715c}");
    try std.testing.expectEqualStrings("\u{715c}", typeKeys(&method, "1").?);
    try std.testing.expect(!method.isComposing());
    // Both together, so that the name comes first the next time.
    try std.testing.expectEqualStrings("learn\tzhang \u{5f20}\tyu \u{715c}\n", try test_program.read());
    // Letters that were kept or dropped teach nothing.
    _ = typeKeys(&method, "abc");
    try answerLast(&method, "");
    _ = pressKey(&method, .enter);
    try std.testing.expect(!test_program.hasMore());
}

test "an answer that comes late doesn't change the page that is looked at" {
    try test_program.init(client);
    defer test_program.deinit();
    defer client.close();
    var method: InputMethod = .{ .language = .chinese };
    _ = typeKeys(&method, "shi");
    _ = pressKey(&method, .right);
    const shown = method.pageCandidates()[0].text();
    try answerLast(&method, "\t3 \u{662f}");
    try std.testing.expectEqualStrings(shown, method.pageCandidates()[0].text());
}

test "a field for a password has no input method, and nothing of it reaches the program" {
    try test_program.init(client);
    defer test_program.deinit();
    defer client.close();
    var method: InputMethod = .{ .is_off = true };
    try std.testing.expectEqual(InputMethod.Outcome.ignored, method.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true }, 64));
    // Not even if the language were set.
    method.language = .chinese;
    try std.testing.expectEqual(null, typeKeys(&method, "nihao1"));
    try std.testing.expect(!method.isComposing() and !test_program.hasMore());
}

test "an apostrophe goes with the word before it, and never starts a word" {
    var method: InputMethod = .{ .language = .chinese };
    try std.testing.expectEqual(InputMethod.Outcome.ignored, method.handleKey(.{ .key = .{ .character = '\'' }, .down = true }, 64));
    _ = typeKeys(&method, "xi'an");
    try std.testing.expectEqualStrings("\u{897f}\u{5b89}", method.pageCandidates()[0].text()); // 西安
    while (method.pageCandidates()[0].letters > 2) _ = pressKey(&method, .right);
    _ = typeKeys(&method, "1");
    try std.testing.expectEqualStrings("an", method.spelling());
}

test "a spelling takes 64 letters, and a line that can't scroll shows its end" {
    var method: InputMethod = .{ .language = .chinese };
    for (0..70) |_| _ = typeKeys(&method, "a");
    try std.testing.expectEqual(64, method.spelling().len);
    try std.testing.expectEqual(10, method.spellingEnd(10).len);
    try std.testing.expectEqual(64, method.spellingEnd(80).len);
}

test "pages with sentences keep every character inside the popup" {
    var prng: std.Random.DefaultPrng = .init(7);
    const random = prng.random();
    const character = "\u{597d}";
    const long: [max_spelling][character.len]u8 = @splat(character.*);
    for (0..2000) |_| {
        var words: [40]pinyin.Candidate = undefined;
        for (&words) |*word| {
            const length = if (random.boolean()) random.intRangeAtMost(usize, 1, 4) else random.intRangeAtMost(usize, 1, max_spelling);
            word.* = .{ .word = @ptrCast(long[0..length]), .letters = 1 };
        }
        var first: usize = 0;
        while (first < words.len) {
            const shown = words[first..][0..Layout.of(words[first..], indicator_room).count];
            try std.testing.expect(shown.len > 0);
            first += shown.len;
            const page_number = mono.advance * random.intRangeAtMost(i32, 3, 7);
            const layout: Layout = .of(shown, page_number);
            try std.testing.expectEqual(shown.len, layout.count);
            try std.testing.expect(layout.width <= max_width);
            const rect = InputMethod.place(layout.width, layout.height(), random.intRangeAtMost(i32, 0, 319), 60, 80);
            try std.testing.expect(rect.y > widgets.content.y and rect.y + rect.h < widgets.content.y + widgets.content.h);
            for (shown, layout.places[0..shown.len], 0..) |word, spot, index| {
                try std.testing.expect(spot.row + spot.rows <= layout.rows);
                try std.testing.expect(spot.x + spot.width <= layout.width - 2 * popup_padding);
                const cells: i32 = @intCast(font.cells(word.text()));
                try std.testing.expect(spot.rows * row_cells >= cells);
                // Nothing lies over another candidate or the page number.
                for (layout.places[0..index]) |other| {
                    const apart = other.row + other.rows <= spot.row or other.x + other.width <= spot.x;
                    try std.testing.expect(apart);
                }
                const page_number_row = if (layout.row_height == row_height) 0 else layout.rows - 1;
                if (spot.row <= page_number_row and page_number_row < spot.row + spot.rows)
                    try std.testing.expect(spot.x + spot.width <= layout.width - popup_padding - 2 - page_number);
            }
        }
    }
}
