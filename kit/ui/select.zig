//! Select: a closed field that shows the saved choice, and opens a menu of all the choices
//! over what is below it.

const mono = @import("../font.zig").mono;
const components = @import("components.zig");
const elements = @import("element.zig");
const keys = @import("keys.zig");
const menus = @import("menu.zig");
const Ui = @import("ui.zig").Ui;

const Element = elements.Element;
const Space = elements.Space;

/// The mark at the right end of the field that says it opens.
const mark = "v";

/// The field, as wide as the longest choice so that it keeps its size, and while open the
/// menu of choices in a layer of its own: under the field, or over it where there is more
/// room, scrolled to the selected choice. Opening it moves nothing, and nothing later on the
/// screen can cover it.
pub fn select(ui: *Ui, labels: []const []const u8, saved: usize, options: struct { open: ?*const keys.TabsState = null, disabled: bool = false }) *Element {
    var widest: i32 = 0;
    for (labels) |label| widest = @max(widest, mono.measure(label));
    const padding = Space.large.pixels();
    const field = components.button(ui, if (saved < labels.len) labels[saved] else "", .{ .disabled = options.disabled })
        .width(padding + widest + Space.medium.pixels() + mono.measure(mark) + padding)
        .children(.{ ui.spacer(), ui.text(mark) });
    const column = ui.column().child(field);
    if (options.open) |state| ui.menuLayer(field, menus.menu(ui, state, labels), state.selected);
    return column;
}
