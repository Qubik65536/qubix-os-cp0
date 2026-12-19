//! Parts counter: a small app. Count three kinds of parts and reset with a confirmation.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const parts = [_][]const u8{ "Screws", "Washers", "Nuts" };

var counts: [parts.len]u32 = .{ 4, 2, 1 };
var selected: usize = 0;
var confirming = false;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (confirming) {
        if (event.is(.enter)) counts = @splat(0);
        if (event.is(.enter) or event.is(.esc)) confirming = false;
        return .stay;
    }
    if (event.is(.esc)) return .leave;
    if (event.is(.backspace)) confirming = true;
    if (ui.direction(event)) |to| switch (to) {
        .up => selected = (selected + parts.len - 1) % parts.len,
        .down => selected = (selected + 1) % parts.len,
        .left => counts[selected] -|= 1,
        .right => counts[selected] = @min(counts[selected] + 1, 999),
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    var total: u32 = 0;
    for (parts, counts, 0..) |name, count, index| {
        total += count;
        const rect: kit.Rect = .{ .x = 4, .y = 22 + @as(i32, @intCast(index)) * 26, .w = 312, .h = 26 };
        kit.widgets.drawListItem(canvas, theme, rect, null, name, index == selected);
        var buffer: [8]u8 = undefined;
        kit.mono.drawRightAligned(canvas, 304, rect.y + 9, std.fmt.bufPrint(&buffer, "{d}", .{count}) catch unreachable, if (index == selected and theme.selected == .fill) theme.text_on_main else theme.name);
    }
    var buffer: [24]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 110, std.fmt.bufPrint(&buffer, "{d} parts in total", .{total}) catch unreachable, theme.text);
    if (confirming) {
        const box: kit.Rect = .{ .x = 40, .y = 40, .w = 240, .h = 60 };
        canvas.fill(box, theme.tile);
        canvas.stroke(box, 1, theme.highlight);
        kit.mono.draw(canvas, 56, 56, "Reset all counts?", theme.name);
        kit.mono.draw(canvas, 56, 76, "Enter resets. Esc keeps.", theme.text);
    }
    kit.widgets.drawTitleBar(canvas, theme, "parts", context.status);
    kit.widgets.drawHintBar(canvas, theme, if (confirming) &.{
        .{ .key = "ent", .action = "reset" },
        .{ .key = "esc", .action = "keep" },
    } else &.{
        .{ .key = "f/x", .action = "part" },
        .{ .key = "z/c", .action = "-/+" },
        .{ .key = "bksp", .action = "reset" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Parts counter",
        .category = .recipes,
        .terms = &.{ "counter", "confirm", "list", "inventory" },
        .use = "A list, values that change in place, and a question before losing data.",
        .keys = "F/X picks a part, Z/C counts. Backspace asks to reset; Esc cancels.",
        .result = "Cancelling keeps every count. The total follows each change.",
    },
    .file = "parts_counter",
    .handleKey = handleKey,
    .render = render,
};
