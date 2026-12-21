//! Slider: a value between two ends. Z and C step it, Fine steps by one.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{text_width, Align, Hint, Key, Role, SliderOptions, Space, Ui};

pub static INFO: Info = Info {
    name: "Slider",
    category: Category::Fields,
    kind: Kind::Component,
    api: &["ui.slider"],
    terms: &["range", "volume", "value"],
    use_case: "A value between two ends, such as volume.",
    keys: "C raises it from 70% to 80%.",
    result: "The same key adds one point in Fine and nothing in Disabled.",
};

states!(State: Normal, Fine, Disabled);

pub struct Slider {
    control: Control<State>,
    value: i32,
}

impl Default for Slider {
    fn default() -> Self {
        Slider { control: Control::default(), value: 70 }
    }
}

impl Demo for Slider {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        let amount = if self.control.state() == State::Fine { 1 } else { 10 };
        self.value = control::adjust(self.value, amount, 0, 100, key);
        self.control.result = if self.value == 0 || self.value == 100 { "At the end" } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let disabled = self.control.disabled();
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "-/+" }],
            ui.column().fill_width().gap(Space::Medium).disabled(disabled).children([
                ui.text("Volume").color(Role::Name),
                ui.row().gap(Space::Medium).alignment(Align::Center).children([
                    ui.slider(self.value as u8, SliderOptions { disabled }),
                    // As wide as the widest value, so the track keeps its length.
                    ui.textf(format_args!("{}%", self.value)).width(text_width("100%")).color(Role::Name),
                ]),
            ]),
        );
    }
}
