//! The Pinyin dictionary: the words that a spelling can be, most common first.
//!
//! assets/pinyin/words.txt has one line for each spelling, sorted, so a binary search finds a
//! line without an index in memory. scripts/pinyin.ml makes it and describes the format.

const std = @import("std");

const words = @embedFile("assets/pinyin/words.txt");

/// A word that a spelling can be, and how many letters of the spelling it uses. A word can
/// use only the start, such as 你好 in "nihaoshijie"; the rest is spelled on.
pub const Candidate = struct {
    start: u32,
    length: u16,
    letters: u8,
    weight: u8,

    /// The word, in UTF-8.
    pub fn text(self: Candidate) []const u8 {
        return words[self.start..][0..self.length];
    }
};

/// A line of the dictionary: a spelling and its words.
const Line = struct {
    start: usize,
    end: usize,

    fn at(index: usize) Line {
        var start = index;
        while (start > 0 and words[start - 1] != '\n') start -= 1;
        const end = std.mem.indexOfScalarPos(u8, words, start, '\n') orelse words.len;
        return .{ .start = start, .end = end };
    }

    fn spelling(self: Line) []const u8 {
        const space = std.mem.indexOfScalarPos(u8, words, self.start, ' ') orelse self.end;
        return words[self.start..@min(space, self.end)];
    }

    /// Calls `found` with each word of the line, in order.
    fn each(self: Line, letters: u8, context: anytype, comptime found: fn (@TypeOf(context), Candidate) void) void {
        var index = self.start + self.spelling().len + 1;
        var start = index;
        while (index < self.end) : (index += 1) {
            if (!std.ascii.isDigit(words[index])) continue;
            found(context, .{ .start = @intCast(start), .length = @intCast(index - start), .letters = letters, .weight = words[index] - '0' });
            start = index + 1;
        }
    }
};

/// The first line whose spelling is `spelling` or comes after it.
fn lowerBound(spelling: []const u8) usize {
    var low: usize = 0;
    var high: usize = words.len;
    while (low < high) {
        const line = Line.at((low + high) / 2);
        if (std.mem.order(u8, line.spelling(), spelling) == .lt) low = line.end + 1 else high = line.start;
    }
    return low;
}

fn find(spelling: []const u8) ?Line {
    const start = lowerBound(spelling);
    if (start >= words.len) return null;
    const line = Line.at(start);
    return if (std.mem.eql(u8, line.spelling(), spelling)) line else null;
}

/// Candidates gathered into a buffer, up to its size.
const List = struct {
    buffer: []Candidate,
    count: usize = 0,

    fn add(self: *List, candidate: Candidate) void {
        if (self.count == self.buffer.len) return;
        self.buffer[self.count] = candidate;
        self.count += 1;
    }

    /// Keeps the heaviest, in order of weight, then of the dictionary.
    fn addByWeight(self: *List, candidate: Candidate) void {
        var index = self.count;
        while (index > 0 and self.buffer[index - 1].weight < candidate.weight) index -= 1;
        if (index == self.buffer.len) return;
        const last = @min(self.count, self.buffer.len - 1);
        std.mem.copyBackwards(Candidate, self.buffer[index + 1 .. last + 1], self.buffer[index..last]);
        self.buffer[index] = candidate;
        self.count = last + 1;
    }
};

/// Words that begin with an unfinished spelling, such as 世界 for "shij", at most this many.
const max_completions = 30;

/// Finds the candidates for a spelling of lowercase letters. First the words spelled exactly
/// so; when there are none, the words whose spelling starts with it. Then the words that use
/// only its start, longest first.
pub fn lookup(spelling: []const u8, buffer: []Candidate) []Candidate {
    var list: List = .{ .buffer = buffer };
    if (spelling.len == 0 or spelling.len > std.math.maxInt(u8)) return buffer[0..0];
    const letters: u8 = @intCast(spelling.len);
    if (find(spelling)) |line| {
        line.each(letters, &list, List.add);
    } else {
        var completions: List = .{ .buffer = buffer[0..@min(buffer.len, max_completions)] };
        var index = lowerBound(spelling);
        while (index < words.len) {
            const line = Line.at(index);
            if (!std.mem.startsWith(u8, line.spelling(), spelling)) break;
            line.each(letters, &completions, List.addByWeight);
            index = line.end + 1;
        }
        list.count = completions.count;
    }
    var length = spelling.len - 1;
    while (length > 0) : (length -= 1) {
        // No syllable starts with i, u or v, so the rest couldn't be spelled on.
        if (std.mem.indexOfScalar(u8, "iuv", spelling[length]) != null) continue;
        if (find(spelling[0..length])) |line| line.each(@intCast(length), &list, List.add);
    }
    return buffer[0..list.count];
}

fn texts(found: []const Candidate, buffer: *[8][]const u8) [][]const u8 {
    const count = @min(found.len, buffer.len);
    for (found[0..count], buffer[0..count]) |candidate, *text| text.* = candidate.text();
    return buffer[0..count];
}

test "a spelling finds its words, most common first" {
    var buffer: [64]Candidate = undefined;
    var shown: [8][]const u8 = undefined;
    const found = lookup("nihao", &buffer);
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", found[0].text()); // 你好
    try std.testing.expectEqual(5, found[0].letters);
    // Then the words for its start: 你 for "ni", leaving "hao". Not 嗯 for "n", since no
    // syllable starts with i.
    const all = texts(found, &shown);
    try std.testing.expectEqualStrings("\u{4f60}", all[1]);
    for (found) |candidate| if (candidate.letters < 5) try std.testing.expect(candidate.letters == 2);
}

test "an unfinished spelling finds the words that start with it" {
    var buffer: [64]Candidate = undefined;
    const found = lookup("zhongg", &buffer);
    try std.testing.expectEqualStrings("\u{4e2d}\u{56fd}", found[0].text()); // 中国
    for (found[1..], 0..) |candidate, index| {
        if (candidate.letters == 6) try std.testing.expect(candidate.weight <= found[index].weight);
    }
}

test "letters that spell nothing find nothing, and every line is sorted" {
    var buffer: [8]Candidate = undefined;
    try std.testing.expectEqual(0, lookup("vv", &buffer).len);
    try std.testing.expectEqual(0, lookup("", &buffer).len);
    try std.testing.expectEqual(8, lookup("shi", &buffer).len); // cut at the buffer's size
    var previous: []const u8 = "";
    var index: usize = 0;
    while (index < words.len) {
        const line = Line.at(index);
        try std.testing.expect(std.mem.order(u8, previous, line.spelling()) == .lt);
        for (line.spelling()) |letter| try std.testing.expect(letter >= 'a' and letter <= 'z');
        try std.testing.expect(std.unicode.utf8ValidateSlice(words[line.start..line.end]));
        previous = line.spelling();
        index = line.end + 1;
    }
}
