//! Time field: hours and minutes that wrap around midnight in both directions.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Align, Font, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Time Field",
    category: Category::Fields,
    kind: Kind::Recipe,
    api: &[],
    terms: &["clock", "alarm", "hours", "minutes"],
    use_case: "Set a time of day, such as an alarm.",
    keys: "C passes 23:59 to 00:00.",
    result: "It wraps at midnight both ways and says so.",
};

const DAY: i32 = 24 * 60;

states!(State: Normal, Hours, Disabled);

pub struct TimeField {
    control: Control<State>,
    minutes: i32,
}

impl Default for TimeField {
    fn default() -> Self {
        TimeField { control: Control::default(), minutes: 23 * 60 + 58 }
    }
}

impl Demo for TimeField {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let step = control::step(key);
        if step == 0 || self.control.refused() {
            return Reply::Stay;
        }
        let next = self.minutes + step * if self.control.state() == State::Hours { 60 } else { 1 };
        self.control.result = if !(0..DAY).contains(&next) { "Crossed Midnight" } else { "" }.into();
        self.minutes = next.rem_euclid(DAY);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        self.control.view(
            ui,
            &[Hint { key: "Z/C", action: "-/+" }],
            ui.column().alignment(Align::Center).gap(Space::Medium).disabled(self.control.disabled()).children([
                ui.textf(format_args!("{:02}:{:02}", self.minutes / 60, self.minutes % 60))
                    .font(Font::Clock)
                    .color(Role::Name),
                ui.text("Alarm"),
            ]),
        );
    }
}
