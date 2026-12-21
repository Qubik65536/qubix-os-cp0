//! Checkbox: marks an item for inclusion. Mixed means only some of a group are on.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, CheckboxOptions, Hint, Key, Ui};

pub static INFO: Info = Info {
    name: "Checkbox",
    category: Category::Actions,
    kind: Kind::Component,
    api: &["ui.checkbox"],
    terms: &["tick", "mixed", "indeterminate", "include"],
    use_case: "Choose items to include, such as rows to copy.",
    keys: "Enter checks or clears.",
    result: "From Mixed, Enter checks all. A switch changes a setting at once.",
};

states!(State: Normal, Mixed, Disabled);

#[derive(Default)]
pub struct Checkbox {
    control: Control<State>,
    checked: bool,
    /// Only the Mixed state starts with some of the group on.
    mixed: bool,
}

impl Demo for Checkbox {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.mixed = self.control.state() == State::Mixed;
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        // From mixed, Enter checks everything first.
        self.checked = self.mixed || !self.checked;
        self.mixed = false;
        self.control.result = if self.checked { "Labels included" } else { "Labels left out" }.into();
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
