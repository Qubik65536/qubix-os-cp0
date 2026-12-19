//! Frame size: the bytes of one frame at each render scale.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var chosen: usize = 1;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left, .up => chosen = @max(chosen - 1, 1),
        .right, .down => chosen = @min(chosen + 1, 4),
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (1..5) |scale| {
        var buffer: [48]u8 = undefined;
        const bytes = kit.width * kit.height * scale * scale * 2;
        const line = std.fmt.bufPrint(&buffer, "{d}x  {d:>4} by {d:>3}  {d:>7} bytes", .{ scale, kit.width * scale, kit.height * scale, bytes }) catch unreachable;
        kit.mono.draw(canvas, ui.left, 28 + @as(i32, @intCast(scale - 1)) * 18, line, if (scale == chosen) theme.highlight else theme.name);
    }
    var buffer: [40]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 110, std.fmt.bufPrint(&buffer, "this frame: {d}x, {d} bytes", .{ canvas.scale, canvas.frameSize() }) catch unreachable, theme.text);
    _ = ui.paragraph(canvas, 126, "The emulator's zoom changes the scale.", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "frame size", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "scale" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Frame size",
        .category = .drawing,
        .terms = &.{ "frameSize", "scale", "setScale", "resolution" },
        .use = "Apps draw in 320 by 170 logical pixels. The host may ask for more.",
        .keys = "Z/C picks a scale. Change the zoom in the emulator panel too.",
        .result = "Twice the scale means four times the bytes.",
    },
    .file = "frame_size",
    .handleKey = handleKey,
    .render = render,
};
