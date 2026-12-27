//! The boards that nobody made by hand: a generator, and the solver that proves each board and measures how hard it is.

const std = @import("std");
const board = @import("board.zig");
const levels = @import("levels.zig");

const Cell = board.Cell;
const Direction = board.Direction;
const Layout = board.Layout;
const Level = levels.Level;
const Random = levels.Random;
const Tier = levels.Tier;

const columns = board.columns;
const rows = board.rows;
const area = columns * rows;

/// A set of cells, a bit for each. A row has 16 bits, and the last is never free, so that a step to the side can't
/// reach the next row.
const Cells = u128;
const stride = columns + 1;
const Index = u7;

const whole_board: Cells = filled: {
    var cells: Cells = 0;
    for (0..rows) |y| cells |= ((1 << columns) - 1) << (y * stride);
    break :filled cells;
};

fn indexOf(cell: Cell) Index {
    return @intCast(@as(usize, cell.y) * stride + cell.x);
}

fn bitOf(index: Index) Cells {
    return @as(Cells, 1) << index;
}

fn cellOf(index: Index) Cell {
    return .{ .x = @intCast(index % stride), .y = @intCast(index / stride) };
}

/// The cells and their neighbours.
fn spread(cells: Cells) Cells {
    return cells | (cells << 1) | (cells >> 1) | (cells << stride) | (cells >> stride);
}

/// The cell one step away. At the edge it is a cell that is never free.
fn step(index: Index, direction: Direction) Index {
    return switch (direction) {
        .up => index -% stride,
        .down => index +% stride,
        .left => index -% 1,
        .right => index +% 1,
    };
}

pub const max_contacts = 6;
/// Farther than any way on the board.
const unreachable_far = 1000;

/// A board as the solver needs it.
const Field = struct {
    /// Every cell without a chip.
    free: Cells,
    start: Index,
    contacts: []const Index,
    /// The steps from each cell to each contact around the chips, when the trace may cross itself.
    distance: [max_contacts][128]u16 = undefined,
    /// The steps from a contact through all others of a set, when the trace may cross itself.
    tour: [1 << max_contacts][max_contacts]u16 = undefined,

    fn init(free: Cells, start: Index, contacts: []const Index) Field {
        var field: Field = .{ .free = free, .start = start, .contacts = contacts };
        for (contacts, 0..) |contact, which| fillDistances(&field.distance[which], free, contact);
        for (0..@as(usize, 1) << @intCast(contacts.len)) |set| for (contacts, 0..) |contact, from| {
            field.tour[set][from] = if (set == 0) 0 else field.least(set, contact);
        };
        return field;
    }

    fn fillDistances(distances: *[128]u16, free: Cells, from: Index) void {
        distances.* = @splat(unreachable_far);
        var reached = bitOf(from);
        var edge = reached;
        var steps: u16 = 0;
        while (edge != 0) : (steps += 1) {
            var left = edge;
            while (left != 0) : (left &= left - 1) distances[@ctz(left)] = steps;
            edge = spread(edge) & free & ~reached;
            reached |= edge;
        }
    }

    /// The fewest steps from a cell through a set of contacts, when the trace may cross itself. The real way is at
    /// least as long.
    fn least(self: *const Field, set: usize, from: Index) u16 {
        if (set == 0) return 0;
        var best: u16 = std.math.maxInt(u16);
        var left = set;
        while (left != 0) : (left &= left - 1) {
            const contact = @ctz(left);
            best = @min(best, self.distance[contact][from] + self.tour[set & ~(@as(usize, 1) << @intCast(contact))][contact]);
        }
        return best;
    }
};

/// The moves of a solution. No way is longer than the board has cells.
pub const Moves = struct {
    list: [area]Direction = undefined,
    count: u16 = 0,

    pub fn slice(self: *const Moves) []const Direction {
        return self.list[0..self.count];
    }

    fn turns(self: *const Moves) u16 {
        var count: u16 = 0;
        for (self.slice()[1..], self.slice()[0 .. self.count - 1]) |move, before| count += @intFromBool(move != before);
        return count;
    }
};

/// Finds the shortest trace through all contacts. It tries every way of the least length that is possible, then those
/// that are longer, step by step.
const Search = struct {
    field: *const Field,
    /// How many cells it may still try.
    budget: u32,
    moves: Moves = .{},

    const Found = enum { solved, none, too_much_work };

    /// The solution, or null when there is none or the work was too much.
    fn run(self: *Search, longest: u16) Found {
        const all = (@as(usize, 1) << @intCast(self.field.contacts.len)) - 1;
        var limit = self.field.least(all, self.field.start);
        while (limit <= longest) : (limit += 1) {
            const result = self.from(self.field.start, self.field.free & ~bitOf(self.field.start), all, 0, limit);
            if (result != .none) return result;
        }
        return .none;
    }

    fn from(self: *Search, at: Index, open: Cells, set: usize, count: u16, limit: u16) Found {
        if (set == 0) {
            self.moves.count = count;
            return .solved;
        }
        if (self.budget == 0) return .too_much_work;
        self.budget -= 1;
        for (std.enums.values(Direction)) |direction| {
            const next = step(at, direction);
            if (open & bitOf(next) == 0) continue;
            var left = set;
            for (self.field.contacts, 0..) |contact, which| {
                if (contact == next) left &= ~(@as(usize, 1) << @intCast(which));
            }
            if (count + 1 + self.field.least(left, next) > limit) continue;
            self.moves.list[count] = direction;
            const result = self.from(next, open & ~bitOf(next), left, count + 1, limit);
            if (result != .none) return result;
        }
        return .none;
    }
};

/// The length of the trace when it always goes straight to the nearest contact, or null when it gets stuck.
fn greedy(field: *const Field) ?u16 {
    var open = field.free & ~bitOf(field.start);
    var at = field.start;
    var set = (@as(usize, 1) << @intCast(field.contacts.len)) - 1;
    var length: u16 = 0;
    while (set != 0) {
        var nearest: ?usize = null;
        var distances: [128]u16 = undefined;
        // From the end of the trace, around the trace itself.
        Field.fillDistances(&distances, open, at);
        for (field.contacts, 0..) |contact, which| {
            if (set & (@as(usize, 1) << @intCast(which)) == 0 or distances[contact] == unreachable_far) continue;
            if (nearest == null or distances[contact] < distances[field.contacts[nearest.?]]) nearest = which;
        }
        const target = field.contacts[nearest orelse return null];
        length += distances[target];
        // Back from the contact, each step one nearer. On the way are no other contacts, as they would be nearer.
        var back = target;
        while (back != at) {
            open &= ~bitOf(back);
            const now = distances[back];
            back = for (std.enums.values(Direction)) |direction| {
                const next = step(back, direction);
                if (distances[next] == now - 1) break next;
            } else unreachable;
        }
        at = target;
        set &= ~(@as(usize, 1) << @intCast(nearest.?));
    }
    return length;
}

/// How hard a board is. The solver measures it on the board itself.
pub const Measure = struct {
    /// The length of the shortest trace.
    par: u16 = 0,
    /// The corners of that trace.
    turns: u16 = 0,
    /// The steps that it needs because it can't cross itself.
    detour: u16 = 0,
    /// The length of the trace that always goes to the nearest contact, or null when that one gets stuck.
    greedy: ?u16 = null,

    /// How many steps more going to the nearest contact costs, or null when it doesn't work at all.
    fn greedyLoss(self: Measure) ?u16 {
        return (self.greedy orelse return null) - self.par;
    }
};

/// What the boards of a tier have, and what a board must measure to be one of them.
const Recipe = struct {
    contacts: u8,
    chips: u8,
    least_par: u16,
    most_par: u16,
    least_turns: u16,
    least_detour: u16 = 0,
    /// Going to the nearest contact must cost this many steps more, or not work. Null when it must work.
    greedy_loss: ?u16,
};

fn recipeOf(tier: Tier) Recipe {
    return switch (tier) {
        .classic => unreachable,
        .easy => .{ .contacts = 3, .chips = 16, .least_par = 12, .most_par = 24, .least_turns = 4, .greedy_loss = null },
        .normal => .{ .contacts = 4, .chips = 22, .least_par = 20, .most_par = 34, .least_turns = 7, .greedy_loss = 2 },
        .hard => .{ .contacts = 5, .chips = 27, .least_par = 28, .most_par = 46, .least_turns = 11, .least_detour = 2, .greedy_loss = 6 },
        .expert => .{ .contacts = 6, .chips = 28, .least_par = 34, .most_par = 60, .least_turns = 15, .least_detour = 3, .greedy_loss = 12 },
    };
}

/// A board with a solution that the rules accept.
pub const Puzzle = struct {
    layout: Layout,
    solution: Moves,
    measure: Measure,
};

/// The most cells that the solver tries for one attempt and for a board, and the most attempts. They bound the work,
/// whatever the code. Most of the good boards are solved early, so an attempt that takes long is given up.
const attempt_budget = 1_500;
const max_cells = 400_000;
const max_attempts = 900;

/// The chips lie in groups, as on a real circuit board: the cells of each group from its first.
const groups = [_][]const [2]u8{
    &.{.{ 0, 0 }},
    &.{ .{ 0, 0 }, .{ 1, 0 } },
    &.{ .{ 0, 0 }, .{ 0, 1 } },
    &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 2, 0 } },
    &.{ .{ 0, 0 }, .{ 0, 1 }, .{ 0, 2 } },
    &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 0, 1 } },
    &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 } },
    &.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 } },
};

fn placeChips(random: *Random, count: u8) Cells {
    var free = whole_board;
    var left: usize = count;
    // Most tries find a place. The limit is there so that the work has one.
    for (0..300) |_| {
        if (left == 0) break;
        const group = groups[random.below(groups.len)];
        const at: Index = @intCast(random.below(rows) * stride + random.below(columns));
        for (group) |offset| {
            const index = @as(usize, at) + offset[0] + offset[1] * stride;
            if (index >= rows * stride) continue;
            const bit = bitOf(@intCast(index));
            if (free & bit == 0 or left == 0) continue;
            free &= ~bit;
            left -= 1;
        }
    }
    return free;
}

/// The cells that can be reached from one of them.
fn reachedFrom(free: Cells, from: Index) Cells {
    var reached = bitOf(from);
    while (true) {
        const more = spread(reached) & free;
        if (more == reached) return reached;
        reached = more;
    }
}

fn apart(one: Index, other: Index) u16 {
    const a = cellOf(one);
    const b = cellOf(other);
    return @intCast(@abs(@as(i32, a.x) - b.x) + @abs(@as(i32, a.y) - b.y));
}

/// Whether all cells are in one row, one column or one slanted line.
fn inOneLine(cells: []const Index) bool {
    const first = cellOf(cells[0]);
    const second = cellOf(cells[1]);
    const dx = @as(i32, second.x) - first.x;
    const dy = @as(i32, second.y) - first.y;
    for (cells[2..]) |index| {
        const cell = cellOf(index);
        if (dx * (@as(i32, cell.y) - first.y) != dy * (@as(i32, cell.x) - first.x)) return false;
    }
    return true;
}

/// The cells from the start or a contact to the next are at least so many.
const least_apart = 3;
/// Cells that chips close off from the rest.
const most_closed = 3;

/// The start and then the contacts, or null when they don't find a good place.
fn placeContacts(random: *Random, free: *Cells, count: u8, cells: *[1 + max_contacts]Index) ?[]const Index {
    var placed: usize = 0;
    for (0..60) |_| {
        const index: Index = @intCast(random.below(rows) * stride + random.below(columns));
        if (free.* & bitOf(index) == 0) continue;
        const crowded = for (cells[0..placed]) |other| {
            if (apart(index, other) < least_apart) break true;
        } else false;
        if (crowded) continue;
        if (placed == 0) {
            const reached = reachedFrom(free.*, index);
            if (@popCount(free.* & ~reached) > most_closed) return null;
            // Chips fill the rest.
            free.* = reached;
        }
        cells[placed] = index;
        placed += 1;
        if (placed == 1 + count) return if (inOneLine(cells[1..placed])) null else cells[0..placed];
    }
    return null;
}

fn layoutOf(free: Cells, start: Index, contacts: []const Index) Layout {
    var layout: Layout = .{ .start = cellOf(start), .contact_count = @intCast(contacts.len) };
    for (0..rows) |y| for (0..columns) |x| {
        if (free & bitOf(@intCast(y * stride + x)) == 0) layout.tiles[y][x] = .chip;
    };
    for (contacts) |contact| layout.tiles[cellOf(contact).y][cellOf(contact).x] = .contact;
    return layout;
}

/// The work of making a board, counted and not timed, so that a test can check its bound.
const Work = struct {
    attempts: u32 = 0,
    /// Cells that the solver tried.
    cells: u32 = 0,
    fell_back: bool = false,
};

fn maskOf(count: usize) usize {
    return (@as(usize, 1) << @intCast(count)) - 1;
}

/// One attempt at a board, or null when it isn't good enough for the tier.
fn attemptAt(level: Level, attempt: u32, work: *Work) ?Puzzle {
    const recipe = recipeOf(level.tier);
    var random: Random = .init(level, attempt);
    work.attempts += 1;
    var free = placeChips(&random, recipe.chips);
    var cells: [1 + max_contacts]Index = undefined;
    const placed = placeContacts(&random, &free, recipe.contacts, &cells) orelse return null;
    const field: Field = .init(free, placed[0], placed[1..]);
    const shortest = field.least(maskOf(recipe.contacts), field.start);
    if (shortest > recipe.most_par) return null;
    // Going to the nearest contact needs no solver, so it comes first. The shortest trace can only be longer than
    // `shortest`, so what is refused here would be refused later too.
    const nearest = greedy(&field);
    if (recipe.greedy_loss) |loss| {
        if (nearest) |length| if (length < shortest + loss) return null;
    } else if (nearest == null) return null;
    var search: Search = .{ .field = &field, .budget = attempt_budget };
    const found = search.run(recipe.most_par);
    work.cells += attempt_budget - search.budget;
    if (found != .solved) return null;
    const measure: Measure = .{
        .par = search.moves.count,
        .turns = search.moves.turns(),
        .detour = search.moves.count - shortest,
        .greedy = nearest,
    };
    if (measure.par < recipe.least_par or measure.turns < recipe.least_turns or measure.detour < recipe.least_detour) return null;
    if (recipe.greedy_loss) |loss| if (measure.greedyLoss()) |lost| if (lost < loss) return null;
    return .{ .layout = layoutOf(free, field.start, field.contacts), .solution = search.moves, .measure = measure };
}

/// Numbers of each tier whose first attempt is good. A test makes them all.
const good_numbers = [_][16]u16{
    .{ 1, 2, 6, 7, 8, 9, 11, 13, 15, 16, 19, 20, 21, 22, 23, 24 },
    .{ 1, 2, 13, 16, 17, 23, 24, 32, 36, 41, 46, 48, 56, 57, 59, 60 },
    .{ 32, 62, 85, 115, 138, 143, 144, 155, 172, 194, 219, 227, 231, 277, 285, 294 },
    .{ 5, 45, 134, 276, 434, 707, 808, 897, 926, 934, 952, 1033, 1229, 1271, 1273, 1471 },
};

/// The board for a code whose attempts all failed: that of a number known to be good.
fn fallback(level: Level, work: *Work) Puzzle {
    work.fell_back = true;
    const numbers = &good_numbers[@backingInt(level.tier) - @backingInt(Tier.easy)];
    return attemptAt(.{ .tier = level.tier, .number = numbers[level.number % numbers.len] }, 0, work).?;
}

fn makeCounted(level: Level, work: *Work) Puzzle {
    for (0..max_attempts) |attempt| {
        if (work.cells + attempt_budget > max_cells) break;
        if (attemptAt(level, @intCast(attempt), work)) |puzzle| return puzzle;
    }
    return fallback(level, work);
}

/// The length of the shortest trace on Classic. A test asks the solver.
pub const classic_par = 19;

/// The board of a level, the same on every computer.
pub fn make(level: Level) Puzzle {
    std.debug.assert(level.tier != .classic);
    var work: Work = .{};
    return makeCounted(level, &work);
}

/// Solves a board of any kind, however long it takes. The tests ask it about Classic.
fn solve(layout: *const Layout) Moves {
    var free: Cells = whole_board;
    var contacts: [max_contacts]Index = undefined;
    var count: usize = 0;
    for (0..rows) |y| for (0..columns) |x| switch (layout.tiles[y][x]) {
        .empty => {},
        .chip => free &= ~bitOf(@intCast(y * stride + x)),
        .contact => {
            contacts[count] = @intCast(y * stride + x);
            count += 1;
        },
    };
    const field: Field = .init(free, indexOf(layout.start), contacts[0..count]);
    var search: Search = .{ .field = &field, .budget = std.math.maxInt(u32) };
    std.debug.assert(search.run(area) == .solved);
    return search.moves;
}

/// A board as text, as in board.zig.
fn textOf(layout: *const Layout, buffer: *[rows * (columns + 1)]u8) []const u8 {
    for (0..rows) |y| {
        for (0..columns) |x| buffer[y * stride + x] = switch (layout.tiles[y][x]) {
            .empty => '.',
            .chip => '#',
            .contact => 'o',
        };
        buffer[y * stride + columns] = '\n';
    }
    buffer[indexOf(layout.start)] = 's';
    return buffer[0 .. buffer.len - 1];
}

/// Plays a solution on the real board: every move must be taken, and the last one must finish it.
fn expectSolved(layout: Layout, moves: []const Direction) !void {
    var played: board.Board = .init(layout);
    for (moves) |move| {
        try std.testing.expect(!played.isComplete());
        try std.testing.expectEqual(board.Move.moved, played.move(move));
    }
    try std.testing.expect(played.isComplete());
}

test "the solver finds the shortest trace on Classic" {
    const moves = solve(&board.classic);
    try expectSolved(board.classic, moves.slice());
    try std.testing.expectEqual(classic_par, moves.count);
}

test "hundreds of boards of each tier are solved by the real rules, and keep to their recipe" {
    var before: Measure = .{};
    var stuck_before: u32 = 0;
    for (Tier.generated) |tier| {
        const recipe = recipeOf(tier);
        const count = 400;
        var sum: Measure = .{};
        var stuck: u32 = 0;
        for (0..count) |index| {
            // Over the whole range of numbers.
            const level: Level = .{ .tier = tier, .number = @intCast(1 + index * 9998 / (count - 1)) };
            var work: Work = .{};
            const puzzle = makeCounted(level, &work);
            // The bound of the work, in cells and attempts.
            try std.testing.expect(work.cells <= max_cells + attempt_budget and work.attempts <= max_attempts + 1);
            try expectSolved(puzzle.layout, puzzle.solution.slice());
            const layout = &puzzle.layout;
            const measure = puzzle.measure;
            try std.testing.expectEqual(puzzle.solution.count, measure.par);
            try std.testing.expect(measure.par >= recipe.least_par and measure.par <= recipe.most_par);
            try std.testing.expect(measure.turns >= recipe.least_turns and measure.detour >= recipe.least_detour);
            if (recipe.greedy_loss) |loss| {
                if (measure.greedyLoss()) |lost| try std.testing.expect(lost >= loss);
            } else try std.testing.expect(measure.greedy != null);
            try expectSound(layout, recipe);
            sum.par += measure.par;
            sum.turns += measure.turns;
            sum.detour += measure.detour;
            stuck += @intFromBool(measure.greedy == null);
        }
        // Each tier is harder than the one before it, on average.
        try std.testing.expect(sum.par > before.par and sum.turns > before.turns and sum.detour > before.detour);
        try std.testing.expect(tier == .easy or stuck > stuck_before);
        before = sum;
        stuck_before = stuck;
    }
}

/// Checks what makes a board fair to look at: the contacts apart from each other and from the start, not in one line, no
/// free cell closed off, and enough chips.
fn expectSound(layout: *const Layout, recipe: Recipe) !void {
    var free: Cells = whole_board;
    var places: [1 + max_contacts]Index = undefined;
    places[0] = indexOf(layout.start);
    var count: usize = 1;
    for (0..rows) |y| for (0..columns) |x| {
        const index: Index = @intCast(y * stride + x);
        switch (layout.tiles[y][x]) {
            .empty => {},
            .chip => free &= ~bitOf(index),
            .contact => {
                places[count] = index;
                count += 1;
            },
        }
    };
    try std.testing.expectEqual(board.Tile.empty, layout.tile(layout.start));
    try std.testing.expectEqual(recipe.contacts, layout.contact_count);
    try std.testing.expectEqual(1 + recipe.contacts, count);
    const chips = area - @popCount(free);
    try std.testing.expect(chips >= recipe.chips and chips <= recipe.chips + most_closed);
    try std.testing.expectEqual(free, reachedFrom(free, places[0]));
    try std.testing.expect(!inOneLine(places[1..count]));
    for (places[0..count], 0..) |place, which| for (places[0..which]) |other| try std.testing.expect(apart(place, other) >= least_apart);
}

test "the solver's steps are the moves of the real board" {
    var random: Random = .{ .state = 0x7ace };
    for (Tier.generated) |tier| for (1..40) |number| {
        const layout = make(.{ .tier = tier, .number = @intCast(number) }).layout;
        var played: board.Board = .init(layout);
        var open: Cells = whole_board & ~bitOf(indexOf(layout.start));
        for (0..rows) |y| for (0..columns) |x| {
            if (layout.tiles[y][x] == .chip) open &= ~bitOf(@intCast(y * stride + x));
        };
        for (0..60) |_| {
            if (played.isComplete()) break;
            const direction: Direction = @fromBackingInt(@intCast(random.below(4)));
            const next = step(indexOf(played.head()), direction);
            const may = open & bitOf(next) != 0;
            try std.testing.expectEqual(may, played.move(direction) == .moved);
            if (!may) continue;
            try std.testing.expect(cellOf(next).eql(played.head()));
            open &= ~bitOf(next);
        }
    };
}

/// Whether some trace of at most so many moves goes through all contacts, by trying each one.
fn existsWithin(played: *board.Board, moves: u16) bool {
    if (played.isComplete()) return true;
    if (moves == 0) return false;
    for (std.enums.values(Direction)) |direction| {
        if (played.move(direction) != .moved) continue;
        defer _ = played.undo();
        if (existsWithin(played, moves - 1)) return true;
    }
    return false;
}

test "no trace is shorter than par, by trying them all" {
    var checked: u32 = 0;
    for (1..200) |number| {
        const puzzle = make(.{ .tier = .easy, .number = @intCast(number) });
        if (puzzle.measure.par > 13) continue;
        var played: board.Board = .init(puzzle.layout);
        try std.testing.expect(!existsWithin(&played, puzzle.measure.par - 1));
        try std.testing.expect(existsWithin(&played, puzzle.measure.par));
        checked += 1;
    }
    try std.testing.expect(checked >= 5);
}

test "the solver sees when there is no way, and gives up at its limit" {
    // A chip on each side of the start.
    const closed: Cells = whole_board & ~(bitOf(1) | bitOf(stride));
    const contacts = [_]Index{40};
    const field: Field = .init(closed, 0, &contacts);
    var search: Search = .{ .field = &field, .budget = 1000 };
    try std.testing.expectEqual(.none, search.run(area));
    try std.testing.expectEqual(null, greedy(&field));
    const open: Field = .init(whole_board, 0, &contacts);
    search = .{ .field = &open, .budget = 3 };
    try std.testing.expectEqual(.too_much_work, search.run(area));
    try std.testing.expectEqual(0, search.budget);
}

test "the boards for codes that fail are good at the first attempt" {
    for (Tier.generated, good_numbers) |tier, numbers| for (numbers) |number| {
        var work: Work = .{};
        const puzzle = attemptAt(.{ .tier = tier, .number = number }, 0, &work) orelse return error.TestUnexpectedResult;
        try std.testing.expectEqualDeep(puzzle.layout, make(.{ .tier = tier, .number = number }).layout);
        try expectSolved(puzzle.layout, puzzle.solution.slice());
    };
    // Any code gets one of them.
    for ([_]u16{ 1, 16, 427, 9999 }) |number| {
        var work: Work = .{};
        const puzzle = fallback(.{ .tier = .expert, .number = number }, &work);
        try std.testing.expect(work.fell_back and work.attempts == 1);
        try expectSolved(puzzle.layout, puzzle.solution.slice());
    }
}

test "a code always gives the same board" {
    const known = [_]struct { Level, u16, []const u8 }{
        .{
            .{ .tier = .easy, .number = 1 }, 18,
            \\............#..
            \\o.............#
            \\.........####.#
            \\.o..o....##...s
            \\..##...........
            \\...............
            \\....#..##.##...
        },
        .{
            .{ .tier = .normal, .number = 1 }, 24,
            \\...............
            \\o.......o...##.
            \\....o..##...#s.
            \\...###..##.....
            \\...o..#####.##.
            \\.......######..
            \\...............
        },
        .{
            .{ .tier = .hard, .number = 427 }, 31,
            \\##........s....
            \\...#...#....##.
            \\.o.##..#.......
            \\.....o.#o......
            \\...o..##..###o.
            \\......#######..
            \\.#...#######...
        },
        .{
            .{ .tier = .expert, .number = 9999 }, 44,
            \\..o##..o.##....
            \\.#..#...####...
            \\.#..#.....##o..
            \\.##.#...####...
            \\o..............
            \\..o..###.#s...#
            \\......o..##....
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
}

test "different codes give different boards" {
    var texts: [100][rows * (columns + 1)]u8 = undefined;
    for (&texts, 1..) |*text, number| _ = textOf(&make(.{ .tier = .normal, .number = @intCast(number) }).layout, text);
    for (&texts, 0..) |*text, index| for (texts[0..index]) |*other| try std.testing.expect(!std.mem.eql(u8, text, other));
}
