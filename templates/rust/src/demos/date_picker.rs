//! Date picker: a day that Z and C move, across months and years.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Align, Date, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Date Picker",
    category: Category::Fields,
    kind: Kind::Recipe,
    api: &["Date.fromDays"],
    terms: &["calendar", "day", "Date"],
    use_case: "Pick a day, such as for an event.",
    keys: "Z/C moves a day.",
    result: "Crossing the end of a month says so. Dec 31 leads to Jan 1.",
};

states!(State: Normal, Week, Disabled);

pub struct DatePicker {
    control: Control<State>,
    /// Dec 18, 2026, as days since Jan 1, 1970, where dates start.
    days: i32,
}

impl Default for DatePicker {
    fn default() -> Self {
        DatePicker { control: Control::default(), days: 20805 }
    }
}

impl Demo for DatePicker {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let step = control::step(key);
        if step == 0 || self.control.refused() {
            return Reply::Stay;
        }
        let before = Date::from_days(self.days as u32);
        self.days = (self.days + step * if self.control.state() == State::Week { 7 } else { 1 }).max(0);
        let month_changed = Date::from_days(self.days as u32).month != before.month;
        self.control.result = if month_changed { "A New Month" } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let date = Date::from_days(self.days as u32);
        // In the system font: the clock font has digits only, and a date has letters.
        self.control.view(
            ui,
            &[Hint { key: "Z/C", action: "Day" }],
            ui.column()
                .alignment(Align::Center)
                .gap(Space::Medium)
                .disabled(self.control.disabled())
                .children([ui.text(&date.print()).color(Role::Name), ui.text(date.weekday())]),
        );
    }
}
