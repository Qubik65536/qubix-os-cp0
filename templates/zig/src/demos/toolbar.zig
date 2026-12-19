//! Toolbar: a row of actions. Z/C moves, Enter applies, and active styles stay marked.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Compact", "Disabled" };
const tools = [_][]const u8{ "Bold", "Italic", "Code" };

var state: usize = 0;
var focus: usize = 0;
var active: [tools.len]bool = @splat(false);
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!control.acts(event)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    focus = control.cycle(focus, tools.len, event);
    if (event.is(.enter)) {
        active[focus] = !active[focus];
        result = if (active[focus]) "Style applied" else "Style removed";
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (tools, 0..) |tool, index| {
        const label = if (state == 1) tool[0..1] else tool;
        const width: i32 = if (state == 1) 30 else 80;
        const rect: kit.Rect = .{ .x = 160 - @divTrunc(width * 3 + 8, 2) + @as(i32, @intCast(index)) * (width + 4), .y = 66, .w = width, .h = 24 };
        canvas.fill(rect, if (active[index] and state != 2) theme.main else theme.tile);
        if (index == focus and state != 2) canvas.stroke(rect, 1, theme.highlight);
        kit.mono.draw(canvas, rect.x + @divTrunc(width - kit.mono.measure(label), 2), 74, label, if (state == 2) theme.wallpaper else if (active[index]) theme.text_on_main else theme.name);
    }
    control.frame(canvas, context, .{ .title = "Toolbar", .states = &states, .state = state, .result = result, .hints = &.{
        .{ .key = "z/c", .action = "move" },
        .{ .key = "ent", .action = "apply" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Toolbar",
        .category = .actions,
        .terms = &.{ "formatting", "tools", "bold" },
        .use = "Several actions side by side, such as text styles in Editor.",
        .keys = "Z/C moves, Enter applies or removes. F/X: Normal, Compact and Disabled.",
        .result = "Applied styles stay filled while the focus moves on.",
    },
    .file = "toolbar",
    .handleKey = handleKey,
    .render = render,
};
