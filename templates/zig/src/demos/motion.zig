//! Motion: a ball you push around, with live physics numbers. It animates with ticks.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const size = 10;
/// Where the ball moves, in screen pixels: the top of the content box, the full width.
const area: kit.Rect = .{ .x = 4, .y = 22, .w = 312, .h = 106 };
const push = 60.0; // pixels per second, per key press
const friction = 1.5; // the share of speed lost per second

const Ball = struct { x: f32, y: f32 };

/// The frame of the area and the ball in it.
fn drawArea(ball: Ball, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    canvas.stroke(rect, 1, theme.main);
    canvas.fill(.{ .x = @intFromFloat(ball.x), .y = @intFromFloat(ball.y), .w = size, .h = size }, theme.highlight);
}

const Motion = struct {
    x: f32 = 150,
    y: f32 = 70,
    speed_x: f32 = 0,
    speed_y: f32 = 0,
    paused: bool = false,

    fn moving(self: *const Motion) bool {
        return @abs(self.speed_x) + @abs(self.speed_y) > 1;
    }

    pub fn handleKey(self: *Motion, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (event.is(.space)) self.paused = !self.paused;
        if (event.is(.enter)) {
            self.speed_x = 0;
            self.speed_y = 0;
        }
        if (kit.nav(event)) |to| switch (to) {
            .left => self.speed_x -= push,
            .right => self.speed_x += push,
            .up => self.speed_y -= push,
            .down => self.speed_y += push,
            .enter, .back => {},
        };
        return .stay;
    }

    /// 50 ticks a second while the ball moves; none while it rests or is paused.
    pub fn tickInterval(self: *const Motion) ?u32 {
        return if (!self.paused and self.moving()) 20 else null;
    }

    /// Moves the ball, bounces it off the walls and slows it down.
    pub fn tick(self: *Motion, elapsed_ms: u32) void {
        const seconds = @as(f32, @floatFromInt(@min(elapsed_ms, 100))) / 1000;
        self.x += self.speed_x * seconds;
        self.y += self.speed_y * seconds;
        const left: f32 = @floatFromInt(area.x);
        const top: f32 = @floatFromInt(area.y);
        const right: f32 = @floatFromInt(area.x + area.w - size);
        const bottom: f32 = @floatFromInt(area.y + area.h - size);
        if (self.x < left or self.x > right) self.speed_x = -self.speed_x;
        if (self.y < top or self.y > bottom) self.speed_y = -self.speed_y;
        self.x = std.math.clamp(self.x, left, right);
        self.y = std.math.clamp(self.y, top, bottom);
        const keep = @max(0, 1 - friction * seconds);
        self.speed_x *= keep;
        self.speed_y *= keep;
        if (!self.moving()) {
            self.speed_x = 0;
            self.speed_y = 0;
        }
    }

    pub fn view(self: *const Motion, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "fxzc", .action = "push" },
            .{ .key = "spc", .action = "pause" },
            .{ .key = "ent", .action = "stop" },
        });
        const speed = @sqrt(self.speed_x * self.speed_x + self.speed_y * self.speed_y);
        // The area is the top of the content box, so the ball's numbers are screen pixels.
        ui.add(.{
            ui.paint(Ball{ .x = self.x, .y = self.y }, drawArea).height(area.h),
            ui.textf("x {d:>3}  y {d:>3}  {d:>3} px/s{s}", .{
                @as(u32, @intFromFloat(@max(0, self.x))),
                @as(u32, @intFromFloat(@max(0, self.y))),
                @as(u32, @intFromFloat(@max(0, speed))),
                if (self.paused) "  paused" else "",
            }).paddingX(.small),
        });
    }
};

pub const demo = Demo.of(Motion, .{
    .info = .{
        .name = "Motion",
        .category = .runtime,
        .kind = .helper,
        .api = &.{ "tickInterval", "tick", "ui.paint" },
        .terms = &.{ "animation", "physics" },
        .use = "Animation with ticks. The app sleeps when nothing moves.",
        .keys = "F/X/Z/C push the ball. Space pauses, Enter stops it.",
        .result = "It slows down and stops asking for ticks. Paused, it asks for none.",
    },
    .file = "motion",
});
