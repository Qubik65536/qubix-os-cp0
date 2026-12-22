//! Alert: a notice that stays until dismissed, and says what to do next.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, AlertOptions, Hint, Key, Ui};

pub static INFO: Info = Info {
    name: "Alert",
    category: Category::Feedback,
    kind: Kind::Component,
    api: &["ui.alert"],
    terms: &["warning", "error", "notice"],
    use_case: "Something needs attention, such as a failed save.",
    keys: "Enter dismisses or shows it.",
    result: "The error says what to do to retry, not only what failed.",
};

states!(State: Normal, Error, Disabled);

pub struct Alert {
    control: Control<State>,
    shown: bool,
}

impl Default for Alert {
    fn default() -> Self {
        Alert { control: Control::default(), shown: true }
    }
}

impl Demo for Alert {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.shown = true;
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        self.shown = !self.shown;
        self.control.result = if self.shown { "" } else { "It's dismissed. Enter shows it again." }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let failed = self.control.state() == State::Error;
        let notice = if !self.shown {
            ui.box_()
        } else {
            let title = if failed { "Could Not Save" } else { "Storage Almost Full" };
            let message = if failed {
                "Free 2 MB, then press Enter to retry."
            } else {
                "12 MB are left. Old recordings use most."
            };
            ui.alert(title, message, AlertOptions { failed })
                .fill_width()
                .disabled(self.control.disabled())
                .child(ui.text("Enter dismisses it."))
        };
        self.control.view(ui, &[Hint { key: "Ent", action: "Dismiss" }], notice);
    }
}
