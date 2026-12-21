//! The Bank Shot screen: the arena in a frame, the rover, and its beam drawn cell by cell as it
//! travels. The title counts the receivers lit.

const std = @import("std");
const kit = @import("kit");
const arena = @import("arena.zig");

const Arena = arena.Arena;
const Beam = arena.Beam;
const Cell = arena.Cell;
const Direction = arena.Direction;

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

fn drawArena(canvas: *kit.Canvas, theme: *const kit.Theme) void {
    canvas.stroke(frame, 1, theme.main);
    for (0..arena.rows) |y| for (0..arena.columns) |x| {
        const cell: Cell = .{ .x = @intCast(x), .y = @intCast(y) };
        const at = centre(cell);
        switch (arena.tile(cell)) {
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

pub const BankShot = struct {
    arena: Arena = .{},
    /// The last shot, while it travels and until the rover moves.
    beam: ?Beam = null,
    beam_ms: u32 = 0,
    landed: bool = false,

    /// Steps the beam takes to its end: a cell each, and one more to reach a wall or the edge.
    fn beamSteps(beam: *const Beam) u32 {
        return @intCast(beam.count + @intFromBool(beam.end != .receiver));
    }

    fn fire(self: *BankShot) void {
        self.beam = self.arena.shoot();
        self.beam_ms = 0;
        self.landed = false;
    }

    /// Shows the whole beam and lights what it hit, so that a key never waits for it.
    fn finishBeam(self: *BankShot) void {
        const beam = &(self.beam orelse return);
        if (self.landed) return;
        self.beam_ms = beamSteps(beam) * ms_per_cell;
        _ = self.arena.land(beam);
        self.landed = true;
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

    pub fn handleKey(self: *BankShot, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt) return .none;
        // Turning and driving repeat while a key is held. A shot doesn't: each repeat would
        // start the beam again, so it would never be seen to travel.
        if (event.repeat and (event.is(.space) or event.is(.enter) or event.is(.esc))) return .none;
        if (event.is(.esc)) return .quit;
        self.finishBeam();
        if (event.is(.enter)) {
            self.* = .{};
            return .none;
        }
        if (event.is(.space)) {
            self.fire();
            return .none;
        }
        const key: u8 = switch (event.key) {
            .character => |character| std.ascii.toLower(character),
            .named => |named| switch (named) {
                .up => 'f',
                .down => 'x',
                .left => 'z',
                .right => 'c',
                else => return .none,
            },
        };
        switch (key) {
            'z', 'c' => self.arena.turn(key == 'c'),
            'f', 'x' => if (!self.arena.drive(key == 'f')) return .none,
            else => return .none,
        }
        self.beam = null;
        return .none;
    }

    pub fn tickInterval(self: *const BankShot) ?u32 {
        return if (self.beam != null and !self.landed) ms_per_cell else null;
    }

    pub fn tick(self: *BankShot, elapsed_ms: u32) void {
        const beam = &(self.beam orelse return);
        if (self.landed) return;
        self.beam_ms +|= elapsed_ms;
        if (self.beam_ms >= beamSteps(beam) * ms_per_cell) self.finishBeam();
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

    const fire_hint: kit.widgets.Hint = .{ .key = "spc", .action = "fire" };
    const reset_hint: kit.widgets.Hint = .{ .key = "ent", .action = "reset" };

    fn hints(self: *const BankShot) [3]kit.widgets.Hint {
        return .{
            .{ .key = "z/c", .action = "turn" },
            .{ .key = "f/x", .action = "drive" },
            if (self.arena.isComplete()) reset_hint else fire_hint,
        };
    }

    /// The key that the hint bar has no room for, for the help.
    fn otherKey(self: *const BankShot) kit.widgets.Hint {
        return if (self.arena.isComplete()) fire_hint else reset_hint;
    }

    pub fn render(self: *const BankShot, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        drawArena(canvas, theme);
        self.drawBeam(canvas, theme);
        for (arena.receivers, self.arena.lit) |cell, is_lit| drawReceiver(canvas, theme, centre(cell), is_lit);
        drawRover(canvas, theme, centre(self.arena.rover), self.arena.facing);

        var buffer: [32]u8 = undefined;
        const done = if (self.arena.isComplete()) " done" else "";
        const title = std.fmt.bufPrint(&buffer, "bank shot {d}/{d}{s}", .{ self.arena.litCount(), arena.receivers.len, done }) catch unreachable;
        kit.widgets.drawTitleBar(canvas, theme, title, context.status);
        const bar = self.hints();
        kit.widgets.drawHintBar(canvas, theme, &bar, null);
        kit.help.offer(context, &bar, &.{self.otherKey()});
    }
};

var test_canvas: kit.Canvas = .{};
var test_bank_shot: BankShot = .{};

fn press(bank_shot: *BankShot, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return bank_shot.handleKey(.{ .key = key, .down = true });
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
    try std.testing.expectEqual(arena.start.x + 2, bank_shot.arena.rover.x);
}

test "the keys of the design light both receivers, and Enter resets" {
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    for ("_zf_") |key| _ = press(bank_shot, if (key == '_') .{ .named = .space } else .{ .character = key });
    bank_shot.finishBeam();
    try std.testing.expect(bank_shot.arena.isComplete());
    _ = press(bank_shot, .{ .named = .enter });
    try std.testing.expectEqual(0, bank_shot.arena.litCount());
    try std.testing.expect(bank_shot.arena.rover.eql(arena.start));
    try std.testing.expectEqual(kit.Action.quit, press(bank_shot, .{ .named = .esc }));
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
    // The key that the hints leave out, before the end and after it.
    try std.testing.expectEqualStrings("ent", bank_shot.otherKey().key);
    bank_shot.arena.lit = @splat(true);
    try std.testing.expectEqualStrings("spc", bank_shot.otherKey().key);
    for (bank_shot.hints()) |hint| try std.testing.expect(!std.mem.eql(u8, hint.key, "spc"));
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
    }
}

test "random keys keep the rover on open floor and count each receiver once" {
    const theme = kit.BuiltInTheme.orange.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0xba4c);
    const random = prng.random();
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'f' }, .{ .character = 'x' }, .{ .character = 'z' }, .{ .character = 'c' },
        .{ .named = .up },     .{ .named = .down },   .{ .named = .left },   .{ .named = .right },
        .{ .named = .space },  .{ .character = 'F' }, .{ .named = .enter },
    };
    const bank_shot = &test_bank_shot;
    bank_shot.* = .{};
    for (0..5000) |step| {
        const was_lit = bank_shot.arena.lit;
        const key = keys[random.uintLessThan(usize, if (random.uintLessThan(u8, 40) == 0) keys.len else keys.len - 1)];
        const is_reset = key == .named and key.named == .enter;
        _ = press(bank_shot, key);
        if (random.boolean()) bank_shot.tick(random.uintLessThan(u32, 300));
        const rover = bank_shot.arena.rover;
        try std.testing.expect(rover.x < arena.columns and rover.y < arena.rows);
        try std.testing.expectEqual(arena.Tile.empty, arena.tile(rover));
        // A receiver stays lit until Enter, and the count is the receivers lit, each once.
        if (!is_reset) for (was_lit, bank_shot.arena.lit) |before, after| try std.testing.expect(!before or after);
        try std.testing.expectEqual(std.mem.count(bool, &bank_shot.arena.lit, &.{true}), bank_shot.arena.litCount());
        try std.testing.expect(bank_shot.arena.litCount() <= arena.receivers.len);
        if (bank_shot.beam) |*beam| for (beam.cells[0..beam.count]) |cell| {
            try std.testing.expect(cell.x < arena.columns and cell.y < arena.rows);
            try std.testing.expect(arena.tile(cell) != .wall);
        };
        if (step % 25 == 0) bank_shot.render(&test_canvas, context);
    }
    try std.testing.expectEqual(kit.Action.quit, press(bank_shot, .{ .named = .esc }));
}
