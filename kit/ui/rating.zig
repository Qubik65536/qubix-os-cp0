//! Rating: a few stars, some of them lit, such as the score of a track.

const canvases = @import("../canvas.zig");
const themes = @import("../theme.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Element = elements.Element;

const star_width = 18;
const star_height = 20;

const Star = struct { lit: bool, disabled: bool };

/// A star is a diamond that fills its rect.
fn drawStar(star: Star, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    const left: f32 = @floatFromInt(rect.x);
    const top: f32 = @floatFromInt(rect.y);
    const middle = left + star_width / 2;
    const level = top + star_height / 2;
    const color = if (!star.lit) theme.tile else if (star.disabled) theme.wallpaper else theme.highlight;
    canvas.fillPolygon(&.{ .{ middle, top }, .{ left + star_width, level }, .{ middle, top + star_height }, .{ left, level } }, color);
}

/// The most stars in a row, the first value of them lit. Disabled, the lit ones are muted.
pub fn rating(ui: *Ui, value: usize, most: usize, options: struct { disabled: bool = false }) *Element {
    const row = ui.row().gap(.medium);
    for (0..most) |index| {
        _ = row.child(ui.paint(Star{ .lit = index < value, .disabled = options.disabled }, drawStar).size(star_width, star_height));
    }
    return row;
}
