//! Motion: a ball you push around, with live physics numbers. It animates with ticks.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const size = 10;
const area: kit.Rect = .{ .x = 4, .y = 22, .w = 312, .h = 106 };
const push = 60.0; // pixels per second, per key press
const friction = 1.5; // the share of speed lost per second

var x: f32 = 150;
var y: f32 = 70;
var speed_x: f32 = 0;
var speed_y: f32 = 0;
var paused = false;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (event.is(.space)) paused = !paused;
    if (event.is(.enter)) {
        speed_x = 0;
        speed_y = 0;
    }
    if (ui.direction(event)) |to| switch (to) {
        .left => speed_x -= push,
        .right => speed_x += push,
        .up => speed_y -= push,
        .down => speed_y += push,
    };
    return .stay;
}

fn moving() bool {
    return @abs(speed_x) + @abs(speed_y) > 1;
}

/// 50 ticks a second while the ball moves; none while it rests or is paused.
fn tickInterval() ?u32 {
    return if (!paused and moving()) 20 else null;
}

/// Moves the ball, bounces it off the walls and slows it down.
fn tick(elapsed_ms: u32) void {
    const seconds = @as(f32, @floatFromInt(@min(elapsed_ms, 100))) / 1000;
    x += speed_x * seconds;
    y += speed_y * seconds;
    const right: f32 = @floatFromInt(area.x + area.w - size);
    const bottom: f32 = @floatFromInt(area.y + area.h - size);
    if (x < @as(f32, @floatFromInt(area.x)) or x > right) speed_x = -speed_x;
    if (y < @as(f32, @floatFromInt(area.y)) or y > bottom) speed_y = -speed_y;
    x = std.math.clamp(x, @as(f32, @floatFromInt(area.x)), right);
    y = std.math.clamp(y, @as(f32, @floatFromInt(area.y)), bottom);
    const keep = @max(0, 1 - friction * seconds);
    speed_x *= keep;
    speed_y *= keep;
    if (!moving()) {
        speed_x = 0;
        speed_y = 0;
    }
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    canvas.stroke(area, 1, theme.main);
    canvas.fill(.{ .x = @intFromFloat(x), .y = @intFromFloat(y), .w = size, .h = size }, theme.highlight);
    var buffer: [48]u8 = undefined;
    const speed = @sqrt(speed_x * speed_x + speed_y * speed_y);
    kit.mono.draw(canvas, ui.left, 136, std.fmt.bufPrint(&buffer, "x {d:>3}  y {d:>3}  {d:>3} px/s{s}", .{ @as(u32, @intFromFloat(@max(0, x))), @as(u32, @intFromFloat(@max(0, y))), @as(u32, @intFromFloat(@max(0, speed))), if (paused) "  paused" else "" }) catch unreachable, theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "motion", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "fxzc", .action = "push" },
        .{ .key = "spc", .action = "pause" },
        .{ .key = "ent", .action = "stop" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Motion",
        .category = .runtime,
        .terms = &.{ "tick", "tickInterval", "animation", "physics" },
        .use = "Animation with ticks. The app sleeps when nothing moves.",
        .keys = "F/X/Z/C push the ball. Space pauses, Enter stops it.",
        .result = "It slows down and stops asking for ticks. Paused, it asks for none.",
    },
    .file = "motion",
    .handleKey = handleKey,
    .render = render,
    .tickInterval = tickInterval,
    .tick = tick,
};
