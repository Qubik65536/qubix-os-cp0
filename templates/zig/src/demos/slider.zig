//! Slider: a value between two ends. Z and C step it, Fine steps by one.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Fine", "Disabled" };

var state: usize = 0;
var value: i32 = 70;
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
    value = control.adjust(value, if (state == 1) 1 else 10, 0, 100, event);
    result = if (value == 0 or value == 100) "At the end" else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const muted = state == 2;
    kit.mono.draw(canvas, 40, 60, "Volume", if (muted) theme.wallpaper else theme.name);
    canvas.fill(.{ .x = 40, .y = 82, .w = 200, .h = 4 }, theme.tile);
    canvas.fill(.{ .x = 40, .y = 82, .w = value * 2, .h = 4 }, if (muted) theme.wallpaper else theme.main);
    canvas.fill(.{ .x = 36 + value * 2, .y = 76, .w = 8, .h = 16 }, if (muted) theme.wallpaper else theme.highlight);
    var buffer: [8]u8 = undefined;
    kit.mono.draw(canvas, 256, 79, std.fmt.bufPrint(&buffer, "{d}%", .{value}) catch unreachable, theme.name);
    control.frame(canvas, context, .{ .title = "Slider", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "-/+" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Slider",
        .category = .fields,
        .terms = &.{ "range", "volume", "value" },
        .use = "A value between two ends, such as volume.",
        .keys = "C raises it from 70% to 80%. F/X: Normal, Fine and Disabled.",
        .result = "The same key adds one point in Fine and nothing in Disabled.",
    },
    .file = "slider",
    .handleKey = handleKey,
    .render = render,
};
