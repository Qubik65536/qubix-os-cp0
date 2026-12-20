//! Steps: where you are in a sequence, such as setup: the steps done, the current one and
//! those still to come, and a step that failed.

const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Element = elements.Element;
const Role = elements.Role;

/// The square of a step, and the line that joins two steps.
const mark_size = 16;
const line_width = 2;

/// Half of the line between two steps, from the edge of a step's share to its mark. Before
/// the first step and after the last there is none, but the room stays so the marks line up.
fn half(ui: *Ui, shown: bool, reached: bool, disabled: bool) *Element {
    const line = ui.box().height(line_width).grow();
    if (shown) _ = line.background(if (!reached) .tile else if (disabled) Role.muted else .main);
    return line;
}

/// Each step has an equal share of the width: its mark joined to the next by a line, and its
/// name under it. The steps up to the current one are filled, a failed one in the highlight.
pub fn steps(ui: *Ui, names: []const []const u8, current: usize, options: struct { failed: ?usize = null, disabled: bool = false }) *Element {
    const row = ui.row().fillWidth().disabled(options.disabled);
    for (names, 0..) |name, index| {
        const mark: Role = if (options.failed == index) .highlight else if (index > current) .tile else if (options.disabled) Role.muted else .main;
        const track = ui.row().fillWidth().alignment(.center).gap(.small).children(.{
            half(ui, index > 0, index <= current, options.disabled),
            ui.box().size(mark_size, mark_size).background(mark),
            half(ui, index + 1 < names.len, index < current, options.disabled),
        });
        _ = row.child(ui.column().grow().alignment(.center).gap(.medium).children(.{
            track,
            ui.text(name).color(if (index == current) .name else .text),
        }));
    }
    return row;
}
