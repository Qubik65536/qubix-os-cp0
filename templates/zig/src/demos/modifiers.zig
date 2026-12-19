//! Modifiers: which of Ctrl and Alt came with the last key. Shift arrives as capitals.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var last: ?kit.KeyEvent = null;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    last = event;
    return .stay;
}

fn lamp(canvas: *kit.Canvas, theme: *const kit.Theme, x: i32, label: []const u8, on: bool) void {
    const rect: kit.Rect = .{ .x = x, .y = 40, .w = 90, .h = 40 };
    if (on) canvas.fill(rect, theme.main) else canvas.stroke(rect, 1, theme.main);
    kit.mono.draw(canvas, x + 45 - @divTrunc(kit.mono.measure(label), 2), 55, label, if (on) theme.text_on_main else theme.text);
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const event = last orelse kit.KeyEvent{ .key = .{ .named = .esc }, .down = false };
    lamp(canvas, theme, 10, "ctrl", last != null and event.ctrl);
    lamp(canvas, theme, 115, "alt", last != null and event.alt);
    const capital = last != null and event.key == .character and std.ascii.isUpper(event.key.character);
    lamp(canvas, theme, 220, "capital", capital);
    var buffer: [32]u8 = undefined;
    const key = if (last == null) "press a key" else switch (event.key) {
        .character => |character| std.fmt.bufPrint(&buffer, "key: {c}", .{character}) catch unreachable,
        .named => |named| std.fmt.bufPrint(&buffer, "key: {t}", .{named}) catch unreachable,
    };
    kit.mono.draw(canvas, ui.left, 98, key, theme.name);
    _ = ui.paragraph(canvas, 118, "Try Ctrl+C, Alt+X and Shift+A.", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "modifiers", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "back" }}, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Modifiers",
        .category = .input,
        .terms = &.{ "ctrl", "alt", "shift", "KeyEvent" },
        .use = "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
        .keys = "Press Ctrl+C, then Alt+X, then Shift+A.",
        .result = "Ctrl and Alt light up. Shift has no flag: the character is a capital.",
    },
    .file = "modifiers",
    .handleKey = handleKey,
    .render = render,
};
