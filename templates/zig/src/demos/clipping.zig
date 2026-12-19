//! Clipping: drawing past the edge of the screen is safe. The canvas cuts it off.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var x: i32 = 130;
var y: i32 = 60;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left => x -= 10,
        .right => x += 10,
        .up => y -= 10,
        .down => y += 10,
    };
    x = std.math.clamp(x, -80, kit.width);
    y = std.math.clamp(y, -60, kit.height);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    canvas.fill(.{ .x = x, .y = y, .w = 60, .h = 40 }, theme.highlight);
    canvas.stroke(.{ .x = x, .y = y, .w = 60, .h = 40 }, 2, theme.main);
    var buffer: [32]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 136, std.fmt.bufPrint(&buffer, "x {d}  y {d}  60 by 40", .{ x, y }) catch unreachable, theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "clipping", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "fxzc", .action = "move" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Clipping",
        .category = .drawing,
        .terms = &.{ "clip", "bounds", "edge", "offscreen" },
        .use = "Shapes can start or end outside the screen, as when scrolling.",
        .keys = "F/X/Z/C move the rectangle past each edge.",
        .result = "Only the part on screen shows. Negative coordinates are fine.",
    },
    .file = "clipping",
    .handleKey = handleKey,
    .render = render,
};
