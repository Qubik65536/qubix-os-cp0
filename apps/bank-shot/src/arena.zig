//! The Bank Shot arena: walls, mirrors and receivers, the rover, and the path of its beam. It has the arena that was made
//! by hand. generator.zig makes the others.

const std = @import("std");

pub const columns = 15;
pub const rows = 7;

/// The arena of the design, one line per row: # is a wall, \ and / are mirrors, o a receiver
/// and r where the rover starts. It faces right.
const classic_text =
    \\.....\.........
    \\.#.....o.#.....
    \\....#......\...
    \\../..........o.
    \\....#....#.....
    \\..r..../..##...
    \\...............
;

pub const Tile = enum {
    empty,
    wall,
    /// A mirror from the top left to the bottom right, as \.
    mirror_falling,
    /// A mirror from the bottom left to the top right, as /.
    mirror_rising,
    receiver,
};

pub const Cell = struct {
    x: u8,
    y: u8,

    pub fn eql(self: Cell, other: Cell) bool {
        return self.x == other.x and self.y == other.y;
    }
};

pub const Direction = enum {
    up,
    right,
    down,
    left,

    pub fn clockwise(self: Direction) Direction {
        return switch (self) {
            .up => .right,
            .right => .down,
            .down => .left,
            .left => .up,
        };
    }

    pub fn opposite(self: Direction) Direction {
        return self.clockwise().clockwise();
    }

    /// The neighbour in this direction, or null at the edge of the arena.
    pub fn from(self: Direction, cell: Cell) ?Cell {
        return switch (self) {
            .up => if (cell.y == 0) null else .{ .x = cell.x, .y = cell.y - 1 },
            .down => if (cell.y + 1 == rows) null else .{ .x = cell.x, .y = cell.y + 1 },
            .left => if (cell.x == 0) null else .{ .x = cell.x - 1, .y = cell.y },
            .right => if (cell.x + 1 == columns) null else .{ .x = cell.x + 1, .y = cell.y },
        };
    }

    /// The way a beam leaves a mirror: each turns it through a right angle.
    pub fn reflected(self: Direction, mirror: Tile) Direction {
        return switch (mirror) {
            .mirror_falling => switch (self) {
                .right => .down,
                .down => .right,
                .left => .up,
                .up => .left,
            },
            .mirror_rising => switch (self) {
                .right => .up,
                .up => .right,
                .left => .down,
                .down => .left,
            },
            else => self,
        };
    }
};

/// The most receivers of an arena.
pub const max_receivers = 4;

/// What stands in an arena before the first move.
pub const Layout = struct {
    tiles: [rows][columns]Tile = @splat(@splat(.empty)),
    start: Cell = .{ .x = 0, .y = 0 },
    facing: Direction = .right,
    /// The receivers, in reading order. The rest of the list isn't used.
    receiver_cells: [max_receivers]Cell = @splat(.{ .x = 0, .y = 0 }),
    receiver_count: u8 = 0,

    /// Reads an arena from its text, one line per row.
    pub fn parse(comptime text: []const u8) Layout {
        std.debug.assert(text.len == rows * (columns + 1) - 1);
        var layout: Layout = .{};
        for (0..rows) |y| for (0..columns) |x| switch (text[y * (columns + 1) + x]) {
            '#' => layout.tiles[y][x] = .wall,
            '\\' => layout.tiles[y][x] = .mirror_falling,
            '/' => layout.tiles[y][x] = .mirror_rising,
            'o' => layout.addReceiver(.{ .x = x, .y = y }),
            'r' => layout.start = .{ .x = x, .y = y },
            else => {},
        };
        return layout;
    }

    /// Puts a receiver behind the others in the list.
    pub fn addReceiver(self: *Layout, cell: Cell) void {
        self.tiles[cell.y][cell.x] = .receiver;
        self.receiver_cells[self.receiver_count] = cell;
        self.receiver_count += 1;
    }

    pub fn tile(self: *const Layout, cell: Cell) Tile {
        return self.tiles[cell.y][cell.x];
    }

    pub fn receivers(self: *const Layout) []const Cell {
        return self.receiver_cells[0..self.receiver_count];
    }

    fn receiverAt(self: *const Layout, cell: Cell) ?usize {
        for (self.receivers(), 0..) |receiver, index| if (receiver.eql(cell)) return index;
        return null;
    }
};

pub const classic: Layout = parsed: {
    @setEvalBranchQuota(10_000);
    break :parsed .parse(classic_text);
};

/// A beam visits each cell at most once in each direction.
pub const max_beam = columns * rows * 4;

/// Why a beam stops.
pub const End = enum { edge, wall, rover, receiver };

/// The path of one shot: the cells the beam crosses after leaving the rover, in order.
pub const Beam = struct {
    cells: [max_beam]Cell = undefined,
    count: usize = 0,
    /// The way it travels at its end.
    heading: Direction,
    end: End = .edge,
    /// The receiver at its end.
    receiver: ?usize = null,

    fn add(self: *Beam, cell: Cell) void {
        self.cells[self.count] = cell;
        self.count += 1;
    }
};

pub const Arena = struct {
    layout: Layout = classic,
    rover: Cell = classic.start,
    facing: Direction = classic.facing,
    /// Receivers the beam has hit.
    lit: [max_receivers]bool = @splat(false),

    /// An arena with the rover at its start and no receiver lit.
    pub fn init(layout: Layout) Arena {
        return .{ .layout = layout, .rover = layout.start, .facing = layout.facing };
    }

    pub fn tile(self: *const Arena, cell: Cell) Tile {
        return self.layout.tile(cell);
    }

    pub fn turn(self: *Arena, clockwise: bool) void {
        self.facing = if (clockwise) self.facing.clockwise() else self.facing.opposite().clockwise();
    }

    /// Drives one cell forward or backward, onto open floor only. Returns whether it moved.
    pub fn drive(self: *Arena, forward: bool) bool {
        const heading = if (forward) self.facing else self.facing.opposite();
        const next = heading.from(self.rover) orelse return false;
        if (self.tile(next) != .empty) return false;
        self.rover = next;
        return true;
    }

    /// Follows the beam from the rover until something stops it. Mirrors turn it.
    pub fn shoot(self: *const Arena) Beam {
        var beam: Beam = .{ .heading = self.facing };
        var at = self.rover;
        // Bounded, though a beam that comes back meets the rover first.
        while (beam.count < max_beam) {
            const next = beam.heading.from(at) orelse break;
            if (next.eql(self.rover)) {
                beam.end = .rover;
                break;
            }
            switch (self.tile(next)) {
                .wall => {
                    beam.end = .wall;
                    break;
                },
                .receiver => {
                    beam.add(next);
                    beam.end = .receiver;
                    beam.receiver = self.layout.receiverAt(next);
                    break;
                },
                .mirror_falling, .mirror_rising => |mirror| {
                    beam.add(next);
                    beam.heading = beam.heading.reflected(mirror);
                },
                .empty => beam.add(next),
            }
            at = next;
        }
        return beam;
    }

    /// Lights the receiver the beam reached. Returns true for one that was dark, so that each
    /// counts once.
    pub fn land(self: *Arena, beam: *const Beam) bool {
        const index = beam.receiver orelse return false;
        if (self.lit[index]) return false;
        self.lit[index] = true;
        return true;
    }

    pub fn litCount(self: *const Arena) usize {
        return std.mem.count(bool, &self.lit, &.{true});
    }

    pub fn isComplete(self: *const Arena) bool {
        return self.litCount() == self.layout.receiver_count;
    }
};

test "the first shot bounces off a mirror into a receiver" {
    var arena: Arena = .{};
    const beam = arena.shoot();
    try std.testing.expectEqual(End.receiver, beam.end);
    try std.testing.expect(beam.cells[beam.count - 1].eql(.{ .x = 7, .y = 1 }));
    try std.testing.expectEqual(Tile.mirror_rising, arena.tile(beam.cells[4]));
    try std.testing.expectEqual(Direction.up, beam.heading);
    try std.testing.expect(arena.land(&beam));
    try std.testing.expect(!arena.land(&beam)); // counted once
    try std.testing.expectEqual(1, arena.litCount());
}

test "each mirror turns the beam through a right angle and back" {
    for ([_]Tile{ .mirror_falling, .mirror_rising }) |mirror| {
        for (std.enums.values(Direction)) |heading| {
            const out = heading.reflected(mirror);
            try std.testing.expect(out != heading and out != heading.opposite());
            // Light runs both ways: the way back leaves where it came in.
            try std.testing.expectEqual(heading.opposite(), out.opposite().reflected(mirror));
        }
    }
}

test "walls, mirrors, receivers and the edge stop the rover" {
    var arena: Arena = .{ .rover = .{ .x = 4, .y = 3 }, .facing = .up };
    try std.testing.expect(!arena.drive(true)); // a wall
    try std.testing.expect(!arena.drive(false)); // another
    arena = .{ .rover = .{ .x = 6, .y = 5 } };
    try std.testing.expect(!arena.drive(true)); // a mirror
    try std.testing.expect(arena.drive(false));
    arena = .{ .rover = .{ .x = 12, .y = 3 } };
    try std.testing.expect(!arena.drive(true)); // a receiver
    arena = .{ .rover = .{ .x = 0, .y = 6 }, .facing = .left };
    try std.testing.expect(!arena.drive(true));
    arena.turn(true);
    try std.testing.expectEqual(Direction.up, arena.facing);
    arena.turn(false);
    arena.turn(false);
    try std.testing.expectEqual(Direction.down, arena.facing);
}

test "a beam stops at a wall or at the edge" {
    const at_wall = (Arena{ .rover = .{ .x = 4, .y = 6 }, .facing = .up }).shoot();
    try std.testing.expectEqual(End.wall, at_wall.end);
    try std.testing.expectEqual(1, at_wall.count);
    const at_edge = (Arena{ .facing = .left }).shoot();
    try std.testing.expectEqual(End.edge, at_edge.end);
    try std.testing.expectEqual(2, at_edge.count);
}

test "turning and driving once more lights the second receiver" {
    var arena: Arena = .{};
    _ = arena.land(&arena.shoot());
    arena.turn(false);
    try std.testing.expect(arena.drive(true));
    const beam = arena.shoot();
    try std.testing.expect(beam.cells[beam.count - 1].eql(.{ .x = 13, .y = 3 }));
    try std.testing.expect(arena.land(&beam));
    try std.testing.expect(arena.isComplete());
}
