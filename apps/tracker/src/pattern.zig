//! The pattern: four parts of 16 steps, and the tempo. A step holds a note, a drum hit or a
//! rest. Also the pattern's text file, small enough to read and change by hand.
//!
//! The file has one line for the tempo and one for each part, with 16 steps each:
//!
//!     # Lines that start with # are comments.
//!     tempo 120
//!     lead E5    --    G5    ...
//!     echo --    E4    --    ...
//!     bass E3    --    E3    ...
//!     drum kick  --    hat   ...
//!
//! A note is a letter, an optional # for sharp or b for flat, and an octave: C4 is middle C,
//! A4 is 440 Hz. The drum part takes kick, snare, hat or tom. -- is a rest. A part that is
//! missing has rests only. The tempo is in beats per minute, from 40 to 240; a step is a
//! sixteenth note, so four steps make a beat.

const std = @import("std");

pub const steps = 16;
pub const lowest_note = 24; // C1
pub const highest_note = 96; // C7
pub const lowest_tempo = 40;
pub const highest_tempo = 240;
/// The largest file that is read.
pub const max_file_size = 4096;

pub const Drum = enum(u2) {
    kick,
    snare,
    hat,
    tom,

    pub fn label(self: Drum) []const u8 {
        return switch (self) {
            .kick => "Kick",
            .snare => "Snare",
            .hat => "Hat",
            .tom => "Tom",
        };
    }
};

pub const Cell = union(enum) {
    rest,
    /// A MIDI note number: 60 is C4, 69 is A4.
    note: u7,
    drum: Drum,
};

pub const Part = enum(u2) {
    lead,
    echo,
    bass,
    drum,

    pub fn label(self: Part) []const u8 {
        return switch (self) {
            .lead => "Lead",
            .echo => "Echo",
            .bass => "Bass",
            .drum => "Drum",
        };
    }

    /// The sound of the part, as the line below the grid shows it.
    pub fn sound(self: Part) []const u8 {
        return switch (self) {
            .lead => "Square 50%",
            .echo => "Square 25%",
            .bass => "Triangle",
            .drum => "Noise",
        };
    }

    /// What Enter adds to a part before anything was played on it.
    fn firstCell(self: Part) Cell {
        return switch (self) {
            .lead => .{ .note = 76 }, // E5
            .echo => .{ .note = 64 }, // E4
            .bass => .{ .note = 52 }, // E3
            .drum => .{ .drum = .kick },
        };
    }
};

pub const parts = std.enums.values(Part).len;

/// Writes a note such as C#4. Sharps only, as most trackers show them.
pub fn noteName(note: u7, buffer: *[4]u8) []const u8 {
    const names = [12][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    const octave = @as(i32, note / 12) - 1;
    return std.fmt.bufPrint(buffer, "{s}{d}", .{ names[note % 12], octave }) catch unreachable;
}

/// Reads a note such as E5, C#4 or Bb3. Null when it isn't one or is out of range.
pub fn parseNote(text: []const u8) ?u7 {
    if (text.len < 2) return null;
    const semitones = [7]i32{ 9, 11, 0, 2, 4, 5, 7 }; // A to G
    const letter = std.ascii.toUpper(text[0]);
    if (letter < 'A' or letter > 'G') return null;
    var semitone = semitones[letter - 'A'];
    var rest = text[1..];
    if (rest[0] == '#') {
        semitone += 1;
        rest = rest[1..];
    } else if (rest[0] == 'b') {
        semitone -= 1;
        rest = rest[1..];
    }
    if (rest.len == 0 or !std.ascii.isDigit(rest[0])) return null;
    // A u8, so that a number of any length in a broken file can't overflow below.
    const octave = std.fmt.parseInt(u8, rest, 10) catch return null;
    const note = (@as(i32, octave) + 1) * 12 + semitone;
    if (note < lowest_note or note > highest_note) return null;
    return @intCast(note);
}

fn parseCell(part: Part, word: []const u8) !Cell {
    if (std.mem.eql(u8, word, "--")) return .rest;
    if (part == .drum) return .{ .drum = std.meta.stringToEnum(Drum, word) orelse return error.UnknownDrum };
    return .{ .note = parseNote(word) orelse return error.InvalidNote };
}

pub const Pattern = struct {
    tempo: u16 = 120,
    cells: [parts][steps]Cell = @splat(@splat(.rest)),

    pub fn at(self: *const Pattern, part: Part, step: usize) Cell {
        return self.cells[@backingInt(part)][step];
    }

    pub fn set(self: *Pattern, part: Part, step: usize, cell: Cell) void {
        self.cells[@backingInt(part)][step] = cell;
    }

    /// Changes a note by semitones, within the range, or picks the next or previous drum.
    /// A rest stays a rest.
    pub fn shift(self: *Pattern, part: Part, step: usize, by: i32) void {
        switch (self.at(part, step)) {
            .rest => {},
            .note => |note| self.set(part, step, .{ .note = @intCast(std.math.clamp(@as(i32, note) + by, lowest_note, highest_note)) }),
            .drum => |drum| {
                const count: i32 = std.enums.values(Drum).len;
                const next = @mod(@as(i32, @backingInt(drum)) + by, count);
                self.set(part, step, .{ .drum = @fromBackingInt(@intCast(next)) });
            },
        }
    }

    /// Whether every part rests on every step.
    pub fn isEmpty(self: *const Pattern) bool {
        for (self.cells) |row| for (row) |cell| if (cell != .rest) return false;
        return true;
    }

    fn write(self: *const Pattern, writer: *std.Io.Writer) !void {
        try writer.writeAll("# A pattern of the Qubix tracker: the tempo, then four parts of 16 steps.\n");
        try writer.writeAll("# A step is a note such as E5 or C#4, a drum (kick, snare, hat, tom), or -- to rest.\n");
        try writer.print("tempo {d}\n", .{self.tempo});
        for (self.cells, 0..) |row, index| {
            const part: Part = @fromBackingInt(@intCast(index));
            try writer.print("{s:<4}", .{@tagName(part)});
            for (row, 0..) |cell, step| {
                var buffer: [4]u8 = undefined;
                const text = switch (cell) {
                    .rest => "--",
                    .note => |note| noteName(note, &buffer),
                    .drum => |drum| @tagName(drum),
                };
                // Columns of six, without spaces at the end of the line.
                if (step + 1 < steps) try writer.print(" {s:<5}", .{text}) else try writer.print(" {s}", .{text});
            }
            try writer.writeAll("\n");
        }
    }

    /// Writes the file. The buffer must hold max_file_size bytes.
    pub fn format(self: *const Pattern, buffer: []u8) []const u8 {
        var writer: std.Io.Writer = .fixed(buffer);
        self.write(&writer) catch unreachable;
        return writer.buffered();
    }

    /// Reads a file. On an error, the line number says which line is wrong.
    pub fn parse(text: []const u8, line: *usize) !Pattern {
        var pattern: Pattern = .{};
        var lines = std.mem.splitScalar(u8, text, '\n');
        line.* = 0;
        while (lines.next()) |raw| {
            line.* += 1;
            const trimmed = std.mem.trim(u8, raw, " \t\r");
            if (trimmed.len == 0 or trimmed[0] == '#') continue;
            var words = std.mem.tokenizeAny(u8, trimmed, " \t");
            const name = words.next().?;
            if (std.mem.eql(u8, name, "tempo")) {
                const value = std.fmt.parseInt(u16, words.next() orelse return error.InvalidTempo, 10) catch return error.InvalidTempo;
                if (value < lowest_tempo or value > highest_tempo) return error.InvalidTempo;
                if (words.next() != null) return error.InvalidTempo;
                pattern.tempo = value;
                continue;
            }
            const part = std.meta.stringToEnum(Part, name) orelse return error.UnknownLine;
            var step: usize = 0;
            while (words.next()) |word| : (step += 1) {
                if (step == steps) return error.TooManySteps;
                pattern.set(part, step, try parseCell(part, word));
            }
            if (step != steps) return error.TooFewSteps;
        }
        line.* = 0;
        return pattern;
    }
};

/// What Enter adds to a part: the note or drum it last had, so that a tune is quick to extend.
pub const Memory = struct {
    cells: [parts]Cell = .{ Part.lead.firstCell(), Part.echo.firstCell(), Part.bass.firstCell(), Part.drum.firstCell() },

    pub fn remember(self: *Memory, part: Part, cell: Cell) void {
        if (cell != .rest) self.cells[@backingInt(part)] = cell;
    }

    pub fn recall(self: *const Memory, part: Part) Cell {
        return self.cells[@backingInt(part)];
    }
};

/// The pattern that comes with the app: the one in the design's picture.
pub const sample_text = @embedFile("sample.txt");

/// Read when the app is built, so a mistake in the sample can't get further.
const sample_pattern: Pattern = read: {
    @setEvalBranchQuota(100_000);
    var line: usize = 0;
    break :read Pattern.parse(sample_text, &line) catch unreachable;
};

pub fn sample() Pattern {
    return sample_pattern;
}

test "notes are named and read back" {
    var buffer: [4]u8 = undefined;
    try std.testing.expectEqualStrings("C4", noteName(60, &buffer));
    try std.testing.expectEqualStrings("A4", noteName(69, &buffer));
    try std.testing.expectEqualStrings("C#1", noteName(25, &buffer));
    try std.testing.expectEqual(69, parseNote("A4"));
    try std.testing.expectEqual(70, parseNote("Bb4"));
    try std.testing.expectEqual(70, parseNote("A#4"));
    try std.testing.expectEqual(76, parseNote("e5"));
    for ([_][]const u8{ "", "H4", "C", "C#", "C9", "B0", "C-1", " 4", "Cx4", "C#+4", "C255", "C999999999", "C99999999999999999999" }) |text| try std.testing.expectEqual(null, parseNote(text));
    for (lowest_note..highest_note + 1) |note| try std.testing.expectEqual(@as(?u7, @intCast(note)), parseNote(noteName(@intCast(note), &buffer)));
}

test "a note moves by semitones within the range, and a drum cycles" {
    var pattern: Pattern = .{};
    pattern.set(.lead, 0, .{ .note = 76 });
    pattern.shift(.lead, 0, 3);
    try std.testing.expectEqual(Cell{ .note = 79 }, pattern.at(.lead, 0)); // E5 to G5, as in the design
    pattern.shift(.lead, 0, 100);
    try std.testing.expectEqual(Cell{ .note = highest_note }, pattern.at(.lead, 0));
    pattern.shift(.lead, 0, -200);
    try std.testing.expectEqual(Cell{ .note = lowest_note }, pattern.at(.lead, 0));
    pattern.set(.drum, 5, .{ .drum = .kick });
    pattern.shift(.drum, 5, -1);
    try std.testing.expectEqual(Cell{ .drum = .tom }, pattern.at(.drum, 5));
    pattern.shift(.drum, 5, 1);
    try std.testing.expectEqual(Cell{ .drum = .kick }, pattern.at(.drum, 5));
    pattern.shift(.bass, 3, 1);
    try std.testing.expectEqual(Cell.rest, pattern.at(.bass, 3));
}

test "the memory gives back the last note of each part" {
    var memory: Memory = .{};
    try std.testing.expectEqual(Cell{ .note = 76 }, memory.recall(.lead));
    memory.remember(.bass, .{ .note = 40 });
    memory.remember(.bass, .rest);
    try std.testing.expectEqual(Cell{ .note = 40 }, memory.recall(.bass));
    try std.testing.expectEqual(Cell{ .drum = .kick }, memory.recall(.drum));
}

test "a pattern is written and read back the same" {
    var buffer: [max_file_size]u8 = undefined;
    const original = sample();
    try std.testing.expect(!original.isEmpty());
    try std.testing.expectEqual(Cell{ .note = 76 }, original.at(.lead, 0));
    try std.testing.expectEqual(Cell.rest, original.at(.drum, 5)); // where the design adds a hit
    const text = original.format(&buffer);
    var line: usize = undefined;
    try std.testing.expectEqualDeep(original, try Pattern.parse(text, &line));
    try std.testing.expect(std.mem.indexOf(u8, text, " \n") == null);
    try std.testing.expectEqualStrings(sample_text[std.mem.indexOf(u8, sample_text, "tempo").?..], text[std.mem.indexOf(u8, text, "tempo").?..]);

    // Every kind of cell, at the ends of the ranges.
    var full: Pattern = .{ .tempo = highest_tempo };
    for (0..steps) |step| {
        full.set(.lead, step, .{ .note = @intCast(lowest_note + step) });
        full.set(.echo, step, .{ .note = @intCast(highest_note - step) });
        full.set(.bass, step, .{ .note = @intCast(lowest_note + 12 + step) });
        full.set(.drum, step, .{ .drum = @fromBackingInt(@intCast(step % 4)) });
    }
    try std.testing.expectEqualDeep(full, try Pattern.parse(full.format(&buffer), &line));
}

test "a broken file says which line is wrong" {
    var line: usize = undefined;
    try std.testing.expectError(error.InvalidTempo, Pattern.parse("tempo 400\n", &line));
    try std.testing.expectEqual(1, line);
    try std.testing.expectError(error.TooFewSteps, Pattern.parse("# hi\n\nlead E5 --\n", &line));
    try std.testing.expectEqual(3, line);
    const sixteen_rests = "-- -- -- -- -- -- -- -- -- -- -- -- -- -- -- --";
    try std.testing.expectError(error.TooManySteps, Pattern.parse("lead " ++ sixteen_rests ++ " --\n", &line));
    try std.testing.expectError(error.UnknownDrum, Pattern.parse("drum E5" ++ sixteen_rests[2..] ++ "\n", &line));
    try std.testing.expectError(error.InvalidNote, Pattern.parse("bass kick" ++ sixteen_rests[2..] ++ "\n", &line));
    try std.testing.expectError(error.UnknownLine, Pattern.parse("piano C4\n", &line));
    // Missing parts rest, and Windows line ends are fine.
    const empty = try Pattern.parse("tempo 90\r\n", &line);
    try std.testing.expect(empty.isEmpty());
    try std.testing.expectEqual(90, empty.tempo);
}
