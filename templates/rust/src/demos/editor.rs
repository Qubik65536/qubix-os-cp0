//! Editor: several lines of text with a cursor. Read only lets the cursor move but not change.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{advance, key, line_height, Corner, Font, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Editor",
    category: Category::Views,
    kind: Kind::Simulation,
    api: &[],
    terms: &["text area", "multiline", "cursor", "notes"],
    use_case: "Edit several lines of text, as notes.",
    keys: "Z/C moves the cursor, Enter inserts an a.",
    result: "It pretends: Enter puts an a. Read only changes nothing.",
};

const WIDTH: usize = 30;

/// A line of the editor: the text, padded with spaces to the width.
fn padded(text: &str) -> [u8; WIDTH] {
    let mut line = [b' '; WIDTH];
    line[..text.len()].copy_from_slice(text.as_bytes());
    line
}

states!(State: Normal, ReadOnly, Disabled);

pub struct Editor {
    control: Control<State>,
    text: [[u8; WIDTH]; 3],
    line: usize,
    column: usize,
}

impl Default for Editor {
    fn default() -> Self {
        let text = [padded("Buy milk"), padded("Call Ana"), padded("Fix bike")];
        Editor { control: Control::default(), text, line: 0, column: 8 }
    }
}

impl Editor {
    fn move_left(&mut self) {
        if self.column > 0 {
            self.column -= 1;
        } else if self.line > 0 {
            self.line -= 1;
            self.column = WIDTH - 1;
        }
    }

    fn move_right(&mut self) {
        if self.column < WIDTH - 1 {
            self.column += 1;
        } else if self.line < self.text.len() - 1 {
            self.line += 1;
            self.column = 0;
        }
    }

    /// Inserts an a at the cursor and pushes the rest of the line right.
    fn insert(&mut self) {
        let row = &mut self.text[self.line];
        row.copy_within(self.column..WIDTH - 1, self.column + 1);
        row[self.column] = b'a';
        self.column = (self.column + 1).min(WIDTH - 1);
    }
}

impl Demo for Editor {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !control::acts(key) || self.control.refused() {
            return Reply::Stay;
        }
        match control::step(key) {
            -1 => self.move_left(),
            1 => self.move_right(),
            _ => {}
        }
        if !key.is(key::ENTER) {
            return Reply::Stay;
        }
        if self.control.state() == State::ReadOnly {
            self.control.result = "It's read only: nothing is inserted.".into();
        } else {
            self.insert();
            self.control.result = "An a is inserted.".into();
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let lines = ui.column().gap(Space::Small).disabled(self.control.disabled());
        for (index, row) in self.text.iter().enumerate() {
            let shown = ui.text(std::str::from_utf8(row).unwrap_or("")).color(Role::Name);
            // The cursor is a line one character wide in front of its column.
            if index == self.line && !self.control.disabled() {
                let x = Space::Px(self.column as i32 * advance(Font::Mono));
                let cursor = ui.box_().size(1, line_height(Font::Mono)).background(Role::Highlight);
                shown.child(cursor.at(Corner::TopLeft, x, Space::None));
            }
            lines.child(shown);
        }
        self.control.view(ui, &[Hint { key: "Z/C", action: "Cursor" }, Hint { key: "Ent", action: "Insert" }], lines);
    }
}
