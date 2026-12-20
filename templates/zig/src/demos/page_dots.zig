//! Page dots: which page of several is showing, at the right of the hint bar.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var count: usize = 3;
var current: usize = 0;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left => current -|= 1,
        .right => current = @min(current + 1, count - 1),
        .up => count = @min(count + 1, 6),
        .down => {
            count = @max(count - 1, 1);
            current = @min(current, count - 1);
        },
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawTitleBar(canvas, theme, "page dots", context.status);
    var buffer: [24]u8 = undefined;
    ui.readout(canvas, theme, 0, "Page  z/c", std.fmt.bufPrint(&buffer, "{d} of {d}", .{ current + 1, count }) catch unreachable);
    ui.readout(canvas, theme, 1, "Pages  f/x", std.fmt.bufPrint(&buffer, "{d}", .{count}) catch unreachable);
    kit.mono.draw(canvas, ui.left, 26, "pages: a count and the current one", theme.highlight);
    kit.mono.draw(canvas, 220, 138, "live demo  v", theme.highlight);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "page" },
        .{ .key = "f/x", .action = "pages" },
    }, .{ .count = count, .current = current });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Page dots",
        .category = .widgets,
        .terms = &.{ "PageIndicator", "pages", "drawHintBar" },
        .use = "Shows that a screen has more pages, and which one you are on.",
        .keys = "Z/C changes the page. F/X adds or removes pages, from one to six.",
        .result = "The highlighted dot follows the page. One page still shows one dot.",
    },
    .file = "page_dots",
    .handleKey = handleKey,
    .render = render,
};
