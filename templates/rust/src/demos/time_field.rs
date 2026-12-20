//! Time field: hours and minutes that wrap around midnight in both directions.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, width_in, Canvas, Context, Font, Hint, Key};

static INFO: Info = Info {
    name: "Time field",
    category: Category::Fields,
    file: "time_field",
    terms: &["clock", "alarm", "hours", "minutes"],
    use_case: "A time of day, such as an alarm.",
    keys: "C passes 23:59 to 00:00. F/X: Normal, Hours and Disabled.",
    result: "It wraps at midnight both ways and says so.",
};

const STATES: [&str; 3] = ["Normal", "Hours", "Disabled"];
const DAY: i32 = 24 * 60;

pub struct TimeField {
    state: usize,
    minutes: i32,
    result: &'static str,
}

impl Default for TimeField {
    fn default() -> Self {
        TimeField { state: 0, minutes: 23 * 60 + 58, result: "" }
    }
}

impl Demo for TimeField {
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
        let next = self.minutes + step * if self.state == 1 { 60 } else { 1 };
        self.result = if (0..DAY).contains(&next) { "" } else { "Crossed midnight" };
        self.minutes = next.rem_euclid(DAY);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let text = format!("{:02}:{:02}", self.minutes / 60, self.minutes % 60);
        let color = if self.state == 2 { theme.wallpaper } else { theme.name };
        canvas.text_in(Font::Clock, 160 - width_in(Font::Clock, &text) / 2, 64, &text, color);
        canvas.text(108, 100, "Alarm", theme.text);
        let hints = [Hint { key: "z/c", action: "-/+" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Time field", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
