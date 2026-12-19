//! Scroll view: text longer than the screen, with a bar that shows where you are.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Page", "Disabled" };
const lines = [_][]const u8{
    "Qubix keeps every key in reach.", "Home shows six tiles a page.",     "F X Z C move the selection.",    "Enter opens, Space searches.",
    "Hold Tab to lock the device.",    "Hold Esc to go Home.",             "Fn+H shows help anywhere.",      "Themes give colours to roles.",
    "Apps draw into a framebuffer.",   "Events arrive on standard input.", "The kit does the rest for you.", "That is all for now.",
};
const visible = 5;

var state: usize = 0;
var first: usize = 0;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    const step = control.step(event);
    if (step == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    const amount: i32 = if (state == 1) visible else 1;
    // Stop at the last complete view.
    first = @intCast(std.math.clamp(@as(i32, @intCast(first)) + step * amount, 0, lines.len - visible));
    result = if (first == lines.len - visible) "The end" else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (lines[first .. first + visible], 0..) |line, index| kit.mono.draw(canvas, ui.left, 48 + @as(i32, @intCast(index)) * 16, line, if (state == 2) theme.wallpaper else theme.name);
    const track: kit.Rect = .{ .x = 310, .y = 46, .w = 4, .h = 80 };
    canvas.fill(track, theme.tile);
    const total: i32 = lines.len;
    const thumb_height = @divTrunc(track.h * visible, total);
    const thumb_top = track.y + @divTrunc((track.h - thumb_height) * @as(i32, @intCast(first)), total - visible);
    canvas.fill(.{ .x = track.x, .y = thumb_top, .w = 4, .h = thumb_height }, theme.main);
    control.frame(canvas, context, .{ .title = "Scroll view", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "scroll" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Scroll view",
        .category = .navigation,
        .terms = &.{ "scroll", "scrollbar", "long text", "pager" },
        .use = "Read text longer than the screen, such as help.",
        .keys = "Z/C scrolls. F/X: Normal, Page and Disabled.",
        .result = "It stops at the last full view. The bar shows the position.",
    },
    .file = "scroll_view",
    .handleKey = handleKey,
    .render = render,
};
