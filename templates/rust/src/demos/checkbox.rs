//! Checkbox: marks an item for inclusion. Mixed means only some of a group are on.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Checkbox",
    category: Category::Actions,
    file: "checkbox",
    terms: &["tick", "mixed", "indeterminate", "include"],
    use_case: "Choose items to include, such as rows to copy.",
    keys: "Enter checks or clears. F/X: Normal, Mixed and Disabled.",
    result: "From Mixed, Enter checks all. A switch changes a setting at once.",
};

const STATES: [&str; 3] = ["Normal", "Mixed", "Disabled"];

pub struct Checkbox {
    state: usize,
    checked: bool,
    mixed: bool,
    result: &'static str,
}

impl Default for Checkbox {
    fn default() -> Self {
        // Only the Mixed state starts with some of the group on.
        Checkbox { state: 0, checked: false, mixed: false, result: "" }
    }
}

impl Demo for Checkbox {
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
            self.mixed = self.state == 1;
            return Reply::Stay;
        }
        if !key.is(key::ENTER) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        // From mixed, Enter checks everything first.
        self.checked = self.mixed || !self.checked;
        self.mixed = false;
        self.result = if self.checked { "Labels included" } else { "Labels left out" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let muted = self.state == 2;
        canvas.stroke(Rect::new(100, 72, 16, 16), 2, if muted { theme.wallpaper } else { theme.main });
        if self.mixed {
            canvas.fill(Rect::new(104, 79, 8, 2), theme.highlight);
        } else if self.checked {
            canvas.fill(Rect::new(104, 76, 8, 8), if muted { theme.wallpaper } else { theme.highlight });
        }
        canvas.text(126, 76, "Include labels", if muted { theme.wallpaper } else { theme.name });
        let hints = [Hint { key: "ent", action: "check" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Checkbox", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
