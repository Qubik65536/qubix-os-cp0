//! Wallpaper: the Qubix cube, or a plain background, behind the content.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

/// Behind the content: the wallpaper over the whole space between the bars, or the background alone.
fn drawBehind(cube: bool, canvas: *kit.Canvas, _: kit.Rect, theme: *const kit.Theme) void {
    if (cube) return kit.wallpaper.draw(canvas, theme, kit.widgets.content);
    canvas.clear(theme.background);
}

const Wallpaper = struct {
    cube: bool = true,

    pub fn handleKey(self: *Wallpaper, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event) != null) self.cube = !self.cube;
        return .stay;
    }

    pub fn view(self: *const Wallpaper, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "Z/C", .action = "Switch" },
            .{ .key = "Esc", .action = "Back" },
        });
        ui.add(ui.paint(self.cube, drawBehind).grow().padding(.small)
            .child(ui.text(if (self.cube) "The Wallpaper" else "The Plain Background").color(.highlight)));
    }
};

pub const demo = Demo.of(Wallpaper, .{
    .info = .{
        .name = "Wallpaper",
        .category = .style,
        .kind = .helper,
        .api = &.{ "wallpaper.draw", "ui.paint" },
        .terms = &.{ "wallpaper", "background", "cube" },
        .use = "Fill space that has no content, such as the end of a short page.",
        .keys = "Z/C switches between the cube and a plain background.",
        .result = "Both use roles of the theme, so they change with it.",
    },
    .file = "wallpaper",
});
