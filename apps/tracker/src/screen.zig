//! The tracker's screen: the grid of four parts and 16 steps, the cursor, the step that plays,
//! and a line about the selected step. F/X choose the part, Z/C the step, Enter adds or removes
//! a note, + and - change its pitch or drum sound, and Space starts or stops the loop.

const std = @import("std");
const kit = @import("kit");
const patterns = @import("pattern.zig");
const players = @import("player.zig");
const synth = @import("synth.zig");

const Cell = patterns.Cell;
const Part = patterns.Part;
const Pattern = patterns.Pattern;

/// Where the pattern is kept, in the home folder.
pub const folder_name = "tracker";
pub const file_name = "p01.txt";
/// The names for a copy go from p01-2.txt up to this number.
const last_copy = 99;

// The grid's own measures, from the top left of its box.
const label_left = 2;
const grid_left = 48;
const grid_top = 20;
const cell_width = 14;
const cell_height = 18;
const column_pitch = 16;
const row_pitch = 22;
/// Extra room between groups of four steps, so that beats are easy to count.
const group_gap = 2;
const numbers_top = 4;

fn cellLeft(box: kit.Rect, step: usize) i32 {
    return box.x + @as(i32, @intCast(grid_left + step * column_pitch + step / 4 * group_gap));
}

fn rowTop(box: kit.Rect, part: Part) i32 {
    return box.y + grid_top + @as(i32, @backingInt(part)) * row_pitch;
}

/// Room for a sentence of the kit on two lines, a character away from the longest step line.
const problem_width = 16 * kit.mono.advance;

/// What the cell holds, as the line below the grid writes it.
fn cellText(cell: Cell, buffer: *[4]u8) []const u8 {
    return switch (cell) {
        .rest => "--",
        .note => |note| patterns.noteName(note, buffer),
        .drum => |drum| drum.label(),
    };
}

/// The direction of a key on the grid: F/X up and down, Z/C left and right.
fn movement(event: kit.KeyEvent) ?[2]i32 {
    return switch (event.key) {
        .character => |character| switch (character) {
            'f', 'F' => .{ 0, -1 },
            'x', 'X' => .{ 0, 1 },
            'z', 'Z' => .{ -1, 0 },
            'c', 'C' => .{ 1, 0 },
            else => null,
        },
        .named => |named| switch (named) {
            .up => .{ 0, -1 },
            .down => .{ 0, 1 },
            .left => .{ -1, 0 },
            .right => .{ 1, 0 },
            else => null,
        },
    };
}

/// The states that the documentation shows.
pub const Example = enum {
    /// The sample with E5 selected on the first step of Lead, as in the design's sketch.
    sketch,
    /// The design's example done: the first note raised to G5 and a drum hit on step 06.
    edited,
    /// Playing, with the fifth step heard.
    playing,
};

pub const Tracker = struct {
    io: std.Io,
    pattern: Pattern = patterns.sample(),
    memory: patterns.Memory = .{},
    part: Part = .lead,
    step: usize = 0,
    player: players.Player,
    /// Where the pattern is saved. Null when there is no home folder.
    path: ?[]const u8 = null,
    path_buffer: [1024]u8 = undefined,
    /// What the file held when it was last read or saved. Null when there was none.
    known_length: ?usize = null,
    known_buffer: [patterns.max_file_size]u8 = undefined,
    /// The pattern has changes that are in no file.
    is_unsaved: bool = false,
    /// False when the file has an error: saving would lose what the user wrote.
    can_save: bool = true,
    /// Why the pattern isn't saved, for the line below the grid.
    file_problem: ?[]const u8 = null,
    problem_buffer: [32]u8 = undefined,

    /// Opens the pattern in home/tracker, or the sample when there is none yet.
    pub fn init(self: *Tracker, io: std.Io, output: kit.audio.Output, home: ?[]const u8) void {
        self.* = .{ .io = io, .player = .{ .output = output } };
        const folder = home orelse return;
        self.path = std.fmt.bufPrint(&self.path_buffer, "{s}/{s}/{s}", .{ folder, folder_name, file_name }) catch return;
        self.load();
    }

    fn know(self: *Tracker, text: []const u8) void {
        @memcpy(self.known_buffer[0..text.len], text);
        self.known_length = text.len;
        self.is_unsaved = false;
    }

    /// Reads the pattern. Without a file, the one that is shown stays.
    fn load(self: *Tracker) void {
        const path = self.path orelse return;
        self.can_save = true;
        self.file_problem = null;
        self.known_length = null;
        var text: [patterns.max_file_size]u8 = undefined;
        const read = kit.paths.readFile(self.io, .cwd(), path, &text) catch |err| {
            if (err != error.FileNotFound) {
                std.log.info("can't read {s}: {t}", .{ path, err });
                self.can_save = false;
                self.file_problem = "Can't Read File";
                self.pattern = patterns.sample();
            }
            return;
        };
        self.know(read);
        // Only the start of it was read, so saving would lose the rest.
        if (read.len == text.len) {
            self.can_save = false;
            self.file_problem = "File Too Long";
            self.pattern = patterns.sample();
            return;
        }
        var line: usize = 0;
        self.pattern = Pattern.parse(read, &line) catch |err| {
            std.log.info("{s}, line {d}: {t}. It is left as it is.", .{ path, line, err });
            self.can_save = false;
            // Short enough to sit beside the longest step line.
            self.file_problem = if (line > 99) "File Has Errors" else std.fmt.bufPrint(&self.problem_buffer, "Error on Line {d}", .{line}) catch unreachable;
            self.pattern = patterns.sample();
            return;
        };
    }

    /// What another program has done to the file. One that is gone can be made again, and is news only when it had a mistake.
    fn onDisk(self: *const Tracker, path: []const u8) enum { same, changed, unreadable } {
        var text: [patterns.max_file_size]u8 = undefined;
        const read = kit.paths.readFile(self.io, .cwd(), path, &text) catch |err| return if (err != error.FileNotFound) .unreadable else if (self.can_save) .same else .changed;
        const known = self.known_buffer[0 .. self.known_length orelse return .changed];
        return if (std.mem.eql(u8, read, known)) .same else .changed;
    }

    /// Puts the pattern into a new file beside its own one, and gives the number in its name. Its own one may be private, and
    /// another program may have replaced it with one that isn't, so only the user can read the copy.
    fn saveCopy(self: *const Tracker, path: []const u8) !u8 {
        var text: [patterns.max_file_size]u8 = undefined;
        const contents = self.pattern.format(&text);
        const stem = path[0 .. path.len - std.fs.path.extension(path).len];
        for (2..last_copy + 1) |number| {
            var buffer: [1024]u8 = undefined;
            const copy = try std.fmt.bufPrint(&buffer, "{s}-{d}.txt", .{ stem, number });
            std.Io.Dir.cwd().writeFile(self.io, .{ .sub_path = copy, .data = contents, .flags = .{ .exclusive = true, .permissions = kit.paths.private_file } }) catch |err| {
                if (err == error.PathAlreadyExists) continue;
                // It was made, and holds only a part.
                std.Io.Dir.cwd().deleteFile(self.io, copy) catch {};
                return err;
            };
            return @intCast(number);
        }
        return error.PathAlreadyExists;
    }

    fn cantSave(self: *Tracker, path: []const u8, problem: anyerror) void {
        std.log.info("can't save {s}: {t}", .{ path, problem });
        self.file_problem = "Can't Save";
    }

    /// Shows the file that another program has changed. Changes that are in no file go into a copy first.
    fn takeOver(self: *Tracker, path: []const u8) void {
        const copy = if (self.is_unsaved) self.saveCopy(path) catch |err| return self.cantSave(path, err) else null;
        self.load();
        // A mistake in the file comes first, as nothing is saved until it is gone.
        if (copy) |number| if (self.file_problem == null) {
            self.file_problem = std.fmt.bufPrint(&self.problem_buffer, "File Changed, Yours Is P01-{d}", .{number}) catch unreachable;
        };
        self.player.edited(&self.pattern);
    }

    fn save(self: *Tracker) void {
        const path = self.path orelse return;
        if (!self.can_save) return;
        self.is_unsaved = true;
        switch (self.onDisk(path)) {
            .same => {},
            .changed => return self.takeOver(path),
            .unreadable => {
                self.file_problem = "Can't Read File";
                return;
            },
        }
        var text: [patterns.max_file_size]u8 = undefined;
        const contents = self.pattern.format(&text);
        kit.paths.replaceFile(self.io, path, contents) catch |err| return self.cantSave(path, err);
        self.know(contents);
        self.file_problem = null;
    }

    fn edited(self: *Tracker) void {
        self.save();
        self.player.edited(&self.pattern);
    }

    /// The app is in front again. Editor may have changed the file meanwhile.
    pub fn focused(self: *Tracker, on: bool) void {
        const path = self.path orelse return;
        if (on and self.onDisk(path) == .changed) self.takeOver(path);
    }

    fn toggle(self: *Tracker) void {
        const cell = self.pattern.at(self.part, self.step);
        self.memory.remember(self.part, cell);
        self.pattern.set(self.part, self.step, if (cell == .rest) self.memory.recall(self.part) else .rest);
        self.edited();
    }

    fn shift(self: *Tracker, by: i32) void {
        if (self.pattern.at(self.part, self.step) == .rest) return;
        self.pattern.shift(self.part, self.step, by);
        self.memory.remember(self.part, self.pattern.at(self.part, self.step));
        self.edited();
    }

    pub fn handleKey(self: *Tracker, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt) return .none;
        // Held, the keys that move and change the pitch go on; the others act once for each press.
        if (event.repeat and (event.is(.esc) or event.is(.enter) or event.is(.space))) return .none;
        if (event.is(.esc)) {
            self.player.stop();
            return .quit;
        }
        if (movement(event)) |by| {
            const part_count: i32 = patterns.parts;
            self.part = @fromBackingInt(@intCast(@mod(@as(i32, @backingInt(self.part)) + by[1], part_count)));
            self.step = @intCast(@mod(@as(i32, @intCast(self.step)) + by[0], patterns.steps));
        } else if (event.is(.enter)) {
            self.toggle();
        } else if (event.is(.space)) {
            if (self.player.playing) self.player.stop() else self.player.start(&self.pattern);
        } else if (event.key == .character) switch (event.key.character) {
            '+', '=' => self.shift(1),
            '-', '_' => self.shift(-1),
            else => {},
        };
        return .none;
    }

    pub fn tickInterval(self: *const Tracker) ?u32 {
        return if (self.player.playing) players.tick_ms else null;
    }

    pub fn tick(self: *Tracker, elapsed_ms: u32) void {
        self.player.advance(&self.pattern, elapsed_ms);
    }

    /// Puts the app in a state for a documentation snapshot, without files or sound.
    pub fn showExample(self: *Tracker, example: Example) void {
        self.* = .{ .io = self.io, .player = .{ .output = .{ .io = self.io, .rate = synth.rate, .choice = .off } } };
        switch (example) {
            .sketch => {},
            .edited => {
                for (0..3) |_| _ = self.handleKey(.{ .key = .{ .character = '+' }, .down = true });
                self.part = .drum;
                self.step = 5;
                _ = self.handleKey(.{ .key = .{ .named = .enter }, .down = true });
            },
            .playing => {
                self.player.start(&self.pattern);
                self.player.advance(&self.pattern, 4 * 125 + 20);
                self.player.output.problem = null;
            },
        }
    }

    /// The step numbers, the part names and the cells, with the cursor and the step that plays.
    fn drawGrid(self: *const Tracker, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        var number: [2]u8 = undefined;
        for (0..patterns.steps / 4) |group| {
            const text = std.fmt.bufPrint(&number, "{d:0>2}", .{group * 4 + 1}) catch unreachable;
            kit.mono.draw(canvas, cellLeft(box, group * 4), box.y + numbers_top, text, theme.text);
        }
        const heard = self.player.heardStep(self.pattern.tempo);
        if (heard) |step| canvas.fill(.{ .x = cellLeft(box, step), .y = box.y + grid_top - 5, .w = cell_width, .h = 2 }, theme.highlight);
        for (std.enums.values(Part)) |part| {
            const top = rowTop(box, part);
            const label_color = if (part == self.part) theme.highlight else theme.text;
            kit.mono.draw(canvas, box.x + label_left, top + @divTrunc(cell_height - kit.mono.cap_height, 2), part.label(), label_color);
            for (0..patterns.steps) |step| {
                const rect: kit.Rect = .{ .x = cellLeft(box, step), .y = top, .w = cell_width, .h = cell_height };
                const filled = self.pattern.at(part, step) != .rest;
                const selected = part == self.part and step == self.step;
                // The step being heard lights up, so the loop can be followed by eye.
                const lit = if (step == heard) theme.name else theme.icon;
                // A theme that frames its selection keeps the note's own colour inside the frame.
                const selected_fill = if (theme.selected == .fill) theme.selected_tile else lit;
                canvas.fill(rect, if (!filled) theme.tile else if (selected) selected_fill else lit);
                if (filled and !selected) canvas.fill(.{ .x = rect.x + 2, .y = rect.y + rect.h - 4, .w = rect.w - 4, .h = 2 }, theme.selected_tile);
                if (selected) canvas.stroke(rect, 2, theme.highlight);
            }
        }
    }

    /// The selected step, its part and what it holds; at the right, the part's sound, or why
    /// the pattern isn't saved or heard.
    fn status(self: *const Tracker, ui: *kit.Ui) *kit.ui.Element {
        var name: [4]u8 = undefined;
        const cell = self.pattern.at(self.part, self.step);
        const problem = self.file_problem orelse if (self.player.playing) self.player.output.problem else null;
        return ui.row().paddingX(.tiny).children(.{
            ui.textf("Step {d:0>2} / {s} / {s}", .{ self.step + 1, self.part.label(), ui.keepBytes(cellText(cell, &name)) }).color(.name).grow(),
            if (problem) |shown| ui.text(shown).wrap().width(problem_width).color(.highlight) else ui.text(self.part.sound()).color(.main),
        });
    }

    pub fn view(self: *const Tracker, ui: *kit.Ui) void {
        // The pattern and its tempo, in the title, as the device status keeps its place.
        ui.title(ui.print("Tracker / P01 {d} BPM", .{self.pattern.tempo}));
        ui.hint("Spc", if (self.player.playing) "Stop" else "Play");
        ui.hint("F/X", "Part");
        ui.hint("Z/C", "Step");
        ui.hint("Ent", "Note");
        ui.help(&.{.{ .key = "+/-", .action = "Note Up or Down" }});
        ui.add(.{ ui.paint(self, drawGrid).grow().fillWidth(), self.status(ui) });
    }

    /// The whole frame, for the snapshots, which draw the tracker outside the runtime.
    pub fn render(self: *const Tracker, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

var test_canvas: kit.Canvas = .{};
var test_tracker: Tracker = undefined;

fn press(tracker: *Tracker, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return tracker.handleKey(.{ .key = key, .down = true });
}

fn typeKeys(tracker: *Tracker, keys: []const u8) void {
    for (keys) |key| _ = press(tracker, if (key == ' ') .{ .named = .space } else if (key == '\n') .{ .named = .enter } else .{ .character = key });
}

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
}

fn startInFolder(directory: *std.testing.TmpDir) !*Tracker {
    var folder: [1024]u8 = undefined;
    const home = folder[0..try directory.dir.realPathFile(std.testing.io, ".", &folder)];
    test_tracker.init(std.testing.io, .{ .io = std.testing.io, .rate = synth.rate, .choice = .off }, home);
    return &test_tracker;
}

fn savedPattern(tracker: *const Tracker) !Pattern {
    var text: [patterns.max_file_size]u8 = undefined;
    const read = try std.Io.Dir.cwd().readFile(std.testing.io, tracker.path.?, &text);
    var line: usize = undefined;
    return Pattern.parse(read, &line);
}

test "the design's example: raise the first note to G5, then add a drum hit on step 06" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const tracker = try startInFolder(&directory);
    try std.testing.expectEqual(Cell{ .note = 76 }, tracker.pattern.at(.lead, 0));
    typeKeys(tracker, "+++");
    try std.testing.expectEqual(Cell{ .note = 79 }, tracker.pattern.at(.lead, 0));
    typeKeys(tracker, "xxxccccc\n");
    try std.testing.expectEqual(Part.drum, tracker.part);
    try std.testing.expectEqual(5, tracker.step);
    try std.testing.expectEqual(Cell{ .drum = .kick }, tracker.pattern.at(.drum, 5));
    typeKeys(tracker, "+");
    try std.testing.expectEqual(Cell{ .drum = .snare }, tracker.pattern.at(.drum, 5));
    // Saved at once, and read back when the app starts again.
    try std.testing.expectEqualDeep(tracker.pattern, try savedPattern(tracker));
    const edited = tracker.pattern;
    test_tracker = undefined;
    const again = try startInFolder(&directory);
    try std.testing.expectEqualDeep(edited, again.pattern);
}

test "Enter removes a note and puts it back, and moves wrap around the grid" {
    var tracker: Tracker = undefined;
    tracker.init(std.testing.io, .{ .io = std.testing.io, .rate = synth.rate, .choice = .off }, null);
    typeKeys(&tracker, "---\n");
    try std.testing.expectEqual(Cell.rest, tracker.pattern.at(.lead, 0));
    typeKeys(&tracker, "+"); // nothing to raise
    try std.testing.expectEqual(Cell.rest, tracker.pattern.at(.lead, 0));
    typeKeys(&tracker, "\n");
    try std.testing.expectEqual(Cell{ .note = 73 }, tracker.pattern.at(.lead, 0));
    typeKeys(&tracker, "zf");
    try std.testing.expectEqual(15, tracker.step);
    try std.testing.expectEqual(Part.drum, tracker.part);
    _ = press(&tracker, .{ .named = .right });
    _ = press(&tracker, .{ .named = .down });
    try std.testing.expectEqual(0, tracker.step);
    try std.testing.expectEqual(Part.lead, tracker.part);
    try std.testing.expectEqual(kit.Action.quit, press(&tracker, .{ .named = .esc }));
}

test "the help on Fn+H has the keys that change a note, which the hints leave out" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try expectHelp(try startInFolder(&directory), "+/-");
}

test "a broken file is left alone and the line below the grid says where" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.createDirPath(std.testing.io, folder_name);
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = folder_name ++ "/" ++ file_name, .data = "tempo 120\nlead E5\n" });
    const tracker = try startInFolder(&directory);
    try std.testing.expectEqualStrings("Error on Line 2", tracker.file_problem.?);
    typeKeys(tracker, "\n");
    var text: [64]u8 = undefined;
    try std.testing.expectEqualStrings("tempo 120\nlead E5\n", try directory.dir.readFile(std.testing.io, folder_name ++ "/" ++ file_name, &text));
}

test "a file that Editor changed behind the app is read again, and nothing goes over it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const name = folder_name ++ "/" ++ file_name;
    const tracker = try startInFolder(&directory);
    typeKeys(tracker, "+");
    const mine = tracker.pattern;
    try std.testing.expectEqual(120, mine.tempo);
    // As the guide says it: the tempo is changed in the file.
    tracker.focused(false);
    var buffer: [patterns.max_file_size]u8 = undefined;
    var faster = mine;
    faster.tempo = 200;
    try directory.dir.writeFile(io, .{ .sub_path = name, .data = faster.format(&buffer) });
    tracker.focused(true);
    try std.testing.expectEqualDeep(faster, tracker.pattern);
    try std.testing.expectEqual(null, tracker.file_problem);
    typeKeys(tracker, "\n");
    try std.testing.expectEqual(200, (try savedPattern(tracker)).tempo);
    // A mistake shows, and the app goes on once it is gone.
    try directory.dir.writeFile(io, .{ .sub_path = name, .data = "tempo 120\nlead E5\n" });
    tracker.focused(true);
    try std.testing.expectEqualStrings("Error on Line 2", tracker.file_problem.?);
    typeKeys(tracker, "\n");
    try std.testing.expectEqualStrings("tempo 120\nlead E5\n", try directory.dir.readFile(io, name, &buffer));
    try directory.dir.writeFile(io, .{ .sub_path = name, .data = faster.format(&buffer) });
    tracker.focused(true);
    try std.testing.expectEqualDeep(faster, tracker.pattern);
    try std.testing.expect(tracker.can_save and tracker.file_problem == null);
    // No copy was needed.
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, folder_name ++ "/p01-2.txt", .{}));
}

test "a file that changes while the app is in front stays, and the app's own pattern goes into a copy" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const name = folder_name ++ "/" ++ file_name;
    const tracker = try startInFolder(&directory);
    // Also a file that wasn't there before counts.
    for ([_][]const u8{ "p01-2.txt", "p01-3.txt" }, [_]u16{ 200, 90 }) |copy_name, tempo| {
        var mine = tracker.pattern;
        mine.shift(.lead, 0, 1);
        var theirs = patterns.sample();
        theirs.tempo = tempo;
        var buffer: [patterns.max_file_size]u8 = undefined;
        try directory.dir.createDirPath(io, folder_name);
        try directory.dir.writeFile(io, .{ .sub_path = name, .data = theirs.format(&buffer) });
        typeKeys(tracker, "+");
        try std.testing.expectEqualDeep(theirs, tracker.pattern);
        try std.testing.expectEqualDeep(theirs, try savedPattern(tracker));
        var line: usize = undefined;
        var path: [64]u8 = undefined;
        const kept = try directory.dir.readFile(io, try std.fmt.bufPrint(&path, "{s}/{s}", .{ folder_name, copy_name }), &buffer);
        try std.testing.expectEqualDeep(mine, try Pattern.parse(kept, &line));
        if (@import("builtin").os.tag != .windows) {
            const stat = try directory.dir.statFile(io, try std.fmt.bufPrint(&path, "{s}/{s}", .{ folder_name, copy_name }), .{});
            try std.testing.expectEqual(0o600, stat.permissions.toMode() & 0o777);
        }
        try std.testing.expect(std.mem.startsWith(u8, tracker.file_problem.?, "File Changed, Yours Is P01-"));
        // The next change is saved as always.
        typeKeys(tracker, "++");
        try std.testing.expectEqual(null, tracker.file_problem);
        try std.testing.expectEqualDeep(tracker.pattern, try savedPattern(tracker));
    }
}

test "a file that can't be read any more isn't replaced" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const name = folder_name ++ "/" ++ file_name;
    const tracker = try startInFolder(&directory);
    typeKeys(tracker, "+");
    // A folder in its place can't be read as a file.
    try directory.dir.deleteFile(io, name);
    try directory.dir.createDirPath(io, name);
    typeKeys(tracker, "+");
    const mine = tracker.pattern;
    try std.testing.expectEqualStrings("Can't Read File", tracker.file_problem.?);
    // The next change saves both once it can be read, or is gone.
    try directory.dir.deleteDir(io, name);
    typeKeys(tracker, "-+");
    try std.testing.expectEqualDeep(mine, try savedPattern(tracker));
}

test "a file too long to read whole is left alone" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.createDirPath(io, folder_name);
    // Empty lines that fill all that is read, and a tempo after them.
    const filler: [patterns.max_file_size]u8 = @splat('\n');
    const long = "tempo 90\n" ++ filler ++ "tempo 200\n";
    try directory.dir.writeFile(io, .{ .sub_path = folder_name ++ "/" ++ file_name, .data = long });
    const tracker = try startInFolder(&directory);
    try std.testing.expectEqualStrings("File Too Long", tracker.file_problem.?);
    typeKeys(tracker, "\n");
    const stat = try directory.dir.statFile(io, folder_name ++ "/" ++ file_name, .{});
    try std.testing.expectEqual(long.len, stat.size);
}

test "held, Enter adds one note and Space starts once, while + goes on" {
    var tracker: Tracker = undefined;
    tracker.init(std.testing.io, .{ .io = std.testing.io, .rate = synth.rate, .choice = .off }, null);
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .named = .enter }, .{ .named = .space } }) |key| {
        for ([_]bool{ false, true, true, true }) |repeat| _ = tracker.handleKey(.{ .key = key, .down = true, .repeat = repeat });
    }
    try std.testing.expectEqual(Cell.rest, tracker.pattern.at(.lead, 0));
    try std.testing.expect(tracker.player.playing);
    typeKeys(&tracker, "\n");
    for ([_]bool{ false, true, true }) |repeat| _ = tracker.handleKey(.{ .key = .{ .character = '+' }, .down = true, .repeat = repeat });
    try std.testing.expectEqual(Cell{ .note = 79 }, tracker.pattern.at(.lead, 0));
    tracker.player.stop();
}

test "the examples of the documentation render in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        for (std.enums.values(Example)) |example| {
            test_tracker = .{ .io = std.testing.io, .player = .{ .output = .{ .io = std.testing.io, .rate = synth.rate, .choice = .off } } };
            test_tracker.showExample(example);
            test_tracker.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        }
    }
    test_tracker.showExample(.playing);
    try std.testing.expectEqual(4, test_tracker.player.heardStep(120));
    test_tracker.showExample(.edited);
    try std.testing.expectEqual(Cell{ .note = 79 }, test_tracker.pattern.at(.lead, 0));
    try std.testing.expectEqual(Cell{ .drum = .kick }, test_tracker.pattern.at(.drum, 5));
}

test "thousands of random keys while playing keep the grid, the file and the screen whole" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const tracker = try startInFolder(&directory);
    const theme = kit.BuiltInTheme.default.load();
    var prng: std.Random.DefaultPrng = .init(0x7ac4e2);
    const random = prng.random();
    const keys = "fxzc+-=_ \n\nqa1";
    _ = press(tracker, .{ .named = .space });
    for (0..5000) |round| {
        if (random.uintLessThan(u8, 4) == 0) {
            tracker.tick(random.uintLessThan(u32, 300));
        } else {
            const key = keys[random.uintLessThan(usize, keys.len)];
            const event: kit.KeyEvent = .{
                .key = if (key == ' ') .{ .named = .space } else if (key == '\n') .{ .named = .enter } else .{ .character = key },
                .down = random.uintLessThan(u8, 8) != 0,
                .ctrl = random.uintLessThan(u8, 20) == 0,
            };
            try std.testing.expectEqual(kit.Action.none, tracker.handleKey(event));
        }
        try std.testing.expect(tracker.step < patterns.steps);
        try std.testing.expectEqual(tracker.player.playing, tracker.tickInterval() != null);
        if (tracker.player.heardStep(tracker.pattern.tempo)) |step| try std.testing.expect(step < patterns.steps);
        for (tracker.pattern.cells, 0..) |row, part| for (row) |cell| switch (cell) {
            .rest => {},
            .note => |note| try std.testing.expect(part != 3 and note >= patterns.lowest_note and note <= patterns.highest_note),
            .drum => try std.testing.expectEqual(3, part),
        };
        if (round % 25 == 0) {
            // Before the first edit there is no file yet: the sample is what plays.
            const saved = savedPattern(tracker) catch |err| if (err == error.FileNotFound) patterns.sample() else return err;
            try std.testing.expectEqualDeep(tracker.pattern, saved);
            tracker.render(&test_canvas, .{ .theme = &theme, .status = .{} });
            // Esc leads out from anywhere, and stops the sound.
            var copy = tracker.*;
            try std.testing.expectEqual(kit.Action.quit, copy.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
            try std.testing.expect(!copy.player.playing);
        }
    }
    try std.testing.expectEqual(kit.Action.quit, press(tracker, .{ .named = .esc }));
    try std.testing.expect(!tracker.player.playing);
}
