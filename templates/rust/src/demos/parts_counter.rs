//! Parts counter: a small app. Count three kinds of parts and reset with a confirmation.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Parts counter",
    category: Category::Recipes,
    file: "parts_counter",
    terms: &["counter", "confirm", "list", "inventory"],
    use_case: "A list, values that change in place, and a question before losing data.",
    keys: "F/X picks a part, Z/C counts. Backspace asks to reset; Esc cancels.",
    result: "Cancelling keeps every count. The total follows each change.",
};

const PARTS: [&str; 3] = ["Screws", "Washers", "Nuts"];

pub struct PartsCounter {
    counts: [u32; 3],
    selected: usize,
    confirming: bool,
}

impl Default for PartsCounter {
    fn default() -> Self {
        PartsCounter { counts: [4, 2, 1], selected: 0, confirming: false }
    }
}

impl Demo for PartsCounter {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if self.confirming {
            if key.is(key::ENTER) {
                self.counts = [0; 3];
            }
            if key.is(key::ENTER) || key.is(key::ESC) {
                self.confirming = false;
            }
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::BACKSPACE) {
            self.confirming = true;
        }
        let count = &mut self.counts[self.selected];
        match ui::direction(key) {
            Some(Direction::Up) => self.selected = (self.selected + PARTS.len() - 1) % PARTS.len(),
            Some(Direction::Down) => self.selected = (self.selected + 1) % PARTS.len(),
            Some(Direction::Left) => *count = count.saturating_sub(1),
            Some(Direction::Right) => *count = (*count + 1).min(999),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, (name, count)) in PARTS.iter().zip(self.counts).enumerate() {
            let rect = Rect::new(4, 22 + index as i32 * 26, 312, 26);
            let chosen = index == self.selected;
            canvas.list_item(rect, None, name, chosen);
            let color = if chosen && theme.selected_fill { theme.text_on_main } else { theme.name };
            canvas.text_right(304, rect.y + 9, &count.to_string(), color);
        }
        let total: u32 = self.counts.iter().sum();
        canvas.text(ui::LEFT, 110, &format!("{total} parts in total"), theme.text);
        if self.confirming {
            let question = Rect::new(40, 40, 240, 60);
            canvas.fill(question, theme.tile);
            canvas.stroke(question, 1, theme.highlight);
            canvas.text(56, 56, "Reset all counts?", theme.name);
            canvas.text(56, 76, "Enter resets. Esc keeps.", theme.text);
        }
        canvas.title_bar("parts");
        if self.confirming {
            canvas.hint_bar(&[Hint { key: "ent", action: "reset" }, Hint { key: "esc", action: "keep" }], 0, 0);
        } else {
            let hints = [
                Hint { key: "f/x", action: "part" },
                Hint { key: "z/c", action: "-/+" },
                Hint { key: "bksp", action: "reset" },
            ];
            canvas.hint_bar(&hints, 0, 0);
        }
    }
}
