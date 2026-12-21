//! Button: an action on Enter, a pressed state that stays, and a busy state that ignores repeats.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, ButtonOptions, Hint, Key, Ui};

pub static INFO: Info = Info {
    name: "Button",
    category: Category::Actions,
    kind: Kind::Component,
    api: &["ui.button"],
    terms: &["Toggle", "pressed", "busy", "action"],
    use_case: "One action, such as Save. A toggle keeps its pressed state.",
    keys: "Enter acts.",
    result: "Busy ignores a second Enter, so only one save runs.",
};

states!(State: Normal, Toggle, Busy, Disabled);

#[derive(Default)]
pub struct Button {
    control: Control<State>,
    saves: u32,
    pinned: bool,
}

impl Demo for Button {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        match self.control.state() {
            State::Normal => {
                self.saves += 1;
                let times = if self.saves == 1 { "time" } else { "times" };
                self.control.result = format!("Saved {} {times}", self.saves).into();
            }
            State::Toggle => {
                self.pinned = !self.pinned;
                self.control.result = if self.pinned { "Pinned" } else { "Unpinned" }.into();
            }
            State::Busy => self.control.result = "Busy: Enter ignored, one save runs".into(),
            State::Disabled => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let state = self.control.state();
        let label = match state {
            State::Toggle => "Pin track",
            State::Busy => "Saving...",
            _ => "Save draft",
        };
        let options = ButtonOptions {
            // A toggle is filled while it is pressed.
            primary: state != State::Toggle || self.pinned,
            disabled: state == State::Busy || state == State::Disabled,
        };
        self.control.view(ui, &[Hint { key: "ent", action: "act" }], ui.button(label, options));
    }
}
