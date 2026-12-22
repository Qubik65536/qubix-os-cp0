//! Frame size: the bytes of one frame at each render scale.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

/// Bytes of a pixel in RGB565.
const pixel_bytes = 2;
/// The scales the emulator may ask for. The device stays at 1.
const largest_scale = 4;

const FrameSize = struct {
    chosen: usize = 1,

    pub fn handleKey(self: *FrameSize, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left, .up => self.chosen = @max(self.chosen - 1, 1),
            .right, .down => self.chosen = @min(self.chosen + 1, largest_scale),
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const FrameSize, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "Z/C", .action = "Scale" },
            .{ .key = "Esc", .action = "Back" },
        });
        const scales = ui.column().gap(.small);
        for (1..largest_scale + 1) |scale| {
            const bytes = kit.width * kit.height * scale * scale * pixel_bytes;
            _ = scales.child(ui.textf("{d}x  {d:>4} by {d:>3}  {d:>7} bytes", .{ scale, kit.width * scale, kit.height * scale, bytes })
                .color(if (scale == self.chosen) .highlight else .name));
        }
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            scales,
            ui.column().gap(.small).children(.{
                ui.textf("This Frame: {d}x, {d} bytes", .{ ui.canvas.scale, ui.canvas.frameSize() }),
                ui.text("The emulator's zoom changes the scale.").wrap(),
            }),
        }));
    }
};

pub const demo = Demo.of(FrameSize, .{
    .info = .{
        .name = "Frame Size",
        .category = .drawing,
        .kind = .helper,
        .api = &.{ "Canvas.frameSize", "width", "height" },
        .terms = &.{ "scale", "setScale", "resolution" },
        .use = "Apps draw in 320 by 170 logical pixels. The host may ask for more.",
        .keys = "Z/C picks a scale. Change the zoom in the emulator panel too.",
        .result = "Twice the scale means four times the bytes.",
    },
    .file = "frame_size",
});
