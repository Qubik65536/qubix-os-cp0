//! Text entry: a field where plain letters type, with Backspace and a line to commit.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Field, FieldOutcome, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Text entry",
    category: Category::Input,
    kind: Kind::Component,
    api: &["ui.input", "TextField", "drawTextField"],
    terms: &["typing", "field"],
    use_case: "Typing into a field. Plain letters type, so they cannot move.",
    keys: "Type fxzc: it is text. Ctrl+Space: Pinyin. Ctrl+U clears, Enter commits.",
    result: "The field stops at 30 bytes: a Chinese character takes 3. Committed lines list below.",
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
    /// The field gets every key first, releases too: while a word is spelled in Pinyin, Enter
    /// and Esc are its own. The keys it leaves act once for each press.
    fn handle_key(&mut self, key: &Key) -> Reply {
        if self.line.key(*key) != FieldOutcome::Ignored || !key.down || key.repeat {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::ENTER) {
            self.commit();
        } else if key.ctrl && key.character() == Some('u') {
            self.line.set_text("");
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
                .children([ui.textf(format_args!("{} of {} bytes", self.line.text().len(), LIMIT)), lines]),
        ]);
    }
}
