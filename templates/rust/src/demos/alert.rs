//! Alert: a notice that stays until dismissed, and says what to do next.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Font, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Alert",
    category: Category::Feedback,
    file: "alert",
    terms: &["warning", "error", "notice"],
    use_case: "Something needs attention, such as a failed save.",
    keys: "Enter dismisses or shows it. F/X: Normal, Error and Disabled.",
    result: "The error says what to do to retry, not only what failed.",
};

const STATES: [&str; 3] = ["Normal", "Error", "Disabled"];

pub struct Alert {
    state: usize,
    shown: bool,
    result: &'static str,
}

impl Default for Alert {
    fn default() -> Self {
        Alert { state: 0, shown: true, result: "" }
    }
}

impl Demo for Alert {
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
        if !key.is(key::ENTER) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.shown = !self.shown;
        self.result = if self.shown { "" } else { "Dismissed. Enter shows it again." };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        if self.shown {
            let error = self.state == 1;
            let rect = Rect::new(20, 50, 280, 60);
            canvas.fill(rect, theme.tile);
            canvas.fill(Rect::new(rect.x, rect.y, 4, rect.h), if error { theme.highlight } else { theme.main });
            canvas.text(32, 58, if error { "Could not save" } else { "Storage almost full" }, theme.name);
            let detail =
                if error { "Free 2 MB, then press Enter to retry." } else { "12 MB left. Old recordings use most." };
            canvas.text_in(Font::Small, 32, 78, detail, theme.text);
            canvas.text_in(Font::Small, 32, 94, "Enter dismisses", theme.text);
        }
        let hints = [Hint { key: "ent", action: "dismiss" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Alert", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
