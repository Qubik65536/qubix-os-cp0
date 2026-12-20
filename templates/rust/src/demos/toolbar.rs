//! Toolbar: a row of actions. Z/C moves, Enter applies, and active styles stay marked.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, text_width, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Toolbar",
    category: Category::Actions,
    file: "toolbar",
    terms: &["formatting", "tools", "bold"],
    use_case: "Several actions side by side, such as text styles in Editor.",
    keys: "Z/C moves, Enter applies or removes. F/X: Normal, Compact and Disabled.",
    result: "Applied styles stay filled while the focus moves on.",
};

const STATES: [&str; 3] = ["Normal", "Compact", "Disabled"];
const TOOLS: [&str; 3] = ["Bold", "Italic", "Code"];

#[derive(Default)]
pub struct Toolbar {
    state: usize,
    focus: usize,
    active: [bool; 3],
    result: &'static str,
}

impl Demo for Toolbar {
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
        self.focus = control::cycle(self.focus, TOOLS.len(), key);
        if key.is(key::ENTER) {
            let active = &mut self.active[self.focus];
            *active = !*active;
            self.result = if *active { "Style applied" } else { "Style removed" };
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let compact = self.state == 1;
        let muted = self.state == 2;
        for (index, tool) in TOOLS.iter().enumerate() {
            let label = if compact { &tool[..1] } else { tool };
            let width = if compact { 30 } else { 80 };
            let rect = Rect::new(160 - (width * 3 + 8) / 2 + index as i32 * (width + 4), 66, width, 24);
            let active = self.active[index];
            canvas.fill(rect, if active && !muted { theme.main } else { theme.tile });
            if index == self.focus && !muted {
                canvas.stroke(rect, 1, theme.highlight);
            }
            let color = if muted {
                theme.wallpaper
            } else if active {
                theme.text_on_main
            } else {
                theme.name
            };
            canvas.text(rect.x + (width - text_width(label)) / 2, 74, label, color);
        }
        let hints = [Hint { key: "z/c", action: "move" }, Hint { key: "ent", action: "apply" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Toolbar", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
