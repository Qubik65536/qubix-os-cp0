//! Macros: saved shortcuts and saved text, and the text file that keeps them. Each line is the
//! kind, the name and the action, separated by tabs. In text, \n, \t and \\ stand for a new line,
//! a tab and a backslash.

const std = @import("std");
const kit = @import("kit");
const profile = @import("profile.zig");

const Shortcut = profile.Shortcut;

pub const max_name = 20;
pub const max_text = 120;
pub const max_macros = 32;
pub const max_file_size = 16 * 1024;
pub const file_name = "keyboard-macros.txt";

pub const Kind = enum {
    shortcut,
    text,

    pub fn label(self: Kind) []const u8 {
        return switch (self) {
            .shortcut => "Shortcuts",
            .text => "Text",
        };
    }
};

pub const Macro = struct {
    kind: Kind,
    name_buffer: [max_name]u8 = undefined,
    name_len: usize = 0,
    text_buffer: [max_text]u8 = undefined,
    text_len: usize = 0,
    shortcut: Shortcut = .{},

    pub fn name(self: *const Macro) []const u8 {
        return self.name_buffer[0..self.name_len];
    }

    pub fn text(self: *const Macro) []const u8 {
        return self.text_buffer[0..self.text_len];
    }

    pub fn initText(name_text: []const u8, value: []const u8) Macro {
        var macro: Macro = .{ .kind = .text };
        macro.setName(name_text);
        // Cut on a character, so a long text in Chinese stays valid UTF-8.
        const kept = kit.utf8.cut(value, max_text);
        @memcpy(macro.text_buffer[0..kept.len], kept);
        macro.text_len = kept.len;
        return macro;
    }

    pub fn initShortcut(name_text: []const u8, shortcut: Shortcut) Macro {
        var macro: Macro = .{ .kind = .shortcut, .shortcut = shortcut };
        macro.setName(name_text);
        return macro;
    }

    fn setName(self: *Macro, value: []const u8) void {
        const kept = kit.utf8.cut(value, max_name);
        @memcpy(self.name_buffer[0..kept.len], kept);
        self.name_len = kept.len;
    }
};

/// Writes text with its escapes. Returns the length written, or null when it doesn't fit.
fn escape(value: []const u8, buffer: []u8) ?usize {
    var length: usize = 0;
    for (value) |character| {
        const written: []const u8 = switch (character) {
            '\n' => "\\n",
            '\t' => "\\t",
            '\\' => "\\\\",
            else => &.{character},
        };
        if (length + written.len > buffer.len) return null;
        @memcpy(buffer[length..][0..written.len], written);
        length += written.len;
    }
    return length;
}

fn unescape(value: []const u8, buffer: []u8) []const u8 {
    var length: usize = 0;
    var at: usize = 0;
    while (at < value.len and length < buffer.len) : (at += 1) {
        var character = value[at];
        if (character == '\\' and at + 1 < value.len) {
            at += 1;
            character = switch (value[at]) {
                'n' => '\n',
                't' => '\t',
                else => value[at],
            };
        }
        buffer[length] = character;
        length += 1;
    }
    return buffer[0..length];
}

pub const Library = struct {
    items: [max_macros]Macro = undefined,
    count: usize = 0,

    pub fn countOf(self: *const Library, kind: Kind) usize {
        var found: usize = 0;
        for (self.items[0..self.count]) |*macro| found += @intFromBool(macro.kind == kind);
        return found;
    }

    /// Where the macro that is nth of its kind is in the whole list.
    pub fn indexOf(self: *const Library, kind: Kind, nth: usize) ?usize {
        var seen: usize = 0;
        for (self.items[0..self.count], 0..) |*macro, index| {
            if (macro.kind != kind) continue;
            if (seen == nth) return index;
            seen += 1;
        }
        return null;
    }

    pub fn get(self: *const Library, kind: Kind, nth: usize) ?*const Macro {
        return &self.items[self.indexOf(kind, nth) orelse return null];
    }

    /// Replaces the macro at a place of its kind, or adds it at the end. Returns its place
    /// among its kind.
    pub fn put(self: *Library, at: ?usize, macro: Macro) !usize {
        if (at) |nth| {
            const index = self.indexOf(macro.kind, nth) orelse return error.NotFound;
            self.items[index] = macro;
            return nth;
        }
        if (self.count == max_macros) return error.TooManyMacros;
        self.items[self.count] = macro;
        self.count += 1;
        return self.countOf(macro.kind) - 1;
    }

    pub fn parse(text: []const u8) Library {
        var library: Library = .{};
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == '#' or library.count == max_macros) continue;
            var fields = std.mem.splitScalar(u8, line, '\t');
            const kind = std.meta.stringToEnum(Kind, fields.next() orelse continue) orelse continue;
            const name = std.mem.trim(u8, fields.next() orelse continue, " ");
            const value = fields.next() orelse continue;
            if (name.len == 0 or value.len == 0) continue;
            const macro: Macro = switch (kind) {
                .shortcut => .initShortcut(name, Shortcut.parse(value) orelse continue),
                .text => blk: {
                    var buffer: [max_text]u8 = undefined;
                    break :blk .initText(name, unescape(value, &buffer));
                },
            };
            library.items[library.count] = macro;
            library.count += 1;
        }
        return library;
    }

    pub fn format(self: *const Library, buffer: *[max_file_size]u8) []const u8 {
        const header = "# Keyboard and mouse macros: kind, name and action, separated by tabs.\n";
        @memcpy(buffer[0..header.len], header);
        var length = header.len;
        for (self.items[0..self.count]) |*macro| {
            const start = std.fmt.bufPrint(buffer[length..], "{t}\t{s}\t", .{ macro.kind, macro.name() }) catch unreachable;
            length += start.len;
            switch (macro.kind) {
                .shortcut => {
                    var keys: [48]u8 = undefined;
                    const written = macro.shortcut.format(&keys);
                    @memcpy(buffer[length..][0..written.len], written);
                    length += written.len;
                },
                .text => length += escape(macro.text(), buffer[length..]) orelse unreachable,
            }
            buffer[length] = '\n';
            length += 1;
        }
        return buffer[0..length];
    }

    /// Neutral examples for a first start, before anything is saved.
    pub fn samples() Library {
        var library: Library = .{};
        const shortcuts = [_]struct { []const u8, []const u8 }{
            .{ "Start Show", "f5" },
            .{ "Select All", "ctrl+a" },
            .{ "Undo", "ctrl+z" },
            .{ "End Show", "esc" },
        };
        for (shortcuts) |entry| _ = library.put(null, .initShortcut(entry[0], Shortcut.parse(entry[1]).?)) catch unreachable;
        const texts = [_]struct { []const u8, []const u8 }{
            .{ "Welcome", "Welcome" },
            .{ "Agenda", "Today's agenda" },
            .{ "Break", "Back at 3" },
            .{ "Closing", "Thank you" },
        };
        for (texts) |entry| _ = library.put(null, .initText(entry[0], entry[1])) catch unreachable;
        return library;
    }
};

test "the samples are four shortcuts and four texts" {
    const library = Library.samples();
    try std.testing.expectEqual(4, library.countOf(.shortcut));
    try std.testing.expectEqual(4, library.countOf(.text));
    try std.testing.expectEqualStrings("Start Show", library.get(.shortcut, 0).?.name());
    try std.testing.expectEqualStrings("Back at 3", library.get(.text, 2).?.text());
    try std.testing.expectEqual(null, library.get(.text, 4));
}

// Too large for the stack.
var test_buffer: [max_file_size]u8 = undefined;

test "macros are written as they are read, escapes and all" {
    var library = Library.samples();
    _ = try library.put(null, .initText("Lines", "one\ttwo\nthree \\ four"));
    _ = try library.put(0, .initShortcut("Save", Shortcut.parse("ctrl+s").?));
    const text = library.format(&test_buffer);
    const again = Library.parse(text);
    try std.testing.expectEqual(library.count, again.count);
    try std.testing.expectEqualStrings("one\ttwo\nthree \\ four", again.get(.text, 4).?.text());
    try std.testing.expectEqualStrings("Save", again.get(.shortcut, 0).?.name());
    var keys: [32]u8 = undefined;
    try std.testing.expectEqualStrings("ctrl+s", again.get(.shortcut, 0).?.shortcut.format(&keys));
}

test "bad lines are skipped" {
    const library = Library.parse("# notes\nshortcut\tBroken\thyper+q\ntext\t\tNo name\nsong\tX\tY\ntext\tHi\tHello\nshortcut\tOnly name\n");
    try std.testing.expectEqual(1, library.count);
    try std.testing.expectEqualStrings("Hello", library.get(.text, 0).?.text());
}

test "a full library refuses more" {
    var library: Library = .{};
    for (0..max_macros) |_| _ = try library.put(null, .initText("A", "a"));
    try std.testing.expectError(error.TooManyMacros, library.put(null, .initText("B", "b")));
    try std.testing.expectError(error.NotFound, library.put(5, .initShortcut("C", .{})));
}

test "a name and text in Chinese are kept whole, and cut only between characters" {
    var library: Library = .{};
    // 你好, then one character too many for the name: 21 bytes.
    _ = try library.put(null, .initText("\u{4f60}\u{597d}\u{4f60}\u{597d}\u{4f60}\u{597d}\u{4f60}", "\u{4f60}\u{597d}, Welcome"));
    var buffer: [max_file_size]u8 = undefined;
    const read = Library.parse(library.format(&buffer));
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}\u{4f60}\u{597d}\u{4f60}\u{597d}", read.get(.text, 0).?.name());
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}, Welcome", read.get(.text, 0).?.text());
}
