//! Palette: the colour roles of a theme. Apps ask for a role, never for a colour.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const themes = [_]kit.BuiltInTheme{ .default, .orange };

/// The roles: every colour field of a theme.
const roles = list: {
    var names: []const []const u8 = &.{};
    for (std.meta.fieldNames(kit.Theme)) |field| {
        if (@FieldType(kit.Theme, field) == kit.Color) names = names ++ .{field};
    }
    break :list names;
};

var theme_index: usize = 0;
var role: usize = 0;

fn colorOf(theme: *const kit.Theme, index: usize) kit.Color {
    inline for (roles, 0..) |field, at| if (at == index) return @field(theme, field);
    unreachable;
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left, .right => theme_index = (theme_index + 1) % themes.len,
        .up => role = (role + roles.len - 1) % roles.len,
        .down => role = (role + 1) % roles.len,
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const shown = themes[theme_index].load();
    for (roles, 0..) |name, index| {
        const x: i32 = 6 + @as(i32, @intCast(index / 5)) * 158;
        const y: i32 = 24 + @as(i32, @intCast(index % 5)) * 22;
        const swatch: kit.Rect = .{ .x = x, .y = y, .w = 18, .h = 18 };
        canvas.fill(swatch, colorOf(&shown, index));
        canvas.stroke(swatch, 1, if (index == role) theme.highlight else theme.main);
        kit.mono.draw(canvas, x + 24, y + 5, name, if (index == role) theme.highlight else theme.name);
    }
    const color = colorOf(&shown, role);
    var buffer: [48]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 138, std.fmt.bufPrint(&buffer, "{t}  {s} = #{X:0>2}{X:0>2}{X:0>2}", .{ themes[theme_index], roles[role], color.r, color.g, color.b }) catch unreachable, theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "palette", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "f/x", .action = "role" },
        .{ .key = "z/c", .action = "theme" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Palette",
        .category = .style,
        .terms = &.{ "Theme", "colour role", "color", "theme.main", "highlight" },
        .use = "Ask for a role such as main or highlight. The theme picks the colour.",
        .keys = "F/X selects a role. Z/C switches the default and orange themes.",
        .result = "The same role has another colour in each theme. The code stays.",
    },
    .file = "palette",
    .handleKey = handleKey,
    .render = render,
};
