//! Chart: values over time, with a cursor that reads one exactly.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Line", "Disabled" };
const samples = [_]i32{ -62, -58, -71, -55, -49, -60, -52, -47 };

var state: usize = 0;
var cursor: usize = samples.len - 1;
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
    cursor = control.cycle(cursor, samples.len, event);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const bottom = 118;
    for (samples, 0..) |sample, index| {
        // -80 dBm at the bottom, -40 dBm at the top.
        const height = @divTrunc((sample + 80) * 64, 40);
        const x = 20 + @as(i32, @intCast(index)) * 26;
        const color = if (index == cursor and state != 2) theme.highlight else theme.main;
        if (state == 1) canvas.fill(.{ .x = x + 6, .y = bottom - height - 2, .w = 5, .h = 5 }, color) else canvas.fill(.{ .x = x, .y = bottom - height, .w = 18, .h = height }, color);
    }
    canvas.fill(.{ .x = 16, .y = bottom, .w = 214, .h = 1 }, theme.wallpaper);
    var buffer: [24]u8 = undefined;
    kit.mono.draw(canvas, 238, 60, std.fmt.bufPrint(&buffer, "{d} dBm", .{samples[cursor]}) catch unreachable, theme.name);
    kit.small.draw(canvas, 238, 78, "signal", theme.text);
    control.frame(canvas, context, .{ .title = "Chart", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "sample" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Chart",
        .category = .data,
        .terms = &.{ "graph", "bars", "line", "history", "signal" },
        .use = "A history of values, such as Wi-Fi signal.",
        .keys = "Z/C moves the cursor. F/X: Normal, Line and Disabled.",
        .result = "The selected sample gives its exact value beside the chart.",
    },
    .file = "chart",
    .handleKey = handleKey,
    .render = render,
};
