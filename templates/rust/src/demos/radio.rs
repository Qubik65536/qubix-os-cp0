//! Radio: exactly one of a few choices. A new choice clears the old one.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Hint, Key, RadioOptions, Space, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Radio",
    category: Category::Fields,
    kind: Kind::Component,
    api: &["ui.radio", "TabsState"],
    terms: &["Choices", "option", "single choice", "radio button"],
    use_case: "One of a few choices, all visible, such as the angle unit.",
    keys: "F/X picks the one above or below.",
    result: "Exactly one is chosen. Fewer choices keep a valid one.",
};

const UNITS: [&str; 3] = ["Degrees", "Radians", "Gradians"];

states!(State: Normal, TwoChoices, Disabled);

pub struct Radio {
    control: Control<State>,
    chosen: TabsState,
}

impl Default for Radio {
    fn default() -> Self {
        Radio { control: Control::default(), chosen: TabsState { vertical: true, ..TabsState::new() } }
    }
}

impl Radio {
    fn count(&self) -> usize {
        if self.control.state() == State::TwoChoices {
            2
        } else {
            UNITS.len()
        }
    }
}

impl Demo for Radio {
    guide_picks_states!();

    fn state_changed(&mut self) {
        // Fewer choices keep a valid one.
        self.chosen.selected = self.chosen.selected.min(self.count() as u32 - 1);
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::row_step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.chosen.handle_key(key, self.count());
        self.control.result = UNITS[self.chosen.selected as usize].into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let choices = ui.column().gap(Space::Medium);
        for (index, unit) in UNITS[..self.count()].iter().enumerate() {
            let chosen = index == self.chosen.selected as usize;
            choices.child(ui.radio(unit, RadioOptions { chosen, disabled: self.control.disabled() }));
        }
        self.control.view(ui, &[Hint { key: "f/x", action: "choose" }], choices);
    }
}
