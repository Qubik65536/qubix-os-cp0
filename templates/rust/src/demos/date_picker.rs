//! Date picker: a day that Z and C move, across months and years.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, text_width, width_in, Canvas, Context, Date, Font, Hint, Key};

static INFO: Info = Info {
    name: "Date picker",
    category: Category::Fields,
    file: "date_picker",
    terms: &["calendar", "day", "Date"],
    use_case: "A day, such as for an event.",
    keys: "Z/C moves a day. F/X: Normal, Week and Disabled.",
    result: "Crossing the end of a month says so. Dec 31 leads to Jan 1.",
};

const STATES: [&str; 3] = ["Normal", "Week", "Disabled"];

pub struct DatePicker {
    state: usize,
    /// Dec 18, 2026, as days since 1970.
    days: i32,
    result: &'static str,
}

impl Default for DatePicker {
    fn default() -> Self {
        DatePicker { state: 0, days: 20805, result: "" }
    }
}

impl DatePicker {
    fn date(&self) -> Date {
        Date::from_days(self.days.max(0) as u32)
    }
}

impl Demo for DatePicker {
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
        if control::change_state(&mut self.state, STATES.len(), key) {
            self.result = "";
            return Reply::Stay;
        }
        let step = control::step(key);
        if step == 0 {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        let before = self.date();
        // Dates start at Jan 1, 1970.
        self.days = (self.days + step * if self.state == 1 { 7 } else { 1 }).max(0);
        self.result = if self.date().month != before.month { "A new month" } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let date = self.date();
        let text = date.print();
        let color = if self.state == 2 { theme.wallpaper } else { theme.name };
        // The clock font has digits only; a date has letters.
        canvas.text_in(Font::Mono, 160 - width_in(Font::Mono, &text) / 2, 70, &text, color);
        canvas.text(160 - text_width(date.weekday()) / 2, 96, date.weekday(), theme.text);
        let hints = [Hint { key: "z/c", action: "day" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Date picker", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
