//! Split view: two panes side by side, with a divider you can move.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Stacked", "Disabled" };

var state: usize = 0;
/// The left pane's share, in tenths.
var share: i32 = 5;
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
    // Keep room for the smaller pane.
    share = control.adjust(share, 1, 3, 7, event);
    result = if (share == 3 or share == 7) "Smallest pane reached" else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const area: kit.Rect = .{ .x = 4, .y = 46, .w = 312, .h = 80 };
    if (state == 1) {
        const top_height = @divTrunc(area.h * share, 10);
        canvas.stroke(.{ .x = area.x, .y = area.y, .w = area.w, .h = top_height }, 1, theme.main);
        canvas.stroke(.{ .x = area.x, .y = area.y + top_height, .w = area.w, .h = area.h - top_height }, 1, theme.main);
        kit.mono.draw(canvas, 12, area.y + 6, "Files", theme.name);
        kit.mono.draw(canvas, 12, area.y + top_height + 6, "Preview", theme.name);
    } else {
        const left_width = @divTrunc(area.w * share, 10);
        canvas.stroke(.{ .x = area.x, .y = area.y, .w = left_width, .h = area.h }, 1, theme.main);
        canvas.stroke(.{ .x = area.x + left_width, .y = area.y, .w = area.w - left_width, .h = area.h }, 1, if (state == 2) theme.wallpaper else theme.main);
        canvas.fill(.{ .x = area.x + left_width - 1, .y = area.y + 30, .w = 3, .h = 20 }, if (state == 2) theme.wallpaper else theme.highlight);
        kit.mono.draw(canvas, 12, area.y + 6, "Files", theme.name);
        kit.mono.draw(canvas, area.x + left_width + 8, area.y + 6, "Preview", theme.name);
    }
    control.frame(canvas, context, .{ .title = "Split view", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "resize" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Split view",
        .category = .views,
        .terms = &.{ "panes", "divider", "preview", "columns" },
        .use = "Two things side by side, such as files and a preview.",
        .keys = "Z/C moves the divider. F/X: Normal, Stacked and Disabled.",
        .result = "Neither pane gets smaller than three tenths.",
    },
    .file = "split_view",
    .handleKey = handleKey,
    .render = render,
};
