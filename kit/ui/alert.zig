//! Alert: a notice that stays until it is dismissed, and says what to do next.

const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Element = elements.Element;

/// The bar down the left side: in the main colour, or the highlight when something failed.
const accent = 4;

/// A title and a message in the small font, which wraps. Lines added to it follow the message.
pub fn alert(ui: *Ui, title: []const u8, message: []const u8, options: struct { failed: bool = false }) *Element {
    const box = ui.column().gap(.small).padding(.medium).background(.tile).font(.small).color(.text).children(.{
        ui.text(title).font(.mono).color(.name),
        ui.text(message).wrap(),
    });
    box.style.border = if (options.failed) .highlight else .main;
    box.style.border_width = .{ .left = accent };
    box.style.padding.left += accent;
    return box;
}
