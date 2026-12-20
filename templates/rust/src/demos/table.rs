//! Table: rows and aligned columns, sortable without losing alignment.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Table",
    category: Category::Data,
    file: "table",
    terms: &["columns", "grid", "sort", "levels"],
    use_case: "Rows with several values each, such as track levels.",
    keys: "Z/C selects a row. F/X: Normal, By peak and Disabled.",
    result: "Numbers align on the right in both orders.",
};

const STATES: [&str; 3] = ["Normal", "By peak", "Disabled"];
/// Each track with its peak and average level.
const BY_NAME: [(&str, i32, i32); 3] = [("Bass", -8, -18), ("Drum", -4, -12), ("Lead", -6, -15)];
const BY_PEAK: [(&str, i32, i32); 3] = [BY_NAME[1], BY_NAME[2], BY_NAME[0]];

#[derive(Default)]
pub struct Table {
    state: usize,
    selected: usize,
    result: &'static str,
}

impl Demo for Table {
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
        self.selected = control::cycle(self.selected, BY_NAME.len(), key);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text(12, 48, "Track", theme.text);
        canvas.text_right(210, 48, "Peak", theme.text);
        canvas.text_right(300, 48, "Average", theme.text);
        let rows = if self.state == 1 { &BY_PEAK } else { &BY_NAME };
        for (index, (track, peak, average)) in rows.iter().enumerate() {
            let rect = Rect::new(4, 62 + index as i32 * 20, 312, 20);
            let chosen = index == self.selected && self.state != 2;
            canvas.list_item(rect, None, track, chosen);
            let color = if chosen && theme.selected_fill { theme.text_on_main } else { theme.name };
            canvas.text_right(210, rect.y + 6, &peak.to_string(), color);
            canvas.text_right(300, rect.y + 6, &average.to_string(), color);
        }
        let hints = [Hint { key: "z/c", action: "row" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Table", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
