//! Battery: the charge and charging state, as the host reports them.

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
    const outline: kit.Rect = .{ .x = 20, .y = 40, .w = 120, .h = 50 };
    canvas.stroke(outline, 2, theme.main);
    canvas.fill(.{ .x = 140, .y = 55, .w = 6, .h = 20 }, theme.main);
    const level: i32 = @intCast(@as(u32, status.battery) * 112 / 100);
    canvas.fill(.{ .x = 24, .y = 44, .w = level, .h = 42 }, if (status.battery <= 20) theme.highlight else theme.main);
    var buffer: [32]u8 = undefined;
    kit.clock.draw(canvas, 166, 50, std.fmt.bufPrint(&buffer, "{d}%", .{status.battery}) catch unreachable, theme.name);
    kit.mono.draw(canvas, 20, 104, if (status.charging) "charging" else "on battery", theme.text);
    _ = ui.paragraph(canvas, 122, "Change both in the emulator panel.", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "battery", status);
    kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "back" }}, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Battery",
        .category = .runtime,
        .terms = &.{ "battery", "charging", "DeviceStatus", "status" },
        .use = "Show the real charge. The host sends battery and charging events.",
        .keys = "Change the battery and charging in the emulator panel.",
        .result = "The next frame shows the new level. At 20% or less the bar turns orange.",
    },
    .file = "battery",
    .handleKey = handleKey,
    .render = render,
};
