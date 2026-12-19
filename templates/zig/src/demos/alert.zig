//! Alert: a notice that stays until dismissed, and says what to do next.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Error", "Disabled" };

var state: usize = 0;
var shown = true;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        shown = true;
        result = "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    shown = !shown;
    result = if (shown) "" else "Dismissed. Enter shows it again.";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    if (shown) {
        const rect: kit.Rect = .{ .x = 20, .y = 50, .w = 280, .h = 60 };
        canvas.fill(rect, theme.tile);
        canvas.fill(.{ .x = rect.x, .y = rect.y, .w = 4, .h = rect.h }, if (state == 1) theme.highlight else theme.main);
        kit.mono.draw(canvas, 32, 58, if (state == 1) "Could not save" else "Storage almost full", theme.name);
        kit.small.draw(canvas, 32, 78, if (state == 1) "Free 2 MB, then press Enter to retry." else "12 MB left. Old recordings use most.", theme.text);
        kit.small.draw(canvas, 32, 94, "Enter dismisses", theme.text);
    }
    control.frame(canvas, context, .{ .title = "Alert", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = "dismiss" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Alert",
        .category = .feedback,
        .terms = &.{ "warning", "error", "notice" },
        .use = "Something needs attention, such as a failed save.",
        .keys = "Enter dismisses or shows it. F/X: Normal, Error and Disabled.",
        .result = "The error says what to do to retry, not only what failed.",
    },
    .file = "alert",
    .handleKey = handleKey,
    .render = render,
};
