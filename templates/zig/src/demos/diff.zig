//! Diff: what changed, with old and new values together.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Inline", "Disabled" };
const Change = struct { name: []const u8, old: []const u8, new: []const u8 };
const changes = [_]Change{
    .{ .name = "timeout", .old = "2 min", .new = "5 min" },
    .{ .name = "theme", .old = "default", .new = "orange" },
    .{ .name = "sounds", .old = "on", .new = "off" },
};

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
    selected = control.cycle(selected, changes.len, event);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (changes, 0..) |change, index| {
        const y = 48 + @as(i32, @intCast(index)) * 24;
        const chosen = index == selected and state != 2;
        if (chosen) canvas.fill(.{ .x = 4, .y = y - 4, .w = 312, .h = 22 }, theme.tile);
        kit.mono.draw(canvas, 12, y, change.name, theme.text);
        if (state == 1) {
            var buffer: [32]u8 = undefined;
            kit.mono.draw(canvas, 100, y, std.fmt.bufPrint(&buffer, "{s} -> {s}", .{ change.old, change.new }) catch unreachable, theme.name);
        } else {
            kit.mono.draw(canvas, 100, y, change.old, theme.wallpaper);
            kit.mono.draw(canvas, 210, y, change.new, theme.highlight);
        }
    }
    control.frame(canvas, context, .{ .title = "Diff", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "line" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Diff",
        .category = .data,
        .terms = &.{ "changes", "compare", "before after", "review" },
        .use = "Review changes before applying them, such as settings.",
        .keys = "Z/C selects a change. F/X: Normal, Inline and Disabled.",
        .result = "Old and new values stay on the same line in both layouts.",
    },
    .file = "diff",
    .handleKey = handleKey,
    .render = render,
};
