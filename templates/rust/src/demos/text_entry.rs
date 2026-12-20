//! Text entry: a field where plain letters type, with Backspace and a line to commit.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Field, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Text entry",
    category: Category::Input,
    terms: &["drawTextField", "typing", "field", "input"],
    use_case: "Typing into a field. Plain letters type, so they cannot move.",
    keys: "Type fxzc: they appear as text. Backspace deletes, Ctrl+U clears, Enter commits.",
    result: "The field stops at 30 characters. Committed lines list below, newest first.",
};

const LIMIT: usize = 30;

pub struct TextEntry {
    line: Field,
    /// The committed lines, newest first.
    committed: Vec<String>,
}

impl Default for TextEntry {
    fn default() -> Self {
        TextEntry { line: Field::new(LIMIT, false).expect("a free text field"), committed: Vec::new() }
    }
}

impl TextEntry {
    fn commit(&mut self) {
        let text = self.line.text();
        if text.is_empty() {
            return;
        }
        self.committed.insert(0, text.to_string());
        self.committed.truncate(3);
        self.line.set_text("");
    }
}

impl Demo for TextEntry {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::ENTER) {
            self.commit();
        } else if key.ctrl && key.character() == Some('u') {
            self.line.set_text("");
        } else if (key.is(key::CHARACTER) && !key.ctrl && !key.alt) || key.is(key::SPACE) || key.is(key::BACKSPACE) {
            // The field takes characters, Space and Backspace, and nothing else.
            self.line.key(*key);
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "ent", action: "commit" },
            Hint { key: "bksp", action: "delete" },
            Hint { key: "ctrl+u", action: "clear" },
        ]);
        let lines = ui.column().gap(Space::Small);
        for (index, line) in self.committed.iter().enumerate() {
            lines.child(ui.text(line).color(if index == 0 { Role::Name } else { Role::Text }));
        }
        ui.add([
            ui.input(&self.line, "~$"),
            ui.column()
                .padding(Space::Small)
                .gap(Space::Medium)
                .children([ui.textf(format_args!("{} of {} characters", self.line.text().len(), LIMIT)), lines]),
        ]);
    }
}
