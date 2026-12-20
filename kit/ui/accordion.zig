//! Accordion: a section whose header opens it for the details and closes it to a summary.

const components = @import("components.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Element = elements.Element;

/// The header as a row of a list, marked v when open and > when closed, and under it the
/// body, indented: the details, or what the app shows while it is closed, such as a summary.
pub fn accordion(ui: *Ui, title: []const u8, open: bool, body: *Element, options: struct { selected: bool = false, disabled: bool = false }) *Element {
    const header = ui.print("{s} {s}", .{ if (open) "v" else ">", title });
    return ui.column().gap(.medium).disabled(options.disabled).children(.{
        components.listRow(ui, .{ .label = header }, options.selected),
        ui.column().paddingLeft(.large).child(body),
    });
}
