//! Menu: the actions for one item. Z/C moves, Enter picks.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Compact", "Disabled" };
const long = [_][]const u8{ "Open file", "Edit label", "Move file" };
const short = [_][]const u8{ "View", "Edit", "Move" };

var state: usize = 0;
var focus: usize = 0;
var result: []const u8 = "";
var buffer: [24]u8 = undefined;

fn actions() []const []const u8 {
    return if (state == 1) &short else &long;
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!control.acts(event)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    focus = control.cycle(focus, long.len, event);
    result = if (event.is(.enter)) std.fmt.bufPrint(&buffer, "Picked {s}", .{actions()[focus]}) catch unreachable else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.mono.draw(canvas, 20, 52, "notes.txt", theme.name);
    for (actions(), 0..) |action, index| {
        kit.widgets.drawListItem(canvas, theme, .{ .x = 120, .y = 48 + @as(i32, @intCast(index)) * 24, .w = 180, .h = 24 }, null, action, index == focus and state != 2);
    }
    control.frame(canvas, context, .{ .title = "Menu", .states = &states, .state = state, .result = result, .hints = &.{
        .{ .key = "z/c", .action = "move" },
        .{ .key = "ent", .action = "pick" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Menu",
        .category = .navigation,
        .terms = &.{ "actions", "context menu", "app menu" },
        .use = "The actions for one item, such as a file.",
        .keys = "Z/C moves, Enter picks. F/X: Normal, Compact and Disabled.",
        .result = "The action applies to the item named beside the menu.",
    },
    .file = "menu",
    .handleKey = handleKey,
    .render = render,
};
