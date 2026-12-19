//! Command: find an action by typing part of its name.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "No matches", "Disabled" };
const commands = [_][]const u8{ "Open Editor", "Open Files", "Open Terminal" };

var state: usize = 0;
var focus: usize = 0;
var result: []const u8 = "";
var buffer: [24]u8 = undefined;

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
    if (state == 1) {
        result = "Nothing to run";
        return .stay;
    }
    focus = control.cycle(focus, commands.len, event);
    result = if (event.is(.enter)) std.fmt.bufPrint(&buffer, "Ran {s}", .{commands[focus]}) catch unreachable else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 44, .w = 312, .h = 20 }, ">", if (state == 1) "xyz" else "open");
    if (state == 1) {
        _ = ui.paragraph(canvas, 74, "No command matches xyz. Backspace widens the search.", theme.text);
    } else for (commands, 0..) |command, index| {
        kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 66 + @as(i32, @intCast(index)) * 20, .w = 312, .h = 20 }, null, command, index == focus and state != 2);
    }
    control.frame(canvas, context, .{ .title = "Command", .states = &states, .state = state, .result = result, .hints = &.{
        .{ .key = "z/c", .action = "move" },
        .{ .key = "ent", .action = "run" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Command",
        .category = .navigation,
        .terms = &.{ "command palette", "quick action", "run" },
        .use = "Reach any action by name, without menus.",
        .keys = "Z/C moves, Enter runs. F/X: Normal, No matches and Disabled.",
        .result = "With no match, a hint says how to widen the search.",
    },
    .file = "command",
    .handleKey = handleKey,
    .render = render,
};
