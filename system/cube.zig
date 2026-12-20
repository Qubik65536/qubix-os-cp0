//! The cube on the lock screen. It scrambles itself and solves itself again, forever.

const std = @import("std");
const kit = @import("kit");

const Vector = @Vector(3, f32);

/// How long one turn takes, and how long the cube rests before and after solving itself.
const turn_ms = 260;
const solved_rest_ms = 2600;
const scrambled_rest_ms = 900;
const frame_ms = 40;

const turns = 14;

/// The size of the edge of one small cube, in logical pixels.
const unit = 25.5;
/// The sine and cosine of the angle from which we look down at the cube, about 33 degrees.
const down_sine = 0.548;
const down_cosine = 0.836;

const Axis = enum(u8) { x, y, z };

/// One sticker: the small cube it is on, from -1 to 1 in each direction, and where it faces.
const Sticker = struct {
    position: [3]i8,
    facing: [3]i8,
    /// Opposite sides share a colour, so three are enough.
    color: Axis,
};

/// A quarter turn of one layer.
const Turn = struct {
    axis: Axis,
    layer: i8,
    /// 1 or -1.
    direction: i8,

    fn reversed(self: Turn) Turn {
        return .{ .axis = self.axis, .layer = self.layer, .direction = -self.direction };
    }
};

fn rotated(vector: [3]i8, axis: Axis, direction: i8) [3]i8 {
    const a = @backingInt(axis);
    const b = (a + 1) % 3;
    const c = (a + 2) % 3;
    var result = vector;
    result[b] = -direction * vector[c];
    result[c] = direction * vector[b];
    return result;
}

fn rotatedBy(vector: Vector, axis: Axis, angle: f32) Vector {
    const a: usize = @backingInt(axis);
    const b = (a + 1) % 3;
    const c = (a + 2) % 3;
    const from: [3]f32 = vector;
    var result = from;
    result[b] = @cos(angle) * from[b] - @sin(angle) * from[c];
    result[c] = @sin(angle) * from[b] + @cos(angle) * from[c];
    return result;
}

fn toVector(values: [3]i8) Vector {
    return .{ @floatFromInt(values[0]), @floatFromInt(values[1]), @floatFromInt(values[2]) };
}

/// Where we look from. Faces that point away from it are hidden.
const viewer: Vector = .{ std.math.sqrt1_2 * down_cosine, down_sine, std.math.sqrt1_2 * down_cosine };

fn towardsViewer(vector: Vector) f32 {
    return @reduce(.Add, vector * viewer);
}

/// Projects a point onto the screen, without perspective, with edges of `size` pixels.
fn projectAt(center: [2]f32, point: Vector, size: f32) [2]f32 {
    const right = (point[0] - point[2]) * std.math.sqrt1_2;
    const down = (point[0] + point[2]) * std.math.sqrt1_2 * down_sine - point[1] * down_cosine;
    return .{ center[0] + right * size, center[1] + down * size };
}

fn project(center: [2]f32, point: Vector) [2]f32 {
    return projectAt(center, point, unit);
}

const solved: [54]Sticker = stickers: {
    var all: [54]Sticker = undefined;
    var count = 0;
    for ([_]Axis{ .x, .y, .z }) |axis| {
        for ([_]i8{ -1, 1 }) |side| {
            for (0..9) |index| {
                const a = @backingInt(axis);
                var sticker: Sticker = .{ .position = .{ 0, 0, 0 }, .facing = .{ 0, 0, 0 }, .color = axis };
                sticker.position[a] = side;
                sticker.position[(a + 1) % 3] = @as(i8, index % 3) - 1;
                sticker.position[(a + 2) % 3] = @as(i8, index / 3) - 1;
                sticker.facing[a] = side;
                all[count] = sticker;
                count += 1;
            }
        }
    }
    break :stickers all;
};

pub const Cube = struct {
    stickers: [54]Sticker = solved,
    /// The turns of the scramble. Solving plays them backwards.
    scramble: [turns]Turn = undefined,
    phase: enum { solved, scrambling, scrambled, solving } = .solved,
    /// Turns that are finished in this phase.
    finished: usize = 0,
    /// Time spent in this rest or turn.
    elapsed_ms: u32 = 0,
    /// A fixed seed is enough: every scramble still differs from the one before.
    random: std.Random.DefaultPrng = .init(0x9B1C),

    /// The turn that is going on.
    fn current(self: *const Cube) ?Turn {
        return switch (self.phase) {
            .scrambling => self.scramble[self.finished],
            .solving => self.scramble[turns - 1 - self.finished].reversed(),
            .solved, .scrambled => null,
        };
    }

    fn stepLength(self: *const Cube) u32 {
        return switch (self.phase) {
            .solved => solved_rest_ms,
            .scrambled => scrambled_rest_ms,
            .scrambling, .solving => turn_ms,
        };
    }

    fn shuffle(self: *Cube) void {
        const random = self.random.random();
        for (&self.scramble, 0..) |*turn, index| {
            while (true) {
                turn.* = .{
                    .axis = random.enumValue(Axis),
                    .layer = random.intRangeAtMost(i8, -1, 1),
                    .direction = if (random.boolean()) 1 else -1,
                };
                // The same layer twice in a row would look like a pause or a change of mind.
                if (index == 0) break;
                const before = self.scramble[index - 1];
                if (turn.axis != before.axis or turn.layer != before.layer) break;
            }
        }
    }

    fn apply(self: *Cube, turn: Turn) void {
        for (&self.stickers) |*sticker| {
            if (sticker.position[@backingInt(turn.axis)] != turn.layer) continue;
            sticker.position = rotated(sticker.position, turn.axis, turn.direction);
            sticker.facing = rotated(sticker.facing, turn.axis, turn.direction);
        }
    }

    /// Goes to the next rest or turn.
    fn step(self: *Cube) void {
        if (self.current()) |turn| {
            self.apply(turn);
            self.finished += 1;
            if (self.finished < turns) return;
        }
        self.finished = 0;
        self.phase = switch (self.phase) {
            .solved => next: {
                self.shuffle();
                break :next .scrambling;
            },
            .scrambling => .scrambled,
            .scrambled => .solving,
            .solving => .solved,
        };
    }

    pub fn tick(self: *Cube, elapsed_ms: u32) void {
        self.elapsed_ms += elapsed_ms;
        while (self.elapsed_ms >= self.stepLength()) {
            self.elapsed_ms -= self.stepLength();
            self.step();
        }
    }

    /// A resting cube needs no new frame until it moves.
    pub fn tickInterval(self: *const Cube) u32 {
        return if (self.current() == null) self.stepLength() - self.elapsed_ms else frame_ms;
    }

    fn colorOf(theme: *const kit.Theme, axis: Axis) kit.Color {
        return switch (axis) {
            .x => theme.highlight,
            .y => theme.name,
            .z => theme.main,
        };
    }

    /// Draws one side of a box, if it faces the viewer. `middle` is the middle of that side and
    /// `half` holds half the size of the box.
    fn drawSide(
        canvas: *kit.Canvas,
        center: [2]f32,
        middle: Vector,
        facing: [3]i8,
        half: [3]f32,
        turned: struct { axis: Axis, angle: f32 },
        color: kit.Color,
    ) void {
        if (towardsViewer(rotatedBy(toVector(facing), turned.axis, turned.angle)) < 0.001) return;
        const axis: usize = for (facing, 0..) |value, index| {
            if (value != 0) break index;
        } else unreachable;
        var corners: [4][2]f32 = undefined;
        for (&corners, [_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } }) |*corner, signs| {
            var offset: [3]f32 = .{ 0, 0, 0 };
            offset[(axis + 1) % 3] = signs[0] * half[(axis + 1) % 3];
            offset[(axis + 2) % 3] = signs[1] * half[(axis + 2) % 3];
            corner.* = project(center, rotatedBy(middle + @as(Vector, offset), turned.axis, turned.angle));
        }
        canvas.fillPolygon(&corners, color);
    }

    /// Draws the cube around a point of the screen.
    ///
    /// A turn cuts the cube into three slabs. Each slab is convex, so its visible faces never
    /// cover each other, and drawing the slabs from back to front is enough.
    pub fn draw(self: *const Cube, canvas: *kit.Canvas, theme: *const kit.Theme, center: [2]f32) void {
        const turn = self.current();
        const cut: Axis = if (turn) |moving| moving.axis else .y;
        const cut_index = @backingInt(cut);

        // Every axis points towards the viewer, so the lowest layer is the one at the back.
        for ([_]i8{ -1, 0, 1 }) |layer| {
            const moves = if (turn) |moving| moving.layer == layer else false;
            const angle: f32 = if (moves) angle: {
                const progress = @as(f32, @floatFromInt(self.elapsed_ms)) / turn_ms;
                const eased = progress * progress * (3 - 2 * progress);
                break :angle eased * std.math.pi / 2.0 * @as(f32, @floatFromInt(turn.?.direction));
            } else 0;

            // The body of the slab has the colour of the background. It makes the gaps between
            // the stickers, and hides what is behind.
            var half: [3]f32 = .{ 1.5, 1.5, 1.5 };
            half[cut_index] = 0.5;
            for (0..3) |side| {
                for ([_]i8{ -1, 1 }) |direction| {
                    var facing: [3]i8 = .{ 0, 0, 0 };
                    facing[side] = direction;
                    var middle: [3]f32 = .{ 0, 0, 0 };
                    middle[cut_index] = @floatFromInt(layer);
                    middle[side] += @as(f32, @floatFromInt(direction)) * half[side];
                    drawSide(canvas, center, middle, facing, half, .{ .axis = cut, .angle = angle }, theme.background);
                }
            }
            for (self.stickers) |sticker| {
                if (sticker.position[cut_index] != layer) continue;
                const middle = toVector(sticker.position) + toVector(sticker.facing) * @as(Vector, @splat(0.5));
                const size: [3]f32 = .{ 0.43, 0.43, 0.43 };
                drawSide(canvas, center, middle, sticker.facing, size, .{ .axis = cut, .angle = angle }, colorOf(theme, sticker.color));
            }
        }
    }
};

/// The three faces that the viewer sees: the top, then the left and the right.
const shown_faces = [_]Axis{ .y, .z, .x };

/// The roles that light the faces of the typing breaks, one for each face.
fn litColor(theme: *const kit.Theme, face: usize) kit.Color {
    return switch (face) {
        0 => theme.name,
        1 => theme.highlight,
        else => theme.icon,
    };
}

/// Draws the solved cube at rest, small, with stickers lit: all of the faces before `face`
/// and `lit` of its nine. The face being lit shows its other stickers in the main colour and
/// the faces after it are tiles. The typing breaks of the walkthrough light it.
pub fn drawLit(canvas: *kit.Canvas, theme: *const kit.Theme, center: [2]f32, size: f32, face: usize, lit: usize) void {
    const outline = [_][2]f32{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } };
    for (shown_faces, 0..) |axis, index| {
        const a = @backingInt(axis);
        var count: usize = 0;
        for (solved) |sticker| {
            if (sticker.facing[a] != 1) continue;
            defer count += 1;
            const is_lit = index < face or (index == face and count < lit);
            const color = if (is_lit) litColor(theme, index) else if (index == face) theme.main else theme.tile;
            const middle = toVector(sticker.position) + toVector(sticker.facing) * @as(Vector, @splat(0.5));
            var corners: [4][2]f32 = undefined;
            for (&corners, outline) |*corner, signs| {
                var offset: [3]f32 = .{ 0, 0, 0 };
                offset[(a + 1) % 3] = signs[0] * 0.43;
                offset[(a + 2) % 3] = signs[1] * 0.43;
                corner.* = projectAt(center, middle + @as(Vector, offset), size);
            }
            canvas.fillPolygon(&corners, color);
        }
    }
}

fn isSolved(cube: Cube) bool {
    for (cube.stickers) |sticker| {
        if (sticker.facing[@backingInt(sticker.color)] == 0) return false;
    }
    return true;
}

test "four turns of a layer bring every sticker back" {
    var cube: Cube = .{};
    for (0..3) |_| cube.apply(.{ .axis = .z, .layer = 1, .direction = 1 });
    try std.testing.expect(!isSolved(cube));
    cube.apply(.{ .axis = .z, .layer = 1, .direction = 1 });
    try std.testing.expectEqualDeep(solved, cube.stickers);
}

test "the animated turn ends where the sticker lands" {
    for ([_]Axis{ .x, .y, .z }) |axis| {
        const start = [3]i8{ 1, -1, 1 };
        const animated = rotatedBy(toVector(start), axis, std.math.pi / 2.0);
        const distance = animated - toVector(rotated(start, axis, 1));
        try std.testing.expect(@reduce(.Max, @abs(distance)) < 0.001);
    }
}

test "the cube scrambles itself and solves itself" {
    var cube: Cube = .{};
    for (0..3) |_| {
        cube.tick(solved_rest_ms + turns * turn_ms);
        try std.testing.expectEqual(.scrambled, cube.phase);
        try std.testing.expect(!isSolved(cube));
        cube.tick(scrambled_rest_ms + turns * turn_ms);
        try std.testing.expectEqual(.solved, cube.phase);
        try std.testing.expect(isSolved(cube));
    }
}

test "a resting cube waits for its next move" {
    var cube: Cube = .{};
    try std.testing.expectEqual(solved_rest_ms, cube.tickInterval());
    cube.tick(solved_rest_ms);
    try std.testing.expectEqual(frame_ms, cube.tickInterval());
}
