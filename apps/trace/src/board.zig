//! The Trace board: where the chips and contacts are, and the trace laid between them. It has the board that was made
//! by hand. generator.zig makes the others.

const std = @import("std");

pub const columns = 15;
pub const rows = 7;

/// The board of the design, one line per row: # is a chip, o a contact and s where the trace
/// starts.
const classic_text =
    \\............#..
    \\...##.....o....
    \\.s......#......
    \\......o.#......
    \\.#......#..##..
    \\....###......o.
    \\...............
;

pub const Tile = enum { empty, chip, contact };

pub const Cell = struct {
    x: u8,
    y: u8,

    pub fn eql(self: Cell, other: Cell) bool {
        return self.x == other.x and self.y == other.y;
    }
};

pub const Direction = enum {
    up,
    down,
    left,
    right,

    /// The neighbour in this direction, or null at the edge of the board.
    pub fn from(self: Direction, cell: Cell) ?Cell {
        return switch (self) {
            .up => if (cell.y == 0) null else .{ .x = cell.x, .y = cell.y - 1 },
            .down => if (cell.y + 1 == rows) null else .{ .x = cell.x, .y = cell.y + 1 },
            .left => if (cell.x == 0) null else .{ .x = cell.x - 1, .y = cell.y },
            .right => if (cell.x + 1 == columns) null else .{ .x = cell.x + 1, .y = cell.y },
        };
    }
};

/// What lies on a board before the first move.
pub const Layout = struct {
    tiles: [rows][columns]Tile = @splat(@splat(.empty)),
    start: Cell = .{ .x = 0, .y = 0 },
    contact_count: u8 = 0,

    /// Reads a board from its text, one line per row.
    pub fn parse(comptime text: []const u8) Layout {
        std.debug.assert(text.len == rows * (columns + 1) - 1);
        var layout: Layout = .{};
        for (0..rows) |y| for (0..columns) |x| switch (text[y * (columns + 1) + x]) {
            '#' => layout.tiles[y][x] = .chip,
            'o' => {
                layout.tiles[y][x] = .contact;
                layout.contact_count += 1;
            },
            's' => layout.start = .{ .x = x, .y = y },
            else => {},
        };
        return layout;
    }

    pub fn tile(self: *const Layout, cell: Cell) Tile {
        return self.tiles[cell.y][cell.x];
    }
};

pub const classic: Layout = parsed: {
    @setEvalBranchQuota(10_000);
    break :parsed .parse(classic_text);
};

/// What a move did.
pub const Move = enum { moved, blocked, finished };

pub const Board = struct {
    layout: Layout,
    /// The cells of the trace in the order it was laid. The first is the start, the last the head.
    path: [columns * rows]Cell,
    length: usize = 1,
    on_path: [rows][columns]bool = @splat(@splat(false)),
    /// Contacts on the trace.
    connected: u8 = 0,

    /// A board with nothing on it but the start of the trace.
    pub fn init(layout: Layout) Board {
        var board: Board = .{ .layout = layout, .path = @splat(layout.start) };
        board.on_path[layout.start.y][layout.start.x] = true;
        return board;
    }

    pub fn tile(self: *const Board, cell: Cell) Tile {
        return self.layout.tile(cell);
    }

    /// The moves of the trace so far.
    pub fn steps(self: *const Board) u16 {
        return @intCast(self.length - 1);
    }

    pub fn head(self: *const Board) Cell {
        return self.path[self.length - 1];
    }

    pub fn isOnPath(self: *const Board, cell: Cell) bool {
        return self.on_path[cell.y][cell.x];
    }

    pub fn isComplete(self: *const Board) bool {
        return self.connected == self.layout.contact_count;
    }

    /// Extends the trace by one cell. The edge, a chip and the trace itself block it, and a
    /// finished board takes no more moves.
    pub fn move(self: *Board, direction: Direction) Move {
        if (self.isComplete()) return .finished;
        const next = direction.from(self.head()) orelse return .blocked;
        if (self.tile(next) == .chip or self.isOnPath(next)) return .blocked;
        self.path[self.length] = next;
        self.length += 1;
        self.on_path[next.y][next.x] = true;
        if (self.tile(next) == .contact) self.connected += 1;
        return .moved;
    }

    /// Takes back the last move. Returns false at the start.
    pub fn undo(self: *Board) bool {
        if (self.length == 1) return false;
        const last = self.head();
        self.length -= 1;
        // So that a board taken back to the start equals a new one.
        self.path[self.length] = self.layout.start;
        self.on_path[last.y][last.x] = false;
        if (self.tile(last) == .contact) self.connected -= 1;
        return true;
    }
};

fn play(board: *Board, moves: []const u8) void {
    for (moves) |key| _ = board.move(switch (key) {
        'f' => .up,
        'x' => .down,
        'z' => .left,
        else => .right,
    });
}

test "three presses of C reach the first contact from the board in the design" {
    var board: Board = .init(classic);
    play(&board, "fcxxc");
    try std.testing.expectEqual(0, board.connected);
    play(&board, "ccc");
    try std.testing.expectEqual(1, board.connected);
    try std.testing.expectEqual(Tile.contact, board.tile(board.head()));
}

test "the edge, chips and the trace itself block a move" {
    var board: Board = .init(classic);
    try std.testing.expectEqual(Move.moved, board.move(.left));
    try std.testing.expectEqual(Move.blocked, board.move(.left));
    _ = board.undo();
    try std.testing.expectEqual(Move.moved, board.move(.down));
    try std.testing.expectEqual(Move.blocked, board.move(.down)); // a chip
    play(&board, "c");
    try std.testing.expectEqual(Move.moved, board.move(.up));
    try std.testing.expectEqual(Move.blocked, board.move(.left)); // the trace
    try std.testing.expectEqual(4, board.length);
}

test "undo takes a contact back off the trace" {
    var board: Board = .init(classic);
    play(&board, "fcxxcccc" ++ "f");
    try std.testing.expectEqual(1, board.connected);
    try std.testing.expect(board.undo() and board.undo());
    try std.testing.expectEqual(0, board.connected);
    try std.testing.expect(!board.isOnPath(.{ .x = 6, .y = 3 }));
    while (board.undo()) {}
    try std.testing.expectEqual(1, board.length);
    try std.testing.expect(std.meta.eql(Board.init(classic), board));
}

/// A way through the board in the design, past all three contacts.
pub const solution = "fcxxc" ++ "ccc" ++ "fff" ++ "cccc" ++ "x" ++ "ccc" ++ "xxxx";

test "connecting all three contacts finishes the board" {
    var board: Board = .init(classic);
    play(&board, solution);
    try std.testing.expect(board.isComplete());
    try std.testing.expectEqual(Move.finished, board.move(.left));
    try std.testing.expect(board.undo());
    try std.testing.expect(!board.isComplete());
    try std.testing.expectEqual(Move.moved, board.move(.down));
}
