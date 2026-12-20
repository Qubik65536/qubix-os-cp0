//! Pieces that the catalogue and the demos share: movement keys, page turning and text layout.

use crate::qubix::{key, text_width, Canvas, Color, Key, Rect, Theme};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Direction {
    Up,
    Down,
    Left,
    Right,
}

/// Only the arrows, for screens where plain letters type.
pub fn arrow(key: &Key) -> Option<Direction> {
    match key.named {
        key::UP => Some(Direction::Up),
        key::DOWN => Some(Direction::Down),
        key::LEFT => Some(Direction::Left),
        key::RIGHT => Some(Direction::Right),
        _ => None,
    }
}

/// The device has no arrow keys. They are printed on F, X, Z and C, and Fn gives the arrows.
pub fn direction(key: &Key) -> Option<Direction> {
    match key.character() {
        Some('f') => Some(Direction::Up),
        Some('x') => Some(Direction::Down),
        Some('z') => Some(Direction::Left),
        Some('c') => Some(Direction::Right),
        Some(_) => None,
        None => arrow(key),
    }
}

/// Where part first occurs in text, with A to Z matching a to z, as a search box finds names.
pub fn find_ignore_case(text: &str, part: &str) -> Option<usize> {
    let (text, part) = (text.as_bytes(), part.as_bytes());
    (0..=text.len().checked_sub(part.len())?).find(|&at| text[at..at + part.len()].eq_ignore_ascii_case(part))
}

pub const COLUMNS: usize = 3;
pub const PER_PAGE: usize = 6;

/// Moves on pages of six tiles as Home does: stop at the top and bottom, turn at the sides.
pub fn turn_page(index: usize, to: Direction, count: usize) -> usize {
    let page = index / PER_PAGE * PER_PAGE;
    let column = index % COLUMNS;
    let row = index % PER_PAGE / COLUMNS;
    let target = match to {
        Direction::Up => page + column,
        Direction::Down => page + COLUMNS + column,
        Direction::Left if column > 0 => index - 1,
        Direction::Left if page > 0 => page - PER_PAGE + row * COLUMNS + COLUMNS - 1,
        Direction::Right if column < COLUMNS - 1 => index + 1,
        Direction::Right if page + PER_PAGE < count => page + PER_PAGE + row * COLUMNS,
        _ => index,
    };
    // A row or page that is shorter than the others ends at its last tile.
    if target < count {
        target
    } else if target / PER_PAGE == index / PER_PAGE {
        index
    } else {
        count - 1
    }
}

pub fn tile_rect(slot: usize) -> Rect {
    Rect::new(4 + (slot % COLUMNS) as i32 * 105, 22 + (slot / COLUMNS) as i32 * 66, 102, 62)
}

pub const LEFT: i32 = 10;
pub const LINE_HEIGHT: i32 = 13;
const LINE_LENGTH: usize = 37;

/// Where the first line of a text ends: at the last space that fits, or at the edge.
fn line_end(text: &str) -> usize {
    if text.len() <= LINE_LENGTH {
        return text.len();
    }
    match text[..=LINE_LENGTH].rfind(' ') {
        Some(space) if space > 0 => space,
        _ => LINE_LENGTH,
    }
}

/// The lines that paragraph draws, in order.
fn lines(mut text: &str) -> impl Iterator<Item = &str> {
    std::iter::from_fn(move || {
        if text.is_empty() {
            return None;
        }
        let end = line_end(text);
        let line = &text[..end];
        text = text[end..].trim_start_matches(' ');
        Some(line)
    })
}

#[cfg(test)]
pub fn line_count(text: &str) -> usize {
    lines(text).count()
}

/// Draws text in lines of whole words. Returns the y below the last line.
pub fn paragraph(canvas: &mut Canvas, mut y: i32, text: &str, color: Color) -> i32 {
    for line in lines(text) {
        canvas.text(LEFT, y, line, color);
        y += LINE_HEIGHT;
    }
    y
}

/// A label and its value on one line of a readout.
pub fn readout(canvas: &mut Canvas, theme: &Theme, index: i32, label: &str, value: &str) {
    let y = 50 + index * 18;
    canvas.text(LEFT, y, label, theme.text);
    canvas.text(LEFT + 13 * text_width("x"), y, value, theme.name);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pages_turn_at_the_side_edges_and_stop_at_the_outer_ones() {
        assert_eq!(turn_page(0, Direction::Left, 12), 0);
        assert_eq!(turn_page(2, Direction::Right, 12), 6);
        assert_eq!(turn_page(6, Direction::Left, 12), 2);
        assert_eq!(turn_page(11, Direction::Right, 12), 11);
        assert_eq!(turn_page(5, Direction::Right, 8), 7);
    }

    #[test]
    fn a_search_ignores_case() {
        assert_eq!(find_ignore_case("network", "WORK"), Some(3));
        assert_eq!(find_ignore_case("gps", ""), Some(0));
        assert_eq!(find_ignore_case("gps", "gpsd"), None);
    }

    #[test]
    fn paragraphs_break_between_words() {
        assert_eq!(line_count("short"), 1);
        assert_eq!(line_count("a line that is long enough to need a second one, at least"), 2);
    }
}
