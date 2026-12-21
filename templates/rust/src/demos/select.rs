//! Select: a closed field that opens a list. Esc cancels a change not yet saved.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Align, Hint, Key, Role, SelectOptions, Space, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Select",
    category: Category::Fields,
    kind: Kind::Component,
    api: &["ui.select", "TabsState"],
    terms: &["dropdown", "combo box", "picker", "list box"],
    use_case: "One of many choices, such as a theme.",
    keys: "Enter opens, F/X moves, Enter saves. Esc cancels while open.",
    result: "Cancelling keeps the saved choice. Esc leaves only when closed.",
};

const LONG: [&str; 2] = ["Default", "Orange"];
const SHORT: [&str; 2] = ["Def", "Org"];

states!(State: Normal, ShortNames, Disabled);

pub struct Select {
    control: Control<State>,
    saved: usize,
    open: bool,
    /// The choice in the open list, not yet saved.
    choice: TabsState,
}

impl Default for Select {
    fn default() -> Self {
        Select {
            control: Control::default(),
            saved: 0,
            open: false,
            choice: TabsState { vertical: true, ..TabsState::new() },
        }
    }
}

impl Select {
    /// While open, F/X move, Enter saves and Esc cancels; Esc doesn't leave.
    fn handle_open(&mut self, key: &Key) {
        if key.is(key::ESC) {
            self.open = false;
            self.control.result = "Cancelled".into();
        } else if key.is(key::ENTER) {
            self.saved = self.choice.selected as usize;
            self.open = false;
            self.control.result = "Saved".into();
        } else {
            self.choice.handle_key(key, LONG.len());
        }
    }
}

impl Demo for Select {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if self.open {
            self.handle_open(key);
            return Reply::Stay;
        }
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        self.choice.selected = self.saved as u32;
        self.open = true;
        self.control.result = "".into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let disabled = self.control.disabled();
        let hints: &[Hint] = if self.open {
            &[
                Hint { key: "f/x", action: "move" },
                Hint { key: "ent", action: "save" },
                Hint { key: "esc", action: "cancel" },
            ]
        } else {
            &[Hint { key: "ent", action: "open" }]
        };
        let names = if self.control.state() == State::ShortNames { SHORT } else { LONG };
        let options = SelectOptions { open: self.open.then_some(&self.choice), disabled };
        self.control.view(
            ui,
            hints,
            ui.row()
                .gap(Space::Large)
                .alignment(Align::Center)
                .disabled(disabled)
                .children([ui.text("Theme").color(Role::Name), ui.select(&names, self.saved, options)]),
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn f_and_x_move_an_open_choice_and_esc_closes_it_with_the_saved_one_kept() {
        let mut select = Select::default();
        let enter = Key::named(key::ENTER);
        select.handle_key(&enter);
        select.handle_key(&Key::typed('x'));
        assert_eq!(select.choice.selected, 1);
        assert_eq!(select.handle_key(&Key::named(key::ESC)), Reply::Stay);
        assert!(!select.open);
        assert_eq!(select.saved, 0);
        select.handle_key(&enter);
        select.handle_key(&Key::typed('x'));
        select.handle_key(&enter);
        assert_eq!(select.saved, 1);
    }
}
