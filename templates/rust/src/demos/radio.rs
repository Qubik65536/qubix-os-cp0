//! Radio: exactly one of a few choices. A new choice clears the old one.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Radio",
    category: Category::Fields,
    file: "radio",
    terms: &["Choices", "option", "single choice", "radio button"],
    use_case: "One of a few choices, all visible, such as the angle unit.",
    keys: "Z/C picks the previous or next. F/X: Normal, Two choices and Disabled.",
    result: "Exactly one is chosen. Fewer choices keep a valid one.",
};

const STATES: [&str; 3] = ["Normal", "Two choices", "Disabled"];
const UNITS: [&str; 3] = ["Degrees", "Radians", "Gradians"];

#[derive(Default)]
pub struct Radio {
    state: usize,
    chosen: usize,
    result: &'static str,
}

impl Radio {
    fn count(&self) -> usize {
        if self.state == 1 {
            2
        } else {
            3
        }
    }
}

impl Demo for Radio {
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
            self.chosen = self.chosen.min(self.count() - 1);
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
        self.chosen = control::cycle(self.chosen, self.count(), key);
        self.result = UNITS[self.chosen];
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let muted = self.state == 2;
        for (index, unit) in UNITS[..self.count()].iter().enumerate() {
            let y = 54 + index as i32 * 22;
            canvas.stroke(Rect::new(80, y, 14, 14), 1, if muted { theme.wallpaper } else { theme.main });
            if index == self.chosen {
                canvas.fill(Rect::new(84, y + 4, 6, 6), if muted { theme.wallpaper } else { theme.highlight });
            }
            canvas.text(104, y + 3, unit, if muted { theme.wallpaper } else { theme.name });
        }
        let hints = [Hint { key: "z/c", action: "choose" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Radio", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
