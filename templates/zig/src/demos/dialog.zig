//! Dialog: a question that keeps the focus until it is answered.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Three keys", "Disabled" };
const two = [_][]const u8{ "Cancel", "Discard" };
const three = [_][]const u8{ "Cancel", "Save", "Discard" };

var state: usize = 0;
var focus: usize = 0;
var answered = false;
var result: []const u8 = "";
var buffer: [24]u8 = undefined;

fn choices() []const []const u8 {
    return if (state == 1) &three else &two;
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) {
        // Esc first answers Cancel. Only a closed dialog lets Esc leave.
        if (answered) return .leave;
        answered = true;
        result = "Cancelled: edits kept. Focus back on Editor.";
        return .stay;
    }
    if (control.changeState(&state, states.len, event)) {
        focus = 0;
        answered = false;
        result = "";
        return .stay;
    }
    if (answered) {
        if (event.is(.enter)) {
            answered = false;
            result = "";
        }
        return .stay;
    }
    if (!control.acts(event)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    // Z/C stays inside the dialog: it wraps instead of leaving.
    focus = control.cycle(focus, choices().len, event);
    if (event.is(.enter)) {
        answered = true;
        result = std.fmt.bufPrint(&buffer, "Chose {s}", .{choices()[focus]}) catch unreachable;
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.mono.draw(canvas, ui.left, 50, "Editor: notes.txt (changed)", theme.text);
    if (!answered) {
        const rect: kit.Rect = .{ .x = 30, .y = 62, .w = 260, .h = 60 };
        canvas.fill(rect, theme.tile);
        canvas.stroke(rect, 1, theme.main);
        kit.mono.draw(canvas, 42, 70, "Discard your edits?", theme.name);
        const width: i32 = @divTrunc(236, @as(i32, @intCast(choices().len)));
        for (choices(), 0..) |choice, index| {
            const button: kit.Rect = .{ .x = 42 + @as(i32, @intCast(index)) * width, .y = 92, .w = width - 6, .h = 20 };
            const chosen = index == focus and state != 2;
            canvas.fill(button, if (chosen) theme.main else theme.background);
            kit.mono.draw(canvas, button.x + @divTrunc(button.w - kit.mono.measure(choice), 2), 98, choice, if (chosen) theme.text_on_main else theme.text);
        }
    }
    control.frame(canvas, context, .{ .title = "Dialog", .states = &states, .state = state, .result = result, .hints = if (answered) &.{
        .{ .key = "ent", .action = "ask again" },
        .{ .key = "esc", .action = "back" },
    } else &.{
        .{ .key = "z/c", .action = "move" },
        .{ .key = "ent", .action = "choose" },
        .{ .key = "esc", .action = "cancel" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Dialog",
        .category = .views,
        .terms = &.{ "Confirmation", "Focus trap", "modal", "question", "discard" },
        .use = "A question that must be answered first, such as discarding edits.",
        .keys = "Z/C moves inside it, Enter chooses, Esc cancels. F/X: Normal, Three keys.",
        .result = "Focus cannot leave the dialog. Cancel keeps the edits.",
    },
    .file = "dialog",
    .handleKey = handleKey,
    .render = render,
};
