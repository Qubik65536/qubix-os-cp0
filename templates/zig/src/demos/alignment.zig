//! Alignment: text from the left, centred, or from the right.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const Alignment = enum { left, centre, right };

var alignment: Alignment = .left;
const sample = "Battery 82%";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left => alignment = switch (alignment) {
            .left, .centre => .left,
            .right => .centre,
        },
        .right => alignment = switch (alignment) {
            .left => .centre,
            .centre, .right => .right,
        },
        else => {},
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const box: kit.Rect = .{ .x = 20, .y = 40, .w = 280, .h = 30 };
    canvas.stroke(box, 1, theme.main);
    const y = box.y + 10;
    switch (alignment) {
        .left => kit.mono.draw(canvas, box.x + 8, y, sample, theme.name),
        .centre => kit.mono.draw(canvas, box.x + @divTrunc(box.w - kit.mono.measure(sample), 2), y, sample, theme.name),
        .right => kit.mono.drawRightAligned(canvas, box.x + box.w - 8, y, sample, theme.name),
    }
    const code = switch (alignment) {
        .left => "draw(x, ...)",
        .centre => "draw(x + (w - measure) / 2, ...)",
        .right => "drawRightAligned(right, ...)",
    };
    kit.mono.draw(canvas, 20, 90, code, theme.highlight);
    kit.widgets.drawTitleBar(canvas, theme, "alignment", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "align" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Alignment",
        .category = .style,
        .terms = &.{ "drawRightAligned", "measure", "centre", "center" },
        .use = "Numbers line up on the right, titles on the left, single words in the middle.",
        .keys = "Z/C moves the text left, centre and right.",
        .result = "measure gives the width, so centring is plain arithmetic.",
    },
    .file = "alignment",
    .handleKey = handleKey,
    .render = render,
};
