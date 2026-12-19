//! Time field: hours and minutes that wrap around midnight in both directions.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Hours", "Disabled" };
const day = 24 * 60;

var state: usize = 0;
var minutes: i32 = 23 * 60 + 58;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    const step = control.step(event);
    if (step == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    const next = minutes + step * @as(i32, if (state == 1) 60 else 1);
    result = if (next < 0 or next >= day) "Crossed midnight" else "";
    minutes = @mod(next, day);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    var buffer: [8]u8 = undefined;
    const text = std.fmt.bufPrint(&buffer, "{d:0>2}:{d:0>2}", .{ @as(u32, @intCast(@divTrunc(minutes, 60))), @as(u32, @intCast(@mod(minutes, 60))) }) catch unreachable;
    kit.clock.draw(canvas, 160 - @divTrunc(kit.clock.measure(text), 2), 64, text, if (state == 2) theme.wallpaper else theme.name);
    kit.mono.draw(canvas, 108, 100, "Alarm", theme.text);
    control.frame(canvas, context, .{ .title = "Time field", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "-/+" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Time field",
        .category = .fields,
        .terms = &.{ "clock", "alarm", "hours", "minutes" },
        .use = "A time of day, such as an alarm.",
        .keys = "C passes 23:59 to 00:00. F/X: Normal, Hours and Disabled.",
        .result = "It wraps at midnight both ways and says so.",
    },
    .file = "time_field",
    .handleKey = handleKey,
    .render = render,
};
