//! Menu: the actions for one item. Z/C moves, Enter picks.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Menu",
    category: Category::Navigation,
    file: "menu",
    terms: &["actions", "context menu", "app menu"],
    use_case: "The actions for one item, such as a file.",
    keys: "Z/C moves, Enter picks. F/X: Normal, Compact and Disabled.",
    result: "The action applies to the item named beside the menu.",
};

const STATES: [&str; 3] = ["Normal", "Compact", "Disabled"];
const LONG: [&str; 3] = ["Open file", "Edit label", "Move file"];
const SHORT: [&str; 3] = ["View", "Edit", "Move"];

#[derive(Default)]
pub struct Menu {
    state: usize,
    focus: usize,
    result: String,
}

impl Menu {
    fn actions(&self) -> &'static [&'static str; 3] {
        if self.state == 1 {
            &SHORT
        } else {
            &LONG
        }
    }
}

impl Demo for Menu {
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
            self.result.clear();
            return Reply::Stay;
        }
        if !control::acts(key) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT.to_string();
            return Reply::Stay;
        }
        self.focus = control::cycle(self.focus, LONG.len(), key);
        self.result = if key.is(key::ENTER) { format!("Picked {}", self.actions()[self.focus]) } else { String::new() };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text(20, 52, "notes.txt", theme.name);
        for (index, action) in self.actions().iter().enumerate() {
            let rect = Rect::new(120, 48 + index as i32 * 24, 180, 24);
            canvas.list_item(rect, None, action, index == self.focus && self.state != 2);
        }
        let hints = [Hint { key: "z/c", action: "move" }, Hint { key: "ent", action: "pick" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Menu", states: &STATES, state: self.state, result: &self.result, hints: &hints },
        );
    }
}
