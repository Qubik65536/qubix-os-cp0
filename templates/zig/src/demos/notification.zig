//! Notification: a brief banner over what you are doing, without taking the focus.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Long text", "Disabled" };
const rows = [_][]const u8{ "Chat with Ana", "Chat with Ben", "Chat with Cai" };

var state: usize = 0;
var shown = true;
var focus: usize = 1;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        shown = true;
        result = "";
        return .stay;
    }
    if (state == 2 and control.acts(event)) {
        result = control.disabled_result;
        return .stay;
    }
    // The list keeps its focus while the banner shows.
    focus = control.cycle(focus, rows.len, event);
    if (event.is(.enter)) {
        shown = !shown;
        result = if (shown) "" else "Dismissed";
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (rows, 0..) |row, index| kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 60 + @as(i32, @intCast(index)) * 22, .w = 312, .h = 22 }, null, row, index == focus);
    if (shown) {
        const banner: kit.Rect = .{ .x = 20, .y = 44, .w = 280, .h = 22 };
        canvas.fill(banner, theme.tile);
        canvas.stroke(banner, 1, theme.highlight);
        const text = if (state == 1) "Ben: are you coming to the ..." else "Ben: on my way";
        kit.mono.draw(canvas, 28, 51, text, theme.name);
    }
    control.frame(canvas, context, .{ .title = "Notification", .states = &states, .state = state, .result = result, .hints = &.{
        .{ .key = "z/c", .action = "move" },
        .{ .key = "ent", .action = "dismiss" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Notification",
        .category = .feedback,
        .terms = &.{ "banner", "toast", "incoming", "notice" },
        .use = "Something arrived, such as a message, while you do something else.",
        .keys = "Z/C still moves the list. Enter dismisses. F/X: Normal, Long text, Disabled.",
        .result = "The focus stays where it was. Long text is shortened.",
    },
    .file = "notification",
    .handleKey = handleKey,
    .render = render,
};
