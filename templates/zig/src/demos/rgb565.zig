//! RGB565: the display has 32 steps of red and blue and 64 of green.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var channels: [3]u8 = .{ 0x56, 0x72, 0x8B };
var channel: usize = 0;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .up => channel = (channel + 2) % 3,
        .down => channel = (channel + 1) % 3,
        .left => channels[channel] -|= 4,
        .right => channels[channel] +|= 4,
    };
    return .stay;
}

/// What the display shows: each channel cut to 5, 6 and 5 bits, then widened again.
fn shown(color: kit.Color) kit.Color {
    return .{ .r = (color.r >> 3) << 3 | color.r >> 5, .g = (color.g >> 2) << 2 | color.g >> 6, .b = (color.b >> 3) << 3 | color.b >> 5 };
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const color: kit.Color = .{ .r = channels[0], .g = channels[1], .b = channels[2] };
    canvas.fill(.{ .x = 200, .y = 30, .w = 50, .h = 50 }, color);
    canvas.fill(.{ .x = 255, .y = 30, .w = 50, .h = 50 }, shown(color));
    kit.small.draw(canvas, 200, 86, "24-bit   display", theme.text);
    const names = [_][]const u8{ "red", "green", "blue" };
    for (names, 0..) |name, index| {
        var buffer: [24]u8 = undefined;
        const line = std.fmt.bufPrint(&buffer, "{s:<6} {d:>3}", .{ name, channels[index] }) catch unreachable;
        kit.mono.draw(canvas, ui.left, 34 + @as(i32, @intCast(index)) * 18, line, if (index == channel) theme.highlight else theme.name);
    }
    const value: u16 = (@as(u16, channels[0] >> 3) << 11) | (@as(u16, channels[1] >> 2) << 5) | (channels[2] >> 3);
    var buffer: [40]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 100, std.fmt.bufPrint(&buffer, "#{X:0>2}{X:0>2}{X:0>2} -> 0x{X:0>4}", .{ channels[0], channels[1], channels[2], value }) catch unreachable, theme.name);
    _ = ui.paragraph(canvas, 120, "Dark shades between steps turn green.", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "rgb565", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "f/x", .action = "channel" },
        .{ .key = "z/c", .action = "value" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "RGB565",
        .category = .drawing,
        .terms = &.{ "encodeRgb565", "framebuffer", "colour depth", "pixel format" },
        .use = "The framebuffer stores each pixel in 16 bits. Pick colours it can show.",
        .keys = "F/X picks red, green or blue. Z/C changes it by 4.",
        .result = "Small changes often show no difference: they fall within one step.",
    },
    .file = "rgb565",
    .handleKey = handleKey,
    .render = render,
};
