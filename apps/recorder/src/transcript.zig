//! Transcripts: sentences with the time where each starts. A speech-to-text program writes
//! timed segments; this file turns them into sentences and keeps them beside the recording.
//!
//! The file has one line for each sentence, in the form whisper.cpp prints its segments:
//!
//!     [00:00:03.000 --> 00:00:06.000]  Bring the spare battery.
//!
//! Lines in another form are skipped, so the program's other output does no harm.

const std = @import("std");

pub const max_sentences = 256;
pub const max_text = 16 * 1024;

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

fn isSentenceEnd(text: []const u8, at: usize) bool {
    const character = text[at];
    if (character != '.' and character != '?' and character != '!') return false;
    return at + 1 == text.len or text[at + 1] == ' ';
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

    pub fn sentenceText(self: *const Transcript, index: usize) []const u8 {
        const sentence = self.sentences[index];
        return self.text[sentence.offset..][0..sentence.len];
    }

    fn closeSentence(self: *Transcript, end_ms: u32) void {
        const from = self.open_from orelse return;
        self.open_from = null;
        const text = std.mem.trim(u8, self.text[from..self.text_len], " ");
        if (text.len == 0 or self.count == max_sentences) return;
        const offset = from + (std.mem.indexOf(u8, self.text[from..self.text_len], text) orelse 0);
        self.sentences[self.count] = .{ .start_ms = self.open_start_ms, .end_ms = @max(end_ms, self.open_start_ms), .offset = @intCast(offset), .len = @intCast(text.len) };
        self.count += 1;
    }

    /// Adds a segment. A sentence ends at ".", "?" or "!" before a space or the end. One that
    /// starts inside a segment starts at a time in proportion to where its text starts, since
    /// the program gives times only for whole segments.
    pub fn addSegment(self: *Transcript, segment: Segment) void {
        const text = segment.text;
        if (text.len == 0) return;
        const span: u64 = segment.end_ms - segment.start_ms;
        var at: usize = 0;
        while (at < text.len) {
            if (self.open_from == null) {
                while (at < text.len and text[at] == ' ') at += 1;
                if (at == text.len) break;
                self.open_from = self.text_len;
                self.open_start_ms = segment.start_ms + @as(u32, @intCast(span * at / text.len));
            } else if (self.text_len > 0 and self.text_len < max_text and at == 0) {
                // Text that goes on from the segment before.
                self.text[self.text_len] = ' ';
                self.text_len += 1;
            }
            var end = at;
            while (end < text.len and !isSentenceEnd(text, end)) end += 1;
            const stop = @min(end + 1, text.len);
            const room = max_text - self.text_len;
            const piece = text[at..stop][0..@min(stop - at, room)];
            @memcpy(self.text[self.text_len..][0..piece.len], piece);
            self.text_len += piece.len;
            if (end < text.len) self.closeSentence(segment.start_ms + @as(u32, @intCast(span * stop / text.len)));
            at = stop;
        }
        if (self.open_from != null and isSentenceEnd(text, text.len - 1)) self.closeSentence(segment.end_ms);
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
            const segment = parseSegment(line) orelse continue;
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

    /// Writes the file, one line for each sentence.
    pub fn format(self: *const Transcript, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.count) |index| {
            const sentence = self.sentences[index];
            var start: [12]u8 = undefined;
            var end: [12]u8 = undefined;
            try writer.print("[{s} --> {s}]  {s}\n", .{ writeTime(sentence.start_ms, &start), writeTime(sentence.end_ms, &end), self.sentenceText(index) });
        }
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
    const long: [1000]u8 = @splat('a');
    for (0..40) |index| transcript.addSegment(.{ .start_ms = @intCast(index * 1000), .end_ms = @intCast(index * 1000 + 1000), .text = &long });
    transcript.finish(40_000);
    try std.testing.expect(transcript.text_len <= max_text);
    try std.testing.expectEqual(1, transcript.count);
}
