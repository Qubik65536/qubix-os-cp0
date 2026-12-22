//! Table: rows and aligned columns, sortable without losing alignment.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Hint, Justify, Key, TableColumn, TableOptions, Ui};

pub static INFO: Info = Info {
    name: "Table",
    category: Category::Data,
    kind: Kind::Component,
    api: &["ui.table", "TableColumn"],
    terms: &["columns", "grid", "sort", "levels"],
    use_case: "Show rows with several values each, such as track levels.",
    keys: "F/X selects a row.",
    result: "Numbers align on the right in both orders.",
};

/// Each track with its peak and average level.
const BY_NAME: [(&str, i32, i32); 3] = [("Bass", -8, -18), ("Drum", -4, -12), ("Lead", -6, -15)];
const BY_PEAK: [(&str, i32, i32); 3] = [BY_NAME[1], BY_NAME[2], BY_NAME[0]];

/// Numbers line up on the right.
const COLUMNS: [TableColumn; 3] = [
    TableColumn { title: "Track", alignment: Justify::Start, color: None },
    TableColumn { title: "Peak", alignment: Justify::End, color: None },
    TableColumn { title: "Average", alignment: Justify::End, color: None },
];

states!(State: Normal, ByPeak, Disabled);

#[derive(Default)]
pub struct Table {
    control: Control<State>,
    selected: usize,
}

impl Demo for Table {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::row_step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.selected = control::cycle_rows(self.selected, BY_NAME.len(), key);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let sorted = if self.control.state() == State::ByPeak { BY_PEAK } else { BY_NAME };
        let numbers =
            sorted.map(|(_, peak, average)| (ui.print(format_args!("{peak}")), ui.print(format_args!("{average}"))));
        let rows: Vec<[&str; 3]> = sorted
            .iter()
            .zip(&numbers)
            .map(|((track, ..), (peak, average))| [*track, peak.as_str(), average.as_str()])
            .collect();
        let disabled = self.control.disabled();
        let options = TableOptions { selected: (!disabled).then_some(self.selected), compact: true, disabled };
        self.control.view(ui, &[Hint { key: "F/X", action: "Row" }], ui.table(&COLUMNS, &rows, options).fill_width());
    }
}
