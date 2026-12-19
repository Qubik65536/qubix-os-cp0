//! Empty state: what a list says when nothing is in it, and how to get out of it.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const names = [_][]const u8{ "settings", "files", "terminal", "network" };

var query: [24]u8 = "zz".* ++ @as([22]u8, @splat(0));
var length: usize = 2;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    switch (event.key) {
        .character => |character| if (length < query.len and !event.ctrl) {
            query[length] = character;
            length += 1;
        },
        .named => |named| switch (named) {
            .esc => return .leave,
            .backspace => length -|= 1,
            else => {},
        },
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", query[0..length]);
    var shown: usize = 0;
    for (names) |name| {
        if (std.ascii.findIgnoreCase(name, query[0..length]) == null) continue;
        kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 48 + @as(i32, @intCast(shown)) * 26, .w = 312, .h = 26 }, null, name, shown == 0);
        shown += 1;
    }
    if (shown == 0) {
        kit.mono.draw(canvas, 12, 58, "no app has this in its name", theme.text);
        _ = ui.paragraph(canvas, 80, "Say what is missing and how to fix it: Backspace clears the filter.", theme.name);
    }
    kit.widgets.drawTitleBar(canvas, theme, "find", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "bksp", .action = "clear" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Empty state",
        .category = .widgets,
        .terms = &.{ "empty", "no results", "nothing found" },
        .use = "A list with nothing to show still explains itself and offers the way back.",
        .keys = "Backspace clears the filter and the list returns. Type to empty it again.",
        .result = "The message replaces the rows. The text field keeps what you typed.",
    },
    .file = "empty_state",
    .handleKey = handleKey,
    .render = render,
};
