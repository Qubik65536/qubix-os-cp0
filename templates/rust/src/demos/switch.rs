//! Switch: turns a setting on or off at once, with the value in words too.

use crate::control::{guide_picks_states, states, Control, DISABLED_RESULT};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{FieldOutcome, Key, SwitchOptions, ToggleState, Ui};

pub static INFO: Info = Info {
    name: "Switch",
    category: Category::Actions,
    kind: Kind::Component,
    api: &["ui.toggleSwitch", "SwitchState"],
    terms: &["on off", "setting"],
    use_case: "A setting that applies at once, such as Mute in Quick Controls.",
    keys: "Enter switches.",
    result: "The word on or off repeats the position, even in Compact.",
};

states!(State: Normal, Compact, Disabled);

pub struct Switch {
    control: Control<State>,
    /// The kit's state turns it over once for each press and gives the hint.
    mute: ToggleState,
}

impl Default for Switch {
    fn default() -> Self {
        let keys = ToggleState::DEFAULT_KEYS.relabel((), "switch");
        Switch { control: Control::default(), mute: ToggleState { keys, ..ToggleState::new(false) } }
    }
}

impl Demo for Switch {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.mute.disabled = self.control.disabled();
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        match self.mute.handle_key(key) {
            FieldOutcome::Ignored => {}
            FieldOutcome::Used => self.control.result = DISABLED_RESULT.into(),
            FieldOutcome::Changed => {
                self.control.result = if self.mute.value { "Sound muted" } else { "Sound on" }.into()
            }
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.add_hints(&self.mute.hints());
        self.control.view(
            ui,
            &[],
            ui.toggle_switch(
                self.mute.value,
                SwitchOptions {
                    label: if self.control.state() == State::Compact { "" } else { "Mute sound" },
                    disabled: self.mute.disabled,
                },
            ),
        );
    }
}
