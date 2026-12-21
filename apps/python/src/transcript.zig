//! What the interactive prompt shows above the line being typed: the entries and the
//! interpreter's answers, oldest first. The reader turns the interpreter's output into those
//! lines: it leaves out control sequences, finds the marks that say an entry has finished,
//! and drops an echo of the entry.

const std = @import("std");
const kit = @import("kit");

pub const Kind = enum {
    /// An entry, after the prompt.
    entry,
    /// A further line of an entry, after the continuation prompt.
    continuation,
    /// A line typed for a running entry, such as Python's input().
    input,
    output,
    failure,
    /// Something the screen says, such as that the interpreter has ended.
    notice,
};

/// The longest text a line holds, a little over four rows of the screen.
pub const max_text = 160;
pub const max_lines = 300;

/// Room on the left for the bar beside errors.
pub const text_x = 5;
/// How many cells of the system font a row holds.
pub const columns = (kit.width - text_x) / kit.mono.advance;

/// The longest start of `text` that takes at most `room` cells.
pub fn fitting(text: []const u8, room: usize) []const u8 {
    var index: usize = 0;
    var used: usize = 0;
    while (index < text.len) {
        const decoded = kit.utf8.decode(text, index);
        const width = kit.cellsOf(decoded.code);
        if (used + width > room) break;
        used += width;
        index += decoded.length;
    }
    return text[0..index];
}

/// The start of a long text that fills whole rows. What follows starts a row of its own, so
/// a text cut here wraps as if it were still in one piece.
fn wholeRows(text: []const u8) []const u8 {
    var end: usize = 0;
    while (true) {
        const row = fitting(text[end..], columns);
        if (end + row.len >= text.len) return if (end == 0) text else text[0..end];
        end += row.len;
    }
}

pub const Line = struct {
    kind: Kind,
    text: [max_text]u8 = undefined,
    len: u16 = 0,

    pub fn slice(self: *const Line) []const u8 {
        return self.text[0..self.len];
    }
};

pub const Transcript = struct {
    /// A ring: the oldest line goes when it is full.
    lines: [max_lines]Line = undefined,
    first: usize = 0,
    count: usize = 0,
    /// How many lines were ever added, which goes on growing once the ring is full.
    added: u64 = 0,

    pub fn clear(self: *Transcript) void {
        self.first = 0;
        self.count = 0;
    }

    fn push(self: *Transcript, kind: Kind, text: []const u8) void {
        const slot = if (self.count < max_lines) blk: {
            self.count += 1;
            break :blk (self.first + self.count - 1) % max_lines;
        } else blk: {
            const oldest = self.first;
            self.first = (self.first + 1) % max_lines;
            break :blk oldest;
        };
        self.lines[slot] = .{ .kind = kind, .len = @intCast(text.len) };
        @memcpy(self.lines[slot].text[0..text.len], text);
        self.added += 1;
    }

    /// Adds a line. A longer one than a line holds becomes several, cut between rows.
    pub fn add(self: *Transcript, kind: Kind, text: []const u8) void {
        var part_kind = kind;
        var rest = text;
        while (rest.len > max_text) {
            const part = wholeRows(kit.utf8.cut(rest, max_text));
            self.push(part_kind, part);
            rest = rest[part.len..];
            // The rest of an entry has no prompt of its own.
            if (kind == .entry or kind == .continuation) part_kind = .input;
        }
        self.push(part_kind, rest);
    }

    /// The line at an index, 0 being the oldest kept.
    pub fn get(self: *const Transcript, index: usize) *const Line {
        return &self.lines[(self.first + index) % max_lines];
    }
};

/// What the reader found besides lines of output.
pub const Event = enum {
    /// The interpreter waits for a new entry.
    ready,
    /// The interpreter waits for the next line of an unfinished entry.
    more,
};

/// The marks that the screen asks an interpreter to print as its prompts: control
/// characters around a word, which no program prints by chance.
pub const ready_mark = "\x1eready\x1f";
pub const more_mark = "\x1emore\x1f";
/// Shift Out and Shift In around what the interpreter writes to its error stream.
pub const failure_start = 0x0e;
pub const failure_end = 0x0f;

/// What the font can draw for a character that takes one cell: ASCII as it is, box drawing as
/// - | and +, and ? for the rest. The same as Terminal's glyphFor in
/// apps/terminal/src/terminal.zig. Wide characters, such as Chinese, are kept as they are.
fn glyphFor(character: u21) u8 {
    if (character >= 0x20 and character <= 0x7e) return @intCast(character);
    return switch (character) {
        0x2500, 0x2501, 0x2504, 0x2505, 0x2508, 0x2509, 0x254C, 0x254D, 0x2550, 0x2574, 0x2576, 0x2578, 0x257A, 0x257C, 0x257E, 0x23BA...0x23BD, 0x2013, 0x2014 => '-',
        0x2502, 0x2503, 0x2506, 0x2507, 0x250A, 0x250B, 0x254E, 0x254F, 0x2551, 0x2575, 0x2577, 0x2579, 0x257B, 0x257D, 0x257F => '|',
        0x250C...0x254B, 0x2552...0x2570, 0x25C6 => '+',
        0x2571 => '/',
        0x2572 => '\\',
        0x2573 => 'X',
        0x2580...0x259F => '#',
        0x00A0 => ' ',
        0x00B7, 0x2022, 0x2026 => '.',
        0x2018, 0x2019 => '\'',
        0x201C, 0x201D => '"',
        else => '?',
    };
}

/// Reads the interpreter's output a piece at a time, as it comes. It hands complete lines
/// and events to a sink with `line(text, is_failure)` and `event(Event)`.
pub const Reader = struct {
    state: enum { ground, escape, csi, osc, osc_escape, mark, utf8 } = .ground,
    mark: [16]u8 = undefined,
    mark_len: usize = 0,
    utf8: [4]u8 = undefined,
    utf8_len: usize = 0,
    utf8_need: usize = 0,
    /// The line so far, not yet ended.
    partial: [max_text]u8 = undefined,
    partial_len: usize = 0,
    /// A carriage return came: the next character starts the line again, as on a terminal.
    carriage: bool = false,
    /// Between Shift Out and Shift In.
    failing: bool = false,
    /// The entry just sent, which a program that echoes shows as its first line.
    echo: [max_text]u8 = undefined,
    echo_len: ?usize = null,

    pub fn partialText(self: *const Reader) []const u8 {
        return self.partial[0..self.partial_len];
    }

    /// Says what was just sent, so that an echo of it is dropped.
    pub fn expectEcho(self: *Reader, sent: []const u8) void {
        const length = @min(sent.len, max_text);
        @memcpy(self.echo[0..length], sent[0..length]);
        self.echo_len = length;
    }

    fn isEcho(self: *Reader, text: []const u8) bool {
        const length = self.echo_len orelse return false;
        self.echo_len = null;
        const sent = self.echo[0..length];
        return sent.len > 0 and std.mem.eql(u8, std.mem.trimEnd(u8, text, " "), std.mem.trimEnd(u8, sent, " "));
    }

    fn endLine(self: *Reader, sink: anytype) void {
        const text = self.partialText();
        self.partial_len = 0;
        self.carriage = false;
        if (self.isEcho(text)) return;
        sink.line(text, self.failing);
    }

    /// Ends the line so far before an event, unless it is empty.
    fn endPartial(self: *Reader, sink: anytype) void {
        if (self.partial_len > 0) self.endLine(sink);
    }

    /// Hands on the whole rows of a full line, and keeps the rest as the line so far.
    fn endRows(self: *Reader, sink: anytype) void {
        const rows = wholeRows(self.partialText());
        sink.line(rows, self.failing);
        std.mem.copyForwards(u8, &self.partial, self.partial[rows.len..self.partial_len]);
        self.partial_len -= rows.len;
    }

    /// Adds a character's bytes to the line. A full line makes room first, so a character is
    /// never split between two.
    fn putBytes(self: *Reader, bytes: []const u8, sink: anytype) void {
        if (self.carriage) {
            self.partial_len = 0;
            self.carriage = false;
        }
        if (self.partial_len + bytes.len > max_text) self.endRows(sink);
        @memcpy(self.partial[self.partial_len..][0..bytes.len], bytes);
        self.partial_len += bytes.len;
    }

    fn put(self: *Reader, character: u8, sink: anytype) void {
        self.putBytes(&.{character}, sink);
    }

    fn finishMark(self: *Reader, sink: anytype) void {
        const word = self.mark[0..self.mark_len];
        const event: ?Event = if (std.mem.eql(u8, word, ready_mark[1 .. ready_mark.len - 1]))
            .ready
        else if (std.mem.eql(u8, word, more_mark[1 .. more_mark.len - 1]))
            .more
        else
            null;
        if (event) |found| {
            self.endPartial(sink);
            self.echo_len = null;
            sink.event(found);
        }
    }

    fn finishCharacter(self: *Reader, character: u21, sink: anytype) void {
        // C1 control characters draw nothing.
        if (character >= 0x80 and character < 0xa0) return;
        if (kit.cellsOf(character) == 2) {
            var bytes: [4]u8 = undefined;
            const length = std.unicode.utf8Encode(character, &bytes) catch return self.put('?', sink);
            return self.putBytes(bytes[0..length], sink);
        }
        self.put(glyphFor(character), sink);
    }

    fn ground(self: *Reader, byte: u8, sink: anytype) void {
        switch (byte) {
            0x1b => self.state = .escape,
            0x1e => {
                self.state = .mark;
                self.mark_len = 0;
            },
            failure_start => self.failing = true,
            failure_end => self.failing = false,
            '\n' => self.endLine(sink),
            '\r' => self.carriage = true,
            0x08 => self.partial_len = kit.utf8.previous(self.partialText(), self.partial_len),
            '\t' => {
                const spaces = 8 - kit.cells(self.partialText()) % 8;
                for (0..spaces) |_| self.put(' ', sink);
            },
            0x20...0x7e => self.put(byte, sink),
            0xc0...0xf7 => {
                self.state = .utf8;
                self.utf8[0] = byte;
                self.utf8_len = 1;
                self.utf8_need = if (byte < 0xe0) 2 else if (byte < 0xf0) 3 else 4;
            },
            // Other control characters, and bytes that can't start a character.
            else => {},
        }
    }

    pub fn feed(self: *Reader, bytes: []const u8, sink: anytype) void {
        for (bytes) |byte| switch (self.state) {
            .ground => self.ground(byte, sink),
            .escape => self.state = switch (byte) {
                '[' => .csi,
                ']' => .osc,
                else => .ground,
            },
            // Parameters and intermediates, up to the final byte.
            .csi => if (byte >= 0x40 and byte <= 0x7e) {
                self.state = .ground;
            },
            .osc => switch (byte) {
                0x07 => self.state = .ground,
                0x1b => self.state = .osc_escape,
                else => {},
            },
            .osc_escape => self.state = if (byte == '\\') .ground else .osc,
            .mark => if (byte == 0x1f) {
                self.state = .ground;
                self.finishMark(sink);
            } else if (self.mark_len == self.mark.len) {
                // Too long for a mark: it was text after all, from this byte on.
                self.state = .ground;
                self.ground(byte, sink);
            } else {
                self.mark[self.mark_len] = byte;
                self.mark_len += 1;
            },
            .utf8 => if (byte & 0xc0 != 0x80) {
                // Not a continuation: the character is cut short, and this byte starts anew.
                self.state = .ground;
                self.put('?', sink);
                self.ground(byte, sink);
            } else {
                self.utf8[self.utf8_len] = byte;
                self.utf8_len += 1;
                if (self.utf8_len == self.utf8_need) {
                    self.state = .ground;
                    const character = std.unicode.utf8Decode(self.utf8[0..self.utf8_len]) catch '?';
                    self.finishCharacter(character, sink);
                }
            },
        };
    }
};

/// Collects what a reader found, for the tests.
const TestSink = struct {
    text: [2048]u8 = undefined,
    len: usize = 0,

    fn append(self: *TestSink, text: []const u8) void {
        @memcpy(self.text[self.len..][0..text.len], text);
        self.len += text.len;
    }

    pub fn line(self: *TestSink, text: []const u8, is_failure: bool) void {
        self.append(if (is_failure) "!" else "|");
        self.append(text);
        self.append("\n");
    }

    pub fn event(self: *TestSink, found: Event) void {
        self.append("<");
        self.append(@tagName(found));
        self.append(">\n");
    }

    fn slice(self: *const TestSink) []const u8 {
        return self.text[0..self.len];
    }
};

fn expectRead(chunks: []const []const u8, expected: []const u8) !void {
    var reader: Reader = .{};
    var sink: TestSink = .{};
    for (chunks) |chunk| reader.feed(chunk, &sink);
    try std.testing.expectEqualStrings(expected, sink.slice());
}

test "the prompt marks end an entry, even split between reads" {
    try expectRead(&.{"69.8\r\n\x1eready\x1f"}, "|69.8\n<ready>\n");
    try expectRead(&.{ "\x1emo", "re\x1f", "8\r", "\n\x1ere", "ady\x1f" }, "<more>\n|8\n<ready>\n");
    // Output without a newline ends before the prompt, as print(end="") leaves it.
    try expectRead(&.{"hi\x1eready\x1f"}, "|hi\n<ready>\n");
    // A word that isn't a mark is left out, and so is a mark cut short.
    try expectRead(&.{"a\x1eother\x1fb\n\x1e0123456789abcdefXYZ\x1f\n"}, "|ab\n|XYZ\n");
}

test "control sequences are left out, and colours and titles too" {
    try expectRead(&.{"\x1b[33m>> \x1b[0mx\x1b]0;title\x07y\x1b]2;t\x1b\\z\x1b(B\x1b=!\r\n"}, "|>> xyzB!\n");
    try expectRead(&.{"a\tb\x08c\x07\x00\r\n"}, "|a       c\n");
    // A tab goes to the next stop by cells: 你 takes two.
    try expectRead(&.{"\xe4\xbd\xa0\tb\n"}, "|\xe4\xbd\xa0      b\n");
    // A carriage return without a newline starts the line again, as a progress bar does.
    try expectRead(&.{"10%\r50%\r100%\r\n"}, "|100%\n");
}

test "Unicode becomes what the font draws" {
    try expectRead(&.{ "\xe2\x94\x80\xe2\x94\x82\xe2\x95\xb0 \xc3", "\xa9 q\n" }, "|-|+ ? q\n");
    // Wide characters stay as they are, as the Chinese font draws them: Han, and the
    // punctuation that it has, such as curly quotes.
    try expectRead(&.{ "\xe4\xbd\xa0\xe5", "\xa5\xbd \xe2\x80\x9cq\xe2\x80\x9d\n" }, "|你好 “q”\n");
    // A character cut short by another byte.
    try expectRead(&.{"\xe2\x94x\n"}, "|?x\n");
}

test "what goes to the error stream is a failure" {
    try expectRead(&.{"ok\n\x0eTraceback\r\n\x0f\x0e\x0f\x0eNameError: x\r\n\x0f\x1eready\x1f"}, "|ok\n!Traceback\n!NameError: x\n<ready>\n");
}

test "an echo of the entry is dropped, once" {
    var reader: Reader = .{};
    var sink: TestSink = .{};
    reader.expectEcho("21 * 9 / 5 + 32");
    reader.feed("21 * 9 / 5 + 32\r\n69.8\r\n", &sink);
    // An answer that ends like the entry is no echo.
    reader.expectEcho("x");
    reader.feed("= x\r\nx\r\n", &sink);
    reader.expectEcho("y");
    reader.feed("1\r\ny\r\n", &sink);
    try std.testing.expectEqualStrings("|69.8\n|= x\n|x\n|1\n|y\n", sink.slice());
}

test "a long line becomes several" {
    var reader: Reader = .{};
    var sink: TestSink = .{};
    // Cut after whole rows, so that no row in the middle of a long line is short.
    const long: [4 * columns + 5]u8 = @splat('y');
    reader.feed(&long, &sink);
    reader.feed("\n", &sink);
    const full: [4 * columns]u8 = @splat('y');
    try std.testing.expectEqualStrings("|" ++ full ++ "\n|yyyyy\n", sink.slice());
}

/// Text made of `count` copies of `text`, for the tests.
fn repeated(comptime text: []const u8, comptime count: usize) [text.len * count]u8 {
    var result: [text.len * count]u8 = undefined;
    for (0..count) |index| @memcpy(result[index * text.len ..][0..text.len], text);
    return result;
}

test "a long line of wide characters becomes several, cut between characters, and Backspace takes a whole one" {
    var reader: Reader = .{};
    var sink: TestSink = .{};
    // 你 is three bytes, so 54 of them are one more than a line holds.
    for (0..max_text / 3 + 1) |_| reader.feed("\xe4\xbd\xa0", &sink);
    reader.feed("\n", &sink);
    const lines = std.mem.count(u8, sink.slice(), "\n");
    try std.testing.expectEqual(2, lines);
    try std.testing.expect(std.unicode.utf8ValidateSlice(sink.slice()));
    var after: TestSink = .{};
    reader.feed("a\xe4\xbd\xa0\x08b\n", &after);
    try std.testing.expectEqualStrings("|ab\n", after.slice());
}

// Too large for the stack.
var test_transcript: Transcript = .{};

test "the transcript keeps the newest lines" {
    const transcript = &test_transcript;
    transcript.* = .{};
    transcript.add(.entry, "first");
    const long: [4 * columns + 5]u8 = @splat('x');
    transcript.add(.output, &long);
    try std.testing.expectEqual(3, transcript.count);
    try std.testing.expectEqual(5, transcript.get(2).len);
    for (0..max_lines) |_| transcript.add(.output, "out");
    try std.testing.expectEqual(max_lines, transcript.count);
    transcript.add(.entry, "last");
    try std.testing.expectEqual(max_lines, transcript.count);
    try std.testing.expectEqualStrings("last", transcript.get(max_lines - 1).slice());
    try std.testing.expectEqual(max_lines + 4, transcript.added);
    // A long line of wide characters is cut between them, after whole rows.
    const wide = comptime repeated("\xe4\xbd\xa0", max_text / 3 + 1);
    transcript.add(.output, &wide);
    try std.testing.expectEqual(2 * (columns - 1), kit.cells(transcript.get(max_lines - 2).slice()));
    try std.testing.expect(std.unicode.utf8ValidateSlice(transcript.get(max_lines - 1).slice()));
    // Only the first line of a long entry has the prompt before it.
    transcript.add(.entry, &long);
    try std.testing.expectEqual(Kind.entry, transcript.get(max_lines - 2).kind);
    try std.testing.expectEqual(Kind.input, transcript.get(max_lines - 1).kind);
    transcript.clear();
    try std.testing.expectEqual(0, transcript.count);
}
