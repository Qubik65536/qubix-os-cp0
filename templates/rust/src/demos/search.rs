//! Search: an inventory you narrow by typing, with counts and an empty state.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Search",
    category: Category::Recipes,
    file: "search",
    terms: &["filter", "inventory", "stock", "find"],
    use_case: "Text entry, a list and an empty state together: find a part in stock.",
    keys: "Type m3, then lora, then zz. Fn+F/X moves through matches.",
    result: "Counts stay aligned on the right. No match says so in plain words.",
};

/// Each part and how many are in stock.
const ITEMS: [(&str, u32); 6] =
    [("M3 screw", 120), ("M3 nut", 80), ("M3 washer", 64), ("LoRa antenna", 2), ("USB-C cable", 3), ("SD card", 5)];
const ROWS: usize = 4;
const MAX_QUERY: usize = 20;

#[derive(Default)]
pub struct Search {
    query: String,
    selected: usize,
}

impl Search {
    fn matches(&self) -> Vec<(&'static str, u32)> {
        let query = self.query.to_ascii_lowercase();
        ITEMS.iter().copied().filter(|(name, _)| name.to_ascii_lowercase().contains(&query)).collect()
    }
}

impl Demo for Search {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        let found = self.matches().len();
        if let Some(character) = key.character() {
            if self.query.len() < MAX_QUERY && !key.ctrl {
                self.query.push(character);
                self.selected = 0;
            }
            return Reply::Stay;
        }
        match key.named {
            key::ESC => return Reply::Leave,
            key::SPACE if self.query.len() < MAX_QUERY => {
                self.query.push(' ');
                self.selected = 0;
            }
            key::BACKSPACE => {
                self.query.pop();
                self.selected = 0;
            }
            key::UP => self.selected = self.selected.saturating_sub(1),
            key::DOWN if self.selected + 1 < found => self.selected += 1,
            _ => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text_field(Rect::new(4, 22, 312, 23), "~$", &self.query);
        let found = self.matches();
        let first = (self.selected + 1).saturating_sub(ROWS);
        for (position, (name, count)) in found.iter().enumerate().skip(first).take(ROWS) {
            let rect = Rect::new(4, 48 + (position - first) as i32 * 26, 312, 26);
            let chosen = position == self.selected;
            canvas.list_item(rect, None, name, chosen);
            let color = if chosen && theme.selected_fill { theme.text_on_main } else { theme.name };
            canvas.text_right(304, rect.y + 9, &count.to_string(), color);
        }
        if found.is_empty() {
            canvas.text(12, 58, "nothing in stock by that name", theme.text);
        }
        canvas.title_bar("stock");
        let hints = [
            Hint { key: "fn+f/x", action: "move" },
            Hint { key: "bksp", action: "delete" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
