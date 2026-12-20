//! Button: an action on Enter, a pressed state that stays, and a busy state that ignores repeats.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};

static INFO: Info = Info {
    name: "Button",
    category: Category::Actions,
    file: "button",
    terms: &["Toggle", "pressed", "busy", "action"],
    use_case: "One action, such as Save. A toggle keeps its pressed state.",
    keys: "Enter acts. F/X: Normal, Toggle, Busy and Disabled.",
    result: "Busy ignores a second Enter, so only one save runs.",
};

const STATES: [&str; 4] = ["Normal", "Toggle", "Busy", "Disabled"];

#[derive(Default)]
pub struct Button {
    state: usize,
    saves: u32,
    pinned: bool,
    result: String,
}

impl Demo for Button {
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
            self.result.clear();
            return Reply::Stay;
        }
        if !key.is(key::ENTER) {
            return Reply::Stay;
        }
        self.result = match self.state {
            0 => {
                self.saves += 1;
                format!("Saved {} time{}", self.saves, if self.saves == 1 { "" } else { "s" })
            }
            1 => {
                self.pinned = !self.pinned;
                (if self.pinned { "Pinned" } else { "Unpinned" }).to_string()
            }
            2 => "Busy: Enter ignored, one save runs".to_string(),
            _ => control::DISABLED_RESULT.to_string(),
        };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let label = match self.state {
            1 => "Pin track",
            2 => "Saving...",
            _ => "Save draft",
        };
        control::label_box(canvas, theme, 70, 168, label, self.state != 1 || self.pinned, self.state >= 2);
        let hints = [Hint { key: "ent", action: "act" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Button", states: &STATES, state: self.state, result: &self.result, hints: &hints },
        );
    }
}
