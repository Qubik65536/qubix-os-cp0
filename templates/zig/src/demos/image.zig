//! Image: a picture with a name, and the name alone when the picture is missing.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Missing", "Disabled" };
const covers = [_][]const u8{ "Platforms", "Harbour", "River" };

var state: usize = 0;
var chosen: usize = 0;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (control.step(event) == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    chosen = control.cycle(chosen, covers.len, event);
    return .stay;
}

/// A cover drawn from shapes, different for each album.
fn drawCover(canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, index: usize) void {
    canvas.fill(rect, theme.tile);
    const x: f32 = @floatFromInt(rect.x);
    const y: f32 = @floatFromInt(rect.y);
    switch (index) {
        0 => canvas.fillPolygon(&.{ .{ x + 10, y + 60 }, .{ x + 35, y + 15 }, .{ x + 60, y + 60 } }, theme.main),
        1 => canvas.fillPolygon(&.{ .{ x + 10, y + 40 }, .{ x + 60, y + 30 }, .{ x + 60, y + 60 }, .{ x + 10, y + 60 } }, theme.icon),
        else => canvas.fillPolygon(&.{ .{ x + 35, y + 10 }, .{ x + 60, y + 35 }, .{ x + 35, y + 60 }, .{ x + 10, y + 35 } }, theme.highlight),
    }
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const rect: kit.Rect = .{ .x = 125, .y = 46, .w = 70, .h = 70 };
    if (state == 1) {
        canvas.stroke(rect, 1, theme.main);
        kit.mono.draw(canvas, rect.x + @divTrunc(rect.w - kit.mono.measure(covers[chosen]), 2), 77, covers[chosen], theme.name);
    } else drawCover(canvas, theme, rect, chosen);
    kit.mono.draw(canvas, 210, 77, covers[chosen], theme.text);
    control.frame(canvas, context, .{ .title = "Image", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "cover" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Image",
        .category = .views,
        .terms = &.{ "picture", "cover", "album art", "thumbnail" },
        .use = "A picture, such as album art, with its name beside it.",
        .keys = "Z/C chooses a cover. F/X: Normal, Missing and Disabled.",
        .result = "Missing art shows the name in its place. The layout stays.",
    },
    .file = "image",
    .handleKey = handleKey,
    .render = render,
};
