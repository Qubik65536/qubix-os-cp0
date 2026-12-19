//! Title bar: the title on the left; signal, clock and battery on the right.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

// A simulated device, so that the demo works without hardware.
var wifi: u3 = 3;
var charging = false;
var full = false;
var late = false;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (event.is(.enter)) late = !late;
    if (ui.direction(event)) |to| switch (to) {
        .left => wifi -|= 1,
        .right => wifi = @min(wifi + 1, 4),
        .up => full = !full,
        .down => charging = !charging,
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    var status = context.status;
    status.wifi = wifi;
    status.charging = charging;
    status.battery = if (full) 100 else 82;
    status.clock = if (late) .{ 23, 59 } else .{ 14, 7 };
    kit.widgets.drawTitleBar(canvas, theme, "qubix@cp0:~$", status);
    kit.mono.draw(canvas, ui.left, 26, "^ live demo: drawTitleBar", theme.highlight);
    var buffer: [16]u8 = undefined;
    ui.readout(canvas, theme, 0, "Wi-Fi  z/c", std.fmt.bufPrint(&buffer, "{d} of 4 bars", .{wifi}) catch unreachable);
    ui.readout(canvas, theme, 1, "Battery  f", if (full) "100%" else "82%");
    ui.readout(canvas, theme, 2, "Charging  x", if (charging) "on" else "off");
    ui.readout(canvas, theme, 3, "Clock  ent", if (late) "23:59" else "14:07");
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "wifi" },
        .{ .key = "x", .action = "charge" },
        .{ .key = "f", .action = "full" },
        .{ .key = "ent", .action = "clock" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Title bar",
        .category = .widgets,
        .terms = &.{ "drawTitleBar", "status", "battery", "clock" },
        .use = "The title names the screen. The right side shows the device.",
        .keys = "Z/C: Wi-Fi bars. F: full battery. X: charging. Enter: a later clock.",
        .result = "The clock stays put whatever the battery shows. No bars: Wi-Fi off.",
    },
    .file = "title_bar",
    .handleKey = handleKey,
    .render = render,
};
