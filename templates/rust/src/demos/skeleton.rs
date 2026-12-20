//! Skeleton: grey rows in the shape of the content, while it loads.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Skeleton",
    category: Category::Feedback,
    file: "skeleton",
    terms: &["loading", "placeholder", "shimmer", "empty"],
    use_case: "Rows that are on their way, such as a folder being read.",
    keys: "Enter loads or unloads. F/X: Normal, No results and Disabled.",
    result: "Rows keep their places when content arrives. Empty says so.",
};

const STATES: [&str; 3] = ["Normal", "No results", "Disabled"];
const FILES: [&str; 3] = ["notes.txt", "photo.jpg", "track.mp3"];

#[derive(Default)]
pub struct Skeleton {
    state: usize,
    loaded: bool,
    result: &'static str,
}

impl Demo for Skeleton {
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
            self.loaded = false;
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
        self.loaded = !self.loaded;
        self.result = if self.loaded { "Loaded" } else { "Loading" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, name) in FILES.iter().enumerate() {
            let y = 50 + index as i32 * 24;
            // The same rows in both states, so nothing jumps when the content arrives.
            if !self.loaded {
                canvas.fill(Rect::new(ui::LEFT, y + 4, 120 - index as i32 * 20, 10), theme.tile);
                canvas.fill(Rect::new(250, y + 4, 50, 10), theme.tile);
            } else if self.state != 1 {
                canvas.text(ui::LEFT, y + 4, name, theme.name);
                canvas.text(250, y + 4, "2 KB", theme.text);
            }
        }
        if self.loaded && self.state == 1 {
            canvas.text(ui::LEFT, 54, "This folder is empty.", theme.text);
        }
        let hints = [Hint { key: "ent", action: "load" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Skeleton", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
