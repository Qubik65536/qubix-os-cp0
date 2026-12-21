//! Date math: days since 1970 to a date and its weekday.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Date, Hint, Key, Nav, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Date math",
    category: Category::Runtime,
    kind: Kind::Helper,
    api: &["Date", "Date.fromDays"],
    terms: &["weekday", "print", "calendar"],
    use_case: "Dates are written Dec 18, 2026 everywhere. The kit does the calendar.",
    keys: "Z/C moves a day. F/X moves 365 days.",
    result: "Feb 29 appears in leap years only. The weekday follows.",
};

pub struct DateMath {
    /// Dec 18, 2026, as days since Jan 1, 1970.
    days: u32,
}

impl Default for DateMath {
    fn default() -> Self {
        DateMath { days: 20805 }
    }
}

impl Demo for DateMath {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match nav(key) {
            Some(Nav::Left) => self.days = self.days.saturating_sub(1),
            Some(Nav::Right) => self.days += 1,
            Some(Nav::Up) => self.days += 365,
            Some(Nav::Down) => self.days = self.days.saturating_sub(365),
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "z/c", action: "day" },
            Hint { key: "f/x", action: "year" },
            Hint { key: "esc", action: "back" },
        ]);
        let date = Date::from_days(self.days);
        // The clock font has digits only; a date has letters.
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children(
            [
                ui.column().gap(Space::Medium).children([
                    ui.text(&date.print()).color(Role::Name),
                    ui.text(date.weekday()).color(Role::Highlight),
                ]),
                ui.column().gap(Space::Small).children([
                    ui.textf(format_args!("day {} since Jan 1, 1970", self.days)),
                    ui.textf(format_args!("{:04}-{:02}-{:02}", date.year, date.month, date.day)),
                ]),
            ],
        ));
    }
}
