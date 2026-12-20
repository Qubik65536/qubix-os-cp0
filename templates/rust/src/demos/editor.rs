//! Editor: several lines of text with a cursor. Read only lets the cursor move but not change.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{advance, cap_height, key, Canvas, Context, Font, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Editor",
    category: Category::Views,
    file: "editor",
    terms: &["text area", "multiline", "cursor", "notes"],
    use_case: "Text over several lines, such as a note.",
    keys: "Z/C moves the cursor, Enter inserts an a. F/X: Normal, Read only, Disabled.",
    result: "Read only still moves the cursor but changes nothing.",
};

const STATES: [&str; 3] = ["Normal", "Read only", "Disabled"];
/// Every line has this many characters, padded with spaces.
const WIDTH: usize = 30;

/// A line of the note, padded to its full width.
fn padded(text: &str) -> [u8; WIDTH] {
    let mut line = [b' '; WIDTH];
    line[..text.len()].copy_from_slice(text.as_bytes());
    line
}

pub struct Editor {
    state: usize,
    text: [[u8; WIDTH]; 3],
    line: usize,
    column: usize,
    result: &'static str,
}

impl Default for Editor {
    fn default() -> Self {
        Editor {
            state: 0,
            text: [padded("Buy milk"), padded("Call Ana"), padded("Fix bike")],
            line: 0,
            column: 8,
            result: "",
        }
    }
}

impl Demo for Editor {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if control::change_state(&mut self.state, STATES.len(), key) {
            self.result = "";
            return Reply::Stay;
        }
        if !control::acts(key) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        match control::step(key) {
            -1 if self.column > 0 => self.column -= 1,
            -1 if self.line > 0 => {
                self.line -= 1;
                self.column = WIDTH - 1;
            }
            1 if self.column < WIDTH - 1 => self.column += 1,
            1 if self.line < self.text.len() - 1 => {
                self.line += 1;
                self.column = 0;
            }
            _ => {}
        }
        if key.is(key::ENTER) {
            if self.state == 1 {
                self.result = "Read only: nothing inserted";
            } else {
                // Insert an a at the cursor and push the rest of the line right.
                let row = &mut self.text[self.line];
                row.copy_within(self.column..WIDTH - 1, self.column + 1);
                row[self.column] = b'a';
                self.column = (self.column + 1).min(WIDTH - 1);
                self.result = "Inserted a";
            }
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, row) in self.text.iter().enumerate() {
            let y = 52 + index as i32 * 18;
            let text = std::str::from_utf8(row).unwrap_or("");
            canvas.text(ui::LEFT, y, text, if self.state == 2 { theme.wallpaper } else { theme.name });
            if index == self.line && self.state != 2 {
                let x = ui::LEFT + self.column as i32 * advance(Font::Mono);
                canvas.fill(Rect::new(x, y - 2, 1, cap_height(Font::Mono) + 4), theme.highlight);
            }
        }
        let hints = [Hint { key: "z/c", action: "cursor" }, Hint { key: "ent", action: "insert" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Editor", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
