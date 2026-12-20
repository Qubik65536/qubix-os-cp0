//! Notification: a brief banner over what you are doing, without taking the focus.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Notification",
    category: Category::Feedback,
    file: "notification",
    terms: &["banner", "toast", "incoming", "notice"],
    use_case: "Something arrived, such as a message, while you do something else.",
    keys: "Z/C still moves the list. Enter dismisses. F/X: Normal, Long text, Disabled.",
    result: "The focus stays where it was. Long text is shortened.",
};

const STATES: [&str; 3] = ["Normal", "Long text", "Disabled"];
const ROWS: [&str; 3] = ["Chat with Ana", "Chat with Ben", "Chat with Cai"];

pub struct Notification {
    state: usize,
    shown: bool,
    focus: usize,
    result: &'static str,
}

impl Default for Notification {
    fn default() -> Self {
        Notification { state: 0, shown: true, focus: 1, result: "" }
    }
}

impl Demo for Notification {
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
            self.shown = true;
            self.result = "";
            return Reply::Stay;
        }
        if self.state == 2 && control::acts(key) {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        // The list keeps its focus while the banner shows.
        self.focus = control::cycle(self.focus, ROWS.len(), key);
        if key.is(key::ENTER) {
            self.shown = !self.shown;
            self.result = if self.shown { "" } else { "Dismissed" };
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, row) in ROWS.iter().enumerate() {
            canvas.list_item(Rect::new(4, 70 + index as i32 * 22, 312, 22), None, row, index == self.focus);
        }
        if self.shown {
            let banner = Rect::new(20, 44, 280, 22);
            canvas.fill(banner, theme.tile);
            canvas.stroke(banner, 1, theme.highlight);
            let text = if self.state == 1 { "Ben: are you coming to the ..." } else { "Ben: on my way" };
            canvas.text(28, 51, text, theme.name);
        }
        let hints = [Hint { key: "z/c", action: "move" }, Hint { key: "ent", action: "dismiss" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Notification", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
