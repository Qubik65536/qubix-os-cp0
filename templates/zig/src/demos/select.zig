//! Select: a closed field that opens a list. Esc cancels a change not yet saved.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Short names", "Disabled" };
const long = [_][]const u8{ "Default", "Orange" };
const short = [_][]const u8{ "Def", "Org" };

var state: usize = 0;
var saved: usize = 0;
var choice: usize = 0;
var open = false;
var result: []const u8 = "";

fn names() []const []const u8 {
    return if (state == 1) &short else &long;
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (open) {
        if (event.is(.esc)) {
            open = false;
            result = "Cancelled";
        } else if (event.is(.enter)) {
            saved = choice;
            open = false;
            result = "Saved";
        } else choice = control.cycle(choice, long.len, event);
        return .stay;
    }
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    choice = saved;
    open = true;
    result = "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    var buffer: [24]u8 = undefined;
    kit.mono.draw(canvas, 40, 56, "Theme", theme.name);
    control.box(canvas, theme, 50, 140, std.fmt.bufPrint(&buffer, "{s} v", .{names()[saved]}) catch unreachable, false, state == 2);
    if (open) {
        for (names(), 0..) |name, index| {
            const y = 78 + @as(i32, @intCast(index)) * 22;
            kit.widgets.drawListItem(canvas, theme, .{ .x = 90, .y = y, .w = 140, .h = 22 }, null, name, index == choice);
        }
    }
    control.frame(canvas, context, .{ .title = "Select", .states = &states, .state = state, .result = result, .hints = if (open) &.{
        .{ .key = "z/c", .action = "move" },
        .{ .key = "ent", .action = "save" },
        .{ .key = "esc", .action = "cancel" },
    } else &.{.{ .key = "ent", .action = "open" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Select",
        .category = .fields,
        .terms = &.{ "dropdown", "combo box", "picker", "list box" },
        .use = "One choice from a list too long to show at once, such as a theme.",
        .keys = "Enter opens, Z/C moves, Enter saves. Esc cancels while open.",
        .result = "Cancelling keeps the saved choice. Esc leaves only when closed.",
    },
    .file = "select",
    .handleKey = handleKey,
    .render = render,
};
