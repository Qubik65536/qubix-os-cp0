//! Shapes: filled and outlined rectangles, corners, and an anti-aliased polygon.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var angle: f32 = 0;
var size: f32 = 30;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left => angle -= 0.2,
        .right => angle += 0.2,
        .up => size = @min(size + 4, 50),
        .down => size = @max(size - 4, 10),
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    canvas.fill(.{ .x = 12, .y = 30, .w = 60, .h = 40 }, theme.main);
    canvas.stroke(.{ .x = 12, .y = 80, .w = 60, .h = 40 }, 2, theme.main);
    canvas.strokeCorners(.{ .x = 84, .y = 30, .w = 60, .h = 90 }, 6, theme.highlight);
    // A triangle turned by the angle, around the centre of the right half.
    var corners: [3][2]f32 = undefined;
    for (&corners, 0..) |*corner, index| {
        const turn = angle + @as(f32, @floatFromInt(index)) * std.math.tau / 3;
        corner.* = .{ 230 + size * @cos(turn), 76 + size * @sin(turn) };
    }
    canvas.fillPolygon(&corners, theme.highlight);
    kit.mono.draw(canvas, 12, 132, "fill  stroke  corners  polygon", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "shapes", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "turn" },
        .{ .key = "f/x", .action = "size" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Shapes",
        .category = .drawing,
        .terms = &.{ "fill", "stroke", "strokeCorners", "fillPolygon", "Rect" },
        .use = "The canvas draws rectangles, outlines, corners and convex polygons.",
        .keys = "Z/C turns the triangle. F/X makes it bigger or smaller.",
        .result = "Polygon edges are anti-aliased at every turn. Rectangles stay sharp.",
    },
    .file = "shapes",
    .handleKey = handleKey,
    .render = render,
};
