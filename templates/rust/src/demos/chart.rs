//! Chart: values over time, with a cursor that reads one exactly.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Font, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Chart",
    category: Category::Data,
    file: "chart",
    terms: &["graph", "bars", "line", "history", "signal"],
    use_case: "A history of values, such as Wi-Fi signal.",
    keys: "Z/C moves the cursor. F/X: Normal, Line and Disabled.",
    result: "The selected sample gives its exact value beside the chart.",
};

const STATES: [&str; 3] = ["Normal", "Line", "Disabled"];
const SAMPLES: [i32; 8] = [-62, -58, -71, -55, -49, -60, -52, -47];

pub struct Chart {
    state: usize,
    cursor: usize,
    result: &'static str,
}

impl Default for Chart {
    fn default() -> Self {
        Chart { state: 0, cursor: SAMPLES.len() - 1, result: "" }
    }
}

impl Demo for Chart {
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
        self.cursor = control::cycle(self.cursor, SAMPLES.len(), key);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let bottom = 118;
        for (index, sample) in SAMPLES.iter().enumerate() {
            // -80 dBm at the bottom, -40 dBm at the top.
            let height = (sample + 80) * 64 / 40;
            let x = 20 + index as i32 * 26;
            let color = if index == self.cursor && self.state != 2 { theme.highlight } else { theme.main };
            if self.state == 1 {
                canvas.fill(Rect::new(x + 6, bottom - height - 2, 5, 5), color);
            } else {
                canvas.fill(Rect::new(x, bottom - height, 18, height), color);
            }
        }
        canvas.fill(Rect::new(16, bottom, 214, 1), theme.wallpaper);
        canvas.text(238, 60, &format!("{} dBm", SAMPLES[self.cursor]), theme.name);
        canvas.text_in(Font::Small, 238, 78, "signal", theme.text);
        let hints = [Hint { key: "z/c", action: "sample" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Chart", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
