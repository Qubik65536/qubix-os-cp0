//! The Trace screen: the board in a frame, the trace in the highlight colour, and the contacts
//! it connects counted in the title.

const std = @import("std");
const kit = @import("kit");
const board = @import("board.zig");

const Board = board.Board;
const Cell = board.Cell;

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
        switch (board.tile(cell)) {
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
        if (board.tile(cell) == .contact) drawContact(canvas, theme, centre(cell), state.isOnPath(cell));
    };
}

fn drawHead(canvas: *kit.Canvas, at: [2]i32, color: kit.Color, inside: kit.Color) void {
    const square: kit.Rect = .{ .x = at[0] - 6, .y = at[1] - 6, .w = 12, .h = 12 };
    canvas.fill(square, inside);
    canvas.stroke(square, 3, color);
}

/// F/X/Z/C, or the arrows that Fn makes of them.
fn directionOf(event: kit.KeyEvent) ?board.Direction {
    return switch (event.key) {
        .character => |character| switch (std.ascii.toLower(character)) {
            'f' => .up,
            'x' => .down,
            'z' => .left,
            'c' => .right,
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
    board: Board = .{},
    /// Time left of the flash after a blocked move.
    flash_ms: u32 = 0,

    /// The board as the design pictures it: five moves laid, three presses of C from the first
    /// contact. For the documentation's snapshot.
    pub fn sketched() Trace {
        var trace: Trace = .{};
        for ([_]board.Direction{ .up, .right, .down, .down, .right }) |direction| _ = trace.board.move(direction);
        return trace;
    }

    pub fn handleKey(self: *Trace, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt) return .none;
        if (event.is(.esc)) return .quit;
        if (event.is(.space)) {
            _ = self.board.undo();
            self.flash_ms = 0;
        } else if (event.is(.enter)) {
            self.* = .{};
        } else if (directionOf(event)) |direction| {
            self.flash_ms = if (self.board.move(direction) == .blocked) flash_ms else 0;
        }
        return .none;
    }

    pub fn tickInterval(self: *const Trace) ?u32 {
        return if (self.flash_ms > 0) self.flash_ms else null;
    }

    pub fn tick(self: *Trace, elapsed_ms: u32) void {
        self.flash_ms -|= elapsed_ms;
    }

    pub fn render(self: *const Trace, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        drawBoard(canvas, theme, &self.board);
        drawHead(canvas, centre(self.board.head()), if (self.flash_ms > 0) theme.name else theme.highlight, theme.background);

        var buffer: [32]u8 = undefined;
        const done = if (self.board.isComplete()) " done" else "";
        const title = std.fmt.bufPrint(&buffer, "trace  {d}/{d}{s}", .{ self.board.connected, board.contact_count, done }) catch unreachable;
        kit.widgets.drawTitleBar(canvas, theme, title, context.status);
        const hints: []const kit.widgets.Hint = if (self.board.isComplete()) &.{
            .{ .key = "spc", .action = "undo" },
            .{ .key = "ent", .action = "reset" },
            .{ .key = "esc", .action = "back" },
        } else &.{
            .{ .key = "fxzc", .action = "move" },
            .{ .key = "spc", .action = "undo" },
            .{ .key = "ent", .action = "reset" },
        };
        kit.widgets.drawHintBar(canvas, theme, hints, null);
        // The hints are all its keys, so the help on Fn+H has no others.
        kit.help.offer(context, hints, &.{});
    }
};

var test_canvas: kit.Canvas = .{};

fn press(trace: *Trace, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return trace.handleKey(.{ .key = key, .down = true });
}

test "keys move, undo and reset, and Esc quits" {
    var trace: Trace = .sketched();
    for (0..3) |_| _ = press(&trace, .{ .character = 'C' });
    try std.testing.expectEqual(1, trace.board.connected);
    _ = press(&trace, .{ .named = .down });
    _ = press(&trace, .{ .named = .space });
    try std.testing.expectEqual(1, trace.board.connected);
    _ = press(&trace, .{ .named = .enter });
    try std.testing.expect(std.meta.eql(Board{}, trace.board));
    try std.testing.expectEqual(kit.Action.quit, press(&trace, .{ .named = .esc }));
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
    }
}

test "random keys keep the trace on the board, and undo leads back to the start" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0x7ace);
    const random = prng.random();
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'f' }, .{ .character = 'x' }, .{ .character = 'z' }, .{ .character = 'c' },
        .{ .named = .up },     .{ .named = .down },   .{ .named = .left },   .{ .named = .right },
        .{ .named = .space },  .{ .named = .enter },  .{ .character = 'q' },
    };
    var trace: Trace = .{};
    for (0..5000) |step| {
        // Reset seldom, so that long traces happen too.
        const key = keys[random.uintLessThan(usize, if (random.uintLessThan(u8, 50) == 0) keys.len else keys.len - 2)];
        _ = press(&trace, key);
        if (random.boolean()) trace.tick(random.uintLessThan(u32, 200));
        const state = &trace.board;
        var contacts: u8 = 0;
        for (state.path[0..state.length], 0..) |cell, index| {
            try std.testing.expect(cell.x < board.columns and cell.y < board.rows);
            try std.testing.expect(board.tile(cell) != .chip);
            try std.testing.expect(state.isOnPath(cell));
            if (board.tile(cell) == .contact) contacts += 1;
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
            try std.testing.expect(std.meta.eql(Board{}, copy.board));
        }
    }
    try std.testing.expectEqual(kit.Action.quit, press(&trace, .{ .named = .esc }));
}
