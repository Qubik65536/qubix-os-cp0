//! Hit test: which rectangle a point is in, with Rect.contains.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const Target = struct { name: []const u8, rect: kit.Rect };
/// Areas on the screen, in screen pixels, as a pointer would see them.
const targets = [_]Target{
    .{ .name = "save", .rect = .{ .x = 20, .y = 40, .w = 80, .h = 30 } },
    .{ .name = "cancel", .rect = .{ .x = 120, .y = 40, .w = 80, .h = 30 } },
    .{ .name = "list", .rect = .{ .x = 20, .y = 84, .w = 180, .h = 40 } },
};
const step = 6;
/// The arms of the cross reach this far from the point.
const arm = 5;

const Point = struct { x: i32, y: i32 };

fn hitAt(point: Point) ?usize {
    for (targets, 0..) |target, index| if (target.rect.contains(point.x, point.y)) return index;
    return null;
}

/// The areas, the one under the point filled, and the cross on the point.
fn drawTargets(point: Point, canvas: *kit.Canvas, _: kit.Rect, theme: *const kit.Theme) void {
    for (targets) |target| {
        canvas.fill(target.rect, if (target.rect.contains(point.x, point.y)) theme.selected_tile else theme.tile);
        canvas.stroke(target.rect, 1, theme.main);
        kit.mono.draw(canvas, target.rect.x + 6, target.rect.y + 6, target.name, theme.name);
    }
    canvas.fill(.{ .x = point.x - arm, .y = point.y, .w = 2 * arm + 1, .h = 1 }, theme.highlight);
    canvas.fill(.{ .x = point.x, .y = point.y - arm, .w = 1, .h = 2 * arm + 1 }, theme.highlight);
}

const HitTest = struct {
    point: Point = .{ .x = 60, .y = 55 },

    pub fn handleKey(self: *HitTest, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left => self.point.x -= step,
            .right => self.point.x += step,
            .up => self.point.y -= step,
            .down => self.point.y += step,
            else => {},
        };
        self.point.x = std.math.clamp(self.point.x, 0, kit.width - 1);
        self.point.y = std.math.clamp(self.point.y, 20, 150);
        return .stay;
    }

    pub fn view(self: *const HitTest, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "fxzc", .action = "move" },
            .{ .key = "esc", .action = "back" },
        });
        const hit = if (hitAt(self.point)) |index| targets[index].name else "nothing";
        // The readout sits right of the areas, which keep their screen places.
        ui.add(ui.row().grow().children(.{
            ui.paint(self.point, drawTargets).grow(),
            ui.column().padding(.large).gap(.medium).children(.{
                ui.textf("{d},{d}", .{ self.point.x, self.point.y }),
                ui.text(hit).color(.highlight),
            }),
        }));
    }
};

pub const demo = Demo.of(HitTest, .{
    .info = .{
        .name = "Hit test",
        .category = .drawing,
        .kind = .recipe,
        .api = &.{ "Rect.contains", "Canvas.fill", "ui.paint" },
        .terms = &.{ "Rect", "pointer", "mouse" },
        .use = "Find what lies under a point, for a pointer or a touch.",
        .keys = "F/X/Z/C move the cross over the three areas.",
        .result = "An edge pixel counts as inside on the left and top, outside on the right and bottom.",
    },
    .file = "hit_test",
});
