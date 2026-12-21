//! Popover: a short explanation next to what has the focus.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Font, Hint, Key, ListItem, Role, Ui};

pub static INFO: Info = Info {
    name: "Popover",
    category: Category::Views,
    kind: Kind::Component,
    api: &["ui.popover", "ui.listRow"],
    terms: &["tooltip", "hint", "explain", "help"],
    use_case: "A short explanation of one setting, next to it.",
    keys: "F/X moves, Enter shows or hides the hint.",
    result: "Esc closes the hint, then leaves.",
};

const ROWS: [&str; 3] = ["Screen timeout", "Key sounds", "Theme"];
/// Short enough for the popover: 16 characters of the small font.
const HELP: [&str; 3] = ["Dims the screen", "Click per key", "Screen colours"];

states!(State: Normal, Extended, Disabled);

#[derive(Default)]
pub struct Popover {
    control: Control<State>,
    focus: usize,
    open: bool,
}

impl Demo for Popover {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            // Close the hint before leaving the page.
            if !self.open {
                return Reply::Leave;
            }
            self.open = false;
            return Reply::Stay;
        }
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !control::acts_on_rows(key) || self.control.refused() {
            return Reply::Stay;
        }
        self.focus = control::cycle_rows(self.focus, ROWS.len(), key);
        if key.is(key::ENTER) {
            self.open = !self.open;
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let list = ui.column().grow().disabled(self.control.disabled());
        let mut focused = list;
        for (index, row) in ROWS.iter().enumerate() {
            let shown = ui.list_row(ListItem { label: row, ..ListItem::default() }, index == self.focus);
            if index == self.focus {
                focused = shown;
            }
            list.child(shown);
        }
        // The rows take half the width, so the popover has room beside them.
        self.control.view(
            ui,
            &[Hint { key: "f/x", action: "move" }, Hint { key: "ent", action: "explain" }],
            ui.row().fill_width().children([list, ui.spacer()]),
        );
        if self.open {
            let extended = self.control.state() == State::Extended;
            ui.popover(
                focused,
                ui.column()
                    .font(Font::Small)
                    .child(ui.text(HELP[self.focus]))
                    .child(extended.then(|| ui.text("Fn+H for more").color(Role::Text))),
            );
        }
    }
}
