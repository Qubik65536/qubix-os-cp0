//! Key events: every press and release as the app gets it, with its modifiers.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const kept = 6;

var events: [kept]kit.KeyEvent = undefined;
var count: usize = 0;

fn handleKey(event: kit.KeyEvent) Reply {
    if (event.down and event.is(.esc)) return .leave;
    // The newest event goes first.
    var index: usize = @min(count, kept - 1);
    while (index > 0) : (index -= 1) events[index] = events[index - 1];
    events[0] = event;
    count = @min(count + 1, kept);
    return .stay;
}

fn describe(buffer: []u8, event: kit.KeyEvent) []const u8 {
    const state = if (event.down) "down" else "up  ";
    const ctrl = if (event.ctrl) "ctrl+" else "";
    const alt = if (event.alt) "alt+" else "";
    return switch (event.key) {
        .character => |character| std.fmt.bufPrint(buffer, "{s}  {s}{s}{c}", .{ state, ctrl, alt, character }),
        .named => |named| std.fmt.bufPrint(buffer, "{s}  {s}{s}{t}", .{ state, ctrl, alt, named }),
    } catch unreachable;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawTitleBar(canvas, theme, "key events", context.status);
    if (count == 0) _ = ui.paragraph(canvas, 30, "Press any key. Try f x z c, then Fn with them, then Ctrl+C.", theme.name);
    for (events[0..count], 0..) |event, index| {
        var buffer: [40]u8 = undefined;
        kit.mono.draw(canvas, ui.left, 28 + @as(i32, @intCast(index)) * 20, describe(&buffer, event), if (index == 0) theme.highlight else theme.text);
    }
    kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "back" }}, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Key events",
        .category = .input,
        .terms = &.{ "KeyEvent", "handleKey", "modifiers", "ctrl", "Fn" },
        .use = "What an app receives for a key: the key, down or up, and Ctrl and Alt.",
        .keys = "Type fxzc, then Fn with the same keys, then Ctrl+C.",
        .result = "Plain letters arrive as characters, Fn+F/X/Z/C as up, down, left and right.",
    },
    .file = "key_events",
    .handleKey = handleKey,
    .render = render,
};
