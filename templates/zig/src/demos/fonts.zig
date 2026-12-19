//! Fonts: the three sizes of the kit's monospaced font.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const Choice = struct { name: []const u8, font: @TypeOf(kit.mono) };
const fonts = [_]Choice{
    .{ .name = "kit.small", .font = kit.small },
    .{ .name = "kit.mono", .font = kit.mono },
    .{ .name = "kit.clock", .font = kit.clock },
};

var chosen: usize = 1;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left, .up => chosen = (chosen + fonts.len - 1) % fonts.len,
        .right, .down => chosen = (chosen + 1) % fonts.len,
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const choice = fonts[chosen];
    choice.font.draw(canvas, ui.left, 36, "14:07 Qubix", theme.name);
    var buffer: [40]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 84, choice.name, theme.highlight);
    kit.mono.draw(canvas, ui.left, 102, std.fmt.bufPrint(&buffer, "advance {d}  cap height {d}", .{ choice.font.advance, choice.font.cap_height }) catch unreachable, theme.text);
    kit.mono.draw(canvas, ui.left, 120, std.fmt.bufPrint(&buffer, "{d} characters a line", .{@divTrunc(kit.width, choice.font.advance)}) catch unreachable, theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "fonts", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "font" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Fonts",
        .category = .style,
        .terms = &.{ "mono", "small", "clock", "Font", "measure", "text" },
        .use = "One typeface in three sizes: small labels, body text and the big clock.",
        .keys = "Z/C switches between small, mono and clock.",
        .result = "Mono fits 40 characters on a line. Measures stay the same at every scale.",
    },
    .file = "fonts",
    .handleKey = handleKey,
    .render = render,
};
