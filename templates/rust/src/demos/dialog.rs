//! Dialog: a question that keeps the focus until it is answered.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Hint, Key, ListItem, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Dialog",
    category: Category::Views,
    kind: Kind::Component,
    api: &["ui.dialog", "TabsState"],
    terms: &["Confirmation", "Focus trap", "modal", "question", "discard"],
    use_case: "A question that must be answered first, such as discarding edits.",
    keys: "Z/C moves inside it, Enter chooses, Esc cancels.",
    result: "Cancel keeps the edits and the focus.",
};

const TWO: &[&str] = &["Cancel", "Discard"];
const THREE: &[&str] = &["Cancel", "Save", "Discard"];

states!(State: Normal, ThreeKeys, Disabled);

#[derive(Default)]
pub struct Dialog {
    control: Control<State>,
    focus: TabsState,
    answered: bool,
}

impl Dialog {
    fn answers(&self) -> &'static [&'static str] {
        if self.control.state() == State::ThreeKeys {
            THREE
        } else {
            TWO
        }
    }
}

impl Demo for Dialog {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.focus = TabsState { disabled: self.control.disabled(), ..TabsState::new() };
        self.answered = false;
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            // Esc first answers Cancel. Only a closed dialog lets Esc leave.
            if self.answered {
                return Reply::Leave;
            }
            self.answered = true;
            self.focus.selected = 0;
            self.control.result = "Cancelled: edits kept".into();
            return Reply::Stay;
        }
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if self.answered {
            if key.is(key::ENTER) {
                self.answered = false;
                self.control.result = "".into();
            }
            return Reply::Stay;
        }
        if !control::acts(key) || self.control.refused() {
            return Reply::Stay;
        }
        // Z/C stays inside the dialog: it wraps instead of leaving.
        self.focus.handle_key(key, self.answers().len());
        if key.is(key::ENTER) {
            self.answered = true;
            self.control.result = format!("Chose {}", self.answers()[self.focus.selected as usize]).into();
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let hints: &[Hint] = if self.answered {
            &[Hint { key: "ent", action: "ask again" }, Hint { key: "esc", action: "back" }]
        } else {
            &[
                Hint { key: "z/c", action: "move" },
                Hint { key: "ent", action: "choose" },
                Hint { key: "esc", action: "cancel" },
            ]
        };
        // The question covers the editor until it is answered. Then the focus is back on the
        // editor's file, which shows whether the edits were kept.
        if !self.answered {
            ui.dialog("Discard your edits?", self.answers(), &self.focus);
        }
        let discarded = self.answers()[self.focus.selected as usize] == "Discard";
        let file = ListItem {
            label: "notes.txt",
            value: Some(if discarded { "as saved" } else { "changed" }),
            ..ListItem::default()
        };
        let editor = self.answered.then(|| ui.list_row(file, true));
        self.control.view(ui, hints, ui.column().fill_width().fill_height().child(editor));
    }
}
