//! Description list: labels and values aligned, with long values shortened.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Long value", "Disabled" };
const labels = [_][]const u8{ "Title", "Album", "Length" };

var state: usize = 0;
var selected: usize = 0;
var result: []const u8 = "";

fn value(index: usize) []const u8 {
    return switch (index) {
        0 => if (state == 1) "A very long title that does not fit on this line" else "Night train",
        1 => "Platforms",
        else => "3:18",
    };
}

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
    selected = control.cycle(selected, labels.len, event);
    result = if (value(selected).len > 24) value(selected)[0..24] else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (labels, 0..) |label, index| {
        const y = 50 + @as(i32, @intCast(index)) * 22;
        const chosen = index == selected and state != 2;
        kit.mono.draw(canvas, 12, y, label, if (chosen) theme.highlight else theme.text);
        const text = value(index);
        // Labels keep their column. A value that does not fit ends in an ellipsis.
        var buffer: [24]u8 = undefined;
        const shown = if (text.len > 24) std.fmt.bufPrint(&buffer, "{s}...", .{text[0..21]}) catch unreachable else text;
        kit.mono.draw(canvas, 100, y, shown, theme.name);
    }
    control.frame(canvas, context, .{ .title = "Description list", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "select" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Description list",
        .category = .data,
        .terms = &.{ "properties", "details", "key value", "info" },
        .use = "Named properties of one thing, such as a track.",
        .keys = "Z/C selects a property. F/X: Normal, Long value and Disabled.",
        .result = "Long values end in ... and the labels stay aligned.",
    },
    .file = "description_list",
    .handleKey = handleKey,
    .render = render,
};
