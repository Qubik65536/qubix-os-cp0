//! RGB565: the display has 32 steps of red and blue and 64 of green.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const names = [_][]const u8{ "Red", "Green", "Blue" };
const step = 4;
/// A swatch, large enough to compare two close colours.
const swatch_side = 50;

/// What the display shows: each channel cut to 5, 6 and 5 bits, then widened again.
fn shown(color: kit.Color) kit.Color {
    return .{ .r = (color.r >> 3) << 3 | color.r >> 5, .g = (color.g >> 2) << 2 | color.g >> 6, .b = (color.b >> 3) << 3 | color.b >> 5 };
}

/// A colour picked by the user, which need not be one of the theme's.
fn drawSwatch(color: kit.Color, canvas: *kit.Canvas, rect: kit.Rect, _: *const kit.Theme) void {
    canvas.fill(rect, color);
}

const Rgb565 = struct {
    channels: [3]u8 = .{ 0x56, 0x72, 0x8B },
    channel: usize = 0,

    pub fn handleKey(self: *Rgb565, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .up => self.channel = (self.channel + 2) % 3,
            .down => self.channel = (self.channel + 1) % 3,
            .left => self.channels[self.channel] -|= step,
            .right => self.channels[self.channel] +|= step,
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const Rgb565, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "F/X", .action = "Channel" },
            .{ .key = "Z/C", .action = "Value" },
            .{ .key = "Esc", .action = "Back" },
        });
        const red, const green, const blue = self.channels;
        const color: kit.Color = .{ .r = red, .g = green, .b = blue };
        const value: u16 = (@as(u16, red >> 3) << 11) | (@as(u16, green >> 2) << 5) | (blue >> 3);
        const channels = ui.column().gap(.small);
        for (names, self.channels, 0..) |name, amount, index| {
            _ = channels.child(ui.textf("{s:<6} {d:>3}", .{ name, amount }).color(if (index == self.channel) .highlight else .name));
        }
        ui.add(ui.column().grow().padding(.small).gap(.large).children(.{
            ui.row().children(.{
                ui.column().grow().gap(.large).children(.{
                    channels,
                    ui.textf("#{X:0>2}{X:0>2}{X:0>2} -> 0x{X:0>4}", .{ red, green, blue, value }).color(.name),
                }),
                ui.column().gap(.small).children(.{
                    ui.row().gap(.small).children(.{
                        ui.paint(color, drawSwatch).size(swatch_side, swatch_side),
                        ui.paint(shown(color), drawSwatch).size(swatch_side, swatch_side),
                    }),
                    ui.text("24-Bit   Display").font(.small),
                }),
            }),
            ui.text("Dark shades between steps turn green.").wrap(),
        }));
    }
};

pub const demo = Demo.of(Rgb565, .{
    .info = .{
        .name = "RGB565",
        .category = .drawing,
        .kind = .helper,
        .api = &.{ "Color", "Canvas.fill", "ui.paint" },
        .terms = &.{ "encodeRgb565", "framebuffer", "colour depth", "pixel format" },
        .use = "The framebuffer stores each pixel in 16 bits. Pick colours it can show.",
        .keys = "F/X picks red, green or blue. Z/C changes it by 4.",
        .result = "Small changes often show no difference: they fall within one step.",
    },
    .file = "rgb565",
});
