//! The Bank Shot arena: walls, mirrors and receivers, the rover, and the path of its beam.

const std = @import("std");

pub const columns = 15;
pub const rows = 7;

/// The arena of the design, one line per row: # is a wall, \ and / are mirrors, o a receiver
/// and r where the rover starts.
const layout =
    \\.....\.........
    \\.#.....o.#.....
    \\....#......\...
    \\../..........o.
    \\....#....#.....
    \\..r..../..##...
    \\...............
;

comptime {
    std.debug.assert(layout.len == rows * (columns + 1) - 1);
}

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

pub fn tile(cell: Cell) Tile {
    return switch (layout[@as(usize, cell.y) * (columns + 1) + cell.x]) {
        '#' => .wall,
        '\\' => .mirror_falling,
        '/' => .mirror_rising,
        'o' => .receiver,
        else => .empty,
    };
}

fn cellAt(index: usize) Cell {
    return .{ .x = @intCast(index % (columns + 1)), .y = @intCast(index / (columns + 1)) };
}

pub const start = cellAt(std.mem.indexOfScalar(u8, layout, 'r').?);

/// The receivers, in reading order.
pub const receivers = found: {
    var cells: [std.mem.countScalar(u8, layout, 'o')]Cell = undefined;
    var count = 0;
    for (layout, 0..) |mark, index| if (mark == 'o') {
        cells[count] = cellAt(index);
        count += 1;
    };
    break :found cells;
};

fn receiverAt(cell: Cell) ?usize {
    for (receivers, 0..) |receiver, index| if (receiver.eql(cell)) return index;
    return null;
}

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
    rover: Cell = start,
    facing: Direction = .right,
    /// Receivers the beam has hit.
    lit: [receivers.len]bool = @splat(false),

    pub fn turn(self: *Arena, clockwise: bool) void {
        self.facing = if (clockwise) self.facing.clockwise() else self.facing.opposite().clockwise();
    }

    /// Drives one cell forward or backward, onto open floor only. Returns whether it moved.
    pub fn drive(self: *Arena, forward: bool) bool {
        const heading = if (forward) self.facing else self.facing.opposite();
        const next = heading.from(self.rover) orelse return false;
        if (tile(next) != .empty) return false;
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
            switch (tile(next)) {
                .wall => {
                    beam.end = .wall;
                    break;
                },
                .receiver => {
                    beam.add(next);
                    beam.end = .receiver;
                    beam.receiver = receiverAt(next);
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
        return self.litCount() == receivers.len;
    }
};

test "the first shot bounces off a mirror into a receiver" {
    var arena: Arena = .{};
    const beam = arena.shoot();
    try std.testing.expectEqual(End.receiver, beam.end);
    try std.testing.expect(beam.cells[beam.count - 1].eql(.{ .x = 7, .y = 1 }));
    try std.testing.expectEqual(Tile.mirror_rising, tile(beam.cells[4]));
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
