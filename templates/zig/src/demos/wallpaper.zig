//! Wallpaper: the Qubix cube, or the plain grid of dots, behind the content.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var cube = true;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event) != null or event.is(.enter)) cube = !cube;
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    if (cube) kit.wallpaper.draw(canvas, theme, kit.widgets.content) else {
        canvas.clear(theme.background);
        kit.wallpaper.drawDots(canvas, theme);
    }
    kit.mono.draw(canvas, ui.left, 30, if (cube) "wallpaper.draw" else "wallpaper.drawDots", theme.highlight);
    kit.widgets.drawTitleBar(canvas, theme, "wallpaper", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "switch" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Wallpaper",
        .category = .style,
        .terms = &.{ "wallpaper", "drawDots", "background", "cube" },
        .use = "Fill space that has no content, such as the end of a short page.",
        .keys = "Z/C switches between the cube and the dots.",
        .result = "Both use the wallpaper role, so they change with the theme.",
    },
    .file = "wallpaper",
    .handleKey = handleKey,
    .render = render,
};
