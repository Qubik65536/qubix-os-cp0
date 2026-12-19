//! Colour picker: chooses a colour role, never a literal colour.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Contrast", "Disabled" };
const roles = [_][]const u8{ "main", "highlight", "icon", "name" };

var state: usize = 0;
var chosen: usize = 0;
var result: []const u8 = "";

fn colorOf(theme: *const kit.Theme, index: usize) kit.Color {
    return switch (index) {
        0 => theme.main,
        1 => theme.highlight,
        2 => theme.icon,
        else => theme.name,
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
    chosen = control.cycle(chosen, roles.len, event);
    result = roles[chosen];
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (roles, 0..) |_, index| {
        const rect: kit.Rect = .{ .x = 60 + @as(i32, @intCast(index)) * 52, .y = 56, .w = 44, .h = 30 };
        canvas.fill(rect, colorOf(theme, index));
        if (index == chosen and state != 2) canvas.stroke(.{ .x = rect.x - 3, .y = rect.y - 3, .w = rect.w + 6, .h = rect.h + 6 }, 1, theme.name);
        if (state == 1) kit.mono.draw(canvas, rect.x + 10, rect.y + 11, "Aa", theme.background);
    }
    kit.mono.draw(canvas, 60, 100, roles[chosen], theme.name);
    control.frame(canvas, context, .{ .title = "Colour picker", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "choose" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Colour picker",
        .category = .fields,
        .terms = &.{ "color picker", "colour role", "accent", "swatch" },
        .use = "Let someone pick a theme colour by its role name.",
        .keys = "Z/C chooses a role. F/X: Normal, Contrast and Disabled.",
        .result = "The role name names the choice, so it survives a theme change.",
    },
    .file = "colour_picker",
    .handleKey = handleKey,
    .render = render,
};
