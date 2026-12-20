//! Virtual list: a thousand rows, of which only the visible ones are drawn.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Font, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Virtual list",
    category: Category::Data,
    file: "virtual_list",
    terms: &["long list", "lazy", "thousand rows", "performance"],
    use_case: "A very long list, such as a log, drawn only where it shows.",
    keys: "Z/C moves a row. F/X: Normal, Jump 100 and Disabled.",
    result: "Four rows are drawn at any position, from the first to 1000.",
};

const STATES: [&str; 3] = ["Normal", "Jump 100", "Disabled"];
const TOTAL: i32 = 1000;
const ROWS: i32 = 4;

#[derive(Default)]
pub struct VirtualList {
    state: usize,
    selected: i32,
    result: &'static str,
}

impl Demo for VirtualList {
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
        let amount = if self.state == 1 { 100 } else { 1 };
        self.selected = control::adjust(self.selected, amount, 0, TOTAL - 1, key);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let first = (self.selected - ROWS + 1).max(0);
        // Only these few rows exist on screen; the others are never drawn or stored.
        for row in first..first + ROWS {
            let rect = Rect::new(4, 44 + (row - first) * 20, 312, 20);
            let label = format!("event {:04}", row + 1);
            canvas.list_item(rect, None, &label, row == self.selected && self.state != 2);
        }
        let drew = format!("drew {ROWS} of {TOTAL} rows");
        canvas.text_in(Font::Small, ui::LEFT, 126, &drew, theme.text);
        let hints = [Hint { key: "z/c", action: "row" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Virtual list", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
