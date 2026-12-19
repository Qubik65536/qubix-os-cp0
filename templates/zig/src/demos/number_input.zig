//! Number input: a whole number within limits, changed with Z and C.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Step 5", "Disabled" };

var state: usize = 0;
var value: i32 = 1;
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
    const before = value;
    value = control.adjust(value, if (state == 1) 5 else 1, 1, 99, event);
    result = if (value == before) "Stays within 1 to 99" else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.mono.draw(canvas, 60, 76, "Copies", theme.name);
    var buffer: [8]u8 = undefined;
    control.box(canvas, theme, 70, 60, std.fmt.bufPrint(&buffer, "- {d} +", .{value}) catch unreachable, false, state == 2);
    control.frame(canvas, context, .{ .title = "Number input", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "-/+" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Number input",
        .category = .fields,
        .terms = &.{ "stepper", "quantity", "spin box", "count" },
        .use = "A small quantity, such as the number of copies.",
        .keys = "Z/C changes it. F/X: Normal, Step 5 and Disabled.",
        .result = "It never leaves 1 to 99, and says so at either end.",
    },
    .file = "number_input",
    .handleKey = handleKey,
    .render = render,
};
