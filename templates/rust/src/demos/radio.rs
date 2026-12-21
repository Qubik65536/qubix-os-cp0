//! Radio: exactly one of a few choices. A new choice clears the old one.

use crate::control::{guide_picks_states, states, Control, DISABLED_RESULT};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Hint, Key, RadioOptions, Space, TabsEvent, TabsState, Ui};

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
    /// The kit's state moves the choice with F/X, and refuses while it is disabled.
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
        self.chosen.disabled = self.control.disabled();
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        match self.chosen.handle_key(key, self.count()) {
            Some(TabsEvent::Select(index)) => self.control.result = UNITS[index].into(),
            Some(TabsEvent::Disabled) => self.control.result = DISABLED_RESULT.into(),
            None => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let choices = ui.column().gap(Space::Medium);
        for (index, unit) in UNITS[..self.count()].iter().enumerate() {
            let chosen = index == self.chosen.selected as usize;
            choices.child(ui.radio(unit, RadioOptions { chosen, disabled: self.chosen.disabled }));
        }
        self.control.view(ui, &[Hint { key: "f/x", action: "choose" }], choices);
    }
}
