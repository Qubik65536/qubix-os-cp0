//! The invented covers of the sample songs: five drawings of a few shapes each, in a square of 64
//! by 64. They stand for the covers of real music in the emulator, in tests and in pictures.

const std = @import("std");

pub const count = 5;
const side = 64.0;

const Rgb = [3]f32;

fn hex(comptime value: u24) Rgb {
    return .{ value >> 16, value >> 8 & 0xFF, value & 0xFF };
}

/// One point of a drawing. Shapes are put over each other in order.
const Point = struct {
    x: f32,
    y: f32,
    color: Rgb,

    /// From one colour at the top to another at the bottom.
    fn sky(self: *Point, comptime top: u24, comptime bottom: u24) void {
        const share = self.y / side;
        for (&self.color, hex(top), hex(bottom)) |*channel, from, to| channel.* = from + (to - from) * share;
    }

    fn rect(self: *Point, x: f32, y: f32, w: f32, h: f32, color: Rgb) void {
        if (self.x >= x and self.x < x + w and self.y >= y and self.y < y + h) self.color = color;
    }

    fn ellipse(self: *Point, x: f32, y: f32, rx: f32, ry: f32, color: Rgb) void {
        const dx = (self.x - x) / rx;
        const dy = (self.y - y) / ry;
        if (dx * dx + dy * dy <= 1) self.color = color;
    }

    /// A shape with straight sides, its corners clockwise.
    fn shape(self: *Point, corners: []const [2]f32, color: Rgb) void {
        for (corners, 0..) |from, index| {
            const to = corners[(index + 1) % corners.len];
            if ((to[0] - from[0]) * (self.y - from[1]) - (to[1] - from[1]) * (self.x - from[0]) < 0) return;
        }
        self.color = color;
    }
};

fn lanterns(point: *Point) void {
    point.sky(0x0a1430, 0x3a5a80);
    for ([_][3]f32{ .{ 18, 22, 9 }, .{ 42, 14, 6 }, .{ 48, 36, 11 }, .{ 26, 46, 7 } }) |lantern| {
        const x, const y, const r = lantern;
        point.ellipse(x, y, r, r * 1.15, hex(0xff9030));
        point.ellipse(x, y + r * 0.2, r * 0.45, r * 0.6, hex(0xffe0a0));
        point.rect(x - r * 0.5, y - r * 1.25, r, 2, hex(0x201008));
        point.rect(x - r * 0.5, y + r * 1.05, r, 2, hex(0x201008));
    }
}

fn nightBus(point: *Point) void {
    point.sky(0x101830, 0x6080a0);
    point.ellipse(46, 16, 9, 9, hex(0xf0f4f8));
    for ([_][3]u8{ .{ 0, 26, 14 }, .{ 13, 18, 11 }, .{ 25, 30, 12 }, .{ 38, 34, 10 }, .{ 49, 24, 15 } }, 0..) |house, number| {
        const x, const y, const w = house;
        point.rect(@floatFromInt(x), @floatFromInt(y), @floatFromInt(w), side, if (number % 2 == 1) hex(0x0c1420) else hex(0x182434));
        var column = x + 2;
        while (column < x + w - 2) : (column += 4) {
            var row = y + 3;
            while (row < 46) : (row += 5) {
                if ((@as(u16, column) * 7 + row * 3) % 5 < 2) point.rect(@floatFromInt(column), @floatFromInt(row), 2, 2, hex(0xe0e8f0));
            }
        }
    }
    point.rect(8, 46, 40, 13, hex(0xff8020));
    for (0..5) |window| point.rect(@floatFromInt(11 + window * 8), 49, 6, 4, hex(0xfff0d0));
    point.rect(0, 59, side, 5, hex(0x080c10));
    for ([_]f32{ 17, 39 }) |x| point.ellipse(x, 59, 4, 4, hex(0x080c10));
}

fn steps(point: *Point) void {
    point.color = hex(0xc8d4e0);
    point.ellipse(18, 18, 10, 10, hex(0xff8838));
    for (0..8) |index| {
        const step: f32 = @floatFromInt(index);
        point.rect(step * 8, 56 - step * 7, side, 3, hex(0x405870));
        point.rect(step * 8, 59 - step * 7, side, side, if (index % 2 == 1) hex(0x101a28) else hex(0x1c2c40));
    }
}

fn lighthouse(point: *Point) void {
    point.sky(0x0c1828, 0x507090);
    point.shape(&.{ .{ 24, 18 }, .{ 64, 4 }, .{ 64, 30 } }, hex(0xffa050));
    point.shape(&.{ .{ 18, 54 }, .{ 21, 22 }, .{ 29, 22 }, .{ 32, 54 } }, hex(0xe8eef4));
    point.rect(20, 31, 10, 6, hex(0x304860));
    point.rect(19, 43, 12, 6, hex(0x304860));
    point.rect(20, 13, 10, 3, hex(0x101820));
    point.rect(20, 21, 10, 2, hex(0x101820));
    point.rect(22, 16, 6, 5, hex(0xffd080));
    point.rect(0, 53, side, 11, hex(0x101c2c));
    for (0..7) |wave| point.rect(@floatFromInt(wave * 19 % 60), @floatFromInt(55 + wave % 4 * 2), 9, 1, hex(0x90a8c0));
}

fn glasshouse(point: *Point) void {
    point.color = hex(0x101c20);
    for (0..5) |index| {
        const line = @as(f32, @floatFromInt(index)) * 16 - 0.5;
        point.rect(line, 0, 1, side, hex(0xa0b8c8));
        point.rect(0, line, side, 1, hex(0xa0b8c8));
    }
    for (0..7) |index| {
        const petal = @as(f32, @floatFromInt(index)) - 3;
        // The point as the turned petal sees it.
        const cos = @cos(petal * 0.42);
        const sin = @sin(petal * 0.42);
        const dx = point.x - 32;
        const dy = point.y - 60;
        var turned: Point = .{ .x = dx * cos + dy * sin, .y = dy * cos - dx * sin, .color = point.color };
        turned.ellipse(0, -24, 6, 24 - @abs(petal) * 2, if (index % 2 == 0) hex(0x8098a8) else hex(0x506878));
        point.color = turned.color;
    }
    for ([_][2]f32{ .{ 32, 14 }, .{ 14, 26 }, .{ 50, 24 } }) |flower| point.ellipse(flower[0], flower[1], 5, 5, hex(0xff7828));
}

/// Draws a cover as size by size RGB triples, each the average of a few points.
pub fn draw(number: usize, size: usize, out: []u8) void {
    const points: usize = if (size > 150) 2 else 4;
    const step = side / @as(f32, @floatFromInt(size * points));
    for (0..size) |y| for (0..size) |x| {
        var sum: Rgb = .{ 0, 0, 0 };
        for (0..points * points) |index| {
            var point: Point = .{
                .x = (@as(f32, @floatFromInt(x * points + index % points)) + 0.5) * step,
                .y = (@as(f32, @floatFromInt(y * points + index / points)) + 0.5) * step,
                .color = undefined,
            };
            switch (number % count) {
                0 => lanterns(&point),
                1 => nightBus(&point),
                2 => steps(&point),
                3 => lighthouse(&point),
                else => glasshouse(&point),
            }
            for (&sum, point.color) |*total, channel| total.* += channel;
        }
        for (out[(y * size + x) * 3 ..][0..3], sum) |*channel, total| channel.* = @intFromFloat(@round(total / @as(f32, @floatFromInt(points * points))));
    };
}

test "each cover is another picture, and the same at every size" {
    var small: [count][16 * 16 * 3]u8 = undefined;
    var large: [64 * 64 * 3]u8 = undefined;
    for (&small, 0..) |*picture, number| {
        draw(number, 16, picture);
        for (small[0..number]) |*other| try std.testing.expect(!std.mem.eql(u8, other, picture));
        draw(number, 64, &large);
        // The middle of the picture is about as bright in both.
        const middle: [2]i32 = .{ picture[(8 * 16 + 8) * 3], large[(34 * 64 + 34) * 3] };
        try std.testing.expect(@abs(middle[0] - middle[1]) < 90);
    }
}
