//! The Trace screen: the board in a frame, the trace in the highlight colour, and the contacts
//! it connects counted in the title. M opens the menu with the other boards.

const std = @import("std");
const kit = @import("kit");
const board = @import("board.zig");
const generator = @import("generator.zig");
const levels = @import("levels.zig");
const menus = @import("menu.zig");

const Board = board.Board;
const Cell = board.Cell;
const Menu = menus.Menu;

const frame: kit.Rect = .{ .x = 9, .y = 22, .w = 302, .h = 128 };
/// How long the head flashes after a blocked move.
const flash_ms = 150;

/// The centre of a cell, on the corner of four pixels, so that shapes around it are symmetric.
fn centre(cell: Cell) [2]i32 {
    return .{ 20 + 20 * @as(i32, cell.x), 32 + 18 * @as(i32, cell.y) };
}

/// A disc of whole pixels around a centre, as in the pixel art of the sketches.
fn fillDisc(canvas: *kit.Canvas, at: [2]i32, radius: i32, color: kit.Color) void {
    const outer: f32 = @floatFromInt(radius);
    var row = -radius;
    while (row < radius) : (row += 1) {
        const middle = @as(f32, @floatFromInt(row)) + 0.5;
        const half: i32 = @intFromFloat(@round(@sqrt(outer * outer - middle * middle)));
        canvas.fill(.{ .x = at[0] - half, .y = at[1] + row, .w = 2 * half, .h = 1 }, color);
    }
}

fn drawChip(canvas: *kit.Canvas, theme: *const kit.Theme, at: [2]i32) void {
    const body: kit.Rect = .{ .x = at[0] - 8, .y = at[1] - 6, .w = 16, .h = 12 };
    canvas.fill(body, theme.tile);
    canvas.stroke(body, 1, theme.main);
    for ([_]i32{ -6, -1, 4 }) |offset| {
        canvas.fill(.{ .x = at[0] + offset, .y = body.y - 2, .w = 1, .h = 2 }, theme.main);
        canvas.fill(.{ .x = at[0] + offset, .y = body.y + body.h, .w = 1, .h = 2 }, theme.main);
    }
    // The dot that marks pin 1 on a real chip.
    canvas.fill(.{ .x = at[0] - 6, .y = at[1] - 4, .w = 2, .h = 2 }, theme.text);
}

fn drawContact(canvas: *kit.Canvas, theme: *const kit.Theme, at: [2]i32, is_connected: bool) void {
    fillDisc(canvas, at, 8, if (is_connected) theme.highlight else theme.main);
    fillDisc(canvas, at, 5, theme.name);
}

fn drawBoard(canvas: *kit.Canvas, theme: *const kit.Theme, state: *const Board) void {
    canvas.stroke(frame, 1, theme.main);
    for (0..board.rows) |y| for (0..board.columns) |x| {
        const cell: Cell = .{ .x = @intCast(x), .y = @intCast(y) };
        const at = centre(cell);
        switch (state.tile(cell)) {
            .empty => canvas.fill(.{ .x = at[0] - 1, .y = at[1] - 1, .w = 2, .h = 2 }, theme.main),
            .chip => drawChip(canvas, theme, at),
            .contact => {},
        }
    };
    // The trace is four pixels wide, from centre to centre.
    for (state.path[1..state.length], 0..) |cell, index| {
        const from = centre(state.path[index]);
        const to = centre(cell);
        canvas.fill(.{
            .x = @min(from[0], to[0]) - 2,
            .y = @min(from[1], to[1]) - 2,
            .w = @as(i32, @intCast(@abs(to[0] - from[0]))) + 4,
            .h = @as(i32, @intCast(@abs(to[1] - from[1]))) + 4,
        }, theme.highlight);
    }
    // Contacts over the trace, so that a connected one still shows.
    for (0..board.rows) |y| for (0..board.columns) |x| {
        const cell: Cell = .{ .x = @intCast(x), .y = @intCast(y) };
        if (state.tile(cell) == .contact) drawContact(canvas, theme, centre(cell), state.isOnPath(cell));
    };
}

fn drawHead(canvas: *kit.Canvas, at: [2]i32, color: kit.Color, inside: kit.Color) void {
    const square: kit.Rect = .{ .x = at[0] - 6, .y = at[1] - 6, .w = 12, .h = 12 };
    canvas.fill(square, inside);
    canvas.stroke(square, 3, color);
}

/// F/X/Z/C, or the arrows that Fn makes of them. W/S/A/D steer too, because the left thumb lies there.
fn directionOf(event: kit.KeyEvent) ?board.Direction {
    return switch (event.key) {
        .character => |character| switch (std.ascii.toLower(character)) {
            'f', 'w' => .up,
            'x', 's' => .down,
            'z', 'a' => .left,
            'c', 'd' => .right,
            else => null,
        },
        .named => |named| switch (named) {
            .up => .up,
            .down => .down,
            .left => .left,
            .right => .right,
            else => null,
        },
    };
}

pub const Trace = struct {
    board: Board = .init(board.classic),
    /// The steps of the shortest trace on this board.
    par: u16 = generator.classic_par,
    /// Time left of the flash after a blocked move.
    flash_ms: u32 = 0,
    menu: ?Menu = null,
    /// Which board this is, and what was done before.
    progress: levels.Progress = .{},
    /// Without a file nothing is kept, as in the snapshots.
    keeper: levels.Keeper = .{ .about = "What Trace keeps." },

    /// The board as the design pictures it: five moves laid, three presses of C from the first
    /// contact. For the documentation's snapshot.
    pub fn sketched() Trace {
        var trace: Trace = .{};
        for ([_]board.Direction{ .up, .right, .down, .down, .right }) |direction| _ = trace.board.move(direction);
        return trace;
    }

    /// Goes on with the board that the file names. Call it once, before the first frame.
    pub fn load(self: *Trace, file: levels.File) void {
        self.keeper.file = file;
        self.progress = self.keeper.load();
        self.setUp();
    }

    /// Lays out the board of the progress.
    fn setUp(self: *Trace) void {
        self.board, self.par = if (self.progress.level.tier == .classic) .{ .init(board.classic), generator.classic_par } else made: {
            const puzzle = generator.make(self.progress.level);
            break :made .{ .init(puzzle.layout), puzzle.measure.par };
        };
        self.flash_ms = 0;
    }

    fn open(self: *Trace, level: levels.Level) void {
        self.progress.open(level);
        self.setUp();
    }

    fn startOver(self: *Trace) void {
        self.board = .init(self.board.layout);
        self.flash_ms = 0;
    }

    fn menuKey(self: *Trace, menu: *Menu, event: kit.KeyEvent) void {
        switch (menu.handleKey(event)) {
            .stay => return,
            .close => {},
            .start_over => self.startOver(),
            .open => |level| self.open(level),
        }
        self.menu = null;
    }

    fn boardKey(self: *Trace, event: kit.KeyEvent) void {
        if (event.is(.space)) {
            _ = self.board.undo();
            self.flash_ms = 0;
        } else if (event.is(.enter)) {
            if (event.repeat) return;
            if (self.board.isComplete()) self.open(self.progress.following()) else self.startOver();
        } else if (menus.isMenuKey(event)) {
            self.flash_ms = 0;
            self.menu = .{ .game = "Trace", .progress = self.progress, .par = self.par, .is_unsaved = self.keeper.is_unsaved };
        } else if (directionOf(event)) |direction| {
            const move = self.board.move(direction);
            self.flash_ms = if (move == .blocked) flash_ms else 0;
            if (move == .moved and self.board.isComplete()) self.progress.finish(self.board.steps());
        }
    }

    pub fn handleKey(self: *Trace, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt) return .none;
        if (self.menu) |*menu| {
            self.menuKey(menu, event);
        } else if (event.is(.esc)) {
            if (event.repeat) return .none;
            // A save that failed may work now.
            self.keeper.keep(&self.progress, self.board.isComplete());
            return .quit;
        } else self.boardKey(event);
        self.keeper.keep(&self.progress, self.board.isComplete());
        // It may be saved only now, after a failure.
        if (self.menu) |*menu| menu.is_unsaved = self.keeper.is_unsaved;
        return .none;
    }

    pub fn tickInterval(self: *const Trace) ?u32 {
        return if (self.flash_ms > 0) self.flash_ms else null;
    }

    pub fn tick(self: *Trace, elapsed_ms: u32) void {
        self.flash_ms -|= elapsed_ms;
    }

    const undo_hint: kit.widgets.Hint = .{ .key = "Spc", .action = "Undo" };
    const leave_hint: kit.widgets.Hint = .{ .key = "Esc", .action = "Back" };
    const hints = [_]kit.widgets.Hint{
        .{ .key = "FXZC", .action = "Move" },
        undo_hint,
        .{ .key = "Ent", .action = "Reset" },
        menus.menu_hint,
    };

    /// The contacts on the trace of all, and on other boards than Classic the code before them.
    fn titleText(self: *const Trace, buffer: *[40]u8) []const u8 {
        const connected = self.board.connected;
        const count = self.board.layout.contact_count;
        var code: [levels.code_length]u8 = undefined;
        return (if (self.progress.level.tier != .classic)
            std.fmt.bufPrint(buffer, "Trace {s} {d}/{d}", .{ self.progress.level.name(&code), connected, count })
        else
            std.fmt.bufPrint(buffer, "Trace {d}/{d}{s}", .{ connected, count, if (self.board.isComplete()) " Done" else "" })) catch unreachable;
    }

    pub fn render(self: *const Trace, canvas: *kit.Canvas, context: kit.Context) void {
        if (self.menu) |*menu| return kit.ui.draw(menu, canvas, context);
        const theme = context.theme;
        canvas.clear(theme.background);
        drawBoard(canvas, theme, &self.board);
        drawHead(canvas, centre(self.board.head()), if (self.flash_ms > 0) theme.name else theme.highlight, theme.background);

        var buffer: [40]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, theme, self.titleText(&buffer), context.status);
        if (self.board.isComplete()) {
            kit.widgets.drawHintBar(canvas, theme, &menus.done_hints, null);
            menus.drawResult(canvas, theme, self.board.steps(), self.par, self.keeper.is_unsaved);
            return kit.help.offer(context, &menus.done_hints, &.{ undo_hint, leave_hint });
        }
        kit.widgets.drawHintBar(canvas, theme, &hints, null);
        kit.help.offer(context, &hints, &.{leave_hint});
    }
};

var test_canvas: kit.Canvas = .{};

fn press(trace: *Trace, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return trace.handleKey(.{ .key = key, .down = true });
}

/// Opens a board and plays the solver's trace with the keys.
fn solveBoard(trace: *Trace, level: levels.Level) void {
    trace.menu = null;
    trace.open(level);
    for (generator.make(level).solution.slice()) |move| _ = press(trace, .{ .character = switch (move) {
        .up => 'f',
        .down => 'x',
        .left => 'z',
        .right => 'c',
    } });
}

test "the first screen is Classic" {
    const trace: Trace = .{};
    try std.testing.expect(std.meta.eql(board.classic, trace.board.layout));
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("Trace 0/3", trace.titleText(&buffer));
}

test "keys move, undo and reset, and Esc quits" {
    var trace: Trace = .sketched();
    for (0..3) |_| _ = press(&trace, .{ .character = 'C' });
    try std.testing.expectEqual(1, trace.board.connected);
    _ = press(&trace, .{ .named = .down });
    _ = press(&trace, .{ .named = .space });
    try std.testing.expectEqual(1, trace.board.connected);
    _ = press(&trace, .{ .named = .enter });
    try std.testing.expect(std.meta.eql(Board.init(board.classic), trace.board));
    try std.testing.expectEqual(kit.Action.quit, press(&trace, .{ .named = .esc }));
}

test "W, A, S and D steer like F, Z, X and C" {
    var one: Trace = .{};
    var other: Trace = .{};
    for ("fczxxcC", "wdassdD") |arrow, letter| {
        _ = press(&one, .{ .character = arrow });
        _ = press(&other, .{ .character = letter });
        try std.testing.expect(std.meta.eql(one.board, other.board));
    }
}

test "a blocked move flashes the head, and then the app rests" {
    var trace: Trace = .{};
    try std.testing.expectEqual(null, trace.tickInterval());
    _ = press(&trace, .{ .character = 'x' });
    _ = press(&trace, .{ .character = 'x' }); // a chip
    try std.testing.expect(trace.tickInterval() != null);
    trace.tick(100);
    trace.tick(100);
    try std.testing.expectEqual(null, trace.tickInterval());
}

test "Fn+H opens the help, and Esc closes it without leaving the game" {
    var trace: Trace = .sketched();
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var help: kit.help.Layer = .{};
    var held: kit.HeldKeys = .{};
    for ([_]kit.NamedKey{ .help, .esc }, [_]bool{ true, false }) |name, is_open| {
        const event: kit.KeyEvent = .{ .key = .{ .named = name }, .down = true };
        try std.testing.expectEqual(kit.Action.none, help.handleKey(&trace, &held, event, &test_canvas, context));
        try std.testing.expectEqual(is_open, help.is_open);
    }
}

test "every state renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        var trace: Trace = .{};
        trace.render(&test_canvas, context);
        for (board.solution) |key| {
            _ = press(&trace, .{ .character = key });
            trace.render(&test_canvas, context);
        }
        try std.testing.expect(trace.board.isComplete());
        for (levels.Tier.generated) |tier| {
            solveBoard(&trace, .{ .tier = tier, .number = 9999 });
            trace.render(&test_canvas, context);
        }
        // The menu, the field for a code, and a code that is wrong.
        for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .character = 'm' }, .{ .named = .up }, .{ .named = .enter }, .{ .named = .enter } }) |key| {
            _ = press(&trace, key);
            trace.render(&test_canvas, context);
        }
    }
}

test "the hints and the longest title fit" {
    var trace: Trace = .{};
    var buffer: [40]u8 = undefined;
    trace.open(.{ .tier = .expert, .number = 9999 });
    trace.keeper.is_unsaved = true;
    try std.testing.expect(trace.titleText(&buffer).len <= kit.widgets.title_room);
    // The gap after the last hint may go past the edge.
    try std.testing.expect(kit.widgets.roomForPages(&Trace.hints) >= 0);
}

test "a board that is done says so, and Enter goes to the next of its tier" {
    var trace: Trace = .{};
    for (board.solution) |key| _ = press(&trace, .{ .character = key });
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("Trace 3/3 Done", trace.titleText(&buffer));
    _ = press(&trace, .{ .named = .enter });
    try std.testing.expect(trace.progress.level.eql(.{ .tier = .easy, .number = 1 }));
    try std.testing.expectEqualStrings("Trace E-0001 0/3", trace.titleText(&buffer));
    solveBoard(&trace, .{ .tier = .hard, .number = 427 });
    try std.testing.expect(trace.board.isComplete());
    try std.testing.expectEqual(trace.par, trace.board.steps());
    try std.testing.expectEqual(trace.par, trace.progress.best);
    // A held key goes no further than one board.
    _ = trace.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    try std.testing.expectEqual(427, trace.progress.level.number);
    _ = press(&trace, .{ .named = .enter });
    try std.testing.expect(trace.progress.level.eql(.{ .tier = .hard, .number = 428 }));
    try std.testing.expectEqual(0, trace.board.steps());
    // Not done, so Enter starts over.
    for ("fxzcfxzc") |key| _ = press(&trace, .{ .character = key });
    _ = press(&trace, .{ .named = .enter });
    try std.testing.expectEqual(428, trace.progress.level.number);
    try std.testing.expectEqual(0, trace.board.steps());
}

test "the menu opens boards, starts over and closes, and keys with Ctrl or Alt do nothing" {
    var trace: Trace = .sketched();
    _ = trace.handleKey(.{ .key = .{ .character = 'm' }, .down = true, .ctrl = true });
    _ = trace.handleKey(.{ .key = .{ .named = .esc }, .down = true, .alt = true });
    try std.testing.expect(trace.menu == null);
    // Esc closes the menu, and not the game.
    _ = press(&trace, .{ .character = 'm' });
    try std.testing.expectEqual(kit.Action.none, press(&trace, .{ .named = .esc }));
    try std.testing.expect(trace.menu == null);
    try std.testing.expectEqual(5, trace.board.steps());
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .character = 'm' }, .{ .character = 'x' }, .{ .named = .enter } }) |key| _ = press(&trace, key);
    try std.testing.expect(trace.menu == null);
    try std.testing.expectEqual(0, trace.board.steps());
    // Enter a Code is the last row.
    _ = press(&trace, .{ .character = 'm' });
    for (0..7) |_| _ = press(&trace, .{ .character = 'x' });
    _ = press(&trace, .{ .named = .enter });
    for ("h427") |character| _ = press(&trace, .{ .character = character });
    _ = press(&trace, .{ .named = .enter });
    try std.testing.expect(trace.menu == null);
    try std.testing.expect(trace.progress.level.eql(.{ .tier = .hard, .number = 427 }));
    try std.testing.expect(std.meta.eql(generator.make(trace.progress.level).layout, trace.board.layout));
    try std.testing.expectEqual(kit.Action.quit, press(&trace, .{ .named = .esc }));
}

test "the board and the counts are kept, and a broken file or a full disk never stops the game" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &folder);
    var path: [1100]u8 = undefined;
    const file: levels.File = .{ .io = io, .path = try std.fmt.bufPrint(&path, "{s}/trace.conf", .{folder[0..length]}) };
    var trace: Trace = .{};
    trace.load(file);
    try std.testing.expect(trace.progress.level.eql(.{}));
    // Moves alone write nothing.
    _ = press(&trace, .{ .character = 'c' });
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "trace.conf", .{}));
    solveBoard(&trace, .{ .tier = .normal, .number = 7 });
    try std.testing.expect(!trace.keeper.is_unsaved);
    var again: Trace = .{};
    again.load(file);
    // The board was done, so the next one opens.
    try std.testing.expect(again.progress.level.eql(.{ .tier = .normal, .number = 8 }));
    try std.testing.expectEqual(1, again.progress.done[@backingInt(levels.Tier.normal)]);
    try std.testing.expect(std.meta.eql(generator.make(again.progress.level).layout, again.board.layout));
    // One that is started over stays, with its best.
    _ = press(&trace, .{ .named = .space });
    again = .{};
    again.load(file);
    try std.testing.expect(again.progress.level.eql(.{ .tier = .normal, .number = 7 }));
    try std.testing.expectEqual(trace.par, again.progress.best);
    try directory.dir.writeFile(io, .{ .sub_path = "trace.conf", .data = "board ?\n\xff\nnormal nine\n" });
    again = .{};
    again.load(file);
    try std.testing.expect(again.progress.level.eql(.{}));
    // A folder is in its place.
    try directory.dir.deleteFile(io, "trace.conf");
    try directory.dir.createDirPath(io, "trace.conf/inside");
    solveBoard(&again, .{ .tier = .easy, .number = 3 });
    try std.testing.expect(again.keeper.is_unsaved and again.board.isComplete());
}

test "scores that can't be read stay in their file, and those that couldn't be saved are saved later" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &folder);
    var path: [1100]u8 = undefined;
    const file: levels.File = .{ .io = io, .path = try std.fmt.bufPrint(&path, "{s}/trace.conf", .{folder[0..length]}) };
    const scores = "board H-0427\nbest 0\nhard 12 427\n";
    var text: [2 * levels.Progress.max_file_size]u8 = undefined;
    try directory.dir.writeFile(io, .{ .sub_path = "trace.conf", .data = scores });
    try directory.dir.setFilePermissions(io, "trace.conf", .fromMode(0), .{});
    // Nothing stops root.
    if (directory.dir.readFile(io, "trace.conf", &text)) |_| return error.SkipZigTest else |_| {}
    var trace: Trace = .{};
    trace.load(file);
    // M and Enter open the next board, and the game says that it keeps nothing.
    _ = press(&trace, .{ .character = 'm' });
    try std.testing.expect(trace.menu.?.is_unsaved);
    _ = press(&trace, .{ .named = .enter });
    try std.testing.expect(trace.progress.level.eql(.{ .tier = .easy, .number = 1 }));
    solveBoard(&trace, .{ .tier = .easy, .number = 1 });
    try std.testing.expect(trace.keeper.is_unsaved);
    try directory.dir.setFilePermissions(io, "trace.conf", .fromMode(0o600), .{});
    // Also when it can be read again: this game never saw what is in it.
    solveBoard(&trace, .{ .tier = .easy, .number = 2 });
    try std.testing.expectEqualStrings(scores, try directory.dir.readFile(io, "trace.conf", &text));

    // The next game has them. A save that fails is tried again with the next key.
    var again: Trace = .{};
    again.load(file);
    try std.testing.expectEqual(12, again.progress.done[@backingInt(levels.Tier.hard)]);
    try directory.dir.setFilePermissions(io, ".", .fromMode(0o500), .{});
    solveBoard(&again, .{ .tier = .hard, .number = 427 });
    try directory.dir.setFilePermissions(io, ".", .fromMode(0o700), .{});
    try std.testing.expect(again.keeper.is_unsaved);
    try std.testing.expectEqualStrings(scores, try directory.dir.readFile(io, "trace.conf", &text));
    _ = press(&again, .{ .character = 'm' });
    try std.testing.expect(!again.keeper.is_unsaved);
    try std.testing.expectEqual(13, (try file.load()).done[@backingInt(levels.Tier.hard)]);
}

test "random keys keep the trace on the board, and undo leads back to the start" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0x7ace);
    const random = prng.random();
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'f' }, .{ .character = 'x' }, .{ .character = 'z' }, .{ .character = 'c' },
        .{ .named = .up },     .{ .named = .down },   .{ .named = .left },   .{ .named = .right },
        .{ .named = .space },  .{ .named = .enter },  .{ .character = 'q' }, .{ .character = 'm' },
    };
    var trace: Trace = .{};
    for (0..20_000) |step| {
        // Now and then another board, so that the keys try many.
        if (step % 200 == 199) trace.open(.{ .tier = levels.Tier.generated[random.uintLessThan(usize, 4)], .number = random.intRangeAtMost(u16, 1, levels.last_number) });
        // Reset seldom, so that long traces happen too.
        const key = keys[random.uintLessThan(usize, if (random.uintLessThan(u8, 50) == 0) keys.len else keys.len - 3)];
        const action = press(&trace, key);
        if (trace.menu != null) try std.testing.expectEqual(kit.Action.none, action);
        if (random.boolean()) trace.tick(random.uintLessThan(u32, 200));
        const state = &trace.board;
        var contacts: u8 = 0;
        for (state.path[0..state.length], 0..) |cell, index| {
            try std.testing.expect(cell.x < board.columns and cell.y < board.rows);
            try std.testing.expect(state.tile(cell) != .chip);
            try std.testing.expect(state.isOnPath(cell));
            if (state.tile(cell) == .contact) contacts += 1;
            if (index > 0) {
                const last = state.path[index - 1];
                const distance = @abs(@as(i32, cell.x) - last.x) + @abs(@as(i32, cell.y) - last.y);
                try std.testing.expectEqual(1, distance);
            }
            for (state.path[0..index]) |earlier| try std.testing.expect(!earlier.eql(cell));
        }
        try std.testing.expectEqual(contacts, state.connected);
        if (step % 25 == 0) trace.render(&test_canvas, context);
        if (step % 500 == 499) {
            var copy = trace;
            while (copy.board.undo()) {}
            try std.testing.expect(std.meta.eql(Board.init(copy.board.layout), copy.board));
        }
    }
    trace.menu = null;
    try std.testing.expectEqual(kit.Action.quit, press(&trace, .{ .named = .esc }));
}
