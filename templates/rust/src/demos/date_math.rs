//! Date math: days since 1970 to a date and its weekday.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Date, Font, Hint, Key};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Date math",
    category: Category::Runtime,
    file: "date_math",
    terms: &["Date", "fromDays", "weekday", "print", "calendar"],
    use_case: "Dates are written Dec 18, 2026 everywhere. The kit does the calendar.",
    keys: "Z/C moves a day. F/X moves 365 days.",
    result: "Feb 29 appears in leap years only. The weekday follows.",
};

pub struct DateMath {
    days: u32,
}

impl Default for DateMath {
    fn default() -> Self {
        // Dec 18, 2026, as days since Jan 1, 1970.
        DateMath { days: 20805 }
    }
}

impl Demo for DateMath {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match ui::direction(key) {
            Some(Direction::Left) => self.days = self.days.saturating_sub(1),
            Some(Direction::Right) => self.days += 1,
            Some(Direction::Up) => self.days += 365,
            Some(Direction::Down) => self.days = self.days.saturating_sub(365),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let date = Date::from_days(self.days);
        // The clock font has digits only; a date has letters.
        canvas.text_in(Font::Mono, ui::LEFT, 40, &date.print(), theme.name);
        canvas.text(ui::LEFT, 70, date.weekday(), theme.highlight);
        canvas.text(ui::LEFT, 92, &format!("day {} since Jan 1, 1970", self.days), theme.text);
        canvas.text(ui::LEFT, 110, &format!("{:04}-{:02}-{:02}", date.year, date.month, date.day), theme.text);
        canvas.title_bar("date math");
        let hints = [
            Hint { key: "z/c", action: "day" },
            Hint { key: "f/x", action: "year" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
