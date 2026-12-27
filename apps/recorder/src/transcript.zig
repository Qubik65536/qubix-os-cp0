//! Transcripts: sentences with the time where each starts. A speech-to-text program writes
//! timed segments; this file turns them into sentences and keeps them beside the recording.
//!
//! The file has one line for each sentence, in the form whisper.cpp prints its segments:
//!
//!     [00:00:03.000 --> 00:00:06.000]  Bring the spare battery.
//!
//! Lines in another form are skipped, so the program's other output does no harm. A transcript
//! that was stopped ends with a line that says how far it goes, and is continued from there:
//!
//!     [Unfinished] The text goes up to 00:05:00.000.

const std = @import("std");
const kit = @import("kit");
const utf8 = kit.utf8;

/// 30 minutes of fast speech: 200 words a minute are about 36 KB.
pub const max_sentences = 1024;
pub const max_text = 48 * 1024;
const unfinished_mark = "[Unfinished]";
/// The longest text file that Recorder reads, and so also the longest that it writes. It has room for a
/// whole transcript, with the times of each sentence and the mark at the end, and for as much again of
/// what the user adds.
pub const max_file = 2 * (max_text + max_sentences * 40 + 128);
/// What a line of the file has beside its sentence, and the line of the mark.
const times_size = "[00:00:00.000 --> 00:00:00.000]  \n".len;
const mark_size = unfinished_mark.len + " The text goes up to 00:00:00.000.\n".len;
/// Speech without a full stop ends its sentence at the next space from here on, and in any case
/// where it has the longest length, so that the screen can show all of a sentence.
const long_sentence = 120;
const longest_sentence = 160;

pub const Sentence = struct {
    start_ms: u32,
    end_ms: u32,
    /// Where its text is in the transcript's text.
    offset: u16,
    len: u16,
};

/// A timed piece of text, as the program writes it. Not always a whole sentence.
pub const Segment = struct {
    start_ms: u32,
    end_ms: u32,
    text: []const u8,
};

/// Reads "hh:mm:ss.mmm" or "hh:mm:ss,mmm".
fn parseTime(text: []const u8) ?u32 {
    if (text.len != 12 or text[2] != ':' or text[5] != ':' or (text[8] != '.' and text[8] != ',')) return null;
    const hours = std.fmt.parseInt(u32, text[0..2], 10) catch return null;
    const minutes = std.fmt.parseInt(u32, text[3..5], 10) catch return null;
    const seconds = std.fmt.parseInt(u32, text[6..8], 10) catch return null;
    const ms = std.fmt.parseInt(u32, text[9..12], 10) catch return null;
    if (minutes > 59 or seconds > 59) return null;
    return ((hours * 60 + minutes) * 60 + seconds) * 1000 + ms;
}

/// One line of the program's output, or null when it is not a timed segment.
pub fn parseSegment(line: []const u8) ?Segment {
    const trimmed = std.mem.trim(u8, line, " \t\r");
    if (trimmed.len < 31 or trimmed[0] != '[' or !std.mem.eql(u8, trimmed[13..18], " --> ") or trimmed[30] != ']') return null;
    const start = parseTime(trimmed[1..13]) orelse return null;
    const end = parseTime(trimmed[18..30]) orelse return null;
    return .{ .start_ms = start, .end_ms = @max(start, end), .text = std.mem.trim(u8, trimmed[31..], " \t") };
}

/// Whether a line of the program is one that takes nothing from the text: an empty one, or a remark
/// such as "main: processing", which starts with a word and a colon.
pub fn isRemark(line: []const u8) bool {
    const trimmed = std.mem.trim(u8, line, " \t\r");
    if (trimmed.len == 0) return true;
    const end = std.mem.indexOfNone(u8, trimmed, "abcdefghijklmnopqrstuvwxyz0123456789_") orelse return false;
    return trimmed[end] == ':' and std.ascii.isLower(trimmed[0]);
}

/// How far an unfinished transcript goes, from its last line. Null for any other line.
fn parseUnfinished(line: []const u8) ?u32 {
    const trimmed = std.mem.trim(u8, line, " \t\r.");
    if (!std.mem.startsWith(u8, trimmed, unfinished_mark) or trimmed.len < unfinished_mark.len + 12) return null;
    return parseTime(trimmed[trimmed.len - 12 ..]);
}

/// Copies the text of a file without the line that says how far it goes, so that more can follow.
/// Every other line stays as it is, also what the user wrote between the sentences. The buffer has
/// room for one byte more than the text.
pub fn withoutMark(text: []const u8, buffer: []u8) []const u8 {
    var length: usize = 0;
    var rest = text;
    while (rest.len > 0) {
        const end = if (std.mem.indexOfScalar(u8, rest, '\n')) |at| at + 1 else rest.len;
        const line = rest[0..end];
        rest = rest[end..];
        if (parseUnfinished(std.mem.trimEnd(u8, line, "\n")) != null) continue;
        @memcpy(buffer[length..][0..line.len], line);
        length += line.len;
    }
    if (length > 0 and buffer[length - 1] != '\n') {
        buffer[length] = '\n';
        length += 1;
    }
    return buffer[0..length];
}

/// Whether a file's text is a transcript: one of its lines has times. An empty one is that of a
/// recording without speech. Anything else is a text of the user, which must not be replaced.
pub fn isTranscript(text: []const u8) bool {
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    var is_empty = true;
    while (lines.next()) |line| {
        if (parseSegment(line) != null or parseUnfinished(line) != null) return true;
        is_empty = false;
    }
    return is_empty;
}

/// Whether a segment only says that nobody speaks, as whisper.cpp writes it.
fn saysNothing(text: []const u8) bool {
    if (text.len == 0) return true;
    if (text[0] != '[' and text[0] != '(') return false;
    const inner = std.mem.trim(u8, text, "[]() ");
    for ([_][]const u8{ "BLANK_AUDIO", "BLANK AUDIO", "SILENCE" }) |name| if (std.ascii.eqlIgnoreCase(inner, name)) return true;
    return false;
}

/// Characters of Chinese and Japanese, which have no spaces between words.
fn isWide(code: u21) bool {
    return code >= 0x2E80 and code != utf8.replacement;
}

/// The full stops of Chinese and Japanese end a sentence without a space.
fn isWideStop(code: u21) bool {
    return code == '。' or code == '？' or code == '！';
}

/// Where the sentence that goes on at `from` ends, or null when it goes on past the segment. It
/// has `before` bytes from the segments before.
fn sentenceStop(text: []const u8, from: usize, before: usize) ?usize {
    var at = from;
    while (at < text.len) {
        const character = utf8.decode(text, at);
        at += character.length;
        if (isWideStop(character.code)) return at;
        const at_gap = at == text.len or text[at] == ' ';
        if (at_gap and (character.code == '.' or character.code == '?' or character.code == '!')) return at;
        if (before + at - from < long_sentence) continue;
        if (at_gap or before + at - from >= longest_sentence) return at;
        // A full stop right after it still belongs to it.
        if (isWide(character.code) and !isWideStop(utf8.decode(text, at).code)) return at;
    }
    return null;
}

/// Formats milliseconds as "hh:mm:ss.mmm".
fn writeTime(ms: u32, buffer: *[12]u8) []const u8 {
    const seconds = ms / 1000;
    return std.fmt.bufPrint(buffer, "{d:0>2}:{d:0>2}:{d:0>2}.{d:0>3}", .{ seconds / 3600, seconds / 60 % 60, seconds % 60, ms % 1000 }) catch unreachable;
}

pub const Transcript = struct {
    sentences: [max_sentences]Sentence = undefined,
    count: usize = 0,
    text: [max_text]u8 = undefined,
    text_len: usize = 0,
    /// A sentence still open at the end of the last segment, and where it started.
    open_from: ?usize = null,
    open_start_ms: u32 = 0,
    /// The text goes only up to here, as it was stopped. Null when it is whole.
    unfinished_ms: ?u32 = null,
    /// There was more text than fits.
    is_full: bool = false,

    pub fn sentenceText(self: *const Transcript, index: usize) []const u8 {
        const sentence = self.sentences[index];
        return self.text[sentence.offset..][0..sentence.len];
    }

    fn closeSentence(self: *Transcript, end_ms: u32) void {
        const from = self.open_from orelse return;
        self.open_from = null;
        const text = std.mem.trim(u8, self.text[from..self.text_len], " ");
        if (text.len == 0) return;
        if (self.count == max_sentences) {
            self.is_full = true;
            return;
        }
        const offset = from + (std.mem.indexOf(u8, self.text[from..self.text_len], text) orelse 0);
        self.sentences[self.count] = .{ .start_ms = self.open_start_ms, .end_ms = @max(end_ms, self.open_start_ms), .offset = @intCast(offset), .len = @intCast(text.len) };
        self.count += 1;
    }

    /// Whether the text so far ends with a character that takes no space after it.
    fn endsWide(self: *const Transcript) bool {
        const text = self.text[0..self.text_len];
        return isWide(utf8.decode(text, utf8.previous(text, text.len)).code);
    }

    /// Adds a segment. A sentence ends at ".", "?" or "!" before a space or the end. One that
    /// starts inside a segment starts at a time in proportion to where its text starts, since
    /// the program gives times only for whole segments.
    pub fn addSegment(self: *Transcript, segment: Segment) void {
        const text = segment.text;
        if (saysNothing(text)) return;
        const span: u64 = segment.end_ms - segment.start_ms;
        var at: usize = 0;
        while (at < text.len) {
            if (self.open_from == null) {
                while (at < text.len and text[at] == ' ') at += 1;
                if (at == text.len) break;
                self.open_from = self.text_len;
                self.open_start_ms = segment.start_ms + @as(u32, @intCast(span * at / text.len));
            } else if (self.text_len > 0 and self.text_len < max_text and at == 0 and !self.endsWide()) {
                // Text that goes on from the segment before.
                self.text[self.text_len] = ' ';
                self.text_len += 1;
            }
            const stop = sentenceStop(text, at, self.text_len - self.open_from.?);
            const end = stop orelse text.len;
            const piece = utf8.cut(text[at..end], max_text - self.text_len);
            @memcpy(self.text[self.text_len..][0..piece.len], piece);
            self.text_len += piece.len;
            if (piece.len < end - at) {
                // It stays open, so that it can be told from a whole one.
                self.is_full = true;
                return;
            }
            if (stop) |place| self.closeSentence(segment.start_ms + @as(u32, @intCast(span * place / text.len)));
            at = end;
        }
    }

    /// Ends a sentence that the last segment left open.
    pub fn finish(self: *Transcript, end_ms: u32) void {
        self.closeSentence(end_ms);
    }

    /// Reads a transcript: the program's output, or a file that this one wrote.
    pub fn parse(self: *Transcript, text: []const u8) void {
        self.* = .{};
        var last_end: u32 = 0;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| {
            const segment = parseSegment(line) orelse {
                if (parseUnfinished(line)) |ms| self.unfinished_ms = ms;
                continue;
            };
            self.addSegment(segment);
            last_end = segment.end_ms;
        }
        self.finish(last_end);
    }

    /// The sentence that is being said at this time: the last one that starts at or before it.
    pub fn sentenceAt(self: *const Transcript, ms: u64) ?usize {
        var found: ?usize = null;
        for (self.sentences[0..self.count], 0..) |sentence, index| {
            if (sentence.start_ms <= ms) found = index;
        }
        return found;
    }

    /// Writes the file, one line for each sentence, and how far an unfinished one goes.
    pub fn format(self: *const Transcript, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        return self.formatFrom(0, writer);
    }

    /// The same from a sentence on, to go after the lines that are in the file already.
    pub fn formatFrom(self: *const Transcript, first: usize, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (first..self.count) |index| {
            const sentence = self.sentences[index];
            var start: [12]u8 = undefined;
            var end: [12]u8 = undefined;
            try writer.print("[{s} --> {s}]  {s}\n", .{ writeTime(sentence.start_ms, &start), writeTime(sentence.end_ms, &end), self.sentenceText(index) });
        }
        var goes_to: [12]u8 = undefined;
        if (self.unfinished_ms) |ms| try writer.print(unfinished_mark ++ " The text goes up to {s}.\n", .{writeTime(ms, &goes_to)});
    }

    /// The most bytes that `formatFrom` writes, now and after the open sentence has ended.
    pub fn sizeFrom(self: *const Transcript, first: usize) usize {
        var size: usize = mark_size;
        for (self.sentences[first..self.count]) |sentence| size += times_size + sentence.len;
        if (self.open_from) |from| size += times_size + self.text_len - from;
        return size;
    }

    /// Writes only the text, one sentence on each line, as for the clipboard.
    pub fn formatPlain(self: *const Transcript, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.count) |index| try writer.print("{s}\n", .{self.sentenceText(index)});
    }
};

/// A transcript of the design's packing list, for tests and documentation pictures.
pub const sample = @embedFile("packing-list.txt");

var test_transcript: Transcript = .{};
var test_copy: Transcript = .{};

test "times are read in both forms, and other lines are skipped" {
    const segment = parseSegment("[00:01:02.500 --> 00:01:04.000]   Hello there.").?;
    try std.testing.expectEqual(62_500, segment.start_ms);
    try std.testing.expectEqual(64_000, segment.end_ms);
    try std.testing.expectEqualStrings("Hello there.", segment.text);
    try std.testing.expectEqual(1_000, parseSegment("[00:00:01,000 --> 00:00:02,000] x").?.start_ms);
    for ([_][]const u8{ "", " \t", "whisper_init: loading model", "main: processing 1 file" }) |line| try std.testing.expect(isRemark(line));
    for ([_][]const u8{ "[00:00:02.000 --> 00", ":04.000]  Two.", "And two words: here.", "Note: a colon", "words" }) |line| try std.testing.expect(!isRemark(line));
    for ([_][]const u8{ "", "whisper_init: loading model", "[00:00:01.000 -> 00:00:02.000] x", "[00:61:00.000 --> 00:62:00.000] x" }) |line| {
        try std.testing.expectEqual(null, parseSegment(line));
    }
}

test "the sample has the three sentences of the design" {
    const transcript = &test_transcript;
    transcript.parse(sample);
    try std.testing.expectEqual(3, transcript.count);
    try std.testing.expectEqualStrings("Pack the camera.", transcript.sentenceText(0));
    try std.testing.expectEqualStrings("Bring the spare battery.", transcript.sentenceText(1));
    try std.testing.expectEqual(3000, transcript.sentences[1].start_ms);
    try std.testing.expectEqual(6000, transcript.sentences[2].start_ms);
    try std.testing.expectEqual(1, transcript.sentenceAt(4500).?);
    try std.testing.expectEqual(0, transcript.sentenceAt(0).?);
}

test "sentences inside a segment start in proportion, and one may span two segments" {
    const transcript = &test_transcript;
    // 40 characters in 4 s: the second sentence starts 21 characters in, 2.1 s later.
    transcript.parse(
        \\[00:00:10.000 --> 00:00:14.000]  Pack the camera now. Bring the batteries
        \\[00:00:14.000 --> 00:00:16.000]  and the charger. Check it?
        \\[00:00:16.000 --> 00:00:17.000]  Done
    );
    try std.testing.expectEqual(4, transcript.count);
    try std.testing.expectEqualStrings("Pack the camera now.", transcript.sentenceText(0));
    try std.testing.expectEqualStrings("Bring the batteries and the charger.", transcript.sentenceText(1));
    try std.testing.expectEqualStrings("Check it?", transcript.sentenceText(2));
    try std.testing.expectEqualStrings("Done", transcript.sentenceText(3));
    try std.testing.expectEqual(10_000, transcript.sentences[0].start_ms);
    try std.testing.expectEqual(12_100, transcript.sentences[1].start_ms);
    try std.testing.expect(transcript.sentences[2].start_ms > 14_000 and transcript.sentences[2].start_ms < 16_000);
    try std.testing.expectEqual(16_000, transcript.sentences[3].start_ms);
    try std.testing.expectEqual(17_000, transcript.sentences[3].end_ms);
}

test "a transcript that is written reads back the same" {
    const transcript = &test_transcript;
    transcript.parse(
        \\[00:00:00.000 --> 00:00:05.000]  One. Two, three! Four?
        \\[00:00:05.000 --> 00:00:09.500]  Five
    );
    var buffer: [1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try transcript.format(&writer);
    test_copy.parse(writer.buffered());
    try std.testing.expectEqual(transcript.count, test_copy.count);
    for (0..transcript.count) |index| {
        try std.testing.expectEqualStrings(transcript.sentenceText(index), test_copy.sentenceText(index));
        try std.testing.expectEqual(transcript.sentences[index].start_ms, test_copy.sentences[index].start_ms);
    }
}

test "no speech gives no sentences, and too much text is cut, not overrun" {
    const transcript = &test_transcript;
    transcript.parse("");
    try std.testing.expectEqual(0, transcript.count);
    try std.testing.expectEqual(null, transcript.sentenceAt(0));
    transcript.* = .{};
    try std.testing.expect(!transcript.is_full);
    const long: [1000]u8 = @splat('a');
    for (0..60) |index| transcript.addSegment(.{ .start_ms = @intCast(index * 1000), .end_ms = @intCast(index * 1000 + 1000), .text = &long });
    transcript.finish(60_000);
    try std.testing.expect(transcript.text_len <= max_text);
    try std.testing.expect(transcript.is_full);
    // The most sentences.
    transcript.* = .{};
    for (0..max_sentences + 1) |_| transcript.addSegment(.{ .start_ms = 0, .end_ms = 1, .text = "Yes." });
    try std.testing.expectEqual(max_sentences, transcript.count);
    try std.testing.expect(transcript.is_full);
}

test "what whisper.cpp writes about silence is no text" {
    const transcript = &test_transcript;
    transcript.parse(
        \\[00:00:00.000 --> 00:00:10.000]   [BLANK_AUDIO]
        \\[00:00:10.000 --> 00:00:12.000]  (silence)
        \\[00:00:12.000 --> 00:00:14.000]  [ Silence ]
        \\[00:00:14.000 --> 00:00:16.000]  [Music]
        \\[00:00:16.000 --> 00:00:18.000]  Silence.
    );
    try std.testing.expectEqual(1, transcript.count);
    try std.testing.expectEqualStrings("[Music] Silence.", transcript.sentenceText(0));
}

test "Chinese sentences end at their own full stops, and segments join without a space" {
    const transcript = &test_transcript;
    transcript.parse(
        \\[00:00:00.000 --> 00:00:04.000]  带上相机。带上备用
        \\[00:00:04.000 --> 00:00:06.000]  电池！好
    );
    try std.testing.expectEqual(3, transcript.count);
    try std.testing.expectEqualStrings("带上相机。", transcript.sentenceText(0));
    try std.testing.expectEqualStrings("带上备用电池！", transcript.sentenceText(1));
    try std.testing.expectEqualStrings("好", transcript.sentenceText(2));
}

test "speech without a full stop is split where it gets long, the same each time it is read" {
    const transcript = &test_transcript;
    transcript.* = .{};
    for (0..20) |index| transcript.addSegment(.{ .start_ms = @intCast(index * 2000), .end_ms = @intCast(index * 2000 + 2000), .text = "and then we went on along the river" });
    for (0..10) |index| transcript.addSegment(.{ .start_ms = @intCast(40_000 + index * 2000), .end_ms = @intCast(42_000 + index * 2000), .text = "然后我们沿着河继续走然后我们沿着河继续走" });
    transcript.finish(60_000);
    try std.testing.expect(transcript.count >= 6);
    for (0..transcript.count) |index| {
        const text = transcript.sentenceText(index);
        try std.testing.expect(text.len <= longest_sentence + 3);
        try std.testing.expect(std.unicode.utf8ValidateSlice(text));
        if (index > 0) try std.testing.expect(transcript.sentences[index].start_ms >= transcript.sentences[index - 1].start_ms);
    }
    var buffer: [4096]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try transcript.format(&writer);
    test_copy.parse(writer.buffered());
    try std.testing.expectEqual(transcript.count, test_copy.count);
    for (0..transcript.count) |index| try std.testing.expectEqualStrings(transcript.sentenceText(index), test_copy.sentenceText(index));
}

test "an unfinished transcript says how far it goes, and a text of the user is told apart" {
    const transcript = &test_transcript;
    transcript.parse(sample);
    try std.testing.expectEqual(null, transcript.unfinished_ms);
    transcript.unfinished_ms = 300_000;
    var buffer: [1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try transcript.format(&writer);
    try std.testing.expect(std.mem.endsWith(u8, writer.buffered(), "\n[Unfinished] The text goes up to 00:05:00.000.\n"));
    test_copy.parse(writer.buffered());
    try std.testing.expectEqual(3, test_copy.count);
    try std.testing.expectEqual(300_000, test_copy.unfinished_ms.?);
    try std.testing.expect(isTranscript(writer.buffered()));
    try std.testing.expect(isTranscript("") and isTranscript("\n"));
    try std.testing.expect(isTranscript("[Unfinished] The text goes up to 00:05:00.000.\n"));
    try std.testing.expect(isTranscript("A title of the user\n[00:00:00.000 --> 00:00:01.000]  Hello."));
    try std.testing.expect(!isTranscript("Notes of the meeting\nThey start at 00:00:01.000.\n"));
    writer = .fixed(&buffer);
    try transcript.formatPlain(&writer);
    try std.testing.expectEqualStrings("Pack the camera.\nBring the spare battery.\nCheck the memory card.\n", writer.buffered());
}

test "the size of a file is known before it is written" {
    const transcript = &test_transcript;
    transcript.parse(sample);
    transcript.unfinished_ms = 9000;
    var buffer: [1024]u8 = undefined;
    for (0..transcript.count + 1) |first| {
        var writer: std.Io.Writer = .fixed(&buffer);
        try transcript.formatFrom(first, &writer);
        try std.testing.expectEqual(writer.end, transcript.sizeFrom(first));
    }
    // A sentence that is still open counts too.
    transcript.addSegment(.{ .start_ms = 9000, .end_ms = 10_000, .text = "And then" });
    const size = transcript.sizeFrom(0);
    transcript.finish(10_000);
    var writer: std.Io.Writer = .fixed(&buffer);
    try transcript.format(&writer);
    try std.testing.expect(writer.end <= size);
}

test "a file goes on without its mark, and with every line of the user" {
    var buffer: [256]u8 = undefined;
    const text = "At the river\r\n[00:00:00.000 --> 00:00:02.000]  One.\nLoud here.\n[Unfinished] The text goes up to 00:00:02.000.\nAsk Ada";
    try std.testing.expectEqualStrings("At the river\r\n[00:00:00.000 --> 00:00:02.000]  One.\nLoud here.\nAsk Ada\n", withoutMark(text, &buffer));
    try std.testing.expectEqualStrings("", withoutMark("[Unfinished] The text goes up to 00:00:02.000.", &buffer));
}
