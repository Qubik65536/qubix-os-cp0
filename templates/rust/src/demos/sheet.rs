//! Sheet: details that slide over a list, leaving a strip of it visible.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Sheet",
    category: Category::Views,
    file: "sheet",
    terms: &["bottom sheet", "details", "drawer", "panel"],
    use_case: "Details of one item without leaving the list, such as a track.",
    keys: "Enter opens or closes; Esc closes. F/X: Normal, Expanded and Disabled.",
    result: "A strip of the list always stays visible above it.",
};

const STATES: [&str; 3] = ["Normal", "Expanded", "Disabled"];
const TRACKS: [&str; 3] = ["Night train", "Harbour lights", "Slow river"];

#[derive(Default)]
pub struct Sheet {
    state: usize,
    open: bool,
    result: &'static str,
}

impl Demo for Sheet {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            if !self.open {
                return Reply::Leave;
            }
            self.open = false;
            self.result = "Closed";
            return Reply::Stay;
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
        self.open = !self.open;
        self.result = if self.open { "Details open" } else { "Closed" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, track) in TRACKS.iter().enumerate() {
            canvas.list_item(Rect::new(4, 46 + index as i32 * 24, 312, 24), None, track, index == 0);
        }
        if self.open {
            // Expanded covers more of the list but always leaves its first row.
            let top = if self.state == 1 { 70 } else { 94 };
            canvas.fill(Rect::new(4, top, 312, 130 - top), theme.tile);
            canvas.fill(Rect::new(4, top, 312, 1), theme.highlight);
            canvas.text(12, top + 6, "Night train  3:18  FLAC", theme.name);
            if self.state == 1 {
                canvas.text(12, top + 24, "Album: Platforms, 2024", theme.text);
            }
        }
        let hints = [Hint { key: "ent", action: if self.open { "close" } else { "details" } }];
        control::frame(
            canvas,
            context,
            Screen { title: "Sheet", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
