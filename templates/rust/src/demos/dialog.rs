//! Dialog: a question that keeps the focus until it is answered.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, text_width, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Dialog",
    category: Category::Views,
    file: "dialog",
    terms: &["Confirmation", "Focus trap", "modal", "question", "discard"],
    use_case: "A question that must be answered first, such as discarding edits.",
    keys: "Z/C moves inside it, Enter chooses, Esc cancels. F/X: Normal, Three keys.",
    result: "Focus cannot leave the dialog. Cancel keeps the edits.",
};

const STATES: [&str; 3] = ["Normal", "Three keys", "Disabled"];
const TWO: [&str; 2] = ["Cancel", "Discard"];
const THREE: [&str; 3] = ["Cancel", "Save", "Discard"];

#[derive(Default)]
pub struct Dialog {
    state: usize,
    focus: usize,
    answered: bool,
    result: String,
}

impl Dialog {
    fn choices(&self) -> &'static [&'static str] {
        if self.state == 1 {
            &THREE
        } else {
            &TWO
        }
    }
}

impl Demo for Dialog {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            // Esc first answers Cancel. Only a closed dialog lets Esc leave.
            if self.answered {
                return Reply::Leave;
            }
            self.answered = true;
            self.result = "Cancelled: edits kept. Focus back on Editor.".to_string();
            return Reply::Stay;
        }
        if control::change_state(&mut self.state, STATES.len(), key) {
            (self.focus, self.answered) = (0, false);
            self.result.clear();
            return Reply::Stay;
        }
        if self.answered {
            if key.is(key::ENTER) {
                self.answered = false;
                self.result.clear();
            }
            return Reply::Stay;
        }
        if !control::acts(key) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT.to_string();
            return Reply::Stay;
        }
        // Z/C stays inside the dialog: it wraps instead of leaving.
        self.focus = control::cycle(self.focus, self.choices().len(), key);
        if key.is(key::ENTER) {
            self.answered = true;
            self.result = format!("Chose {}", self.choices()[self.focus]);
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text(ui::LEFT, 50, "Editor: notes.txt (changed)", theme.text);
        if !self.answered {
            let rect = Rect::new(30, 62, 260, 60);
            canvas.fill(rect, theme.tile);
            canvas.stroke(rect, 1, theme.main);
            canvas.text(42, 70, "Discard your edits?", theme.name);
            let width = 236 / self.choices().len() as i32;
            for (index, choice) in self.choices().iter().enumerate() {
                let button = Rect::new(42 + index as i32 * width, 92, width - 6, 20);
                let chosen = index == self.focus && self.state != 2;
                canvas.fill(button, if chosen { theme.main } else { theme.background });
                canvas.text(
                    button.x + (button.w - text_width(choice)) / 2,
                    98,
                    choice,
                    if chosen { theme.text_on_main } else { theme.text },
                );
            }
        }
        let open = [
            Hint { key: "z/c", action: "move" },
            Hint { key: "ent", action: "choose" },
            Hint { key: "esc", action: "cancel" },
        ];
        let closed = [Hint { key: "ent", action: "ask again" }, Hint { key: "esc", action: "back" }];
        let hints: &[Hint] = if self.answered { &closed } else { &open };
        control::frame(
            canvas,
            context,
            Screen { title: "Dialog", states: &STATES, state: self.state, result: &self.result, hints },
        );
    }
}
