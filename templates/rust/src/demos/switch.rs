//! Switch: turns a setting on or off at once, with the value in words too.

use crate::control::{states, Control};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Hint, Key, SwitchOptions, Ui};

pub static INFO: Info = Info {
    name: "Switch",
    category: Category::Actions,
    terms: &["toggle switch", "on off", "setting"],
    use_case: "A setting that applies at once, such as Mute in Quick Controls.",
    keys: "Enter switches. F/X: Normal, Compact and Disabled.",
    result: "The word on or off repeats the position, even in Compact.",
};

states!(State: Normal, Compact, Disabled);

#[derive(Default)]
pub struct Switch {
    control: Control<State>,
    on: bool,
}

impl Demo for Switch {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        self.on = !self.on;
        self.control.result = if self.on { "Sound muted" } else { "Sound on" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        self.control.view(
            ui,
            &[Hint { key: "ent", action: "switch" }],
            ui.toggle_switch(
                self.on,
                SwitchOptions {
                    label: if self.control.state() == State::Compact { "" } else { "Mute sound" },
                    disabled: self.control.disabled(),
                },
            ),
        );
    }
}
