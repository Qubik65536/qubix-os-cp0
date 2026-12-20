//! Command lines for /bin/sh, built word by word. Terminal runs one argument as such a line,
//! so each word is quoted to reach the program exactly as it is.

const builtin = @import("builtin");
const std = @import("std");

/// Whether the shell reads the word as it is. Anything else, such as a space, a quote, $, ~
/// or *, would be expanded or split.
fn isPlain(word: []const u8) bool {
    if (word.len == 0) return false;
    for (word) |character| switch (character) {
        'a'...'z', 'A'...'Z', '0'...'9', '_', '-', '.', '/', ',', ':', '@', '%', '+' => {},
        else => return false,
    };
    return true;
}

/// A command line being built. A word that doesn't fit marks it as too long.
pub const Line = struct {
    buffer: [2048]u8 = undefined,
    len: usize = 0,
    too_long: bool = false,

    fn append(self: *Line, bytes: []const u8) void {
        if (self.too_long or self.len + bytes.len > self.buffer.len) {
            self.too_long = true;
            return;
        }
        @memcpy(self.buffer[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
    }

    /// Adds shell syntax, such as "&&", as it is.
    pub fn raw(self: *Line, syntax: []const u8) void {
        if (self.len > 0) self.append(" ");
        self.append(syntax);
    }

    /// Adds one word, in single quotes when it needs them. Inside single quotes every
    /// character is literal; a single quote itself is written as '\''.
    pub fn word(self: *Line, value: []const u8) void {
        if (self.len > 0) self.append(" ");
        if (isPlain(value)) return self.append(value);
        self.append("'");
        var rest = value;
        while (std.mem.indexOfScalar(u8, rest, '\'')) |quote| {
            self.append(rest[0..quote]);
            self.append("'\\''");
            rest = rest[quote + 1 ..];
        }
        self.append(rest);
        self.append("'");
    }

    pub fn text(self: *const Line) ?[]const u8 {
        return if (self.too_long) null else self.buffer[0..self.len];
    }
};

test "plain words stay as they are, and others are quoted" {
    var line: Line = .{};
    line.word("ssh");
    line.word("demo@192.0.2.10");
    line.word("my host");
    line.word("it's");
    line.word("");
    line.word("$HOME");
    try std.testing.expectEqualStrings("ssh demo@192.0.2.10 'my host' 'it'\\''s' '' '$HOME'", line.text().?);
}

test "a line that doesn't fit is refused" {
    var line: Line = .{};
    for (0..300) |_| line.word("long-word");
    try std.testing.expectEqual(null, line.text());
}

test "the shell reads each quoted word back exactly" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const words = [_][]const u8{ "plain", "two words", "it's", "\"double\"", "$HOME", "~", "*", "a;b", "\\n", "'", "" };
    var line: Line = .{};
    line.word("printf");
    line.word("%s|");
    for (words) |item| line.word(item);
    const result = try std.process.run(std.testing.allocator, std.testing.io, .{ .argv = &.{ "/bin/sh", "-c", line.text().? } });
    defer std.testing.allocator.free(result.stdout);
    defer std.testing.allocator.free(result.stderr);
    var expected: [256]u8 = undefined;
    var length: usize = 0;
    for (words) |item| {
        @memcpy(expected[length..][0..item.len], item);
        expected[length + item.len] = '|';
        length += item.len + 1;
    }
    try std.testing.expectEqualStrings(expected[0..length], result.stdout);
}
