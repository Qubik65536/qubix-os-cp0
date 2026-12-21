//! Scroll view: text longer than the screen, with a bar that shows where you are.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Scroll view",
    category: Category::Navigation,
    kind: Kind::Recipe,
    api: &["ui.scrollBar"],
    terms: &["scroll", "long text", "pager"],
    use_case: "Read text longer than the screen, such as help.",
    keys: "F/X scroll a line, Z/C a page.",
    result: "It stops at the last full view. The bar shows the position.",
};

const LINES: [&str; 12] = [
    "Qubix keeps every key in reach.",
    "Home shows six tiles a page.",
    "F X Z C move the selection.",
    "Enter opens, Space searches.",
    "Hold Tab to lock the device.",
    "Hold Esc to go Home.",
    "Fn+H shows help anywhere.",
    "Themes give colours to roles.",
    "Apps draw into a framebuffer.",
    "Events arrive on standard input.",
    "The kit does the rest for you.",
    "That is all for now.",
];
const VISIBLE: usize = 5;
/// The first line of the last complete view, where scrolling stops.
const LAST: usize = LINES.len() - VISIBLE;

states!(State: Normal, Disabled);

#[derive(Default)]
pub struct ScrollView {
    control: Control<State>,
    first: usize,
}

impl Demo for ScrollView {
    guide_picks_states!();

    /// F/X scroll a line and Z/C a page, as in a list.
    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let amount = control::row_step(key) + control::step(key) * VISIBLE as i32;
        if amount == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.first = (self.first as i32 + amount).clamp(0, LAST as i32) as usize;
        self.control.result = if self.first == LAST { "The end" } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let text = ui.column().grow().gap(Space::Tiny);
        for line in &LINES[self.first..self.first + VISIBLE] {
            text.child(ui.text(line).color(Role::Name));
        }
        self.control.view(
            ui,
            &[Hint { key: "f/x", action: "line" }, Hint { key: "z/c", action: "page" }],
            ui.row()
                .fill_width()
                .gap(Space::Medium)
                .disabled(self.control.disabled())
                .children([text, ui.scroll_bar(self.first, VISIBLE, LINES.len()).background(Role::Tile)]),
        );
    }
}
