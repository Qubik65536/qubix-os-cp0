//! Clipping: drawing past the edge of the screen is safe. The canvas cuts it off.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const step = 10;
const shape: struct { w: i32, h: i32 } = .{ .w = 60, .h = 40 };

const Position = struct { x: i32, y: i32 };

/// The rectangle at its place on the screen, wherever that is: the canvas cuts it at the edge.
fn drawShape(at: Position, canvas: *kit.Canvas, _: kit.Rect, theme: *const kit.Theme) void {
    const rect: kit.Rect = .{ .x = at.x, .y = at.y, .w = shape.w, .h = shape.h };
    canvas.fill(rect, theme.highlight);
    canvas.stroke(rect, 2, theme.main);
}

const Clipping = struct {
    x: i32 = 130,
    y: i32 = 60,

    pub fn handleKey(self: *Clipping, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left => self.x -= step,
            .right => self.x += step,
            .up => self.y -= step,
            .down => self.y += step,
            else => {},
        };
        self.x = std.math.clamp(self.x, -80, kit.width);
        self.y = std.math.clamp(self.y, -60, kit.height);
        return .stay;
    }

    pub fn view(self: *const Clipping, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "fxzc", .action = "move" },
            .{ .key = "esc", .action = "back" },
        });
        ui.add(.{
            ui.paint(Position{ .x = self.x, .y = self.y }, drawShape).grow(),
            ui.textf("x {d}  y {d}  {d} by {d}", .{ self.x, self.y, shape.w, shape.h }).paddingX(.small),
        });
    }
};

pub const demo = Demo.of(Clipping, .{
    .info = .{
        .name = "Clipping",
        .category = .drawing,
        .kind = .helper,
        .api = &.{ "Canvas.fill", "Canvas.stroke", "ui.paint" },
        .terms = &.{ "clip", "bounds", "edge", "offscreen" },
        .use = "Shapes can start or end outside the screen, as when scrolling.",
        .keys = "F/X/Z/C move the rectangle past each edge.",
        .result = "Only the part on screen shows. Negative coordinates are fine.",
    },
    .file = "clipping",
});
