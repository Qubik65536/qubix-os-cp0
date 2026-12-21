//! Menu: a few actions one under the other, such as those for a file. The focused one looks
//! like a selected row. A TabsState moves the focus and says when the menu is disabled.

const components = @import("components.zig");
const elements = @import("element.zig");
const keys = @import("keys.zig");
const Ui = @import("ui.zig").Ui;

const Element = elements.Element;

/// The actions as compact rows, so that a menu fits beside or under what it acts on. It is as
/// wide as its parent lets it be.
pub fn menu(ui: *Ui, state: *const keys.TabsState, labels: []const []const u8) *Element {
    const column = ui.column().disabled(state.disabled);
    for (labels, 0..) |label, index| {
        const row = ui.row().height(components.compact_height).alignment(.center).paddingX(.medium).child(ui.text(label));
        const chosen = index == state.selected;
        _ = column.child(if (state.disabled) components.selectableMuted(ui, row, chosen) else components.selectable(ui, row, chosen));
    }
    return column;
}
