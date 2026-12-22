//! Diff: what changed, with old and new values together.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Hint, Key, Role, TableColumn, TableOptions, Ui};

pub static INFO: Info = Info {
    name: "Diff",
    category: Category::Data,
    kind: Kind::Recipe,
    api: &["ui.table", "TableColumn"],
    terms: &["changes", "compare", "before after", "review"],
    use_case: "Review changes before applying them, such as settings.",
    keys: "F/X selects a change.",
    result: "Old and new values stay on the same line in both layouts.",
};

/// Each change: the setting, its old value and its new one.
const CHANGES: [[&str; 3]; 3] =
    [["Timeout", "2 min", "5 min"], ["Theme", "Default", "Orange"], ["Sounds", "On", "Off"]];

states!(State: Normal, Inline, Disabled);

#[derive(Default)]
pub struct Diff {
    control: Control<State>,
    selected: usize,
}

impl Demo for Diff {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::row_step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.selected = control::cycle_rows(self.selected, CHANGES.len(), key);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let disabled = self.control.disabled();
        let options = TableOptions { selected: (!disabled).then_some(self.selected), compact: false, disabled };
        let plain = TableColumn::default();
        // Inline puts both values in one column, the old one first.
        let table = if self.control.state() == State::Inline {
            let joined = CHANGES.map(|[_, old, new]| ui.print(format_args!("{old} -> {new}")));
            let rows: Vec<[&str; 2]> =
                CHANGES.iter().zip(&joined).map(|(change, both)| [change[0], both.as_str()]).collect();
            ui.table(&[plain, TableColumn { color: Some(Role::Name), ..plain }], &rows, options)
        } else {
            let old = TableColumn { color: Some(Role::MUTED), ..plain };
            ui.table(&[plain, old, TableColumn { color: Some(Role::Highlight), ..plain }], &CHANGES, options)
        };
        self.control.view(ui, &[Hint { key: "F/X", action: "Line" }], table.fill_width());
    }
}
