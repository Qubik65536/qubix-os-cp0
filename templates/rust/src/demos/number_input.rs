//! Number input: a whole number within limits, changed with Z and C.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};

static INFO: Info = Info {
    name: "Number input",
    category: Category::Fields,
    file: "number_input",
    terms: &["stepper", "quantity", "spin box", "count"],
    use_case: "A small quantity, such as the number of copies.",
    keys: "Z/C changes it. F/X: Normal, Step 5 and Disabled.",
    result: "It never leaves 1 to 99, and says so at either end.",
};

const STATES: [&str; 3] = ["Normal", "Step 5", "Disabled"];

pub struct NumberInput {
    state: usize,
    value: i32,
    result: &'static str,
}

impl Default for NumberInput {
    fn default() -> Self {
        NumberInput { state: 0, value: 1, result: "" }
    }
}

impl Demo for NumberInput {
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
        let before = self.value;
        self.value = control::adjust(self.value, if self.state == 1 { 5 } else { 1 }, 1, 99, key);
        self.result = if self.value == before { "Stays within 1 to 99" } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text(60, 76, "Copies", theme.name);
        control::label_box(canvas, theme, 70, 60, &format!("- {} +", self.value), false, self.state == 2);
        let hints = [Hint { key: "z/c", action: "-/+" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Number input", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
