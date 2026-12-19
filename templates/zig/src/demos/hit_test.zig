//! Hit test: which rectangle a point is in, with Rect.contains.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const targets = [_]struct { name: []const u8, rect: kit.Rect }{
    .{ .name = "save", .rect = .{ .x = 20, .y = 40, .w = 80, .h = 30 } },
    .{ .name = "cancel", .rect = .{ .x = 120, .y = 40, .w = 80, .h = 30 } },
    .{ .name = "list", .rect = .{ .x = 20, .y = 84, .w = 180, .h = 40 } },
};

var x: i32 = 60;
var y: i32 = 55;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left => x -= 6,
        .right => x += 6,
        .up => y -= 6,
        .down => y += 6,
    };
    x = std.math.clamp(x, 0, kit.width - 1);
    y = std.math.clamp(y, 20, 150);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    var hit: []const u8 = "nothing";
    for (targets) |target| {
        const inside = target.rect.contains(x, y);
        if (inside) hit = target.name;
        canvas.fill(target.rect, if (inside) theme.selected_tile else theme.tile);
        canvas.stroke(target.rect, 1, theme.main);
        kit.mono.draw(canvas, target.rect.x + 6, target.rect.y + 6, target.name, theme.name);
    }
    canvas.fill(.{ .x = x - 5, .y = y, .w = 11, .h = 1 }, theme.highlight);
    canvas.fill(.{ .x = x, .y = y - 5, .w = 1, .h = 11 }, theme.highlight);
    var buffer: [40]u8 = undefined;
    kit.mono.draw(canvas, 216, 50, std.fmt.bufPrint(&buffer, "{d},{d}", .{ x, y }) catch unreachable, theme.text);
    kit.mono.draw(canvas, 216, 70, hit, theme.highlight);
    kit.widgets.drawTitleBar(canvas, theme, "hit test", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "fxzc", .action = "move" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Hit test",
        .category = .drawing,
        .terms = &.{ "contains", "Rect", "pointer", "mouse" },
        .use = "Find what lies under a point, for a pointer or a touch.",
        .keys = "F/X/Z/C move the cross over the three areas.",
        .result = "An edge pixel counts as inside on the left and top, outside on the right and bottom.",
    },
    .file = "hit_test",
    .handleKey = handleKey,
    .render = render,
};
