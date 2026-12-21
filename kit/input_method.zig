//! The input method of text fields: English, or Simplified Chinese typed as Pinyin.
//!
//! Ctrl+Space switches between them. In Chinese, lowercase letters spell a word, which is
//! called composing: the letters are underlined at the cursor and numbered candidates show
//! beside them, six to a page. 1 to 6 choose one and Space the first of the page; Fn+Z and
//! Fn+C (left and right) change pages. Enter keeps the letters, Esc drops them and Backspace
//! takes the last one back. While a word is spelled, every key belongs to it, so no app
//! shortcut can act on the letters, and Ctrl+Space says how to finish instead of switching.
//!
//! A key that ends a composition or switches the language also owns its repeats and its
//! release. Holding Enter keeps the letters once, and doesn't submit the field after.

const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const font = @import("font.zig");
const pinyin = @import("pinyin.zig");
const themes = @import("theme.zig");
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

pub const max_spelling = 32;
pub const max_candidates = 120;
pub const page_size = 6;

const popup_padding = 3;
const row_height = 18;
const column_gap = 10;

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
        return self.candidate_buffer[0..self.candidate_count];
    }

    pub fn pageCount(self: *const InputMethod) usize {
        return @max(1, std.math.divCeil(usize, self.candidate_count, page_size) catch unreachable);
    }

    /// The candidates of the current page. The last page can have fewer than six.
    pub fn pageCandidates(self: *const InputMethod) []const pinyin.Candidate {
        const all = self.candidates();
        const first = @min(@as(usize, self.page) * page_size, all.len);
        return all[first..@min(first + page_size, all.len)];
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

    /// Drops an unfinished word.
    pub fn cancel(self: *InputMethod) void {
        self.spelling_length = 0;
        self.candidate_count = 0;
        self.page = 0;
        self.asked_to_finish = false;
    }

    fn lookUp(self: *InputMethod) void {
        self.candidate_count = @intCast(pinyin.lookup(self.spelling(), &self.candidate_buffer).len);
        self.page = 0;
    }

    /// Inserts the candidate at `index` of the page, if there is one and it fits.
    fn choose(self: *InputMethod, index: usize, room: usize, key: events.Key) Outcome {
        const shown = self.pageCandidates();
        if (index >= shown.len) return .used;
        const chosen = shown[index];
        if (chosen.text().len > room) return .used;
        self.held = key;
        const rest = self.spelling()[chosen.letters..];
        std.mem.copyForwards(u8, &self.spelling_buffer, rest);
        self.spelling_length = @intCast(rest.len);
        if (self.isComposing()) self.lookUp() else self.cancel();
        return .{ .commit = chosen.text() };
    }

    /// `room` is how many bytes the field can still take: a word that doesn't fit stays.
    pub fn handleKey(self: *InputMethod, event: events.KeyEvent, room: usize) Outcome {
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
                'a'...'z' => if (self.spelling_length < max_spelling) {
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

    fn columnWidth(self: *const InputMethod) i32 {
        var widest: i32 = mono.advance * 2;
        for (self.pageCandidates()) |candidate| widest = @max(widest, mono.measure(candidate.text()));
        return popup_padding + mono.advance + 3 + widest + column_gap;
    }

    /// Where the popup goes: beside the word, inside the screen and above the hints, below
    /// the line if there is room and above it if not. It never moves the text.
    pub fn popupRect(self: *const InputMethod, anchor_x: i32, line_top: i32, line_bottom: i32, indicator: []const u8) canvases.Rect {
        const area = widgets.content;
        const width = 2 * popup_padding + 3 * self.columnWidth() + mono.measure(indicator) + 2;
        const height = 2 * popup_padding + 2 * row_height;
        const x = std.math.clamp(anchor_x - popup_padding - 3, area.x + 2, area.x + area.w - 2 - width);
        var y = line_bottom + 1;
        if (y + height > area.y + area.h - 1) y = @max(area.y + 1, line_top - 1 - height);
        return .{ .x = x, .y = y, .w = width, .h = height };
    }

    /// Draws the candidates of the page for a word that starts at `anchor_x` on a line.
    pub fn drawCandidates(self: *const InputMethod, canvas: *Canvas, theme: *const Theme, anchor_x: i32, line_top: i32, line_bottom: i32) void {
        if (!self.isComposing()) return;
        var indicator_buffer: [12]u8 = undefined;
        const indicator = std.fmt.bufPrint(&indicator_buffer, "{d}/{d}", .{ self.page + 1, self.pageCount() }) catch unreachable;
        const rect = self.popupRect(anchor_x, line_top, line_bottom, indicator);
        canvas.fill(rect, theme.tile);
        canvas.stroke(rect, 1, theme.main);
        const column = self.columnWidth();
        for (self.pageCandidates(), 0..) |candidate, index| {
            const left = rect.x + popup_padding + @as(i32, @intCast(index % 3)) * column;
            const top = rect.y + popup_padding + @as(i32, @intCast(index / 3)) * row_height;
            const text_top = top + @divTrunc(row_height - mono.cap_height, 2);
            const is_first = index == 0;
            if (is_first) canvas.fill(.{ .x = left, .y = top, .w = column - column_gap + 2, .h = row_height }, theme.main);
            const digit = [_]u8{@intCast('1' + index)};
            mono.draw(canvas, left + 3, text_top, &digit, if (is_first) theme.text_on_main else theme.highlight);
            mono.draw(canvas, left + 3 + mono.advance + 3, text_top, candidate.text(), if (is_first) theme.text_on_main else theme.name);
        }
        const indicator_top = rect.y + popup_padding + @divTrunc(row_height - mono.cap_height, 2);
        mono.drawRightAligned(canvas, rect.x + rect.w - popup_padding - 2, indicator_top, indicator, theme.text);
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
