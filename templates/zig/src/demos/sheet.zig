//! Sheet: details that slide over a list, leaving a strip of it visible.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Expanded", "Disabled" };
const tracks = [_][]const u8{ "Night train", "Harbour lights", "Slow river" };

var state: usize = 0;
var open = false;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) {
        if (!open) return .leave;
        open = false;
        result = "Closed";
        return .stay;
    }
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    open = !open;
    result = if (open) "Details open" else "Closed";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (tracks, 0..) |track, index| kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 46 + @as(i32, @intCast(index)) * 24, .w = 312, .h = 24 }, null, track, index == 0);
    if (open) {
        // Expanded covers more of the list but always leaves its first row.
        const top: i32 = if (state == 1) 70 else 94;
        const rect: kit.Rect = .{ .x = 4, .y = top, .w = 312, .h = 130 - top };
        canvas.fill(rect, theme.tile);
        canvas.fill(.{ .x = 4, .y = top, .w = 312, .h = 1 }, theme.highlight);
        kit.mono.draw(canvas, 12, top + 6, "Night train  3:18  FLAC", theme.name);
        if (state == 1) kit.mono.draw(canvas, 12, top + 24, "Album: Platforms, 2024", theme.text);
    }
    control.frame(canvas, context, .{ .title = "Sheet", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = if (open) "close" else "details" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Sheet",
        .category = .views,
        .terms = &.{ "bottom sheet", "details", "drawer", "panel" },
        .use = "Details of one item without leaving the list, such as a track.",
        .keys = "Enter opens or closes; Esc closes. F/X: Normal, Expanded and Disabled.",
        .result = "A strip of the list always stays visible above it.",
    },
    .file = "sheet",
    .handleKey = handleKey,
    .render = render,
};
