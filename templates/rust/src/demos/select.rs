//! Select: a closed field that opens a list. Esc cancels a change not yet saved.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Select",
    category: Category::Fields,
    file: "select",
    terms: &["dropdown", "combo box", "picker", "list box"],
    use_case: "One choice from a list too long to show at once, such as a theme.",
    keys: "Enter opens, Z/C moves, Enter saves. Esc cancels while open.",
    result: "Cancelling keeps the saved choice. Esc leaves only when closed.",
};

const STATES: [&str; 3] = ["Normal", "Short names", "Disabled"];
const LONG: [&str; 2] = ["Default", "Orange"];
const SHORT: [&str; 2] = ["Def", "Org"];

#[derive(Default)]
pub struct Select {
    state: usize,
    saved: usize,
    choice: usize,
    open: bool,
    result: &'static str,
}

impl Select {
    fn names(&self) -> &'static [&'static str; 2] {
        if self.state == 1 {
            &SHORT
        } else {
            &LONG
        }
    }
}

impl Demo for Select {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if self.open {
            if key.is(key::ESC) {
                self.open = false;
                self.result = "Cancelled";
            } else if key.is(key::ENTER) {
                self.saved = self.choice;
                self.open = false;
                self.result = "Saved";
            } else {
                self.choice = control::cycle(self.choice, LONG.len(), key);
            }
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if control::change_state(&mut self.state, STATES.len(), key) {
            self.result = "";
            return Reply::Stay;
        }
        if !key.is(key::ENTER) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.choice = self.saved;
        self.open = true;
        self.result = "";
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text(40, 56, "Theme", theme.name);
        let label = format!("{} v", self.names()[self.saved]);
        control::label_box(canvas, theme, 50, 140, &label, false, self.state == 2);
        if self.open {
            for (index, name) in self.names().iter().enumerate() {
                let y = 78 + index as i32 * 22;
                canvas.list_item(Rect::new(90, y, 140, 22), None, name, index == self.choice);
            }
        }
        let open_hints = [
            Hint { key: "z/c", action: "move" },
            Hint { key: "ent", action: "save" },
            Hint { key: "esc", action: "cancel" },
        ];
        let closed_hints = [Hint { key: "ent", action: "open" }];
        let hints: &[Hint] = if self.open { &open_hints } else { &closed_hints };
        control::frame(
            canvas,
            context,
            Screen { title: "Select", states: &STATES, state: self.state, result: self.result, hints },
        );
    }
}
