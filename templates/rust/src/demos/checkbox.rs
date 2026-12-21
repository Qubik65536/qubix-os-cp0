//! Checkbox: marks an item for inclusion. Mixed means only some of a group are on.

use crate::control::{guide_picks_states, states, Control, DISABLED_RESULT};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{CheckboxOptions, FieldOutcome, Key, ToggleState, Ui};

pub static INFO: Info = Info {
    name: "Checkbox",
    category: Category::Actions,
    kind: Kind::Component,
    api: &["ui.checkbox", "CheckboxState"],
    terms: &["tick", "mixed", "indeterminate", "include"],
    use_case: "Choose items to include, such as rows to copy.",
    keys: "Enter checks or clears.",
    result: "From Mixed, Enter checks all. A switch changes a setting at once.",
};

states!(State: Normal, Mixed, Disabled);

pub struct Checkbox {
    control: Control<State>,
    /// The kit's state turns it over once for each press and gives the hint.
    labels: ToggleState,
    /// Only the Mixed state starts with some of the group on.
    mixed: bool,
}

impl Default for Checkbox {
    fn default() -> Self {
        let keys = ToggleState::DEFAULT_KEYS.relabel((), "check");
        Checkbox { control: Control::default(), labels: ToggleState { keys, ..ToggleState::new(false) }, mixed: false }
    }
}

impl Demo for Checkbox {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.mixed = self.control.state() == State::Mixed;
        self.labels.disabled = self.control.disabled();
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        match self.labels.handle_key(key) {
            FieldOutcome::Ignored => {}
            FieldOutcome::Used => self.control.result = DISABLED_RESULT.into(),
            FieldOutcome::Changed => {
                // From mixed, Enter checks everything first.
                if self.mixed {
                    self.labels.value = true;
                }
                self.mixed = false;
                self.control.result = if self.labels.value { "Labels included" } else { "Labels left out" }.into();
            }
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.add_hints(&self.labels.hints());
        self.control.view(
            ui,
            &[],
            ui.checkbox(
                "Include labels",
                CheckboxOptions { checked: self.labels.value, mixed: self.mixed, disabled: self.labels.disabled },
            ),
        );
    }
}
