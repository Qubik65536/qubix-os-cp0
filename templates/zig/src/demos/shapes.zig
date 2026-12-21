//! Shapes: filled and outlined rectangles, corners, and an anti-aliased polygon.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const Triangle = struct { angle: f32, size: f32 };

/// A filled and an outlined rectangle, corners, and a triangle turned by the angle around
/// the centre of the right half.
fn drawShapes(triangle: Triangle, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    canvas.fill(.{ .x = rect.x + 8, .y = rect.y + 8, .w = 60, .h = 40 }, theme.main);
    canvas.stroke(.{ .x = rect.x + 8, .y = rect.y + 58, .w = 60, .h = 40 }, 2, theme.main);
    canvas.strokeCorners(.{ .x = rect.x + 80, .y = rect.y + 8, .w = 60, .h = 90 }, 6, theme.highlight);
    const centre_x: f32 = @floatFromInt(rect.x + 226);
    const centre_y: f32 = @floatFromInt(rect.y + 54);
    var corners: [3][2]f32 = undefined;
    for (&corners, 0..) |*corner, index| {
        const turn = triangle.angle + @as(f32, @floatFromInt(index)) * std.math.tau / 3;
        corner.* = .{ centre_x + triangle.size * @cos(turn), centre_y + triangle.size * @sin(turn) };
    }
    canvas.fillPolygon(&corners, theme.highlight);
}

const Shapes = struct {
    triangle: Triangle = .{ .angle = 0, .size = 30 },

    pub fn handleKey(self: *Shapes, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        const triangle = &self.triangle;
        if (kit.nav(event)) |to| switch (to) {
            .left => triangle.angle -= 0.2,
            .right => triangle.angle += 0.2,
            .up => triangle.size = @min(triangle.size + 4, 50),
            .down => triangle.size = @max(triangle.size - 4, 10),
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const Shapes, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "z/c", .action = "turn" },
            .{ .key = "f/x", .action = "size" },
            .{ .key = "esc", .action = "back" },
        });
        ui.add(.{
            ui.paint(self.triangle, drawShapes).grow(),
            ui.text("fill  stroke  corners  polygon").padding(.small),
        });
    }
};

pub const demo = Demo.of(Shapes, .{
    .info = .{
        .name = "Shapes",
        .category = .drawing,
        .kind = .helper,
        .api = &.{ "Canvas.fill", "Canvas.stroke", "Canvas.strokeCorners", "Canvas.fillPolygon", "ui.paint" },
        .terms = &.{"Rect"},
        .use = "The canvas draws rectangles, outlines, corners and convex polygons.",
        .keys = "Z/C turns the triangle. F/X makes it bigger or smaller.",
        .result = "Polygon edges are anti-aliased at every turn. Rectangles stay sharp.",
    },
    .file = "shapes",
});
