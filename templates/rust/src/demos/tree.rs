//! Tree: folders that open in place, with empty folders shown as empty.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Hint, Key, ListOptions, ListState, Ui};

pub static INFO: Info = Info {
    name: "Tree",
    category: Category::Data,
    kind: Kind::Recipe,
    api: &["ui.list", "ListState"],
    terms: &["folders", "hierarchy", "outline", "files"],
    use_case: "Show things in things, as folders.",
    keys: "F/X moves, Enter opens or closes a folder.",
    result: "An empty folder says so instead of showing nothing.",
};

const FOLDERS: [&str; 2] = ["src", "docs"];

states!(State: Normal, EmptyFolder, Disabled);

/// The visible rows: folders, and the files of open ones, indented.
fn rows(state: State, open: [bool; 2]) -> Vec<&'static str> {
    let docs: &[&str] = if state == State::EmptyFolder { &["  (Empty)"] } else { &["  guide.md"] };
    let files = [&["  main.zig", "  ui.zig"][..], docs];
    let mut rows = Vec::new();
    for ((folder, inside), is_open) in FOLDERS.iter().zip(files).zip(open) {
        rows.push(*folder);
        if is_open {
            rows.extend_from_slice(inside);
        }
    }
    rows
}

pub struct Tree {
    control: Control<State>,
    open: [bool; 2],
    /// Four rows show; the list scrolls to the others.
    list: ListState,
}

impl Default for Tree {
    fn default() -> Self {
        Tree { control: Control::default(), open: [true, false], list: ListState { rows: 4, ..ListState::new() } }
    }
}

impl Demo for Tree {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !control::acts_on_rows(key) || self.control.refused() {
            return Reply::Stay;
        }
        let shown = rows(self.control.state(), self.open);
        self.list.selected = control::cycle_rows(self.list.selected as usize, shown.len(), key) as u32;
        let row = shown[self.list.selected as usize];
        if key.is(key::ENTER) && !row.starts_with(' ') {
            let folder = if row == FOLDERS[0] { 0 } else { 1 };
            self.open[folder] = !self.open[folder];
            self.list.clamp(rows(self.control.state(), self.open).len());
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let options = ListOptions { compact: true, disabled: self.control.disabled(), ..ListOptions::default() };
        let list = ui.list(&self.list, &rows(self.control.state(), self.open), options).fill_width();
        self.control.view(ui, &[Hint { key: "F/X", action: "Move" }, Hint { key: "Ent", action: "Open" }], list);
    }
}
