//! The menu of a pause, the same in every game. Esc opens it and closes it again, and leaving a game is a row of its own. So a
//! press too many never costs a run.

use qubix::{key, text_width, Canvas, Color, Hint, Key, Rect, Theme};

use crate::held::Direction;
use crate::picture::WIDTH;
use crate::ui::{text_in_middle, BODY};

/// What the player wants.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Wish {
    GoOn,
    Restart,
    Guide,
    Quit,
}

/// The rows from the top. Going on comes first, so that Enter alone ends nothing.
const ROWS: [(Wish, &str); 4] =
    [(Wish::GoOn, "Go On"), (Wish::Restart, "Restart"), (Wish::Guide, "How to Play"), (Wish::Quit, "Quit to Menu")];

pub const HINTS: [Hint; 3] = [
    Hint { key: "Esc", action: "Go On" },
    Hint { key: "F/X", action: "Choose" },
    Hint { key: "Ent", action: "Select" },
];

const CARD_WIDTH: i32 = 204;
const PADDING: i32 = 12;
/// From the top of the card to the first line under the title, and from line to line.
const FIRST_LINE: i32 = 25;
const LINE: i32 = 14;
const ROW: i32 = 16;
/// The widest text of a line in the middle.
pub const LINE_WIDTH: i32 = CARD_WIDTH - 2 * PADDING;

/// A line over the rows: a text in the middle, or a name and its value at the two sides.
pub type Line<'a> = (&'a str, &'a str, Color);

#[derive(Clone, Copy, Debug, Default)]
pub struct PauseMenu {
    row: usize,
}

impl PauseMenu {
    /// Takes a key that went down. None as long as nothing is decided.
    pub fn press(&mut self, key: &Key) -> Option<Wish> {
        let letter = key.character().map(|letter| letter.to_ascii_lowercase());
        match (letter, key.named) {
            // Space fires or drops in most games. A thumb that is still at it goes on, and restarts or ends nothing.
            (Some('p'), _) | (None, key::ESC | key::SPACE) => return Some(Wish::GoOn),
            (None, key::ENTER) => return Some(ROWS[self.row].0),
            _ => {}
        }
        match Direction::of(key) {
            Some(Direction::Up) => self.row = (self.row + ROWS.len() - 1) % ROWS.len(),
            Some(Direction::Down) => self.row = (self.row + 1) % ROWS.len(),
            _ => {}
        }
        None
    }

    fn area(lines: usize) -> Rect {
        let height = FIRST_LINE + lines as i32 * LINE + ROWS.len() as i32 * ROW + 7;
        Rect::new((WIDTH - CARD_WIDTH) / 2, BODY.y + (BODY.h - height) / 2, CARD_WIDTH, height)
    }

    /// Draws the card with at most two lines over the rows.
    pub fn draw(&self, canvas: &mut Canvas, theme: &Theme, is_unsaved: bool, lines: &[Line]) {
        let area = PauseMenu::area(lines.len());
        let Rect { x, y, w, h } = area;
        let middle = x + w / 2;
        // A dark edge keeps it apart from what is behind it.
        canvas.fill(Rect::new(x - 2, y - 2, w + 4, h + 4), theme.background);
        canvas.fill(area, theme.tile);
        canvas.stroke(area, 1, theme.main);
        let (title, color) = if is_unsaved { ("Paused, Not Saved", theme.highlight) } else { ("Paused", theme.name) };
        text_in_middle(canvas, middle, y + 6, title, color);
        canvas.fill(Rect::new(x + PADDING, y + 20, LINE_WIDTH, 1), theme.wallpaper);
        for (index, (name, value, color)) in lines.iter().enumerate() {
            let y = y + FIRST_LINE + index as i32 * LINE;
            if value.is_empty() {
                text_in_middle(canvas, middle, y, name, *color);
            } else {
                canvas.text(x + PADDING, y, name, theme.text);
                canvas.text_right(x + w - PADDING, y, value, *color);
            }
        }
        let top = y + FIRST_LINE + lines.len() as i32 * LINE + 1;
        for (index, (_, name)) in ROWS.iter().enumerate() {
            let row = Rect::new(x + PADDING, top + index as i32 * ROW, LINE_WIDTH, ROW - 1);
            let is_chosen = index == self.row;
            if is_chosen {
                canvas.fill(row, theme.selected_tile);
                if !theme.selected_fill {
                    canvas.stroke(row, 1, theme.main);
                }
            }
            let color = match (is_chosen, theme.selected_fill) {
                (true, true) => theme.text_on_main,
                (true, false) => theme.name,
                _ => theme.text,
            };
            canvas.text(row.x + (row.w - text_width(name)) / 2, row.y + 3, name, color);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn esc_goes_on_from_every_row_and_only_enter_on_a_row_ends_a_run() {
        for row in 0..ROWS.len() {
            let mut menu = PauseMenu { row };
            for key in [Key::named(key::ESC), Key::named(key::SPACE), Key::typed('p'), Key::typed('P')] {
                assert_eq!(menu.press(&key), Some(Wish::GoOn));
            }
            for letter in ('a'..='z').filter(|letter| *letter != 'p') {
                assert_eq!(menu.press(&Key::typed(letter)), None);
            }
        }
        assert_eq!(PauseMenu::default().press(&Key::named(key::ENTER)), Some(Wish::GoOn));
    }

    #[test]
    fn both_groups_of_keys_go_through_the_rows_and_around_the_end() {
        for (up, down) in [('f', 'x'), ('w', 's')] {
            let mut menu = PauseMenu::default();
            let mut seen = Vec::new();
            for _ in 0..ROWS.len() {
                seen.push(menu.press(&Key::named(key::ENTER)).unwrap());
                menu.press(&Key::typed(down));
            }
            assert_eq!(seen, [Wish::GoOn, Wish::Restart, Wish::Guide, Wish::Quit]);
            assert_eq!(menu.press(&Key::named(key::ENTER)), Some(Wish::GoOn));
            menu.press(&Key::typed(up));
            assert_eq!(menu.press(&Key::named(key::ENTER)), Some(Wish::Quit));
        }
    }

    #[test]
    fn the_card_fits_between_the_bars() {
        for lines in 0..=2 {
            let area = PauseMenu::area(lines);
            assert!(area.y - 2 >= BODY.y && area.y + area.h + 2 <= BODY.y + BODY.h, "{lines}");
        }
        assert!(ROWS.iter().all(|(_, name)| text_width(name) < LINE_WIDTH));
    }
}
