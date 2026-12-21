//! Virtual list: a thousand rows, of which only the visible ones are drawn.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Font, Hint, Key, ListItem, ListState, Ui, COMPACT_HEIGHT};

pub static INFO: Info = Info {
    name: "Virtual list",
    category: Category::Data,
    kind: Kind::Recipe,
    api: &["ListState", "ui.listRow"],
    terms: &["long list", "lazy", "thousand rows", "performance"],
    use_case: "A very long list, such as a log, drawn only where it shows.",
    keys: "Z/C moves a row.",
    result: "Four rows are drawn at any position, from the first to 1000.",
};

const TOTAL: usize = 1000;

states!(State: Normal, Jump100, Disabled);

pub struct VirtualList {
    control: Control<State>,
    list: ListState,
}

impl Default for VirtualList {
    fn default() -> Self {
        VirtualList { control: Control::default(), list: ListState { rows: 4, ..ListState::new() } }
    }
}

impl Demo for VirtualList {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        let amount = if self.control.state() == State::Jump100 { 100 } else { 1 };
        self.list.selected = control::adjust(self.list.selected as i32, amount, 0, TOTAL as i32 - 1, key) as u32;
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let disabled = self.control.disabled();
        // Only the rows in view are made; the others never exist.
        let first = self.list.first(TOTAL);
        let rows = ui.column();
        for index in first..first + self.list.rows as usize {
            let label = ui.print(format_args!("event {:04}", index + 1));
            let selected = index == self.list.selected as usize && !disabled;
            rows.child(ui.list_row(ListItem { label: &label, ..ListItem::default() }, selected).height(COMPACT_HEIGHT));
        }
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "row" }],
            ui.column().fill_width().disabled(disabled).children([
                rows,
                ui.textf(format_args!("drew {} of {} rows", self.list.rows, TOTAL)).font(Font::Small),
            ]),
        );
    }
}
