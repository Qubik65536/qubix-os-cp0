//! Message: a conversation of bubbles, one selected at a time.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Attachment", "Disabled" };
const Line = struct { mine: bool, text: []const u8 };
const lines = [_]Line{
    .{ .mine = false, .text = "Are you at the park?" },
    .{ .mine = true, .text = "Yes, by the lake" },
    .{ .mine = false, .text = "Coming now" },
};

var state: usize = 0;
var selected: usize = 1;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (control.step(event) == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    selected = control.cycle(selected, lines.len, event);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (lines, 0..) |line, index| {
        const attachment = state == 1 and index == 1;
        const text = if (attachment) "[photo.jpg 12 KB]" else line.text;
        const width = kit.mono.measure(text) + 12;
        const rect: kit.Rect = .{ .x = if (line.mine) 316 - width - 4 else 8, .y = 46 + @as(i32, @intCast(index)) * 26, .w = width, .h = 22 };
        canvas.fill(rect, if (line.mine) theme.main else theme.tile);
        if (index == selected and state != 2) canvas.stroke(rect, 1, theme.highlight);
        kit.mono.draw(canvas, rect.x + 6, rect.y + 6, text, if (line.mine) theme.text_on_main else theme.name);
    }
    control.frame(canvas, context, .{ .title = "Message", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "select" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Message",
        .category = .feedback,
        .terms = &.{ "chat", "bubble", "conversation", "lora" },
        .use = "A conversation, such as LoRa Messages.",
        .keys = "Z/C selects a message. F/X: Normal, Attachment and Disabled.",
        .result = "Yours sit on the right. The selection shows in context.",
    },
    .file = "message",
    .handleKey = handleKey,
    .render = render,
};
