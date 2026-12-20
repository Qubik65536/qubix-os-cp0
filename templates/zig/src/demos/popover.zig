//! Popover: a short explanation next to what has the focus.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Extended", "Disabled" };
const rows = [_][]const u8{ "Screen timeout", "Key sounds", "Theme" };
/// Short enough for the popover: 16 characters of the small font.
const help = [_][]const u8{ "Dims the screen", "Click per key", "Screen colours" };

var state: usize = 0;
var focus: usize = 0;
var open = false;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) {
        // Close the hint before leaving the page.
        if (!open) return .leave;
        open = false;
        return .stay;
    }
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!control.acts(event)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    focus = control.cycle(focus, rows.len, event);
    if (event.is(.enter)) open = !open;
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (rows, 0..) |row, index| kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 46 + @as(i32, @intCast(index)) * 24, .w = 180, .h = 24 }, null, row, index == focus);
    if (open) {
        const y = 46 + @as(i32, @intCast(focus)) * 24;
        const rect: kit.Rect = .{ .x = 190, .y = y, .w = 126, .h = if (state == 1) 38 else 24 };
        canvas.fill(rect, theme.tile);
        canvas.stroke(rect, 1, theme.highlight);
        kit.small.draw(canvas, 196, y + 8, help[focus], theme.name);
        if (state == 1) kit.small.draw(canvas, 196, y + 22, "Fn+H for more", theme.text);
    }
    control.frame(canvas, context, .{ .title = "Popover", .states = &states, .state = state, .result = result, .hints = &.{
        .{ .key = "z/c", .action = "move" },
        .{ .key = "ent", .action = "explain" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Popover",
        .category = .views,
        .terms = &.{ "tooltip", "hint", "explain", "help" },
        .use = "A short explanation of one setting, next to it.",
        .keys = "Z/C moves, Enter shows or hides the hint. F/X: Normal, Extended, Disabled.",
        .result = "Esc closes the hint first, then leaves.",
    },
    .file = "popover",
    .handleKey = handleKey,
    .render = render,
};
