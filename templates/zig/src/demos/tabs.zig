//! Tabs: several documents in one place. Ctrl+Tab moves to the next.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Modified", "Disabled" };
const documents = [_][]const u8{ "main", "notes", "log" };

var state: usize = 0;
var current: usize = 0;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    const next = event.is(.tab) and event.ctrl;
    if (!next and control.step(event) == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    current = if (next) (current + 1) % documents.len else control.cycle(current, documents.len, event);
    result = "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (documents, 0..) |name, index| {
        const rect: kit.Rect = .{ .x = 20 + @as(i32, @intCast(index)) * 94, .y = 52, .w = 90, .h = 20 };
        const chosen = index == current;
        canvas.fill(rect, if (chosen) theme.selected_tile else theme.tile);
        var buffer: [12]u8 = undefined;
        const label = std.fmt.bufPrint(&buffer, "{s}{s}", .{ name, if (state == 1 and index == 1) "*" else "" }) catch unreachable;
        kit.mono.draw(canvas, rect.x + 8, rect.y + 6, label, if (state == 2) theme.wallpaper else if (chosen and theme.selected == .fill) theme.text_on_main else theme.name);
    }
    canvas.stroke(.{ .x = 20, .y = 72, .w = 280, .h = 50 }, 1, theme.main);
    kit.mono.draw(canvas, 30, 90, documents[current], theme.text);
    control.frame(canvas, context, .{ .title = "Tabs", .states = &states, .state = state, .result = result, .hints = &.{
        .{ .key = "ctrl+tab", .action = "next" },
        .{ .key = "z/c", .action = "move" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Tabs",
        .category = .navigation,
        .terms = &.{ "documents", "ctrl+tab", "pages" },
        .use = "Several documents or views in one place, as in Editor.",
        .keys = "Ctrl+Tab or Z/C switches. F/X: Normal, Modified and Disabled.",
        .result = "An asterisk marks a modified document.",
    },
    .file = "tabs",
    .handleKey = handleKey,
    .render = render,
};
