//! Blending: a colour laid over another at a chosen opacity.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

/// Blends a rectangle, in logical coordinates, pixel by pixel.
fn blendRect(canvas: *kit.Canvas, rect: kit.Rect, color: kit.Color, opacity: u8) void {
    const scale: i32 = @intCast(canvas.scale);
    var y = rect.y * scale;
    while (y < (rect.y + rect.h) * scale) : (y += 1) {
        var x = rect.x * scale;
        while (x < (rect.x + rect.w) * scale) : (x += 1) canvas.blendPixel(x, y, color, opacity);
    }
}

/// Two squares, the second blended over the first at the opacity.
fn drawSquares(alpha: u8, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    canvas.fill(.{ .x = rect.x + 36, .y = rect.y + 12, .w = 120, .h = 80 }, theme.main);
    blendRect(canvas, .{ .x = rect.x + 106, .y = rect.y + 32, .w = 120, .h = 80 }, theme.highlight, alpha);
}

const Blending = struct {
    alpha: u8 = 128,

    pub fn handleKey(self: *Blending, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left, .down => self.alpha -|= 32,
            .right, .up => self.alpha +|= 32,
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const Blending, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "Z/C", .action = "Opacity" },
            .{ .key = "Esc", .action = "Back" },
        });
        ui.add(ui.row().grow().children(.{
            ui.paint(self.alpha, drawSquares).grow(),
            ui.textf("{d}/255", .{self.alpha}).color(.name).padding(.large),
        }));
    }
};

pub const demo = Demo.of(Blending, .{
    .info = .{
        .name = "Blending",
        .category = .drawing,
        .kind = .helper,
        .api = &.{ "Canvas.blendPixel", "ui.paint" },
        .terms = &.{ "alpha", "opacity", "transparency" },
        .use = "Mix a colour over what is already drawn, for shadows and highlights.",
        .keys = "Z/C lowers or raises the opacity in steps of 32.",
        .result = "At 0 the orange square vanishes; at 255 it covers the blue one.",
    },
    .file = "blending",
});
