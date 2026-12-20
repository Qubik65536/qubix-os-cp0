//! Message: a conversation of bubbles, one selected at a time.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, text_width, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Message",
    category: Category::Feedback,
    file: "message",
    terms: &["chat", "bubble", "conversation", "lora"],
    use_case: "A conversation, such as LoRa Messages.",
    keys: "Z/C selects a message. F/X: Normal, Attachment and Disabled.",
    result: "Yours sit on the right. The selection shows in context.",
};

const STATES: [&str; 3] = ["Normal", "Attachment", "Disabled"];
/// Each message: whether it is yours, and its text.
const LINES: [(bool, &str); 3] = [(false, "Are you at the park?"), (true, "Yes, by the lake"), (false, "Coming now")];

pub struct Message {
    state: usize,
    selected: usize,
    result: &'static str,
}

impl Default for Message {
    fn default() -> Self {
        Message { state: 0, selected: 1, result: "" }
    }
}

impl Demo for Message {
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
        self.selected = control::cycle(self.selected, LINES.len(), key);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, (mine, line)) in LINES.iter().enumerate() {
            let attachment = self.state == 1 && index == 1;
            let text = if attachment { "[photo.jpg 12 KB]" } else { line };
            let width = text_width(text) + 12;
            let rect = Rect::new(if *mine { 316 - width - 4 } else { 8 }, 46 + index as i32 * 26, width, 22);
            canvas.fill(rect, if *mine { theme.main } else { theme.tile });
            if index == self.selected && self.state != 2 {
                canvas.stroke(rect, 1, theme.highlight);
            }
            canvas.text(rect.x + 6, rect.y + 6, text, if *mine { theme.text_on_main } else { theme.name });
        }
        let hints = [Hint { key: "z/c", action: "select" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Message", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
