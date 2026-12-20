//! Badge: a small count on something, such as unread messages.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{icon, key, text_width, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Badge",
    category: Category::Feedback,
    file: "badge",
    terms: &["count", "unread", "dot"],
    use_case: "A count that waits for you, such as unread messages.",
    keys: "Z/C changes the count. F/X: Normal, Compact and Disabled.",
    result: "Above 99 it shows 99+. At zero it disappears.",
};

const STATES: [&str; 3] = ["Normal", "Compact", "Disabled"];

pub struct Badge {
    state: usize,
    count: i32,
    result: &'static str,
}

impl Default for Badge {
    fn default() -> Self {
        Badge { state: 0, count: 98, result: "" }
    }
}

impl Demo for Badge {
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
        self.count = control::adjust(self.count, 1, 0, 120, key);
        self.result = if self.count > 99 { "Shown as 99+" } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.tile(Rect::new(109, 50, 102, 62), icon::MESSAGES, "messages", false);
        if self.count > 0 {
            let compact = self.state == 1;
            let text = if compact {
                String::new()
            } else if self.count > 99 {
                "99+".to_string()
            } else {
                self.count.to_string()
            };
            let width = if compact { 8 } else { text_width(&text) + 8 };
            let color = if self.state == 2 { theme.wallpaper } else { theme.highlight };
            canvas.fill(Rect::new(205 - width, 46, width, if compact { 8 } else { 15 }), color);
            canvas.text(209 - width, 49, &text, theme.background);
        }
        let hints = [Hint { key: "z/c", action: "-/+" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Badge", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
