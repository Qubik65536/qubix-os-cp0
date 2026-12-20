//! Diff: what changed, with old and new values together.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Diff",
    category: Category::Data,
    file: "diff",
    terms: &["changes", "compare", "before after", "review"],
    use_case: "Review changes before applying them, such as settings.",
    keys: "Z/C selects a change. F/X: Normal, Inline and Disabled.",
    result: "Old and new values stay on the same line in both layouts.",
};

const STATES: [&str; 3] = ["Normal", "Inline", "Disabled"];

/// A setting, its old value and its new one.
const CHANGES: [(&str, &str, &str); 3] =
    [("timeout", "2 min", "5 min"), ("theme", "default", "orange"), ("sounds", "on", "off")];

#[derive(Default)]
pub struct Diff {
    state: usize,
    selected: usize,
    result: &'static str,
}

impl Demo for Diff {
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
        if control::step(key) == 0 {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.selected = control::cycle(self.selected, CHANGES.len(), key);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, (name, old, new)) in CHANGES.iter().enumerate() {
            let y = 48 + index as i32 * 24;
            if index == self.selected && self.state != 2 {
                canvas.fill(Rect::new(4, y - 4, 312, 22), theme.tile);
            }
            canvas.text(12, y, name, theme.text);
            if self.state == 1 {
                canvas.text(100, y, &format!("{old} -> {new}"), theme.name);
            } else {
                canvas.text(100, y, old, theme.wallpaper);
                canvas.text(210, y, new, theme.highlight);
            }
        }
        let hints = [Hint { key: "z/c", action: "line" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Diff", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
