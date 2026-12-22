//! What an app and the Pinyin program say to each other, and where they meet.
//!
//! The program, qubix-pinyin, listens on a Unix socket: a connection between two programs of
//! this computer, opened by the name of a file. Both sides send lines of UTF-8, with a tab
//! between their parts:
//!
//!     spell 7<tab>nihao                 the app asks for the words of these letters
//!     words 7<tab>5 你好<tab>2 你         the answer: for each word how many letters it uses
//!     wait 7                            no answer yet: the program still prepares its data
//!     learn<tab>ni 你<tab>hao 好          the user chose these words, one after the other
//!
//! The number of a question comes back with its answer, so a late answer can't be taken for
//! that of another question. Nothing answers learn. When the program starts, it writes one of
//! the words in Started on its standard output.

const std = @import("std");
const paths = @import("paths.zig");

const Map = std.process.Environ.Map;

/// The longest spelling, in letters. A sentence of about 20 characters fits.
pub const max_letters = 64;
/// The most words in an answer.
pub const max_words = 120;
/// The longest word, in bytes. With only the first letter of each syllable, a spelling makes a
/// character of three bytes for each letter.
pub const max_word = 3 * max_letters;
/// The longest line. An answer with more words than fit has fewer.
pub const max_line = 8 * 1024;

/// What the program says when it starts.
pub const Started = enum {
    /// It listens, or another one does already.
    ready,
    /// librime or its data isn't installed.
    missing,
};

/// The folder of a socket's name is short on every system: macOS takes 103 bytes in all.
const max_path = 103;

/// Where the socket is: in $XDG_RUNTIME_DIR/qubix, which only the user can read, or without it
/// in the folder of paths.state. With QUBIX_HOME the name has a number made from that folder,
/// so that a try with a home of its own never shares the learned words of the real one. Null
/// when there is no such folder or its name is too long.
pub fn socketPath(environment: *const Map, buffer: []u8) ?[]const u8 {
    const folder: []const u8 = environment.get("XDG_RUNTIME_DIR") orelse "";
    const moved: []const u8 = environment.get("QUBIX_HOME") orelse "";
    const path = if (!std.fs.path.isAbsolute(folder))
        paths.state(environment, "pinyin.sock", buffer)
    else if (moved.len == 0)
        std.fmt.bufPrint(buffer, "{s}/qubix/pinyin.sock", .{folder}) catch null
    else
        std.fmt.bufPrint(buffer, "{s}/qubix/pinyin-{x:0>8}.sock", .{ folder, std.hash.Crc32.hash(moved) }) catch null;
    return if (path) |found| if (found.len <= max_path) found else null else null;
}

/// Whether letters can be asked for: lowercase, with apostrophes between syllables.
pub fn isSpelling(letters: []const u8) bool {
    if (letters.len == 0 or letters.len > max_letters or letters[0] == '\'') return false;
    for (letters) |letter| if (letter != '\'' and !std.ascii.isLower(letter)) return false;
    return true;
}

/// Whether text can be a word: valid UTF-8 without control characters, which end its part.
pub fn isWord(text: []const u8) bool {
    if (text.len == 0 or text.len > max_word) return false;
    for (text) |byte| if (std.ascii.isControl(byte)) return false;
    return std.unicode.utf8ValidateSlice(text);
}

/// A word with letters: in an answer the letters are a count, in learn they are spelled out.
pub const Part = struct {
    letters: []const u8,
    word: []const u8,

    fn parse(text: []const u8) ?Part {
        const letters, const word = std.mem.cutScalar(u8, text, ' ') orelse return null;
        return if (isWord(word)) .{ .letters = letters, .word = word } else null;
    }
};

/// The parts of a line after its first. One that makes no sense ends them with an error.
pub const Parts = struct {
    rest: ?[]const u8,

    pub fn next(self: *Parts) error{Nonsense}!?Part {
        const rest = self.rest orelse return null;
        const text, self.rest = if (std.mem.cutScalar(u8, rest, '\t')) |cut| .{ cut[0], cut[1] } else .{ rest, null };
        return Part.parse(text) orelse error.Nonsense;
    }
};

/// A line that an app sends.
pub const Request = union(enum) {
    spell: struct { number: u32, letters: []const u8 },
    learn: Parts,

    pub fn parse(line: []const u8) ?Request {
        const head, const rest = std.mem.cutScalar(u8, line, '\t') orelse return null;
        if (std.mem.eql(u8, head, "learn")) return .{ .learn = .{ .rest = rest } };
        const number = std.fmt.parseInt(u32, std.mem.cutPrefix(u8, head, "spell ") orelse return null, 10) catch return null;
        return if (isSpelling(rest)) .{ .spell = .{ .number = number, .letters = rest } } else null;
    }
};

/// A line that the program answers.
pub const Answer = union(enum) {
    words: struct { number: u32, parts: Parts },
    wait: u32,

    pub fn parse(line: []const u8) ?Answer {
        const head, const rest = if (std.mem.cutScalar(u8, line, '\t')) |cut| .{ cut[0], @as(?[]const u8, cut[1]) } else .{ line, null };
        const kind, const digits = std.mem.cutScalar(u8, head, ' ') orelse return null;
        const number = std.fmt.parseInt(u32, digits, 10) catch return null;
        if (std.mem.eql(u8, kind, "words")) return .{ .words = .{ .number = number, .parts = .{ .rest = rest } } };
        return if (std.mem.eql(u8, kind, "wait") and rest == null) .{ .wait = number } else null;
    }
};

/// Writes an answer into a line, word by word.
pub const AnswerWriter = struct {
    buffer: *[max_line]u8,
    length: usize,
    count: usize = 0,

    pub fn init(buffer: *[max_line]u8, number: u32) AnswerWriter {
        return .{ .buffer = buffer, .length = (std.fmt.bufPrint(buffer, "words {d}", .{number}) catch unreachable).len };
    }

    /// Adds a word that uses this many letters. False when the answer is full.
    pub fn add(self: *AnswerWriter, letters: usize, word: []const u8) bool {
        if (self.count == max_words) return false;
        if (!isWord(word)) return true;
        // One byte stays for the end of the line.
        const part = std.fmt.bufPrint(self.buffer[self.length .. max_line - 1], "\t{d} {s}", .{ letters, word }) catch return false;
        self.length += part.len;
        self.count += 1;
        return true;
    }

    /// The whole line, with its end.
    pub fn line(self: *AnswerWriter) []const u8 {
        self.buffer[self.length] = '\n';
        return self.buffer[0 .. self.length + 1];
    }
};

test "requests and answers are read as they were written, and nonsense is none" {
    const spell = Request.parse("spell 7\txi'an").?.spell;
    try std.testing.expectEqual(7, spell.number);
    try std.testing.expectEqualStrings("xi'an", spell.letters);
    var parts = Request.parse("learn\tni \u{4f60}\thao \u{597d}").?.learn;
    try std.testing.expectEqualStrings("ni", (try parts.next()).?.letters);
    try std.testing.expectEqualStrings("\u{597d}", (try parts.next()).?.word);
    try std.testing.expectEqual(null, try parts.next());

    var buffer: [max_line]u8 = undefined;
    var writer: AnswerWriter = .init(&buffer, 7);
    try std.testing.expect(writer.add(5, "\u{4f60}\u{597d}"));
    try std.testing.expect(writer.add(2, "a\tb")); // left out: it would end its part
    const line = writer.line();
    try std.testing.expectEqualStrings("words 7\t5 \u{4f60}\u{597d}\n", line);
    var words = Answer.parse(line[0 .. line.len - 1]).?.words;
    try std.testing.expectEqualStrings("5", (try words.parts.next()).?.letters);
    try std.testing.expectEqual(null, try words.parts.next());
    try std.testing.expectEqual(3, Answer.parse("wait 3").?.wait);

    for ([_][]const u8{ "", "spell", "spell 7", "spell x\tni", "spell 7\tNi", "spell 7\t'ni", "spell 7\t", "spell 7\t" ++ @as([max_letters + 1]u8, @splat('a')), "hello\tni" }) |bad|
        try std.testing.expectEqual(null, Request.parse(bad));
    for ([_][]const u8{ "", "words", "words x", "wait 3\t5 a", "nonsense 4" }) |bad|
        try std.testing.expectEqual(null, Answer.parse(bad));
    var broken = Answer.parse("words 7\t5 \xff").?.words.parts;
    try std.testing.expectError(error.Nonsense, broken.next());
}

test "an answer that is full has whole words" {
    var buffer: [max_line]u8 = undefined;
    var writer: AnswerWriter = .init(&buffer, std.math.maxInt(u32));
    var long: [max_letters][3]u8 = @splat("\u{4f60}".*);
    while (writer.add(max_letters, @ptrCast(&long))) {}
    const line = writer.line();
    try std.testing.expect(line.len <= max_line);
    try std.testing.expect(std.mem.endsWith(u8, line, "\u{4f60}\n"));
}

test "the socket is in the runtime folder, and a home of its own has its own" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqual(null, socketPath(&environment, &buffer));
    try environment.put("HOME", "/home/pi");
    try std.testing.expectEqualStrings("/home/pi/.local/state/qubix/pinyin.sock", socketPath(&environment, &buffer).?);
    try environment.put("XDG_RUNTIME_DIR", "/run/user/1000");
    try std.testing.expectEqualStrings("/run/user/1000/qubix/pinyin.sock", socketPath(&environment, &buffer).?);
    try environment.put("QUBIX_HOME", "/home/pi/try");
    const moved = socketPath(&environment, &buffer).?;
    try std.testing.expect(std.mem.startsWith(u8, moved, "/run/user/1000/qubix/pinyin-"));
    try environment.put("XDG_RUNTIME_DIR", "/" ++ @as([max_path]u8, @splat('a')));
    try std.testing.expectEqual(null, socketPath(&environment, &buffer));
}
