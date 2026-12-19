//! Table: rows and aligned columns, sortable without losing alignment.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "By peak", "Disabled" };
const Row = struct { track: []const u8, peak: i32, average: i32 };
const by_name = [_]Row{
    .{ .track = "Bass", .peak = -8, .average = -18 },
    .{ .track = "Drum", .peak = -4, .average = -12 },
    .{ .track = "Lead", .peak = -6, .average = -15 },
};
const by_peak = [_]Row{ by_name[1], by_name[2], by_name[0] };

var state: usize = 0;
var selected: usize = 0;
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
    selected = control.cycle(selected, by_name.len, event);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.mono.draw(canvas, 12, 48, "Track", theme.text);
    kit.mono.drawRightAligned(canvas, 210, 48, "Peak", theme.text);
    kit.mono.drawRightAligned(canvas, 300, 48, "Average", theme.text);
    const rows = if (state == 1) &by_peak else &by_name;
    for (rows, 0..) |row, index| {
        const rect: kit.Rect = .{ .x = 4, .y = 62 + @as(i32, @intCast(index)) * 20, .w = 312, .h = 20 };
        const chosen = index == selected and state != 2;
        kit.widgets.drawListItem(canvas, theme, rect, null, row.track, chosen);
        const color = if (chosen and theme.selected == .fill) theme.text_on_main else theme.name;
        var peak: [8]u8 = undefined;
        var average: [8]u8 = undefined;
        kit.mono.drawRightAligned(canvas, 210, rect.y + 6, std.fmt.bufPrint(&peak, "{d}", .{row.peak}) catch unreachable, color);
        kit.mono.drawRightAligned(canvas, 300, rect.y + 6, std.fmt.bufPrint(&average, "{d}", .{row.average}) catch unreachable, color);
    }
    control.frame(canvas, context, .{ .title = "Table", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "row" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Table",
        .category = .data,
        .terms = &.{ "columns", "grid", "sort", "levels" },
        .use = "Rows with several values each, such as track levels.",
        .keys = "Z/C selects a row. F/X: Normal, By peak and Disabled.",
        .result = "Numbers align on the right in both orders.",
    },
    .file = "table",
    .handleKey = handleKey,
    .render = render,
};
