//! Slider: a value between two ends. Z and C step it, Fine steps by one.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Slider",
    category: Category::Fields,
    file: "slider",
    terms: &["range", "volume", "value"],
    use_case: "A value between two ends, such as volume.",
    keys: "C raises it from 70% to 80%. F/X: Normal, Fine and Disabled.",
    result: "The same key adds one point in Fine and nothing in Disabled.",
};

const STATES: [&str; 3] = ["Normal", "Fine", "Disabled"];

pub struct Slider {
    state: usize,
    value: i32,
    result: &'static str,
}

impl Default for Slider {
    fn default() -> Self {
        Slider { state: 0, value: 70, result: "" }
    }
}

impl Demo for Slider {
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
        if control::step(key) == 0 {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.value = control::adjust(self.value, if self.state == 1 { 1 } else { 10 }, 0, 100, key);
        self.result = if self.value == 0 || self.value == 100 { "At the end" } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let muted = self.state == 2;
        canvas.text(40, 60, "Volume", if muted { theme.wallpaper } else { theme.name });
        canvas.fill(Rect::new(40, 82, 200, 4), theme.tile);
        canvas.fill(Rect::new(40, 82, self.value * 2, 4), if muted { theme.wallpaper } else { theme.main });
        canvas.fill(Rect::new(36 + self.value * 2, 76, 8, 16), if muted { theme.wallpaper } else { theme.highlight });
        canvas.text(256, 79, &format!("{}%", self.value), theme.name);
        let hints = [Hint { key: "z/c", action: "-/+" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Slider", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
