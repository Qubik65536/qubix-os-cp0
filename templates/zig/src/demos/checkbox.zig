//! Checkbox: marks an item for inclusion. Mixed means only some of a group are on.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Mixed", "Disabled" };

var state: usize = 0;
var checked = false;
/// Only the Mixed state starts with some of the group on.
var mixed = false;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        mixed = state == 1;
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    // From mixed, Enter checks everything first.
    checked = if (mixed) true else !checked;
    mixed = false;
    result = if (checked) "Labels included" else "Labels left out";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const muted = state == 2;
    const square: kit.Rect = .{ .x = 100, .y = 72, .w = 16, .h = 16 };
    canvas.stroke(square, 2, if (muted) theme.wallpaper else theme.main);
    if (mixed) canvas.fill(.{ .x = 104, .y = 79, .w = 8, .h = 2 }, theme.highlight) else if (checked) canvas.fill(.{ .x = 104, .y = 76, .w = 8, .h = 8 }, if (muted) theme.wallpaper else theme.highlight);
    kit.mono.draw(canvas, 126, 76, "Include labels", if (muted) theme.wallpaper else theme.name);
    control.frame(canvas, context, .{ .title = "Checkbox", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = "check" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Checkbox",
        .category = .actions,
        .terms = &.{ "tick", "mixed", "indeterminate", "include" },
        .use = "Choose items to include, such as rows to copy.",
        .keys = "Enter checks or clears. F/X: Normal, Mixed and Disabled.",
        .result = "From Mixed, Enter checks all. A switch changes a setting at once.",
    },
    .file = "checkbox",
    .handleKey = handleKey,
    .render = render,
};
