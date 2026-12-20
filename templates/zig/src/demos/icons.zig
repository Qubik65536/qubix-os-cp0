//! Icons: the kit's 24 by 24 icons, one at a time at its real size.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const all = std.enums.values(kit.Icon);

var shown: usize = 0;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left, .up => shown = (shown + all.len - 1) % all.len,
        .right, .down => shown = (shown + 1) % all.len,
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    // Centred on the screen, not scaled: icons are drawn pixel for pixel.
    all[shown].draw(canvas, 148, 73, theme.icon);
    const name = @tagName(all[shown]);
    kit.mono.draw(canvas, 160 - @divTrunc(kit.mono.measure(name), 2), 108, name, theme.name);
    var buffer: [16]u8 = undefined;
    const position = std.fmt.bufPrint(&buffer, "{d} of {d}", .{ shown + 1, all.len }) catch unreachable;
    kit.mono.draw(canvas, 160 - @divTrunc(kit.mono.measure(position), 2), 126, position, theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "icons", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "browse" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Icons",
        .category = .style,
        .terms = &.{ "Icon", "icon.draw", "kit/assets/icons", "icon.txt" },
        .use = "Icons are text files where # is a pixel, like your app's icon.txt. The kit's are in kit/assets/icons.",
        .keys = "Z/C browses every icon.",
        .result = "Each icon is centred at 24 by 24 and drawn in the icon role.",
    },
    .file = "icons",
    .handleKey = handleKey,
    .render = render,
};
