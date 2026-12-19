//! App lifecycle: what the runtime calls, and when.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var keys: u32 = 0;
var ticks: u32 = 0;
var running = false;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    keys += 1;
    if (event.is(.space)) running = !running;
    return .stay;
}

/// Asks for a tick each second, only while running.
fn tickInterval() ?u32 {
    return if (running) 1000 else null;
}

fn tick(_: u32) void {
    ticks += 1;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    var buffer: [32]u8 = undefined;
    ui.readout(canvas, theme, 0, "handleKey", std.fmt.bufPrint(&buffer, "{d} keys", .{keys}) catch unreachable);
    var tick_buffer: [32]u8 = undefined;
    ui.readout(canvas, theme, 1, "tick", std.fmt.bufPrint(&tick_buffer, "{d} s{s}", .{ ticks, if (running) "" else ", paused" }) catch unreachable);
    _ = ui.paragraph(canvas, 92, "render follows every event. With no tick asked for, the app sleeps.", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "app lifecycle", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "spc", .action = if (running) "pause" else "run" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "App lifecycle",
        .category = .runtime,
        .terms = &.{ "handleKey", "render", "tick", "tickInterval", "run", "quit" },
        .use = "An app is handleKey and render. tick and tickInterval add time.",
        .keys = "Space runs or pauses the seconds. Any key counts.",
        .result = "Paused, nothing ticks and the CPU rests. Esc on the catalogue quits.",
    },
    .file = "app_lifecycle",
    .handleKey = handleKey,
    .render = render,
    .tickInterval = tickInterval,
    .tick = tick,
};
