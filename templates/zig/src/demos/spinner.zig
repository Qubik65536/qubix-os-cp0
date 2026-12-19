//! Spinner: work of unknown length. It turns only while the job runs.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Retry", "Disabled" };

var state: usize = 0;
var running = false;
var angle: f32 = 0;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        running = false;
        result = if (state == 1) "Refresh failed. Enter retries." else "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    running = !running;
    result = if (running) "Refreshing" else "Stopped";
    return .stay;
}

/// Turns 20 times a second while running. Idle, it asks for nothing.
fn tickInterval() ?u32 {
    return if (running) 50 else null;
}

fn tick(elapsed_ms: u32) void {
    angle += @as(f32, @floatFromInt(elapsed_ms)) / 150;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (0..8) |index| {
        const turn = angle + @as(f32, @floatFromInt(index)) * std.math.tau / 8;
        const x = 160 + 18 * @cos(turn);
        const y = 80 + 18 * @sin(turn);
        const lit = running and index == 0;
        canvas.fillPolygon(&.{ .{ x - 3, y }, .{ x, y - 3 }, .{ x + 3, y }, .{ x, y + 3 } }, if (lit) theme.highlight else if (running) theme.main else theme.wallpaper);
    }
    control.frame(canvas, context, .{ .title = "Spinner", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = if (running) "stop" else "start" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Spinner",
        .category = .feedback,
        .terms = &.{ "loading", "busy", "activity", "refresh" },
        .use = "Work of unknown length, such as refreshing the Store.",
        .keys = "Enter starts or stops. F/X: Normal, Retry and Disabled.",
        .result = "Stopped, it asks for no ticks, so the app sleeps.",
    },
    .file = "spinner",
    .handleKey = handleKey,
    .render = render,
    .tickInterval = tickInterval,
    .tick = tick,
};
