//! Steps: where you are in a sequence, and what blocks the next step.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Error", "Disabled" };
const names = [_][]const u8{ "Account", "Network", "Done" };

var state: usize = 0;
var current: usize = 0;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        current = @min(current, 1);
        result = "";
        return .stay;
    }
    const step = control.step(event);
    if (step == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    if (step > 0 and state == 1 and current == 1) {
        result = "Fix Network first";
        return .stay;
    }
    current = @intCast(std.math.clamp(@as(i32, @intCast(current)) + step, 0, names.len - 1));
    result = "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (names, 0..) |name, index| {
        const x = 30 + @as(i32, @intCast(index)) * 96;
        const failed = state == 1 and index == 1;
        const reached = index <= current;
        canvas.fill(.{ .x = x, .y = 60, .w = 16, .h = 16 }, if (failed) theme.highlight else if (reached and state != 2) theme.main else theme.tile);
        if (index + 1 < names.len) canvas.fill(.{ .x = x + 20, .y = 67, .w = 72, .h = 2 }, if (index < current) theme.main else theme.tile);
        kit.mono.draw(canvas, x - 4, 86, name, if (index == current) theme.name else theme.text);
    }
    control.frame(canvas, context, .{ .title = "Steps", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "step" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Steps",
        .category = .navigation,
        .terms = &.{ "progress", "wizard", "setup", "stepper" },
        .use = "A sequence such as setup: done, current and still to come.",
        .keys = "Z/C moves between steps. F/X: Normal, Error and Disabled.",
        .result = "An error stops you moving past it until it is fixed.",
    },
    .file = "steps",
    .handleKey = handleKey,
    .render = render,
};
