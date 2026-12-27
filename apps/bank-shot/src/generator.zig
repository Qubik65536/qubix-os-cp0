//! The arenas that nobody made by hand: a generator, and the solver that proves each arena and measures how hard it is.

const std = @import("std");
const arena = @import("arena.zig");
const levels = @import("levels.zig");

const Cell = arena.Cell;
const Direction = arena.Direction;
const Layout = arena.Layout;
const Level = levels.Level;
const Random = levels.Random;
const Tier = levels.Tier;

const columns = arena.columns;
const rows = arena.rows;
const area = columns * rows;

/// A set of cells, a bit for each.
const Cells = std.bit_set.Static(area);

fn indexOf(cell: Cell) usize {
    return @as(usize, cell.y) * columns + cell.x;
}

fn cellOf(index: usize) Cell {
    return .{ .x = @intCast(index % columns), .y = @intCast(index / columns) };
}

/// What a shot from one place does.
const Shot = struct {
    receiver: ?usize = null,
    /// How often mirrors turn the beam.
    bounces: u8 = 0,
};

/// Follows a beam as Arena.shoot does, without a list of its cells. A test compares the two. With a set it notes the
/// cells that the beam crosses.
fn follow(layout: *const Layout, rover: Cell, facing: Direction, crossed: ?*Cells) Shot {
    var shot: Shot = .{};
    var at = rover;
    var heading = facing;
    // The way back would meet the rover, so the beam always ends.
    while (heading.from(at)) |next| {
        if (next.eql(rover)) return shot;
        const tile = layout.tile(next);
        if (tile == .wall) return shot;
        if (crossed) |cells| cells.set(indexOf(next));
        switch (tile) {
            .receiver => {
                for (layout.receivers(), 0..) |receiver, index| {
                    if (receiver.eql(next)) shot.receiver = index;
                }
                return shot;
            },
            .mirror_falling, .mirror_rising => {
                heading = heading.reflected(tile);
                shot.bounces += 1;
            },
            else => {},
        }
        at = next;
    }
    return shot;
}

/// One key of the game.
pub const Move = enum {
    turn_left,
    turn_right,
    forward,
    back,
    shoot,

    /// Plays the key on an arena. False when it does nothing.
    pub fn play(self: Move, on: *arena.Arena) bool {
        switch (self) {
            .turn_left, .turn_right => on.turn(self == .turn_right),
            .forward, .back => return on.drive(self == .forward),
            .shoot => return on.land(&on.shoot()),
        }
        return true;
    }
};

/// The places of the rover and the receivers that are lit: every state that the game can be in.
const max_states = area * 4 * (1 << arena.max_receivers);

/// No shortest solution is this long: a tier asks for much less.
const max_moves = 120;

/// The keys of a solution.
pub const Moves = struct {
    list: [max_moves]Move = undefined,
    count: u16 = 0,

    pub fn slice(self: *const Moves) []const Move {
        return self.list[0..self.count];
    }
};

/// A state of the game in one number.
const State = struct {
    rover: usize,
    facing: Direction,
    lit: usize,

    fn pack(self: State) u16 {
        return @intCast((self.lit * 4 + @backingInt(self.facing)) * area + self.rover);
    }

    fn unpack(packed_state: u16) State {
        const rest = packed_state / area;
        return .{ .rover = packed_state % area, .facing = @fromBackingInt(@intCast(rest % 4)), .lit = rest / 4 };
    }
};

/// Looks through the states of the game in the order of the keys that they need, so the first solution is a shortest one.
const Search = struct {
    layout: *const Layout,
    /// The shots from every place of the rover that can be reached.
    shots: [area][4]Shot = undefined,
    /// The key that led to a state first, and the state before it.
    came: [max_states]struct { move: Move, before: u16 } = undefined,
    seen: std.bit_set.Array(usize, max_states) = .empty,
    queue: [max_states]u16 = undefined,
    first: usize = 0,
    last: usize = 0,
    /// The most keys of a solution that is wanted.
    longest: u16,

    fn reach(self: *Search, state: State, move: Move, before: u16) void {
        const number = state.pack();
        if (self.seen.isSet(number)) return;
        self.seen.set(number);
        self.came[number] = .{ .move = move, .before = before };
        self.queue[self.last] = number;
        self.last += 1;
    }

    /// Fills the shots from a set of cells.
    fn lookAround(self: *Search, reachable: *const Cells) void {
        var cells = reachable.iterator(.{});
        while (cells.next()) |index| for (std.enums.values(Direction)) |facing| {
            self.shots[index][@backingInt(facing)] = follow(self.layout, cellOf(index), facing, null);
        };
    }

    /// The keys back from a state to the start, turned round.
    fn movesTo(self: *const Search, end: u16) ?Moves {
        const start = self.queue[0];
        var moves: Moves = .{};
        var at = end;
        while (at != start) : (at = self.came[at].before) {
            if (moves.count == self.longest) return null;
            moves.list[moves.count] = self.came[at].move;
            moves.count += 1;
        }
        std.mem.reverse(Move, moves.list[0..moves.count]);
        return moves;
    }

    /// A shortest solution, or null when there is none or it is too long.
    fn run(self: *Search) ?Moves {
        const all = (@as(usize, 1) << @intCast(self.layout.receiver_count)) - 1;
        const start: State = .{ .rover = indexOf(self.layout.start), .facing = self.layout.facing, .lit = 0 };
        self.reach(start, .shoot, 0);
        while (self.first < self.last) {
            const number = self.queue[self.first];
            self.first += 1;
            const state: State = .unpack(number);
            if (state.lit == all) return self.movesTo(number);
            // Shots first, so that of two solutions of one length the one that shoots early is taken.
            if (self.shots[state.rover][@backingInt(state.facing)].receiver) |receiver| {
                self.reach(.{ .rover = state.rover, .facing = state.facing, .lit = state.lit | @as(usize, 1) << @intCast(receiver) }, .shoot, number);
            }
            const right = state.facing.clockwise();
            self.reach(.{ .rover = state.rover, .facing = right, .lit = state.lit }, .turn_right, number);
            self.reach(.{ .rover = state.rover, .facing = right.opposite(), .lit = state.lit }, .turn_left, number);
            for ([_]Move{ .forward, .back }, [_]Direction{ state.facing, state.facing.opposite() }) |move, heading| {
                const next = heading.from(cellOf(state.rover)) orelse continue;
                if (self.layout.tile(next) != .empty) continue;
                self.reach(.{ .rover = indexOf(next), .facing = state.facing, .lit = state.lit }, move, number);
            }
        }
        return null;
    }
};

/// The floor that the rover can reach.
fn reachedFrom(layout: *const Layout, from: Cell) Cells {
    var reached: Cells = .empty;
    var waiting: [area]Cell = undefined;
    var count: usize = 1;
    waiting[0] = from;
    reached.set(indexOf(from));
    while (count > 0) {
        count -= 1;
        const at = waiting[count];
        for (std.enums.values(Direction)) |direction| {
            const next = direction.from(at) orelse continue;
            if (layout.tile(next) != .empty or reached.isSet(indexOf(next))) continue;
            reached.set(indexOf(next));
            waiting[count] = next;
            count += 1;
        }
    }
    return reached;
}

/// How hard an arena is. The solver measures it on the arena itself.
pub const Measure = struct {
    /// The keys of the shortest solution: each turn, each cell driven and each shot.
    par: u16 = 0,
    /// The mirrors that its beams touch, counted for each beam.
    bounces: u16 = 0,
    /// Those of the beam that touches the fewest.
    least_bounces: u16 = 0,
    /// Receivers that no place in reach hits without a mirror.
    hidden: u16 = 0,
};

/// What the arenas of a tier have, and what an arena must measure to be one of them.
const Recipe = struct {
    receivers: u8,
    /// Mirrors and walls that stand anywhere. The receivers have more beside them.
    mirrors: u8,
    walls: u8,
    /// The fewest and the most mirrors on the way that is laid to each receiver.
    beam_bounces: [2]u8,
    /// The most cells from a receiver to the first mirror.
    first_leg: u8,
    /// Whether a side of a receiver may stay open.
    open_sides: bool,
    least_par: u16,
    most_par: u16,
    least_bounces: u16,
    least_hidden: u16,
};

fn recipeOf(tier: Tier) Recipe {
    return switch (tier) {
        .classic => unreachable,
        .easy => .{ .receivers = 2, .mirrors = 2, .walls = 7, .beam_bounces = .{ 1, 1 }, .first_leg = 3, .open_sides = true, .least_par = 6, .most_par = 14, .least_bounces = 2, .least_hidden = 0 },
        .normal => .{ .receivers = 3, .mirrors = 2, .walls = 8, .beam_bounces = .{ 1, 2 }, .first_leg = 2, .open_sides = true, .least_par = 14, .most_par = 26, .least_bounces = 5, .least_hidden = 1 },
        .hard => .{ .receivers = 3, .mirrors = 2, .walls = 10, .beam_bounces = .{ 2, 3 }, .first_leg = 1, .open_sides = false, .least_par = 22, .most_par = 40, .least_bounces = 7, .least_hidden = 3 },
        .expert => .{ .receivers = 4, .mirrors = 2, .walls = 10, .beam_bounces = .{ 2, 4 }, .first_leg = 1, .open_sides = false, .least_par = 30, .most_par = 60, .least_bounces = 10, .least_hidden = 4 },
    };
}

/// An arena with a solution that the rules accept.
pub const Puzzle = struct {
    layout: Layout,
    solution: Moves,
    measure: Measure,
};

/// The most states that the solver looks at for a board, and the most attempts. They bound the work, whatever the code.
const max_work = 100_000;
const max_attempts = 1_200;

/// The rover can reach at least so many cells.
const least_floor = 45;
/// The receivers are at least so many cells from each other.
const least_apart = 4;

fn anyCell(random: *Random) Cell {
    return cellOf(random.below(area));
}

fn anyMirror(random: *Random) arena.Tile {
    return if (random.below(2) == 0) .mirror_falling else .mirror_rising;
}

/// Puts tiles onto free floor, but not where a beam was laid.
fn scatter(random: *Random, layout: *Layout, kept: *const Cells, count: u8, mirrors: bool) void {
    var left = count;
    // Most tries find a place. The limit is there so that the work has one.
    for (0..200) |_| {
        if (left == 0) return;
        const cell = anyCell(random);
        if (layout.tile(cell) != .empty or kept.isSet(indexOf(cell))) continue;
        layout.tiles[cell.y][cell.x] = if (mirrors) anyMirror(random) else .wall;
        left -= 1;
    }
}

fn apart(a: Cell, b: Cell) u32 {
    return @abs(@as(i32, a.x) - b.x) + @abs(@as(i32, a.y) - b.y);
}

/// Lays the way of a beam backwards from a receiver, over free floor and with a mirror at each corner. It notes the cells
/// that must stay free. False when something is in the way.
fn layBeam(random: *Random, layout: *Layout, kept: *Cells, receiver: Cell, bounces: usize, first_leg: usize) bool {
    var at = receiver;
    var heading: Direction = @fromBackingInt(@intCast(random.below(4)));
    for (0..bounces + 1) |leg| {
        const steps = 1 + random.below(if (leg == 0) first_leg else 6);
        for (0..steps) |step| {
            at = heading.from(at) orelse return false;
            if (layout.tile(at) != .empty) return false;
            const is_corner = leg < bounces and step + 1 == steps;
            if (is_corner and kept.isSet(indexOf(at))) return false;
            kept.set(indexOf(at));
        }
        if (leg == bounces) return true;
        const mirror = anyMirror(random);
        layout.tiles[at.y][at.x] = mirror;
        heading = heading.reflected(mirror);
    }
    unreachable;
}

/// How often places for the receivers, and a way for the beam of each, are tried.
const place_tries = 60;
const beam_tries = 40;

/// The receivers, each with a beam that can reach it, and walls on its other sides.
fn placeReceivers(random: *Random, layout: *Layout, kept: *Cells, recipe: Recipe) bool {
    var cells: [arena.max_receivers]Cell = undefined;
    var placed: usize = 0;
    var tries: usize = 0;
    while (placed < recipe.receivers) : (tries += 1) {
        if (tries == place_tries) return false;
        const cell = anyCell(random);
        const crowded = for (cells[0..placed]) |other| {
            if (apart(cell, other) < least_apart) break true;
        } else false;
        if (crowded) continue;
        cells[placed] = cell;
        placed += 1;
    }
    // In reading order.
    std.mem.sort(Cell, cells[0..placed], {}, struct {
        fn before(_: void, a: Cell, b: Cell) bool {
            return indexOf(a) < indexOf(b);
        }
    }.before);
    for (cells[0..placed]) |cell| layout.addReceiver(cell);
    for (cells[0..placed]) |cell| {
        const bounces = recipe.beam_bounces[0] + random.below(recipe.beam_bounces[1] - recipe.beam_bounces[0] + 1);
        for (0..beam_tries) |_| {
            var tried = layout.*;
            var tried_kept = kept.*;
            if (!layBeam(random, &tried, &tried_kept, cell, bounces, recipe.first_leg)) continue;
            layout.* = tried;
            kept.* = tried_kept;
            break;
        } else return false;
    }
    for (cells[0..placed]) |cell| for (std.enums.values(Direction)) |side| {
        const beside = side.from(cell) orelse continue;
        if (layout.tile(beside) != .empty or kept.isSet(indexOf(beside))) continue;
        if (recipe.open_sides and random.below(3) == 0) continue;
        layout.tiles[beside.y][beside.x] = .wall;
    };
    return true;
}

/// Notes what the beams of a solution cross.
fn crossedBy(layout: *const Layout, moves: []const Move, measure: *Measure) Cells {
    var crossed: Cells = .empty;
    var played: arena.Arena = .init(layout.*);
    measure.least_bounces = std.math.maxInt(u16);
    for (moves) |move| {
        if (move == .shoot) {
            const shot = follow(layout, played.rover, played.facing, &crossed);
            measure.bounces += shot.bounces;
            measure.least_bounces = @min(measure.least_bounces, shot.bounces);
        }
        _ = move.play(&played);
    }
    return crossed;
}

/// The work of making a board, counted and not timed, so that a test can check its bound.
const Work = struct {
    attempts: u32 = 0,
    /// States of the game that the solver looked at.
    states: u32 = 0,
    fell_back: bool = false,
};

/// One attempt at an arena, or null when it isn't good enough for the tier.
fn attemptAt(level: Level, attempt: u32, work: *Work) ?Puzzle {
    const recipe = recipeOf(level.tier);
    var random: Random = .init(level, attempt);
    work.attempts += 1;
    var layout: Layout = .{};
    var kept: Cells = .empty;
    if (!placeReceivers(&random, &layout, &kept, recipe)) return null;
    scatter(&random, &layout, &kept, recipe.mirrors, true);
    scatter(&random, &layout, &kept, recipe.walls, false);
    layout.start = anyCell(&random);
    if (layout.tile(layout.start) != .empty) return null;
    layout.facing = @fromBackingInt(@intCast(random.below(4)));
    const reachable = reachedFrom(&layout, layout.start);
    if (reachable.count() < least_floor) return null;

    var search: Search = .{ .layout = &layout, .longest = recipe.most_par };
    search.lookAround(&reachable);
    var measure: Measure = .{};
    for (0..layout.receiver_count) |receiver| {
        var is_hit = false;
        var is_hidden = true;
        var cells = reachable.iterator(.{});
        while (cells.next()) |index| for (search.shots[index]) |shot| {
            if (shot.receiver != receiver) continue;
            is_hit = true;
            if (shot.bounces > 0) continue;
            is_hidden = false;
            // From the start without a mirror: too easy.
            if (index == indexOf(layout.start)) return null;
        };
        if (!is_hit) return null;
        measure.hidden += @intFromBool(is_hidden);
    }
    if (measure.hidden < recipe.least_hidden) return null;

    const found = search.run();
    work.states += @intCast(search.first);
    const moves = found orelse return null;
    measure.par = moves.count;
    if (measure.par < recipe.least_par) return null;
    const crossed = crossedBy(&layout, moves.slice(), &measure);
    if (measure.least_bounces == 0 or measure.bounces < recipe.least_bounces) return null;
    // Mirrors that the solution doesn't need and floor that is closed off become walls. Where the rover can't go, a wall
    // only takes shots away, so no shorter solution comes from that, and this one stays.
    for (0..area) |index| {
        const cell = cellOf(index);
        const tile = layout.tile(cell);
        if (tile == .receiver or crossed.isSet(index) or reachable.isSet(index)) continue;
        layout.tiles[cell.y][cell.x] = .wall;
    }
    return .{ .layout = layout, .solution = moves, .measure = measure };
}

/// Numbers of each tier whose first attempt is good. A test makes them all.
const good_numbers = [_][16]u16{
    .{ 1, 3, 18, 22, 32, 34, 36, 38, 41, 42, 49, 52, 54, 58, 61, 66 },
    .{ 4, 9, 16, 18, 75, 98, 124, 136, 140, 141, 151, 152, 208, 242, 248, 256 },
    .{ 10, 125, 136, 196, 200, 209, 236, 245, 278, 280, 303, 314, 349, 352, 404, 408 },
    .{ 141, 656, 669, 1048, 1449, 1714, 1958, 2143, 2343, 2386, 2429, 2526, 2763, 3468, 3587, 3638 },
};

/// The arena for a code whose attempts all failed: that of a number known to be good.
fn fallback(level: Level, work: *Work) Puzzle {
    work.fell_back = true;
    const numbers = &good_numbers[@backingInt(level.tier) - @backingInt(Tier.easy)];
    return attemptAt(.{ .tier = level.tier, .number = numbers[level.number % numbers.len] }, 0, work).?;
}

fn makeCounted(level: Level, work: *Work) Puzzle {
    for (0..max_attempts) |attempt| {
        if (work.states + max_states > max_work) break;
        if (attemptAt(level, @intCast(attempt), work)) |puzzle| return puzzle;
    }
    return fallback(level, work);
}

/// The keys of the shortest solution of Classic. A test asks the solver.
pub const classic_par = 3;

/// The arena of a level, the same on every computer.
pub fn make(level: Level) Puzzle {
    std.debug.assert(level.tier != .classic);
    var work: Work = .{};
    return makeCounted(level, &work);
}

/// A shortest solution of an arena of any kind. The tests ask it about Classic.
fn solve(layout: *const Layout) ?Moves {
    var search: Search = .{ .layout = layout, .longest = max_moves };
    search.lookAround(&reachedFrom(layout, layout.start));
    return search.run();
}

/// An arena as text, as in arena.zig.
fn textOf(layout: *const Layout, buffer: *[rows * (columns + 1)]u8) []const u8 {
    for (0..rows) |y| {
        for (0..columns) |x| buffer[y * (columns + 1) + x] = switch (layout.tiles[y][x]) {
            .empty => '.',
            .wall => '#',
            .mirror_falling => '\\',
            .mirror_rising => '/',
            .receiver => 'o',
        };
        buffer[y * (columns + 1) + columns] = '\n';
    }
    buffer[@as(usize, layout.start.y) * (columns + 1) + layout.start.x] = 'r';
    return buffer[0 .. buffer.len - 1];
}

/// Plays a solution on the real arena: every key must do something, and the last one must finish it. It gives the cells
/// that the beams cross.
fn expectSolved(layout: Layout, moves: []const Move) !Cells {
    var played: arena.Arena = .init(layout);
    var crossed: Cells = .empty;
    for (moves) |move| {
        try std.testing.expect(!played.isComplete());
        if (move == .shoot) {
            const beam = played.shoot();
            for (beam.cells[0..beam.count]) |cell| crossed.set(indexOf(cell));
        }
        try std.testing.expect(move.play(&played));
    }
    try std.testing.expect(played.isComplete());
    return crossed;
}

test "the solver finds the shortest solution of Classic" {
    const moves = solve(&arena.classic).?;
    _ = try expectSolved(arena.classic, moves.slice());
    try std.testing.expectEqual(classic_par, moves.count);
}

/// Checks what makes an arena fair to look at: enough floor and none closed off, no mirror that the solution doesn't
/// need, and receivers apart from each other that the start can't hit without a mirror.
fn expectSound(layout: *const Layout, recipe: Recipe, crossed: *const Cells) !void {
    const reachable = reachedFrom(layout, layout.start);
    try std.testing.expect(reachable.count() >= least_floor);
    try std.testing.expectEqual(arena.Tile.empty, layout.tile(layout.start));
    try std.testing.expectEqual(recipe.receivers, layout.receiver_count);
    for (layout.receivers(), 0..) |receiver, index| {
        try std.testing.expectEqual(arena.Tile.receiver, layout.tile(receiver));
        for (layout.receivers()[0..index]) |other| {
            try std.testing.expect(apart(receiver, other) >= least_apart);
            try std.testing.expect(indexOf(other) < indexOf(receiver));
        }
    }
    for (0..area) |index| switch (layout.tile(cellOf(index))) {
        .mirror_falling, .mirror_rising => try std.testing.expect(crossed.isSet(index)),
        // Floor out of reach is there only for a beam.
        .empty => try std.testing.expect(reachable.isSet(index) or crossed.isSet(index)),
        .wall, .receiver => {},
    };
    for (std.enums.values(Direction)) |facing| {
        const shot = follow(layout, layout.start, facing, null);
        try std.testing.expect(shot.receiver == null or shot.bounces > 0);
    }
}

test "hundreds of arenas of each tier are solved by the real rules, and keep to their recipe" {
    var before: Measure = .{};
    for (Tier.generated) |tier| {
        const recipe = recipeOf(tier);
        const count = 400;
        var sum: Measure = .{};
        for (0..count) |index| {
            // Over the whole range of numbers.
            const level: Level = .{ .tier = tier, .number = @intCast(1 + index * 9998 / (count - 1)) };
            var work: Work = .{};
            const puzzle = makeCounted(level, &work);
            // The bound of the work, in states and attempts.
            try std.testing.expect(work.states <= max_work + max_states and work.attempts <= max_attempts + 1);
            const crossed = try expectSolved(puzzle.layout, puzzle.solution.slice());
            try expectSound(&puzzle.layout, recipe, &crossed);
            const measure = puzzle.measure;
            try std.testing.expectEqual(puzzle.solution.count, measure.par);
            try std.testing.expect(measure.par >= recipe.least_par and measure.par <= recipe.most_par);
            try std.testing.expect(measure.least_bounces > 0 and measure.bounces >= recipe.least_bounces);
            try std.testing.expect(measure.hidden >= recipe.least_hidden);
            sum.par += measure.par;
            sum.bounces += measure.bounces;
            sum.hidden += measure.hidden;
        }
        // Each tier is harder than the one before it, on average.
        try std.testing.expect(sum.par > before.par and sum.bounces > before.bounces and sum.hidden > before.hidden);
        before = sum;
    }
}

test "the solver's beam is the beam of the real arena, from every place" {
    for (Tier.generated) |tier| for (1..30) |number| {
        const layout = make(.{ .tier = tier, .number = @intCast(number) }).layout;
        for (0..area) |index| {
            const rover = cellOf(index);
            if (layout.tile(rover) != .empty) continue;
            for (std.enums.values(Direction)) |facing| {
                const real: arena.Beam = (arena.Arena{ .layout = layout, .rover = rover, .facing = facing }).shoot();
                var crossed: Cells = .empty;
                const shot = follow(&layout, rover, facing, &crossed);
                try std.testing.expectEqual(real.receiver, shot.receiver);
                var bounces: usize = 0;
                var real_crossed: Cells = .empty;
                for (real.cells[0..real.count]) |cell| {
                    real_crossed.set(indexOf(cell));
                    bounces += @intFromBool(layout.tile(cell) == .mirror_falling or layout.tile(cell) == .mirror_rising);
                }
                try std.testing.expectEqual(bounces, shot.bounces);
                try std.testing.expect(crossed.eql(real_crossed));
            }
        }
    };
}

/// The number of a state that the real arena is in.
fn stateOf(played: *const arena.Arena) u16 {
    var lit: usize = 0;
    for (played.lit, 0..) |is_lit, index| lit |= @as(usize, @intFromBool(is_lit)) << @intCast(index);
    return (State{ .rover = indexOf(played.rover), .facing = played.facing, .lit = lit }).pack();
}

/// The fewest keys that finish an arena, found with nothing but the real rules.
fn leastKeys(layout: Layout) !u16 {
    const Entry = struct { played: arena.Arena, keys: u16 };
    var seen: std.bit_set.Array(usize, max_states) = .empty;
    const entries = try std.testing.allocator.alloc(Entry, max_states);
    defer std.testing.allocator.free(entries);
    entries[0] = .{ .played = .init(layout), .keys = 0 };
    var last: usize = 1;
    var first: usize = 0;
    while (first < last) : (first += 1) for (std.enums.values(Move)) |move| {
        var played = entries[first].played;
        if (!move.play(&played) or seen.isSet(stateOf(&played))) continue;
        if (played.isComplete()) return entries[first].keys + 1;
        seen.set(stateOf(&played));
        entries[last] = .{ .played = played, .keys = entries[first].keys + 1 };
        last += 1;
    };
    return error.TestUnexpectedResult;
}

test "no solution is shorter than par, by the real rules alone" {
    try std.testing.expectEqual(classic_par, try leastKeys(arena.classic));
    for (Tier.generated) |tier| for (1..16) |number| {
        const puzzle = make(.{ .tier = tier, .number = @intCast(number) });
        try std.testing.expectEqual(puzzle.measure.par, try leastKeys(puzzle.layout));
    };
}

test "the solver sees when there is no solution, or none that is short enough" {
    var layout = arena.classic;
    var search: Search = .{ .layout = &layout, .longest = classic_par - 1 };
    search.lookAround(&reachedFrom(&layout, layout.start));
    try std.testing.expectEqual(null, search.run());
    // Walls all around the start.
    for (std.enums.values(Direction)) |side| {
        const beside = side.from(layout.start).?;
        layout.tiles[beside.y][beside.x] = .wall;
    }
    try std.testing.expectEqual(null, solve(&layout));
}

test "a state has a number of its own" {
    for ([_]State{
        .{ .rover = 0, .facing = .up, .lit = 0 },
        .{ .rover = area - 1, .facing = .left, .lit = 15 },
        .{ .rover = 52, .facing = .down, .lit = 6 },
    }) |state| {
        try std.testing.expect(state.pack() < max_states);
        try std.testing.expectEqualDeep(state, State.unpack(state.pack()));
    }
}

test "the arenas for codes that fail are good at the first attempt" {
    for (Tier.generated, good_numbers) |tier, numbers| for (numbers) |number| {
        var work: Work = .{};
        const puzzle = attemptAt(.{ .tier = tier, .number = number }, 0, &work) orelse return error.TestUnexpectedResult;
        try std.testing.expectEqualDeep(puzzle.layout, make(.{ .tier = tier, .number = number }).layout);
        _ = try expectSolved(puzzle.layout, puzzle.solution.slice());
    };
    // Any code gets one of them.
    for ([_]u16{ 1, 16, 427, 9999 }) |number| {
        var work: Work = .{};
        const puzzle = fallback(.{ .tier = .expert, .number = number }, &work);
        try std.testing.expect(work.fell_back and work.attempts == 1);
        _ = try expectSolved(puzzle.layout, puzzle.solution.slice());
    }
}

test "a code always gives the same arena" {
    const known = [_]struct { Level, u16, []const u8 }{
        .{
            .{ .tier = .easy, .number = 1 }, 14,
            \\.........#.o#..
            \\...r...#.......
            \\...#......./.#.
            \\..#..#....\..o.
            \\.............#.
            \\...............
            \\#......###.....
        },
        .{
            .{ .tier = .normal, .number = 1 }, 15,
            \\..#........#o\#
            \\#............/#
            \\..#.........###
            \\....#...#.r../o
            \\...#o...##....#
            \\#..#\..........
            \\........#..../.
        },
        .{
            .{ .tier = .hard, .number = 427 }, 22,
            \\/...\.....#....
            \\o#../......##.#
            \\###............
            \\.#o#.../...#...
            \\..\..../#....r.
            \\..#.....##.#...
            \\....##.###\o#..
        },
        .{
            .{ .tier = .expert, .number = 9999 }, 34,
            \\/o#..#o#...#/\#
            \\.#.././.......#
            \\.#.#.../.......
            \\...#....#..#...
            \\.#.#.#.\o#.##.#
            \\\.../..##..#o/#
            \\........r...###
        },
    };
    for (known) |case| {
        const level, const par, const text = case;
        const puzzle = make(level);
        var buffer: [rows * (columns + 1)]u8 = undefined;
        try std.testing.expectEqualStrings(text, textOf(&puzzle.layout, &buffer));
        try std.testing.expectEqual(par, puzzle.measure.par);
        try std.testing.expectEqualDeep(puzzle.layout, make(level).layout);
    }
    // The text doesn't say where the rover faces.
    for ([_]Direction{ .up, .up, .right, .down }, known) |facing, case| try std.testing.expectEqual(facing, make(case[0]).layout.facing);
}

test "different codes give different arenas" {
    var texts: [100][rows * (columns + 1)]u8 = undefined;
    for (&texts, 1..) |*text, number| _ = textOf(&make(.{ .tier = .normal, .number = @intCast(number) }).layout, text);
    for (&texts, 0..) |*text, index| for (texts[0..index]) |*other| try std.testing.expect(!std.mem.eql(u8, text, other));
}
