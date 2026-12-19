//! Virtual list: a thousand rows, of which only the visible ones are drawn.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Jump 100", "Disabled" };
const total = 1000;
const rows = 4;

var state: usize = 0;
var selected: i32 = 0;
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
    selected = control.adjust(selected, if (state == 1) 100 else 1, 0, total - 1, event);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const first = @max(0, selected - rows + 1);
    var row = first;
    // Only these few rows exist on screen; the others are never drawn or stored.
    while (row < first + rows) : (row += 1) {
        var buffer: [24]u8 = undefined;
        const label = std.fmt.bufPrint(&buffer, "event {d:0>4}", .{@as(u32, @intCast(row + 1))}) catch unreachable;
        kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 44 + (row - first) * 20, .w = 312, .h = 20 }, null, label, row == selected and state != 2);
    }
    var buffer: [32]u8 = undefined;
    kit.small.draw(canvas, ui.left, 126, std.fmt.bufPrint(&buffer, "drew {d} of {d} rows", .{ rows, total }) catch unreachable, theme.text);
    control.frame(canvas, context, .{ .title = "Virtual list", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "row" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Virtual list",
        .category = .data,
        .terms = &.{ "long list", "lazy", "thousand rows", "performance" },
        .use = "A very long list, such as a log, drawn only where it shows.",
        .keys = "Z/C moves a row. F/X: Normal, Jump 100 and Disabled.",
        .result = "Four rows are drawn at any position, from the first to 1000.",
    },
    .file = "virtual_list",
    .handleKey = handleKey,
    .render = render,
};
