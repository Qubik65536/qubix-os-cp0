//! Empty state: what a list says when nothing is in it, and how to get out of it.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Empty state",
    category: Category::Widgets,
    file: "empty_state",
    terms: &["empty", "no results", "nothing found"],
    use_case: "A list with nothing to show still explains itself and offers the way back.",
    keys: "Backspace clears the filter and the list returns. Type to empty it again.",
    result: "The message replaces the rows. The text field keeps what you typed.",
};

const NAMES: [&str; 4] = ["settings", "files", "terminal", "network"];

pub struct EmptyState {
    query: String,
}

impl Default for EmptyState {
    fn default() -> Self {
        EmptyState { query: "zz".to_string() }
    }
}

impl Demo for EmptyState {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        match key.character() {
            Some(character) if !key.ctrl && self.query.len() < 24 => self.query.push(character),
            Some(_) => {}
            None if key.is(key::BACKSPACE) => {
                self.query.pop();
            }
            None if key.is(key::ESC) => return Reply::Leave,
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text_field(Rect::new(4, 22, 312, 23), "~$", &self.query);
        let shown: Vec<&str> =
            NAMES.iter().copied().filter(|name| name.contains(&self.query.to_ascii_lowercase())).collect();
        for (row, name) in shown.iter().enumerate() {
            canvas.list_item(Rect::new(4, 48 + row as i32 * 26, 312, 26), None, name, row == 0);
        }
        if shown.is_empty() {
            canvas.text(12, 58, "no app has this in its name", theme.text);
            ui::paragraph(
                canvas,
                80,
                "Say what is missing and how to fix it: Backspace clears the filter.",
                theme.name,
            );
        }
        canvas.title_bar("find");
        canvas.hint_bar(&[Hint { key: "bksp", action: "clear" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
