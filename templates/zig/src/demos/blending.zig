//! Blending: a colour laid over another at a chosen opacity.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var alpha: u8 = 128;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left, .down => alpha -|= 32,
        .right, .up => alpha +|= 32,
    };
    return .stay;
}

/// Blends a rectangle, in logical coordinates, pixel by pixel.
fn blendRect(canvas: *kit.Canvas, rect: kit.Rect, color: kit.Color, opacity: u8) void {
    const scale: i32 = @intCast(canvas.scale);
    var y = rect.y * scale;
    while (y < (rect.y + rect.h) * scale) : (y += 1) {
        var x = rect.x * scale;
        while (x < (rect.x + rect.w) * scale) : (x += 1) canvas.blendPixel(x, y, color, opacity);
    }
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    canvas.fill(.{ .x = 40, .y = 34, .w = 120, .h = 80 }, theme.main);
    blendRect(canvas, .{ .x = 110, .y = 54, .w = 120, .h = 80 }, theme.highlight, alpha);
    var buffer: [24]u8 = undefined;
    kit.mono.draw(canvas, 244, 60, std.fmt.bufPrint(&buffer, "{d}/255", .{alpha}) catch unreachable, theme.name);
    kit.widgets.drawTitleBar(canvas, theme, "blending", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "opacity" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Blending",
        .category = .drawing,
        .terms = &.{ "blendPixel", "alpha", "opacity", "transparency" },
        .use = "Mix a colour over what is already drawn, for shadows and highlights.",
        .keys = "Z/C lowers or raises the opacity in steps of 32.",
        .result = "At 0 the orange square vanishes; at 255 it covers the blue one.",
    },
    .file = "blending",
    .handleKey = handleKey,
    .render = render,
};
