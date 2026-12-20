//! Text entry: a field where plain letters type, with Backspace and a line to commit.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Text entry",
    category: Category::Input,
    file: "text_entry",
    terms: &["drawTextField", "typing", "field", "input"],
    use_case: "Typing into a field. Plain letters type, so they cannot move.",
    keys: "Type fxzc: they appear as text. Backspace deletes, Ctrl+U clears, Enter commits.",
    result: "The field stops at 30 characters. Committed lines list below, newest first.",
};

const LINE_LENGTH: usize = 30;
const KEPT: usize = 3;

#[derive(Default)]
pub struct TextEntry {
    line: String,
    /// The newest line first.
    committed: Vec<String>,
}

impl TextEntry {
    fn commit(&mut self) {
        if self.line.is_empty() {
            return;
        }
        self.committed.insert(0, std::mem::take(&mut self.line));
        self.committed.truncate(KEPT);
    }
}

impl Demo for TextEntry {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        let room = self.line.len() < LINE_LENGTH;
        match key.character() {
            Some(character) if room && !key.ctrl && !key.alt => self.line.push(character),
            Some('u') if key.ctrl => self.line.clear(),
            Some(_) => {}
            None => match key.named {
                key::ESC => return Reply::Leave,
                key::SPACE if room => self.line.push(' '),
                key::BACKSPACE => {
                    self.line.pop();
                }
                key::ENTER => self.commit(),
                _ => {}
            },
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text_field(Rect::new(4, 22, 312, 23), "~$", &self.line);
        let count = format!("{} of {} characters", self.line.len(), LINE_LENGTH);
        canvas.text(ui::LEFT, 52, &count, theme.text);
        for (index, line) in self.committed.iter().enumerate() {
            canvas.text(ui::LEFT, 74 + index as i32 * 18, line, if index == 0 { theme.name } else { theme.text });
        }
        canvas.title_bar("text entry");
        let hints = [
            Hint { key: "ent", action: "commit" },
            Hint { key: "bksp", action: "delete" },
            Hint { key: "ctrl+u", action: "clear" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
