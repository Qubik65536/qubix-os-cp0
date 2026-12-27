//! Small parts that the screens share: key badges, and cards with lines of text over the field.

use qubix::{cap_height, text_width, Canvas, Color, Font, Rect, Theme};

use crate::draw::{FIELD, FIELD_HEIGHT, FIELD_WIDTH};

const LINE: i32 = 16;
const MARGIN: i32 = 12;
/// Enter also fires. One that was still meant for the battle doesn't answer a card that has just opened.
pub const CARD_PAUSE_MS: u32 = 500;

/// A key in a badge, as the hint bar draws it.
pub fn badge(canvas: &mut Canvas, x: i32, y: i32, width: i32, key: &str, theme: &Theme) {
    canvas.fill(Rect::new(x, y, width, cap_height(Font::Mono) + 5), theme.main);
    canvas.text(x + (width - text_width(key)) / 2, y + 2, key, theme.text_on_main);
}

pub fn text_in_middle(canvas: &mut Canvas, middle: i32, y: i32, text: &str, color: Color) {
    canvas.text(middle - text_width(text) / 2, y, text, color);
}

/// How wide a card is for its lines.
pub fn card_width(lines: &[(String, Color)]) -> i32 {
    lines.iter().map(|(line, _)| text_width(line)).max().unwrap_or(0) + 2 * MARGIN
}

/// Lines of text on a card in the middle of the field.
pub fn card(canvas: &mut Canvas, theme: &Theme, lines: &[(String, Color)]) {
    let (width, height) = (card_width(lines), lines.len() as i32 * LINE + MARGIN);
    let (left, top) = (FIELD.0 + (FIELD_WIDTH - width) / 2, FIELD.1 + (FIELD_HEIGHT - height) / 2);
    let area = Rect::new(left, top, width, height);
    // A dark edge keeps it apart from what is behind it.
    canvas.fill(Rect::new(left - 2, top - 2, width + 4, height + 4), theme.background);
    canvas.fill(area, theme.tile);
    canvas.stroke(area, 1, theme.main);
    for (row, (line, color)) in lines.iter().enumerate() {
        text_in_middle(canvas, FIELD.0 + FIELD_WIDTH / 2, top + 9 + row as i32 * LINE, line, *color);
    }
}
