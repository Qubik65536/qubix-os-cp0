//! Image: a picture with a name, and the name alone when the picture is missing.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const covers = [_][]const u8{ "Platforms", "Harbour", "River" };
/// A cover is this many pixels square.
const side = 70;

/// Mixes two colours, `at` of `last` of the way from `from` to `to`. Whole numbers only, so
/// that every language gets the same pixels.
fn mix(from: kit.Color, to: kit.Color, at: u32, last: u32) [3]u8 {
    const channel = struct {
        fn of(a: u8, b: u8, step: u32, steps: u32) u8 {
            return @intCast((@as(u32, a) * (steps - step) + @as(u32, b) * step) / steps);
        }
    }.of;
    return .{ channel(from.r, to.r, at, last), channel(from.g, to.g, at, last), channel(from.b, to.b, at, last) };
}

/// Picture pixels, one RGB triple each, for one cover.
var pixels: [side * side * 3]u8 = undefined;

/// A cover, different for each album: a gradient as a picture, with a shape on it.
fn drawCover(index: usize, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    const ends = [_][2]kit.Color{ .{ theme.main, theme.highlight }, .{ theme.icon, theme.main }, .{ theme.tile, theme.highlight } };
    const from = ends[index][0];
    const to = ends[index][1];
    for (0..side) |row| for (0..side) |column| {
        // Down, across, or along the diagonal.
        const at: u32 = @intCast(switch (index) {
            0 => row,
            1 => column,
            else => (row + column) / 2,
        });
        pixels[(row * side + column) * 3 ..][0..3].* = mix(from, to, at, side - 1);
    };
    canvas.image(rect, &pixels);
    const x: f32 = @floatFromInt(rect.x);
    const y: f32 = @floatFromInt(rect.y);
    switch (index) {
        0 => canvas.fillPolygon(&.{ .{ x + 10, y + 60 }, .{ x + 35, y + 15 }, .{ x + 60, y + 60 } }, theme.tile),
        1 => canvas.fillPolygon(&.{ .{ x + 10, y + 40 }, .{ x + 60, y + 30 }, .{ x + 60, y + 60 }, .{ x + 10, y + 60 } }, theme.tile),
        else => canvas.fillPolygon(&.{ .{ x + 35, y + 10 }, .{ x + 60, y + 35 }, .{ x + 35, y + 60 }, .{ x + 10, y + 35 } }, theme.background),
    }
}

const Image = struct {
    control: control.Control(enum { normal, missing, disabled }) = .{},
    chosen: usize = 0,

    pub fn handleKey(self: *Image, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        self.chosen = control.cycle(self.chosen, covers.len, event);
        return .stay;
    }

    pub fn view(self: *const Image, ui: *kit.Ui) void {
        const name = covers[self.chosen];
        // Missing art keeps its place, with the name in it.
        const cover = if (self.control.state() == .missing)
            ui.box().size(side, side).border(.main).center().child(ui.text(name).color(.name))
        else
            ui.paint(self.chosen, drawCover).size(side, side);
        // The cover stays in the middle; the name follows it.
        self.control.view(ui, &.{.{ .key = "Z/C", .action = "Cover" }}, ui.row().fillWidth().alignment(.center).disabled(self.control.disabled()).children(.{
            ui.spacer(),
            cover,
            ui.row().grow().paddingLeft(.large).child(ui.text(name)),
        }));
    }
};

pub const demo = Demo.of(Image, .{
    .info = .{
        .name = "Image",
        .category = .views,
        .kind = .recipe,
        .api = &.{ "Canvas.image", "Canvas.fillPolygon", "ui.paint" },
        .terms = &.{ "picture", "cover", "album art", "thumbnail", "pixels" },
        .use = "Show a picture, such as album art, with its name beside it.",
        .keys = "Z/C chooses a cover.",
        .result = "Missing art shows the name in its place. The layout stays.",
    },
    .file = "image",
});
