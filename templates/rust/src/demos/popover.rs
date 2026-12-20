//! Popover: a short explanation next to what has the focus.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Font, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Popover",
    category: Category::Views,
    file: "popover",
    terms: &["tooltip", "hint", "explain", "help"],
    use_case: "A short explanation of one setting, next to it.",
    keys: "Z/C moves, Enter shows or hides the hint. F/X: Normal, Extended, Disabled.",
    result: "Esc closes the hint first, then leaves.",
};

const STATES: [&str; 3] = ["Normal", "Extended", "Disabled"];
const ROWS: [&str; 3] = ["Screen timeout", "Key sounds", "Theme"];
const HELP: [&str; 3] = ["Dims the screen", "Click per key", "Screen colours"];

#[derive(Default)]
pub struct Popover {
    state: usize,
    focus: usize,
    open: bool,
    result: &'static str,
}

impl Demo for Popover {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            // Close the hint before leaving the page.
            if !self.open {
                return Reply::Leave;
            }
            self.open = false;
            return Reply::Stay;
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
        self.focus = control::cycle(self.focus, ROWS.len(), key);
        if key.is(key::ENTER) {
            self.open = !self.open;
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, row) in ROWS.iter().enumerate() {
            canvas.list_item(Rect::new(4, 46 + index as i32 * 24, 180, 24), None, row, index == self.focus);
        }
        if self.open {
            let extended = self.state == 1;
            let y = 46 + self.focus as i32 * 24;
            let rect = Rect::new(190, y, 126, if extended { 38 } else { 24 });
            canvas.fill(rect, theme.tile);
            canvas.stroke(rect, 1, theme.highlight);
            canvas.text_in(Font::Small, 196, y + 8, HELP[self.focus], theme.name);
            if extended {
                canvas.text_in(Font::Small, 196, y + 22, "Fn+H for more", theme.text);
            }
        }
        let hints = [Hint { key: "z/c", action: "move" }, Hint { key: "ent", action: "explain" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Popover", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
