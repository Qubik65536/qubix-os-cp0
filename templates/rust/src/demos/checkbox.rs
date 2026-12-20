//! Checkbox: marks an item for inclusion. Mixed means only some of a group are on.

use crate::control::{Control, States};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, CheckboxOptions, Hint, Key, Ui};

static INFO: Info = Info {
    name: "Checkbox",
    category: Category::Actions,
    file: "checkbox",
    terms: &["tick", "mixed", "indeterminate", "include"],
    use_case: "Choose items to include, such as rows to copy.",
    keys: "Enter checks or clears. F/X: Normal, Mixed and Disabled.",
    result: "From Mixed, Enter checks all. A switch changes a setting at once.",
};

#[derive(Clone, Copy, PartialEq, Eq)]
enum State {
    Normal,
    Mixed,
    Disabled,
}

impl States for State {
    const ALL: &'static [Self] = &[State::Normal, State::Mixed, State::Disabled];
    const NAMES: &'static [&'static str] = &["Normal", "Mixed", "Disabled"];
}

#[derive(Default)]
pub struct Checkbox {
    control: Control<State>,
    checked: bool,
    /// Only the Mixed state starts with some of the group on.
    mixed: bool,
}

impl Demo for Checkbox {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        let before = self.control.state();
        if let Some(reply) = self.control.handle_key(key) {
            if self.control.state() != before {
                self.mixed = self.control.state() == State::Mixed;
            }
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        // From mixed, Enter checks everything first.
        self.checked = self.mixed || !self.checked;
        self.mixed = false;
        self.control.result = if self.checked { "Labels included" } else { "Labels left out" };
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        self.control.view(
            ui,
            &[Hint { key: "ent", action: "check" }],
            ui.checkbox(
                "Include labels",
                CheckboxOptions { checked: self.checked, mixed: self.mixed, disabled: self.control.disabled() },
            ),
        );
    }
}
