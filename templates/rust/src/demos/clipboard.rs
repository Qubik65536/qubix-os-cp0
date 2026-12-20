//! Clipboard: copies the selection. An empty selection copies nothing.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{advance, key, text_width, Canvas, Context, Font, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Clipboard",
    category: Category::Actions,
    file: "clipboard",
    terms: &["copy", "paste", "selection"],
    use_case: "Copy what is selected, for pasting elsewhere.",
    keys: "Enter copies. F/X: Normal, No text and Disabled.",
    result: "With nothing selected, the clipboard keeps what it had.",
};

const STATES: [&str; 3] = ["Normal", "No text", "Disabled"];
const SAMPLE: &str = "Hello Qubix";

#[derive(Default)]
pub struct Clipboard {
    state: usize,
    copied: usize,
    result: String,
}

impl Demo for Clipboard {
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
                self.copied = SAMPLE.len();
                format!("Copied {} characters", self.copied)
            }
            1 => "Nothing selected: nothing copied".to_string(),
            _ => control::DISABLED_RESULT.to_string(),
        };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text(30, 70, &format!("Say {SAMPLE} to your friends"), theme.text);
        // The selection: the sample, highlighted, unless the state has none.
        if self.state != 1 {
            let x = 30 + 4 * advance(Font::Mono);
            canvas.fill(Rect::new(x - 1, 66, text_width(SAMPLE) + 2, 17), theme.main);
            canvas.text(x, 70, SAMPLE, theme.text_on_main);
        }
        let clip = if self.copied > 0 { SAMPLE } else { "empty" };
        canvas.text(30, 96, &format!("clipboard: {clip}"), theme.name);
        let hints = [Hint { key: "ent", action: "copy" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Clipboard", states: &STATES, state: self.state, result: &self.result, hints: &hints },
        );
    }
}
