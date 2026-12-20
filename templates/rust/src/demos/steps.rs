//! Steps: where you are in a sequence, and what blocks the next step.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Steps",
    category: Category::Navigation,
    file: "steps",
    terms: &["progress", "wizard", "setup", "stepper"],
    use_case: "A sequence such as setup: done, current and still to come.",
    keys: "Z/C moves between steps. F/X: Normal, Error and Disabled.",
    result: "An error stops you moving past it until it is fixed.",
};

const STATES: [&str; 3] = ["Normal", "Error", "Disabled"];
const NAMES: [&str; 3] = ["Account", "Network", "Done"];

#[derive(Default)]
pub struct Steps {
    state: usize,
    current: usize,
    result: &'static str,
}

impl Demo for Steps {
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
            self.current = self.current.min(1);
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
        if step > 0 && self.state == 1 && self.current == 1 {
            self.result = "Fix Network first";
            return Reply::Stay;
        }
        self.current = (self.current as i32 + step).clamp(0, NAMES.len() as i32 - 1) as usize;
        self.result = "";
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, name) in NAMES.iter().enumerate() {
            let x = 30 + index as i32 * 96;
            let failed = self.state == 1 && index == 1;
            let reached = index <= self.current;
            let color = if failed {
                theme.highlight
            } else if reached && self.state != 2 {
                theme.main
            } else {
                theme.tile
            };
            canvas.fill(Rect::new(x, 60, 16, 16), color);
            if index + 1 < NAMES.len() {
                canvas.fill(Rect::new(x + 20, 67, 72, 2), if index < self.current { theme.main } else { theme.tile });
            }
            canvas.text(x - 4, 86, name, if index == self.current { theme.name } else { theme.text });
        }
        let hints = [Hint { key: "z/c", action: "step" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Steps", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
