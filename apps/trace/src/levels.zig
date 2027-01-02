//! Levels: the tiers of difficulty, the code that names a board, the numbers that a board is made from, and what the
//! game keeps between two runs. Trace and Bank Shot have the same file.

const std = @import("std");
const kit = @import("kit");

pub const Tier = enum {
    /// The one board made by hand.
    classic,
    easy,
    normal,
    hard,
    expert,

    pub const count = std.enums.values(Tier).len;
    /// The tiers with a generator.
    pub const generated = [_]Tier{ .easy, .normal, .hard, .expert };

    pub fn name(self: Tier) []const u8 {
        return switch (self) {
            .classic => "Classic",
            .easy => "Easy",
            .normal => "Normal",
            .hard => "Hard",
            .expert => "Expert",
        };
    }

    /// The first character of a code. Easy has the E, so Expert has an X.
    pub fn letter(self: Tier) u8 {
        return switch (self) {
            .classic => 'C',
            .easy => 'E',
            .normal => 'N',
            .hard => 'H',
            .expert => 'X',
        };
    }
};

/// The boards of a tier have the numbers 1 to 9999.
pub const last_number = 9999;

/// The bytes of a code, such as H-0427.
pub const code_length = 6;

/// One board: the tier and its number. Classic has one board, number 1.
pub const Level = struct {
    tier: Tier = .classic,
    number: u16 = 1,

    /// The name of the board on the screen: "Classic", or a code such as H-0427.
    pub fn name(self: Level, buffer: *[code_length]u8) []const u8 {
        if (self.tier == .classic) return self.tier.name();
        return std.fmt.bufPrint(buffer, "{c}-{d:0>4}", .{ self.tier.letter(), self.number }) catch unreachable;
    }

    /// Reads a code as people type it: h-427, H 0427 and H0427 are the same board. Null for anything else.
    pub fn parse(text: []const u8) ?Level {
        const code = std.mem.trim(u8, text, " \t\r");
        if (std.ascii.eqlIgnoreCase(code, "classic")) return .{};
        if (code.len < 2) return null;
        const tier = for (Tier.generated) |tier| {
            if (std.ascii.toUpper(code[0]) == tier.letter()) break tier;
        } else return null;
        const digits = if (code[1] == '-' or code[1] == ' ') code[2..] else code[1..];
        if (digits.len == 0 or digits.len > 4) return null;
        // Not parseInt alone, which takes a sign and underscores too.
        for (digits) |digit| if (!std.ascii.isDigit(digit)) return null;
        const number = std.fmt.parseInt(u16, digits, 10) catch return null;
        return if (number == 0) null else .{ .tier = tier, .number = number };
    }

    pub fn eql(self: Level, other: Level) bool {
        return self.tier == other.tier and self.number == other.number;
    }
};

/// The number after this one. The last is followed by the first.
pub fn after(number: u16) u16 {
    return if (number >= last_number) 1 else number + 1;
}

/// Numbers that look random and are the same on every computer and with every compiler, which a board made from a code
/// needs. The generators of the standard library may change. This is SplitMix64.
pub const Random = struct {
    state: u64,

    /// The numbers for one attempt at a board.
    pub fn init(level: Level, attempt: u32) Random {
        return .{ .state = (@as(u64, level.tier.letter()) << 48) | (@as(u64, level.number) << 32) | attempt };
    }

    pub fn next(self: *Random) u64 {
        self.state +%= 0x9e3779b97f4a7c15;
        var mixed = self.state;
        mixed = (mixed ^ (mixed >> 30)) *% 0xbf58476d1ce4e5b9;
        mixed = (mixed ^ (mixed >> 27)) *% 0x94d049bb133111eb;
        return mixed ^ (mixed >> 31);
    }

    /// A number from 0 up to, but not including, the limit.
    pub fn below(self: *Random, limit: usize) usize {
        return @intCast(((self.next() >> 32) * @as(u64, limit)) >> 32);
    }
};

/// What the game keeps in its file, such as ~/.config/qubix/trace.conf.
pub const Progress = struct {
    /// The board that opens.
    level: Level = .{},
    /// The fewest steps in which that board was done, or 0.
    best: u16 = 0,
    /// The boards done, for each tier.
    done: [Tier.count]u32 = @splat(0),
    /// The number of the board that each tier goes on with.
    next: [Tier.count]u16 = @splat(1),
    /// The guide opens by itself until it was closed once.
    has_seen_guide: bool = false,

    pub const max_file_size = 1024;

    /// Opens a board. Its tier goes on from there.
    pub fn open(self: *Progress, level: Level) void {
        self.level = level;
        self.best = 0;
        self.next[@backingInt(level.tier)] = level.number;
    }

    /// The board is done. It counts once, however often it is done before another one opens.
    pub fn finish(self: *Progress, steps: u16) void {
        const index = @backingInt(self.level.tier);
        if (self.best == 0) {
            self.done[index] +|= 1;
            if (self.level.tier != .classic) self.next[index] = after(self.level.number);
        }
        if (self.best == 0 or steps < self.best) self.best = steps;
    }

    /// The board that comes after this one, done or not. After Classic it is an easy one.
    pub fn following(self: *const Progress) Level {
        const tier: Tier = if (self.level.tier == .classic) .easy else self.level.tier;
        const number = self.next[@backingInt(tier)];
        const is_this = self.level.eql(.{ .tier = tier, .number = number });
        return .{ .tier = tier, .number = if (is_this) after(number) else number };
    }

    /// What the file gets. A board that is done has had its turn, so the next one opens.
    fn kept(self: *const Progress, is_done: bool) Progress {
        var progress = self.*;
        if (is_done) progress.open(self.following());
        return progress;
    }

    /// Reads the text of the file. A line that nobody understands stays out, and so does a number out of range, so
    /// a broken file never stops the game.
    pub fn parse(text: []const u8) Progress {
        var progress: Progress = .{};
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            var words = std.mem.tokenizeAny(u8, line, " \t=");
            const key = words.next() orelse continue;
            const value = words.next() orelse continue;
            if (std.mem.eql(u8, key, "guide-seen")) {
                progress.has_seen_guide = std.mem.eql(u8, value, "on");
            } else if (std.mem.eql(u8, key, "board")) {
                progress.level = Level.parse(value) orelse progress.level;
            } else if (std.mem.eql(u8, key, "best")) {
                progress.best = std.fmt.parseInt(u16, value, 10) catch 0;
            } else if (std.meta.stringToEnum(Tier, key)) |tier| {
                const index = @backingInt(tier);
                progress.done[index] = std.fmt.parseInt(u32, value, 10) catch 0;
                const number = std.fmt.parseInt(u16, words.next() orelse continue, 10) catch continue;
                if (number >= 1 and number <= last_number) progress.next[index] = number;
            }
        }
        return progress;
    }

    /// The text of the file, with a first line that says what it is.
    pub fn format(self: *const Progress, about: []const u8, buffer: *[max_file_size]u8) []const u8 {
        var writer: std.Io.Writer = .fixed(buffer);
        var code: [code_length]u8 = undefined;
        writer.print(
            \\# {s}
            \\# The board that opens, and the fewest steps in which it was done, or 0:
            \\board {s}
            \\best {d}
            \\# For each tier, how many boards are done, and the number of the next one:
            \\
        , .{ about, self.level.name(&code), self.best }) catch unreachable;
        for (std.enums.values(Tier), self.done, self.next) |tier, done, number| {
            writer.print("{t} {d} {d}\n", .{ tier, done, number }) catch unreachable;
        }
        if (self.has_seen_guide) writer.writeAll("# Whether the guide was there:\nguide-seen on\n") catch unreachable;
        return writer.buffered();
    }
};

/// The file that keeps the progress. The snapshots and most tests have none.
pub const File = struct {
    io: std.Io,
    path: []const u8,

    /// The start of a new player when there is no file. One that can't be read is an error, and so is one that is longer than
    /// any that the game writes: saving the start of it would lose the rest.
    pub fn load(self: File) !Progress {
        var buffer: [Progress.max_file_size + 1]u8 = undefined;
        const text = kit.paths.readFile(self.io, .cwd(), self.path, &buffer) catch |err| return if (err == error.FileNotFound) .{} else err;
        return if (text.len > Progress.max_file_size) error.FileTooBig else .parse(text);
    }

    /// A file that can't be read stays as it is.
    pub fn save(self: File, about: []const u8, progress: *const Progress) !void {
        _ = try self.load();
        var buffer: [Progress.max_file_size]u8 = undefined;
        try kit.paths.replaceFile(self.io, self.path, progress.format(about, &buffer));
    }
};

/// Keeps the progress in the file, and knows whether that worked.
pub const Keeper = struct {
    file: ?File = null,
    /// The first line of the file.
    about: []const u8 = "",
    /// What the file has.
    saved: Progress = .{},
    is_unsaved: bool = false,

    /// Without the file the game starts anew. It then keeps nothing until it is opened again, as nobody knows what is in the
    /// file.
    pub fn load(self: *Keeper) Progress {
        const file = self.file orelse return self.saved;
        self.saved = file.load() catch {
            self.file = null;
            self.is_unsaved = true;
            return .{};
        };
        return self.saved;
    }

    /// Writes the file when something has changed, and also when the last time failed.
    pub fn keep(self: *Keeper, progress: *const Progress, is_done: bool) void {
        const file = self.file orelse return;
        const now = progress.kept(is_done);
        if (std.meta.eql(now, self.saved)) return;
        file.save(self.about, &now) catch {
            self.is_unsaved = true;
            return;
        };
        self.saved = now;
        self.is_unsaved = false;
    }
};

test "a code is printed and read again" {
    var buffer: [code_length]u8 = undefined;
    for (Tier.generated) |tier| for ([_]u16{ 1, 42, 427, 9999 }) |number| {
        const level: Level = .{ .tier = tier, .number = number };
        try std.testing.expect(Level.parse(level.name(&buffer)).?.eql(level));
    };
    try std.testing.expectEqualStrings("H-0427", (Level{ .tier = .hard, .number = 427 }).name(&buffer));
    try std.testing.expectEqualStrings("Classic", (Level{}).name(&buffer));
}

test "a code is read as people type it, and anything else is refused" {
    const board: Level = .{ .tier = .hard, .number = 427 };
    for ([_][]const u8{ "H-0427", "h-0427", "h-427", "H 427", " h427 ", "H0427" }) |text| try std.testing.expect(Level.parse(text).?.eql(board));
    for ([_][]const u8{ "", "h", "h-", "0427", "h-0", "h-0000", "h-12345", "h--42", "h-+42", "h-4_2", "h-4 2", "c-0001", "q-0001", "h-04x7" }) |text| {
        try std.testing.expectEqual(null, Level.parse(text));
    }
    try std.testing.expect(Level.parse("CLASSIC").?.eql(.{}));
}

test "no two tiers have the same letter, and the last number leads to the first" {
    for (std.enums.values(Tier), 0..) |tier, index| {
        for (std.enums.values(Tier)[0..index]) |other| try std.testing.expect(tier.letter() != other.letter());
    }
    try std.testing.expectEqual(2, after(1));
    try std.testing.expectEqual(1, after(last_number));
}

test "the random numbers are the ones that they always were" {
    // The first numbers of SplitMix64 from 0, as published with it.
    var random: Random = .{ .state = 0 };
    for ([_]u64{ 0xe220a8397b1dcdaf, 0x6e789e6aa1b965f4, 0x06c45d188009454f }) |expected| try std.testing.expectEqual(expected, random.next());
    var seen: [6]bool = @splat(false);
    for (0..200) |_| seen[random.below(6)] = true;
    try std.testing.expectEqual(6, std.mem.count(bool, &seen, &.{true}));
}

test "the progress is written and read again" {
    var progress: Progress = .{ .level = .{ .tier = .expert, .number = 9999 }, .best = std.math.maxInt(u16) };
    progress.done = @splat(std.math.maxInt(u32));
    progress.next = @splat(last_number);
    progress.has_seen_guide = true;
    var buffer: [Progress.max_file_size]u8 = undefined;
    try std.testing.expectEqualDeep(progress, Progress.parse(progress.format("What a game keeps.", &buffer)));
    try std.testing.expectEqualDeep(Progress{}, Progress.parse((Progress{}).format("What a game keeps.", &buffer)));
}

test "a tier goes on from the board that was opened, and counts each board once" {
    var progress: Progress = .{};
    try std.testing.expect(progress.following().eql(.{ .tier = .easy, .number = 1 }));
    progress.finish(30);
    try std.testing.expect(progress.following().eql(.{ .tier = .easy, .number = 1 }));
    progress.open(.{ .tier = .hard, .number = 427 });
    // Left out, or done.
    try std.testing.expect(progress.following().eql(.{ .tier = .hard, .number = 428 }));
    try std.testing.expect(progress.kept(false).level.eql(progress.level));
    progress.finish(40);
    try std.testing.expect(progress.following().eql(.{ .tier = .hard, .number = 428 }));
    try std.testing.expect(progress.kept(true).level.eql(progress.following()));
    progress.finish(35);
    progress.finish(38);
    try std.testing.expectEqual(35, progress.best);
    try std.testing.expectEqualDeep([_]u32{ 1, 0, 0, 1, 0 }, progress.done);
    try std.testing.expectEqualDeep([_]u16{ 1, 1, 1, 428, 1 }, progress.next);
    progress.open(.{ .tier = .hard, .number = last_number });
    try std.testing.expect(progress.following().eql(.{ .tier = .hard, .number = 1 }));
    try std.testing.expectEqual(0, progress.best);
}

test "a broken file gives what can be read, and never stops the game" {
    const progress: Progress = .parse("board H-0427\nbest many\neasy\nnormal 3 0\nhard 2 70000\nexpert x 12\n\x00\xff=\nwhat 7\n===\n");
    try std.testing.expect(progress.level.eql(.{ .tier = .hard, .number = 427 }));
    try std.testing.expectEqual(0, progress.best);
    try std.testing.expectEqualDeep([_]u32{ 0, 0, 3, 2, 0 }, progress.done);
    try std.testing.expectEqualDeep([_]u16{ 1, 1, 1, 1, 12 }, progress.next);
    try std.testing.expectEqualDeep(Progress{}, Progress.parse("board Z-0001\nbest -3\n"));
    var random: Random = .{ .state = 7 };
    for (0..500) |_| {
        var noise: [200]u8 = undefined;
        for (&noise) |*byte| byte.* = "board hxen-0123456789\n\t =\xff\x00"[random.below(27)];
        const read: Progress = .parse(&noise);
        for (read.next) |number| try std.testing.expect(number >= 1 and number <= last_number);
        try std.testing.expect(read.level.number >= 1 and read.level.number <= last_number);
    }
}

test "the file is saved and loaded, a missing one gives a new start, and one that can't be read stays" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &folder);
    var path: [1100]u8 = undefined;
    const file: File = .{ .io = io, .path = try std.fmt.bufPrint(&path, "{s}/deep/game.conf", .{folder[0..length]}) };
    try std.testing.expectEqualDeep(Progress{}, try file.load());
    const progress: Progress = .{ .level = .{ .tier = .easy, .number = 7 }, .best = 12 };
    try file.save("What a game keeps.", &progress);
    try std.testing.expectEqualDeep(progress, try file.load());
    // One that is longer than any of the game.
    const long = "hard 12 427\n#" ++ @as([Progress.max_file_size]u8, @splat('x'));
    try directory.dir.writeFile(io, .{ .sub_path = "deep/game.conf", .data = long });
    var keeper: Keeper = .{ .file = file };
    try std.testing.expectEqualDeep(Progress{}, keeper.load());
    keeper.keep(&progress, false);
    try std.testing.expect(keeper.is_unsaved);
    try std.testing.expectError(error.FileTooBig, file.save("What a game keeps.", &progress));
    var text: [long.len + 1]u8 = undefined;
    try std.testing.expectEqualStrings(long, try directory.dir.readFile(io, "deep/game.conf", &text));
    // A folder in its place can be neither read nor replaced.
    try directory.dir.createDirPath(io, "taken/inside");
    const taken: File = .{ .io = io, .path = try std.fmt.bufPrint(&path, "{s}/taken", .{folder[0..length]}) };
    if (taken.load()) |_| return error.TestUnexpectedResult else |_| {}
    if (taken.save("What a game keeps.", &progress)) return error.TestUnexpectedResult else |_| {}
}
