//! Stopwatch: start, stop, laps and reset, driven by ticks.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var running = false;
var elapsed_ms: u32 = 0;
var laps: [3]u32 = undefined;
var lap_count: usize = 0;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (event.is(.space)) running = !running;
    if (event.is(.enter) and running) {
        var index: usize = @min(lap_count, laps.len - 1);
        while (index > 0) : (index -= 1) laps[index] = laps[index - 1];
        laps[0] = elapsed_ms;
        lap_count = @min(lap_count + 1, laps.len);
    }
    if (event.is(.backspace) and !running) {
        elapsed_ms = 0;
        lap_count = 0;
    }
    return .stay;
}

fn tickInterval() ?u32 {
    return if (running) 100 else null;
}

fn tick(ms: u32) void {
    elapsed_ms +|= ms;
}

fn format(buffer: []u8, ms: u32) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:0>2}:{d:0>2}.{d}", .{ ms / 60000, ms / 1000 % 60, ms / 100 % 10 }) catch unreachable;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    var buffer: [16]u8 = undefined;
    kit.clock.draw(canvas, ui.left, 32, format(&buffer, elapsed_ms), if (running) theme.highlight else theme.name);
    for (laps[0..lap_count], 0..) |lap, index| {
        var line: [24]u8 = undefined;
        var time: [16]u8 = undefined;
        kit.mono.draw(canvas, ui.left, 76 + @as(i32, @intCast(index)) * 18, std.fmt.bufPrint(&line, "lap {d}  {s}", .{ lap_count - index, format(&time, lap) }) catch unreachable, theme.text);
    }
    kit.widgets.drawTitleBar(canvas, theme, "stopwatch", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "spc", .action = if (running) "stop" else "start" },
        .{ .key = "ent", .action = "lap" },
        .{ .key = "bksp", .action = "reset" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Stopwatch",
        .category = .recipes,
        .terms = &.{ "timer", "tick", "lap", "time" },
        .use = "Time with ticks: ten a second while running, none while stopped.",
        .keys = "Space starts and stops. Enter takes a lap. Backspace resets when stopped.",
        .result = "Stopped, the time holds still. Reset only works when stopped.",
    },
    .file = "stopwatch",
    .handleKey = handleKey,
    .render = render,
    .tickInterval = tickInterval,
    .tick = tick,
};
