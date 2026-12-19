//! Rating: a few stars that Z and C add or remove. Zero clears it.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Three stars", "Disabled" };

var state: usize = 0;
var stars: i32 = 3;
var result: []const u8 = "";

fn maximum() i32 {
    return if (state == 1) 3 else 5;
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        stars = @min(stars, maximum());
        result = "";
        return .stay;
    }
    if (control.step(event) == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    stars = control.adjust(stars, 1, 0, maximum(), event);
    result = if (stars == 0) "Rating cleared" else "";
    return .stay;
}

fn star(canvas: *kit.Canvas, x: f32, color: kit.Color) void {
    canvas.fillPolygon(&.{ .{ x, 66 }, .{ x + 9, 76 }, .{ x, 86 }, .{ x - 9, 76 } }, color);
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const count = maximum();
    var index: i32 = 0;
    while (index < count) : (index += 1) {
        const x = 160 + (@as(f32, @floatFromInt(index)) - @as(f32, @floatFromInt(count - 1)) / 2) * 26;
        const lit = index < stars and state != 2;
        star(canvas, x, if (lit) theme.highlight else theme.tile);
    }
    var buffer: [16]u8 = undefined;
    kit.mono.draw(canvas, 128, 96, std.fmt.bufPrint(&buffer, "{d} of {d}", .{ stars, count }) catch unreachable, theme.name);
    control.frame(canvas, context, .{ .title = "Rating", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "-/+" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Rating",
        .category = .actions,
        .terms = &.{ "stars", "favourite", "score" },
        .use = "A quick score, such as for a track.",
        .keys = "Z/C removes or adds a star. F/X: Normal, Three stars and Disabled.",
        .result = "It stops at zero and at the most stars. Zero clears the rating.",
    },
    .file = "rating",
    .handleKey = handleKey,
    .render = render,
};
