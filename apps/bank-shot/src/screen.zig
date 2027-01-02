//! The Bank Shot screen: the arena in a frame, the rover, and its beam drawn cell by cell as it
//! travels. The title counts the receivers lit. Esc opens the menu with the other arenas.

const std = @import("std");
const kit = @import("kit");
const arena = @import("arena.zig");
const generator = @import("generator.zig");
const guides = @import("guide.zig");
const levels = @import("levels.zig");
const menus = @import("menu.zig");

const Arena = arena.Arena;
const Beam = arena.Beam;
const Cell = arena.Cell;
const Direction = arena.Direction;
const Menu = menus.Menu;

const frame: kit.Rect = .{ .x = 9, .y = 22, .w = 302, .h = 128 };
/// How long the beam takes to cross one cell.
const ms_per_cell = 20;

/// The centre of a cell, on the corner of four pixels, so that shapes around it are symmetric.
fn centre(cell: Cell) [2]i32 {
    return .{ 20 + 20 * @as(i32, cell.x), 32 + 18 * @as(i32, cell.y) };
}

fn offset(point: [2]i32, heading: Direction, horizontal: i32, vertical: i32) [2]i32 {
    return switch (heading) {
        .up => .{ point[0], point[1] - vertical },
        .down => .{ point[0], point[1] + vertical },
        .left => .{ point[0] - horizontal, point[1] },
        .right => .{ point[0] + horizontal, point[1] },
    };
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

/// A rectangle around the rover's centre, drawn for a rover facing right, turned the way the
/// rover faces.
fn turned(local: kit.Rect, facing: Direction) kit.Rect {
    return switch (facing) {
        .right => local,
        .down => .{ .x = -local.y - local.h, .y = local.x, .w = local.h, .h = local.w },
        .left => .{ .x = -local.x - local.w, .y = -local.y - local.h, .w = local.w, .h = local.h },
        .up => .{ .x = local.y, .y = -local.x - local.w, .w = local.h, .h = local.w },
    };
}

fn fillTurned(canvas: *kit.Canvas, at: [2]i32, facing: Direction, local: kit.Rect, color: kit.Color) void {
    const rect = turned(local, facing);
    canvas.fill(.{ .x = at[0] + rect.x, .y = at[1] + rect.y, .w = rect.w, .h = rect.h }, color);
}

fn drawRover(canvas: *kit.Canvas, theme: *const kit.Theme, at: [2]i32, facing: Direction) void {
    for ([_]i32{ -8, 5 }) |track| {
        fillTurned(canvas, at, facing, .{ .x = -8, .y = track, .w = 16, .h = 3 }, theme.main);
        for (0..4) |tread| {
            const x = -7 + 4 * @as(i32, @intCast(tread));
            fillTurned(canvas, at, facing, .{ .x = x, .y = track, .w = 2, .h = 3 }, theme.name);
        }
    }
    fillTurned(canvas, at, facing, .{ .x = -6, .y = -5, .w = 12, .h = 10 }, theme.highlight);
    fillTurned(canvas, at, facing, .{ .x = -4, .y = -3, .w = 8, .h = 6 }, theme.background);
    fillTurned(canvas, at, facing, .{ .x = 0, .y = -1, .w = 13, .h = 2 }, theme.highlight);
}

fn drawWall(canvas: *kit.Canvas, theme: *const kit.Theme, at: [2]i32) void {
    const crate: kit.Rect = .{ .x = at[0] - 9, .y = at[1] - 8, .w = 18, .h = 16 };
    canvas.fill(crate, theme.tile);
    canvas.stroke(crate, 2, theme.main);
    for ([_]i32{ -5, -1, 3 }) |x| canvas.fill(.{ .x = at[0] + x, .y = at[1] - 4, .w = 2, .h = 8 }, theme.main);
}

fn drawMirror(canvas: *kit.Canvas, theme: *const kit.Theme, at: [2]i32, mirror: arena.Tile) void {
    const box: kit.Rect = .{ .x = at[0] - 8, .y = at[1] - 8, .w = 16, .h = 16 };
    canvas.fill(box, theme.tile);
    canvas.stroke(box, 1, theme.main);
    for (0..12) |step| {
        const along: i32 = @intCast(step);
        const y = if (mirror == .mirror_falling) at[1] - 7 + along else at[1] + 5 - along;
        canvas.fill(.{ .x = at[0] - 7 + along, .y = y, .w = 2, .h = 2 }, theme.name);
    }
}

fn drawReceiver(canvas: *kit.Canvas, theme: *const kit.Theme, at: [2]i32, is_lit: bool) void {
    fillDisc(canvas, at, 8, theme.highlight);
    fillDisc(canvas, at, 5, if (is_lit) theme.highlight else theme.main);
    if (is_lit) fillDisc(canvas, at, 2, theme.name);
}

fn drawArena(canvas: *kit.Canvas, theme: *const kit.Theme, layout: *const arena.Layout) void {
    canvas.stroke(frame, 1, theme.main);
    for (0..arena.rows) |y| for (0..arena.columns) |x| {
        const cell: Cell = .{ .x = @intCast(x), .y = @intCast(y) };
        const at = centre(cell);
        switch (layout.tile(cell)) {
            .empty => canvas.fill(.{ .x = at[0] - 1, .y = at[1] - 1, .w = 2, .h = 2 }, theme.main),
            .wall => drawWall(canvas, theme, at),
            .mirror_falling, .mirror_rising => |mirror| drawMirror(canvas, theme, at, mirror),
            .receiver => {},
        }
    };
}

/// A line two pixels wide between two points on the same row or column.
fn drawSegment(canvas: *kit.Canvas, from: [2]i32, to: [2]i32, color: kit.Color) void {
    canvas.fill(.{
        .x = @min(from[0], to[0]) - 1,
        .y = @min(from[1], to[1]) - 1,
        .w = @as(i32, @intCast(@abs(to[0] - from[0]))) + 2,
        .h = @as(i32, @intCast(@abs(to[1] - from[1]))) + 2,
    }, color);
}

/// What each lesson of the guide waits for, where it isn't only read.
const Goal = enum(usize) { shoot = 1, move = 2, light = 3, _ };

const lessons = [_]guides.Lesson{
    .{ .text = &.{ "Light all receivers, the round", "targets, with the beam of the rover.", "The beam flies straight, and each", "slanted mirror turns it by a corner.", "A wall stops it." } },
    .{ .text = &.{ "Space fires. Follow the beam from the", "rover from mirror to mirror." }, .task = "Fire with Space, and watch the beam." },
    .{ .text = &.{ "Z and C turn the rover. F drives it", "ahead and X back. So do A, D, W, S." }, .task = "Turn with Z, then drive with F." },
    .{ .text = &.{ "A receiver that is lit stays lit.", "Trace the way back from the next one", "to find the place to shoot from.", "Enter puts all back to the start." }, .task = "Light both receivers." },
    .{ .text = &.{ "Par is the fewest keys there are:", "each turn, each cell and each shot", "is one. Enter opens the next arena,", "and the menu has harder ones." } },
    guides.last,
};

/// The guide with an arena of its own. That of the game waits aside, with its steps.
const Practice = struct {
    guide: guides.Guide = .{ .lessons = &lessons },
    arena: Arena,
    steps: u16,
    has_turned: bool = false,
    has_driven: bool = false,
};

pub const BankShot = struct {
    arena: Arena = .{},
    /// The keys of the shortest solution of this arena.
    par: u16 = generator.classic_par,
    /// The keys since the start of the rover: each turn, each cell driven and each shot.
    steps: u16 = 0,
    /// The last shot, while it travels and until the rover moves.
    beam: ?Beam = null,
    beam_ms: u32 = 0,
    landed: bool = false,
    menu: ?Menu = null,
    practice: ?Practice = null,
    /// Which arena this is, and what was done before.
    progress: levels.Progress = .{},
    /// Without a file nothing is kept, as in the snapshots.
    keeper: levels.Keeper = .{ .about = "What Bank Shot keeps." },

    /// Steps the beam takes to its end: a cell each, and one more to reach a wall or the edge.
    fn beamSteps(beam: *const Beam) u32 {
        return @intCast(beam.count + @intFromBool(beam.end != .receiver));
    }

    /// Counts a key, until all receivers are lit.
    fn count(self: *BankShot) void {
        if (!self.arena.isComplete()) self.steps = @min(self.steps + 1, menus.most_steps);
    }

    fn fire(self: *BankShot) void {
        self.count();
        self.beam = self.arena.shoot();
        self.beam_ms = 0;
        self.landed = false;
    }

    /// Shows the whole beam and lights what it hit, so that a key never waits for it.
    fn finishBeam(self: *BankShot) void {
        const beam = &(self.beam orelse return);
        if (self.landed) return;
        self.beam_ms = beamSteps(beam) * ms_per_cell;
        self.landed = true;
        if (self.arena.land(beam) and self.arena.isComplete() and self.practice == null) self.progress.finish(self.steps);
    }

    fn startOver(self: *BankShot) void {
        self.arena = .init(self.arena.layout);
        self.steps = 0;
        self.beam = null;
        self.landed = false;
    }

    /// Lays out the arena of the progress.
    fn setUp(self: *BankShot) void {
        self.arena.layout, self.par = if (self.progress.level.tier == .classic) .{ arena.classic, generator.classic_par } else made: {
            const puzzle = generator.make(self.progress.level);
            break :made .{ puzzle.layout, puzzle.measure.par };
        };
        self.startOver();
    }

    fn open(self: *BankShot, level: levels.Level) void {
        self.progress.open(level);
        self.setUp();
    }

    /// Goes on with the arena that the file names. Call it once, before the first frame.
    pub fn load(self: *BankShot, file: levels.File) void {
        self.keeper.file = file;
        self.progress = self.keeper.load();
        self.setUp();
        if (!self.progress.has_seen_guide) self.openGuide();
    }

    /// The arena as the design pictures it. For the documentation's snapshot.
    pub fn sketched() BankShot {
        return .{};
    }

    /// The first shot of the design's arena, landed in a receiver. For the documentation's
    /// snapshot.
    pub fn firstShot() BankShot {
        var bank_shot: BankShot = .{};
        bank_shot.fire();
        bank_shot.finishBeam();
        return bank_shot;
    }

    fn startPractice(self: *BankShot) void {
        self.arena = .init(arena.classic);
        self.steps = 0;
        self.beam = null;
        self.landed = false;
    }

    fn openGuide(self: *BankShot) void {
        self.practice = .{ .arena = self.arena, .steps = self.steps };
        self.startPractice();
    }

    /// The arena from before is back.
    fn putBack(self: *BankShot) void {
        const practice = self.practice orelse return;
        self.startPractice();
        self.arena = practice.arena;
        self.steps = practice.steps;
        self.practice = null;
    }

    /// Nothing that happens here counts.
    fn practiceKey(self: *BankShot, practice: *Practice, event: kit.KeyEvent) void {
        const guide = &practice.guide;
        switch (guide.handleKey(event)) {
            .stay => return,
            .begin => {
                practice.has_turned = false;
                practice.has_driven = false;
                return self.startPractice();
            },
            .leave => {
                self.putBack();
                self.progress.has_seen_guide = true;
                return;
            },
            .play => {},
        }
        if (event.repeat and event.is(.space)) return;
        const was = .{ self.arena.facing, self.arena.rover };
        if (event.is(.enter)) {
            if (!event.repeat) self.startPractice();
        } else if (event.is(.space)) {
            self.finishBeam();
            self.fire();
        } else {
            self.finishBeam();
            _ = self.move(event);
            practice.has_turned = practice.has_turned or self.arena.facing != was[0];
            practice.has_driven = practice.has_driven or !self.arena.rover.eql(was[1]);
        }
        if (guide.at == @backingInt(Goal.move) and practice.has_turned and practice.has_driven) guide.finish();
        self.judge();
    }

    /// Tells the guide when a beam has done what its lesson asks for.
    fn judge(self: *BankShot) void {
        const practice = &(self.practice orelse return);
        if (!self.landed) return;
        switch (@as(Goal, @fromBackingInt(practice.guide.at))) {
            .shoot => practice.guide.finish(),
            .light => if (self.arena.isComplete()) practice.guide.finish(),
            else => {},
        }
    }

    fn menuKey(self: *BankShot, menu: *Menu, event: kit.KeyEvent) kit.Action {
        const choice = menu.handleKey(event);
        if (choice == .stay) return .none;
        self.menu = null;
        switch (choice) {
            .stay, .close => {},
            .start_over => self.startOver(),
            .guide => self.openGuide(),
            .quit => return .quit,
            .open => |level| self.open(level),
        }
        return .none;
    }

    /// Turns or drives the rover. False when the key does neither, or something is in the way.
    fn move(self: *BankShot, event: kit.KeyEvent) bool {
        const key: u8 = switch (event.key) {
            .character => |character| std.ascii.toLower(character),
            .named => |named| switch (named) {
                .up => 'f',
                .down => 'x',
                .left => 'z',
                .right => 'c',
                else => return false,
            },
        };
        switch (key) {
            // The left thumb lies on W, A, S and D.
            'z', 'a', 'c', 'd' => self.arena.turn(key == 'c' or key == 'd'),
            'f', 'w', 'x', 's' => if (!self.arena.drive(key == 'f' or key == 'w')) return false,
            else => return false,
        }
        self.beam = null;
        return true;
    }

    fn arenaKey(self: *BankShot, event: kit.KeyEvent) void {
        // Turning and driving repeat while a key is held. A shot doesn't: each repeat would
        // start the beam again, so it would never be seen to travel.
        if (event.repeat and (event.is(.space) or event.is(.enter))) return;
        const was_complete = self.arena.isComplete();
        self.finishBeam();
        if (event.is(.enter)) {
            // Enter during the last beam shows its end, and only the next Enter goes on.
            if (was_complete) self.open(self.progress.following()) else if (!self.arena.isComplete()) self.startOver();
            return;
        }
        if (event.is(.space)) return self.fire();
        if (menus.isMenuKey(event)) {
            self.menu = .{ .game = "Bank Shot", .progress = self.progress, .par = self.par, .is_unsaved = self.keeper.is_unsaved };
            return;
        }
        if (self.move(event)) self.count();
    }

    pub fn handleKey(self: *BankShot, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt) return .none;
        var action: kit.Action = .none;
        if (self.practice) |*practice| {
            self.practiceKey(practice, event);
            if (self.practice != null) return .none;
        } else if (self.menu) |*menu| {
            action = self.menuKey(menu, event);
            // The arena of the guide isn't the one of the progress.
            if (self.practice != null) return .none;
        } else self.arenaKey(event);
        self.keeper.keep(&self.progress, self.arena.isComplete());
        // It may be saved only now, after a failure.
        if (self.menu) |*menu| menu.is_unsaved = self.keeper.is_unsaved;
        return action;
    }

    pub fn tickInterval(self: *const BankShot) ?u32 {
        return if (self.beam != null and !self.landed) ms_per_cell else null;
    }

    pub fn tick(self: *BankShot, elapsed_ms: u32) void {
        const beam = &(self.beam orelse return);
        if (self.landed) return;
        self.beam_ms +|= elapsed_ms;
        if (self.beam_ms >= beamSteps(beam) * ms_per_cell) {
            self.finishBeam();
            if (self.practice != null) return self.judge();
            self.keeper.keep(&self.progress, self.arena.isComplete());
        }
    }

    /// Draws as much of the beam as has travelled, from the centre of the rover.
    fn drawBeam(self: *const BankShot, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const beam = &(self.beam orelse return);
        const steps = self.beam_ms / ms_per_cell;
        var last = centre(self.arena.rover);
        for (beam.cells[0..@min(beam.count, steps)]) |cell| {
            const next = centre(cell);
            drawSegment(canvas, last, next, theme.highlight);
            last = next;
        }
        if (steps < beamSteps(beam) or beam.end == .receiver) return;
        // To the face of what stopped it.
        const end = switch (beam.end) {
            .edge => offset(last, beam.heading, 10, 9),
            .wall => offset(last, beam.heading, 11, 10),
            .rover, .receiver => offset(last, beam.heading, 12, 10),
        };
        drawSegment(canvas, last, end, theme.highlight);
    }

    const fire_hint: kit.widgets.Hint = .{ .key = "Spc", .action = "Fire" };
    const reset_hint: kit.widgets.Hint = .{ .key = "Ent", .action = "Reset" };
    const move_hints = [_]kit.widgets.Hint{
        .{ .key = "Z/C", .action = "Turn" },
        .{ .key = "F/X", .action = "Drive" },
    };

    fn hints(self: *const BankShot) []const kit.widgets.Hint {
        return if (self.arena.isComplete()) &menus.done_hints else &(move_hints ++ .{ fire_hint, menus.menu_hint });
    }

    /// The keys that the hint bar has no room for, for the help.
    fn otherKeys(self: *const BankShot) []const kit.widgets.Hint {
        return if (self.arena.isComplete()) &(move_hints ++ .{ fire_hint, menus.other_menu_hint }) else &.{ reset_hint, menus.other_menu_hint };
    }

    /// The receivers lit of all, and on other arenas than Classic the code before them.
    fn titleText(self: *const BankShot, buffer: *[40]u8) []const u8 {
        const lit = self.arena.litCount();
        const count_all = self.arena.layout.receiver_count;
        var code: [levels.code_length]u8 = undefined;
        return (if (self.progress.level.tier != .classic)
            std.fmt.bufPrint(buffer, "Bank Shot {s} {d}/{d}", .{ self.progress.level.name(&code), lit, count_all })
        else
            std.fmt.bufPrint(buffer, "Bank Shot {d}/{d}{s}", .{ lit, count_all, if (self.arena.isComplete()) " Done" else "" })) catch unreachable;
    }

    pub fn render(self: *const BankShot, canvas: *kit.Canvas, context: kit.Context) void {
        if (self.menu) |*menu| return kit.ui.draw(menu, canvas, context);
        const theme = context.theme;
        const layout = &self.arena.layout;
        canvas.clear(theme.background);
        drawArena(canvas, theme, layout);
        self.drawBeam(canvas, theme);
        for (layout.receivers(), self.arena.lit[0..layout.receiver_count]) |cell, is_lit| drawReceiver(canvas, theme, centre(cell), is_lit);
        drawRover(canvas, theme, centre(self.arena.rover), self.arena.facing);

        if (self.practice) |*practice| {
            kit.widgets.drawTitleBar(canvas, theme, "Bank Shot", context.status);
            practice.guide.draw(canvas, theme);
            return kit.help.offer(context, self.hints(), self.otherKeys());
        }

        var buffer: [40]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, theme, self.titleText(&buffer), context.status);
        menus.drawHints(canvas, theme, self.hints());
        if (self.arena.isComplete()) menus.drawResult(canvas, theme, self.steps, self.par, self.keeper.is_unsaved);
        kit.help.offer(context, self.hints(), self.otherKeys());
    }
};

var test_canvas: kit.Canvas = .{};
var test_bank_shot: BankShot = .{};

fn press(bank_shot: *BankShot, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return bank_shot.handleKey(.{ .key = key, .down = true });
}

/// Opens the file with the guide closed, as if it had been there before.
fn loadPast(bank_shot: *BankShot, file: levels.File) void {
    bank_shot.load(file);
    bank_shot.putBack();
}

/// F in the menu goes up from the first row to Quit.
fn quit(bank_shot: *BankShot) kit.Action {
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .named = .esc }, .{ .character = 'f' } }) |key| std.debug.assert(press(bank_shot, key) == .none);
    return press(bank_shot, .{ .named = .enter });
}

/// Opens an arena and plays the solver's keys, except the last shot's way.
fn solveArena(bank_shot: *BankShot, level: levels.Level) void {
    bank_shot.menu = null;
    bank_shot.open(level);
    for (generator.make(level).solution.slice()) |move| _ = press(bank_shot, switch (move) {
        .turn_left => .{ .character = 'z' },
        .turn_right => .{ .character = 'c' },
        .forward => .{ .character = 'f' },
        .back => .{ .character = 'x' },
        .shoot => .{ .named = .space },
    });
}

test "the first screen is Classic" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    try std.testing.expect(std.meta.eql(arena.classic, bank_shot.arena.layout));
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("Bank Shot 0/2", bank_shot.titleText(&buffer));
}

test "the beam travels, then lights the receiver, and the app rests" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    try std.testing.expectEqual(null, bank_shot.tickInterval());
    _ = press(bank_shot, .{ .named = .space });
    try std.testing.expectEqual(ms_per_cell, bank_shot.tickInterval());
    bank_shot.tick(60);
    try std.testing.expectEqual(0, bank_shot.arena.litCount());
    for (0..20) |_| bank_shot.tick(ms_per_cell);
    try std.testing.expectEqual(1, bank_shot.arena.litCount());
    try std.testing.expectEqual(null, bank_shot.tickInterval());
    // The same receiver again counts once.
    _ = press(bank_shot, .{ .named = .space });
    _ = press(bank_shot, .{ .character = 'c' });
    try std.testing.expectEqual(1, bank_shot.arena.litCount());
    try std.testing.expectEqual(null, bank_shot.beam);
}

test "a held Space fires once, and a held key drives on" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    _ = press(bank_shot, .{ .named = .space });
    bank_shot.tick(60);
    const travelled = bank_shot.beam_ms;
    _ = bank_shot.handleKey(.{ .key = .{ .named = .space }, .down = true, .repeat = true });
    try std.testing.expectEqual(travelled, bank_shot.beam_ms);
    try std.testing.expect(!bank_shot.landed);
    bank_shot.* = .{};
    _ = press(bank_shot, .{ .character = 'f' });
    _ = bank_shot.handleKey(.{ .key = .{ .character = 'f' }, .down = true, .repeat = true });
    try std.testing.expectEqual(arena.classic.start.x + 2, bank_shot.arena.rover.x);
}

test "W, A, S and D drive like F, Z, X and C" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    for ("fczx", "wdas") |arrow, letter| {
        bank_shot.startOver();
        _ = press(bank_shot, .{ .character = arrow });
        const expected = .{ bank_shot.arena.rover, bank_shot.arena.facing, bank_shot.steps };
        bank_shot.startOver();
        _ = press(bank_shot, .{ .character = letter });
        try std.testing.expect(std.meta.eql(expected, .{ bank_shot.arena.rover, bank_shot.arena.facing, bank_shot.steps }));
    }
}

test "the keys of the design light both receivers, and Enter resets before the end and goes on after it" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    for ("_zf") |key| _ = press(bank_shot, if (key == '_') .{ .named = .space } else .{ .character = key });
    try std.testing.expectEqual(1, bank_shot.arena.litCount());
    _ = press(bank_shot, .{ .named = .enter });
    try std.testing.expectEqual(0, bank_shot.arena.litCount());
    try std.testing.expect(bank_shot.arena.rover.eql(arena.classic.start));
    try std.testing.expectEqual(0, bank_shot.steps);
    for ("_zf_") |key| _ = press(bank_shot, if (key == '_') .{ .named = .space } else .{ .character = key });
    // Enter while the last beam travels shows its end.
    _ = press(bank_shot, .{ .named = .enter });
    try std.testing.expect(bank_shot.arena.isComplete());
    try std.testing.expectEqual(4, bank_shot.steps);
    try std.testing.expectEqual(4, bank_shot.progress.best);
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("Bank Shot 2/2 Done", bank_shot.titleText(&buffer));
    // A held key goes no further, and keys after the end count no more.
    _ = bank_shot.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    _ = press(bank_shot, .{ .character = 'z' });
    try std.testing.expectEqual(4, bank_shot.steps);
    _ = press(bank_shot, .{ .named = .enter });
    try std.testing.expect(bank_shot.progress.level.eql(.{ .tier = .easy, .number = 1 }));
    try std.testing.expectEqualStrings("Bank Shot E-0001 0/2", bank_shot.titleText(&buffer));
    try std.testing.expect(bank_shot.arena.rover.eql(bank_shot.arena.layout.start));
    try std.testing.expectEqual(0, bank_shot.steps);
    try std.testing.expectEqual(kit.Action.quit, quit(bank_shot));
}

test "Fn+H opens the help, and Esc closes it without leaving the game" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var help: kit.help.Layer = .{};
    var held: kit.HeldKeys = .{};
    for ([_]kit.NamedKey{ .help, .esc }, [_]bool{ true, false }) |name, is_open| {
        const event: kit.KeyEvent = .{ .key = .{ .named = name }, .down = true };
        try std.testing.expectEqual(kit.Action.none, help.handleKey(bank_shot, &held, event, &test_canvas, context));
        try std.testing.expectEqual(is_open, help.is_open);
    }
    // Every key is in the hints or in the help, before the end and after it.
    for ([_]bool{ false, true }) |is_done| {
        if (is_done) bank_shot.arena.lit = .{ true, true, false, false };
        try std.testing.expectEqual(is_done, bank_shot.arena.isComplete());
        try std.testing.expect(menus.widthOf(bank_shot.hints()) <= kit.width);
        for ([_][]const u8{ "Z/C", "F/X", "Spc", "Ent", "M", "Esc" }) |key| {
            var found: usize = 0;
            for ([_][]const kit.widgets.Hint{ bank_shot.hints(), bank_shot.otherKeys() }) |list| {
                for (list) |hint| found += @intFromBool(std.mem.eql(u8, hint.key, key));
            }
            try std.testing.expectEqual(1, found);
        }
    }
}

test "Esc opens and closes the menu, and never ends the game" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    _ = press(bank_shot, .{ .character = 'f' });
    for (0..9) |index| {
        try std.testing.expectEqual(kit.Action.none, press(bank_shot, .{ .named = .esc }));
        // A key that is held does nothing more.
        _ = bank_shot.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true });
        try std.testing.expectEqual(index % 2 == 0, bank_shot.menu != null);
    }
    try std.testing.expectEqual(1, bank_shot.steps);
}

test "the guide can be done with both groups of keys, and the arena waits behind it" {
    try guides.check(&lessons);
    const bank_shot = &test_bank_shot;
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    for ([_][2]u8{ .{ 'z', 'f' }, .{ 'a', 'w' } }) |letters| {
        const turn: @FieldType(kit.KeyEvent, "key") = .{ .character = letters[0] };
        const drive: @FieldType(kit.KeyEvent, "key") = .{ .character = letters[1] };
        bank_shot.* = .{};
        _ = press(bank_shot, drive);
        bank_shot.openGuide();
        _ = press(bank_shot, .{ .named = .enter });
        for ([_][]const @FieldType(kit.KeyEvent, "key"){ &.{.{ .named = .space }}, &.{ turn, drive }, &.{ .{ .named = .space }, turn, drive, .{ .named = .space } } }, 1..) |keys, at| {
            try std.testing.expectEqual(at, bank_shot.practice.?.guide.at);
            _ = press(bank_shot, .{ .named = .enter });
            for (keys) |key| {
                try std.testing.expectEqual(.trying, bank_shot.practice.?.guide.state);
                _ = press(bank_shot, key);
                while (bank_shot.tickInterval()) |interval| bank_shot.tick(interval);
                bank_shot.render(&test_canvas, context);
            }
            try std.testing.expectEqual(.done, bank_shot.practice.?.guide.state);
            _ = press(bank_shot, .{ .named = .enter });
        }
        for (0..2) |_| _ = press(bank_shot, .{ .named = .enter });
        try std.testing.expect(bank_shot.practice == null and bank_shot.progress.has_seen_guide);
        try std.testing.expectEqual(1, bank_shot.steps);
        try std.testing.expectEqual(0, bank_shot.progress.done[0]);
    }
}

test "the solver's keys light every receiver on the screen too, in par" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    var buffer: [40]u8 = undefined;
    for (levels.Tier.generated) |tier| for ([_]u16{ 1, 427, 9999 }) |number| {
        solveArena(bank_shot, .{ .tier = tier, .number = number });
        for (0..100) |_| bank_shot.tick(ms_per_cell);
        try std.testing.expect(bank_shot.arena.isComplete());
        try std.testing.expectEqual(bank_shot.par, bank_shot.steps);
        try std.testing.expectEqual(bank_shot.par, bank_shot.progress.best);
        try std.testing.expect(bank_shot.titleText(&buffer).len <= kit.widgets.title_room);
        _ = press(bank_shot, .{ .named = .enter });
        try std.testing.expect(bank_shot.progress.level.eql(.{ .tier = tier, .number = levels.after(number) }));
    };
}

test "the menu opens arenas, starts over and closes, and keys with Ctrl or Alt do nothing" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    _ = press(bank_shot, .{ .character = 'c' });
    _ = bank_shot.handleKey(.{ .key = .{ .character = 'm' }, .down = true, .ctrl = true });
    _ = bank_shot.handleKey(.{ .key = .{ .named = .esc }, .down = true, .alt = true });
    try std.testing.expect(bank_shot.menu == null);
    // Esc closes the menu, and not the game.
    _ = press(bank_shot, .{ .character = 'm' });
    try std.testing.expectEqual(kit.Action.none, press(bank_shot, .{ .named = .esc }));
    try std.testing.expect(bank_shot.menu == null);
    try std.testing.expectEqual(1, bank_shot.steps);
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .character = 'm' }, .{ .character = 'x' }, .{ .named = .enter } }) |key| _ = press(bank_shot, key);
    try std.testing.expect(bank_shot.menu == null);
    try std.testing.expectEqual(0, bank_shot.steps);
    try std.testing.expectEqual(arena.classic.facing, bank_shot.arena.facing);
    // Enter a Code is the third row from the end.
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .character = 'm' }, .{ .character = 'f' }, .{ .character = 'f' }, .{ .character = 'f' }, .{ .named = .enter } }) |key| _ = press(bank_shot, key);
    for ("h427") |character| _ = press(bank_shot, .{ .character = character });
    _ = press(bank_shot, .{ .named = .enter });
    try std.testing.expect(bank_shot.menu == null);
    try std.testing.expect(bank_shot.progress.level.eql(.{ .tier = .hard, .number = 427 }));
    try std.testing.expect(std.meta.eql(generator.make(bank_shot.progress.level).layout, bank_shot.arena.layout));
}

test "the arena and the counts are kept, and a broken file or a full disk never stops the game" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &folder);
    var path: [1100]u8 = undefined;
    const file: levels.File = .{ .io = io, .path = try std.fmt.bufPrint(&path, "{s}/bank-shot.conf", .{folder[0..length]}) };
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    loadPast(bank_shot, file);
    try std.testing.expect(bank_shot.progress.level.eql(.{}));
    // Keys alone write nothing.
    _ = press(bank_shot, .{ .character = 'c' });
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "bank-shot.conf", .{}));
    solveArena(bank_shot, .{ .tier = .normal, .number = 7 });
    // Leaving while the last beam travels counts too.
    try std.testing.expect(!bank_shot.arena.isComplete());
    const par = bank_shot.par;
    try std.testing.expectEqual(kit.Action.quit, quit(bank_shot));
    try std.testing.expect(!bank_shot.keeper.is_unsaved);
    bank_shot.* = .{};
    loadPast(bank_shot, file);
    // The arena was done, so the next one opens.
    try std.testing.expect(bank_shot.progress.level.eql(.{ .tier = .normal, .number = 8 }));
    try std.testing.expectEqual(1, bank_shot.progress.done[@backingInt(levels.Tier.normal)]);
    try std.testing.expect(std.meta.eql(generator.make(bank_shot.progress.level).layout, bank_shot.arena.layout));
    // One that is started over stays, with its best. The end of a beam saves by itself.
    solveArena(bank_shot, .{ .tier = .normal, .number = 7 });
    for (0..100) |_| bank_shot.tick(ms_per_cell);
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .character = 'm' }, .{ .character = 'x' }, .{ .named = .enter } }) |key| _ = press(bank_shot, key);
    bank_shot.* = .{};
    loadPast(bank_shot, file);
    try std.testing.expect(bank_shot.progress.level.eql(.{ .tier = .normal, .number = 7 }));
    try std.testing.expectEqual(par, bank_shot.progress.best);
    try directory.dir.writeFile(io, .{ .sub_path = "bank-shot.conf", .data = "board ?\n\xff\nnormal nine\n" });
    bank_shot.* = .{};
    loadPast(bank_shot, file);
    try std.testing.expect(bank_shot.progress.level.eql(.{}));
    // A folder is in its place.
    try directory.dir.deleteFile(io, "bank-shot.conf");
    try directory.dir.createDirPath(io, "bank-shot.conf/inside");
    solveArena(bank_shot, .{ .tier = .easy, .number = 3 });
    for (0..100) |_| bank_shot.tick(ms_per_cell);
    try std.testing.expect(bank_shot.keeper.is_unsaved and bank_shot.arena.isComplete());
}

test "the rover renders facing every way, in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        test_bank_shot = .firstShot();
        for (0..4) |_| {
            _ = press(&test_bank_shot, .{ .character = 'c' });
            _ = press(&test_bank_shot, .{ .named = .space });
            test_bank_shot.render(&test_canvas, context);
        }
        // Each tier while the last beam travels, and at its end.
        for (levels.Tier.generated) |tier| {
            solveArena(&test_bank_shot, .{ .tier = tier, .number = 9999 });
            for (0..60) |_| {
                test_bank_shot.render(&test_canvas, context);
                test_bank_shot.tick(ms_per_cell);
            }
            try std.testing.expect(test_bank_shot.arena.isComplete());
        }
        // The menu, the field for a code, and a code that is wrong.
        for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .character = 'm' }, .{ .character = 'f' }, .{ .character = 'w' }, .{ .character = 'f' }, .{ .named = .enter }, .{ .named = .enter } }) |key| {
            _ = press(&test_bank_shot, key);
            test_bank_shot.render(&test_canvas, context);
        }
    }
}

test "scores that can't be read stay in their file, and those that couldn't be saved are saved later" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &folder);
    var path: [1100]u8 = undefined;
    const file: levels.File = .{ .io = io, .path = try std.fmt.bufPrint(&path, "{s}/bank-shot.conf", .{folder[0..length]}) };
    const scores = "board H-0427\nbest 0\nhard 12 427\n";
    var text: [2 * levels.Progress.max_file_size]u8 = undefined;
    try directory.dir.writeFile(io, .{ .sub_path = "bank-shot.conf", .data = scores });
    try directory.dir.setFilePermissions(io, "bank-shot.conf", .fromMode(0), .{});
    // Nothing stops root.
    if (directory.dir.readFile(io, "bank-shot.conf", &text)) |_| return error.SkipZigTest else |_| {}
    var bank_shot: BankShot = .{};
    loadPast(&bank_shot, file);
    // M and Enter open the next board, and the game says that it keeps nothing.
    _ = press(&bank_shot, .{ .character = 'm' });
    try std.testing.expect(bank_shot.menu.?.is_unsaved);
    _ = press(&bank_shot, .{ .named = .enter });
    try std.testing.expect(bank_shot.progress.level.eql(.{ .tier = .easy, .number = 1 }));
    solveArena(&bank_shot, .{ .tier = .easy, .number = 1 });
    try std.testing.expect(bank_shot.keeper.is_unsaved);
    try directory.dir.setFilePermissions(io, "bank-shot.conf", .fromMode(0o600), .{});
    // Also when it can be read again: this game never saw what is in it.
    solveArena(&bank_shot, .{ .tier = .easy, .number = 2 });
    try std.testing.expectEqualStrings(scores, try directory.dir.readFile(io, "bank-shot.conf", &text));

    // The next game has them. A save that fails is tried again with the next key.
    var again: BankShot = .{};
    loadPast(&again, file);
    try std.testing.expectEqual(12, again.progress.done[@backingInt(levels.Tier.hard)]);
    try directory.dir.setFilePermissions(io, ".", .fromMode(0o500), .{});
    solveArena(&again, .{ .tier = .hard, .number = 427 });
    // The last beam lands.
    while (again.tickInterval()) |interval| again.tick(interval);
    try directory.dir.setFilePermissions(io, ".", .fromMode(0o700), .{});
    try std.testing.expect(again.keeper.is_unsaved);
    try std.testing.expectEqualStrings(scores, try directory.dir.readFile(io, "bank-shot.conf", &text));
    _ = press(&again, .{ .character = 'm' });
    try std.testing.expect(!again.keeper.is_unsaved);
    try std.testing.expectEqual(13, (try file.load()).done[@backingInt(levels.Tier.hard)]);
}

test "random keys keep the rover on open floor and count each receiver once" {
    const theme = kit.BuiltInTheme.orange.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0xba4c);
    const random = prng.random();
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'f' }, .{ .character = 'x' }, .{ .character = 'z' }, .{ .character = 'c' },
        .{ .named = .up },     .{ .named = .down },   .{ .named = .left },   .{ .named = .right },
        .{ .named = .space },  .{ .character = 'F' }, .{ .character = 'm' }, .{ .named = .enter },
    };
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    for (0..20_000) |step| {
        // Now and then another arena, so that the keys try many.
        if (step % 200 == 199) bank_shot.open(.{ .tier = levels.Tier.generated[random.uintLessThan(usize, 4)], .number = random.intRangeAtMost(u16, 1, levels.last_number) });
        const was_lit = bank_shot.arena.lit;
        const was_steps = bank_shot.steps;
        const key = keys[random.uintLessThan(usize, if (random.uintLessThan(u8, 40) == 0) keys.len else keys.len - 2)];
        const is_reset = key == .named and key.named == .enter;
        const had_menu = bank_shot.menu != null;
        const action = press(bank_shot, key);
        if (had_menu) try std.testing.expectEqual(kit.Action.none, action);
        if (!is_reset) try std.testing.expect(bank_shot.steps == was_steps or bank_shot.steps == was_steps + 1);
        if (random.boolean()) bank_shot.tick(random.uintLessThan(u32, 300));
        const rover = bank_shot.arena.rover;
        try std.testing.expect(rover.x < arena.columns and rover.y < arena.rows);
        try std.testing.expectEqual(arena.Tile.empty, bank_shot.arena.tile(rover));
        // A receiver stays lit until Enter, and the count is the receivers lit, each once.
        if (!is_reset) for (was_lit, bank_shot.arena.lit) |before, after| try std.testing.expect(!before or after);
        try std.testing.expectEqual(std.mem.count(bool, &bank_shot.arena.lit, &.{true}), bank_shot.arena.litCount());
        try std.testing.expect(bank_shot.arena.litCount() <= bank_shot.arena.layout.receiver_count);
        if (bank_shot.beam) |*beam| for (beam.cells[0..beam.count]) |cell| {
            try std.testing.expect(cell.x < arena.columns and cell.y < arena.rows);
            try std.testing.expect(bank_shot.arena.tile(cell) != .wall);
        };
        if (step % 25 == 0) bank_shot.render(&test_canvas, context);
    }
    bank_shot.putBack();
    bank_shot.menu = null;
    try std.testing.expectEqual(kit.Action.quit, quit(bank_shot));
}
