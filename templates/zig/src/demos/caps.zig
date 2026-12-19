//! Caps: which add-on board is on the device, LoRa, CC1101 or none.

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
    const caps = [_]struct { tag: []const u8, name: []const u8, unlocks: []const u8 }{
        .{ .tag = "none", .name = "no cap", .unlocks = "Network, SSH and the other tools" },
        .{ .tag = "lora", .name = "LoRa cap", .unlocks = "Messages, Radio and GPS" },
        .{ .tag = "cc1101", .name = "CC1101 cap", .unlocks = "Sub-GHz listener and NFC" },
    };
    const current = @tagName(context.status.cap);
    for (caps, 0..) |cap, index| {
        const on = std.mem.eql(u8, cap.tag, current);
        const y = 28 + @as(i32, @intCast(index)) * 34;
        kit.mono.draw(canvas, ui.left, y, cap.name, if (on) theme.highlight else theme.name);
        kit.small.draw(canvas, ui.left, y + 14, cap.unlocks, theme.text);
    }
    _ = ui.paragraph(canvas, 132, "Switch the cap in the emulator panel.", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "caps", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "back" }}, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Caps",
        .category = .runtime,
        .terms = &.{ "cap", "lora", "cc1101", "hardware" },
        .use = "Some apps need a cap. Show what works with the one attached.",
        .keys = "Switch caps in the emulator panel.",
        .result = "The highlighted line follows the cap event on the next frame.",
    },
    .file = "caps",
    .handleKey = handleKey,
    .render = render,
};
