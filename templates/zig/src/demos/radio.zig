//! Radio: exactly one of a few choices. A new choice clears the old one.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Two choices", "Disabled" };
const units = [_][]const u8{ "Degrees", "Radians", "Gradians" };

var state: usize = 0;
var chosen: usize = 0;
var result: []const u8 = "";

fn count() usize {
    return if (state == 1) 2 else 3;
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        chosen = @min(chosen, count() - 1);
        result = "";
        return .stay;
    }
    if (control.step(event) == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    chosen = control.cycle(chosen, count(), event);
    result = units[chosen];
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (units[0..count()], 0..) |unit, index| {
        const y = 54 + @as(i32, @intCast(index)) * 22;
        canvas.stroke(.{ .x = 80, .y = y, .w = 14, .h = 14 }, 1, if (state == 2) theme.wallpaper else theme.main);
        if (index == chosen) canvas.fill(.{ .x = 84, .y = y + 4, .w = 6, .h = 6 }, if (state == 2) theme.wallpaper else theme.highlight);
        kit.mono.draw(canvas, 104, y + 3, unit, if (state == 2) theme.wallpaper else theme.name);
    }
    control.frame(canvas, context, .{ .title = "Radio", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "choose" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Radio",
        .category = .fields,
        .terms = &.{ "Choices", "option", "single choice", "radio button" },
        .use = "One of a few choices, all visible, such as the angle unit.",
        .keys = "Z/C picks the previous or next. F/X: Normal, Two choices and Disabled.",
        .result = "Exactly one is chosen. Fewer choices keep a valid one.",
    },
    .file = "radio",
    .handleKey = handleKey,
    .render = render,
};
