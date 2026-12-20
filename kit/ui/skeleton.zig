//! Skeleton: a bar in place of text that is still loading, where its capitals will be, so
//! nothing moves when the text arrives.

const fonts = @import("../font.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Element = elements.Element;

/// A line box as wide as this many characters of the system font, filled between the room
/// above the capitals and the room below the baseline.
pub fn skeleton(ui: *Ui, characters: usize) *Element {
    const width = fonts.mono.advance * @as(i32, @intCast(characters));
    return ui.column().size(width, fonts.mono.lineHeight()).paddingY(.px(fonts.line_room))
        .child(ui.box().grow().background(.tile));
}
