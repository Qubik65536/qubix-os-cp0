//! Parts counter: a small app. Count three kinds of parts and reset with a confirmation.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Hint, Key, ListItem, ListOptions, ListState, Nav, Space, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Parts counter",
    category: Category::Recipes,
    kind: Kind::Recipe,
    api: &["ui.list", "ListState", "ui.dialog"],
    terms: &["counter", "confirm", "inventory"],
    use_case: "A list, values that change in place, and a question before losing data.",
    keys: "F/X picks a part, Z/C counts. Backspace asks to reset; Esc cancels.",
    result: "Cancelling keeps every count. The total follows each change.",
};

const PARTS: [&str; 3] = ["Screws", "Washers", "Nuts"];
/// The question has one answer; Esc keeps the counts.
const RESET_FOCUS: TabsState = TabsState::new();

pub struct PartsCounter {
    counts: [u32; 3],
    list: ListState,
    confirming: bool,
}

impl Default for PartsCounter {
    fn default() -> Self {
        PartsCounter { counts: [4, 2, 1], list: ListState { wrap: true, ..ListState::new() }, confirming: false }
    }
}

impl Demo for PartsCounter {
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
        let count = &mut self.counts[self.list.selected as usize];
        match nav(key) {
            Some(Nav::Up | Nav::Down) => _ = self.list.handle_key(key, PARTS.len()),
            Some(Nav::Left) => *count = count.saturating_sub(1),
            Some(Nav::Right) => *count = (*count + 1).min(999),
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.title("parts");
        if self.confirming {
            ui.hints(&[Hint { key: "ent", action: "reset" }, Hint { key: "esc", action: "keep" }]);
        } else {
            ui.hints(&[
                Hint { key: "f/x", action: "part" },
                Hint { key: "z/c", action: "-/+" },
                Hint { key: "bksp", action: "reset" },
            ]);
        }
        let values = self.counts.map(|count| ui.print(format_args!("{count}")));
        let items = [0, 1, 2].map(|index| ListItem {
            label: PARTS[index],
            value: Some(values[index].as_str()),
            ..ListItem::default()
        });
        let total: u32 = self.counts.iter().sum();
        ui.add([
            ui.list(&self.list, &items, ListOptions::default()),
            ui.textf(format_args!("{total} parts in total")).padding(Space::Small),
        ]);
        if self.confirming {
            ui.dialog("Reset all counts?", &["Reset"], &RESET_FOCUS);
        }
    }
}
