//! Device status: everything the host reports, in one readout.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

fn handleKey(event: kit.KeyEvent) Reply {
    if (event.down and event.is(.esc)) return .leave;
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const status = context.status;
    var buffer: [32]u8 = undefined;
    var date: [12]u8 = undefined;
    ui.readout(canvas, theme, 0, "Clock", std.fmt.bufPrint(&buffer, "{d:0>2}:{d:0>2}", .{ status.clock[0], status.clock[1] }) catch unreachable);
    ui.readout(canvas, theme, 1, "Date", status.date.print(&date));
    var battery: [16]u8 = undefined;
    ui.readout(canvas, theme, 2, "Battery", std.fmt.bufPrint(&battery, "{d}%{s}", .{ status.battery, if (status.charging) " +" else "" }) catch unreachable);
    var wifi: [16]u8 = undefined;
    ui.readout(canvas, theme, 3, "Wi-Fi", std.fmt.bufPrint(&wifi, "{d} of 4", .{status.wifi}) catch unreachable);
    var uptime: [16]u8 = undefined;
    ui.readout(canvas, theme, 4, "Up", std.fmt.bufPrint(&uptime, "{d} h {d} min", .{ status.uptime / 60, status.uptime % 60 }) catch unreachable);
    kit.mono.draw(canvas, ui.left, 28, "the device status", theme.highlight);
    kit.widgets.drawTitleBar(canvas, theme, "device status", status);
    kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "back" }}, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Device status",
        .category = .runtime,
        .terms = &.{ "DeviceStatus", "context", "clock", "uptime", "wifi" },
        .use = "Every render gets the device status in its context. No polling needed.",
        .keys = "Change values in the emulator panel and watch the readout.",
        .result = "Each change arrives as an event and shows in the next frame.",
    },
    .file = "device_status",
    .handleKey = handleKey,
    .render = render,
};
