//! Description list: labels and values aligned, with long values shortened.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};

static INFO: Info = Info {
    name: "Description list",
    category: Category::Data,
    file: "description_list",
    terms: &["properties", "details", "key value", "info"],
    use_case: "Named properties of one thing, such as a track.",
    keys: "Z/C selects a property. F/X: Normal, Long value and Disabled.",
    result: "Long values end in ... and the labels stay aligned.",
};

const STATES: [&str; 3] = ["Normal", "Long value", "Disabled"];
const LABELS: [&str; 3] = ["Title", "Album", "Length"];
/// The most characters a value shows.
const FITS: usize = 24;

#[derive(Default)]
pub struct DescriptionList {
    state: usize,
    selected: usize,
    result: &'static str,
}

impl DescriptionList {
    fn value(&self, index: usize) -> &'static str {
        match index {
            0 if self.state == 1 => "A very long title that does not fit on this line",
            0 => "Night train",
            1 => "Platforms",
            _ => "3:18",
        }
    }
}

impl Demo for DescriptionList {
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
        self.selected = control::cycle(self.selected, LABELS.len(), key);
        let value = self.value(self.selected);
        self.result = if value.len() > FITS { &value[..FITS] } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, label) in LABELS.iter().enumerate() {
            let y = 50 + index as i32 * 22;
            let chosen = index == self.selected && self.state != 2;
            canvas.text(12, y, label, if chosen { theme.highlight } else { theme.text });
            let text = self.value(index);
            // Labels keep their column. A value that does not fit ends in an ellipsis.
            let shown = if text.len() > FITS { format!("{}...", &text[..FITS - 3]) } else { text.to_string() };
            canvas.text(100, y, &shown, theme.name);
        }
        let hints = [Hint { key: "z/c", action: "select" }];
        control::frame(
            canvas,
            context,
            Screen {
                title: "Description list",
                states: &STATES,
                state: self.state,
                result: self.result,
                hints: &hints,
            },
        );
    }
}
