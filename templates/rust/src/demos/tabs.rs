//! Tabs: several documents in one place. Ctrl+Tab moves to the next.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Tabs",
    category: Category::Navigation,
    file: "tabs",
    terms: &["documents", "ctrl+tab", "pages"],
    use_case: "Several documents or views in one place, as in Editor.",
    keys: "Ctrl+Tab or Z/C switches. F/X: Normal, Modified and Disabled.",
    result: "An asterisk marks a modified document.",
};

const STATES: [&str; 3] = ["Normal", "Modified", "Disabled"];
const DOCUMENTS: [&str; 3] = ["main", "notes", "log"];

#[derive(Default)]
pub struct Tabs {
    state: usize,
    current: usize,
    result: &'static str,
}

impl Demo for Tabs {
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
        let next = key.is(key::TAB) && key.ctrl;
        if !next && control::step(key) == 0 {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.current = if next {
            (self.current + 1) % DOCUMENTS.len()
        } else {
            control::cycle(self.current, DOCUMENTS.len(), key)
        };
        self.result = "";
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, name) in DOCUMENTS.iter().enumerate() {
            let rect = Rect::new(20 + index as i32 * 94, 52, 90, 20);
            let chosen = index == self.current;
            canvas.fill(rect, if chosen { theme.selected_tile } else { theme.tile });
            let modified = if self.state == 1 && index == 1 { "*" } else { "" };
            let color = if self.state == 2 {
                theme.wallpaper
            } else if chosen && theme.selected_fill {
                theme.text_on_main
            } else {
                theme.name
            };
            canvas.text(rect.x + 8, rect.y + 6, &format!("{name}{modified}"), color);
        }
        canvas.stroke(Rect::new(20, 72, 280, 50), 1, theme.main);
        canvas.text(30, 90, DOCUMENTS[self.current], theme.text);
        let hints = [Hint { key: "ctrl+tab", action: "next" }, Hint { key: "z/c", action: "move" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Tabs", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
