//! Badge: a small count on something, such as unread messages.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Compact", "Disabled" };

var state: usize = 0;
var count: i32 = 98;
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
    count = control.adjust(count, 1, 0, 120, event);
    result = if (count > 99) "Shown as 99+" else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawTile(canvas, theme, .{ .x = 109, .y = 50, .w = 102, .h = 62 }, .messages, "messages", false);
    if (count > 0) {
        var buffer: [8]u8 = undefined;
        const text = if (state == 1) "" else if (count > 99) "99+" else std.fmt.bufPrint(&buffer, "{d}", .{count}) catch unreachable;
        const width: i32 = if (state == 1) 8 else kit.mono.measure(text) + 8;
        canvas.fill(.{ .x = 205 - width, .y = 46, .w = width, .h = if (state == 1) 8 else 15 }, if (state == 2) theme.wallpaper else theme.highlight);
        kit.mono.draw(canvas, 209 - width, 49, text, theme.background);
    }
    control.frame(canvas, context, .{ .title = "Badge", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "-/+" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Badge",
        .category = .feedback,
        .terms = &.{ "count", "unread", "dot" },
        .use = "A count that waits for you, such as unread messages.",
        .keys = "Z/C changes the count. F/X: Normal, Compact and Disabled.",
        .result = "Above 99 it shows 99+. At zero it disappears.",
    },
    .file = "badge",
    .handleKey = handleKey,
    .render = render,
};
