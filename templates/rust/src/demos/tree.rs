//! Tree: folders that open in place, with empty folders shown as empty.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Tree",
    category: Category::Data,
    file: "tree",
    terms: &["folders", "hierarchy", "outline", "files"],
    use_case: "Things inside things, such as folders.",
    keys: "Z/C moves, Enter opens or closes a folder. F/X: Normal, Empty folder.",
    result: "An empty folder says so instead of showing nothing.",
};

const STATES: [&str; 3] = ["Normal", "Empty folder", "Disabled"];
const FOLDERS: [&str; 2] = ["src", "docs"];

pub struct Tree {
    state: usize,
    open: [bool; 2],
    selected: usize,
    result: &'static str,
}

impl Default for Tree {
    fn default() -> Self {
        Tree { state: 0, open: [true, false], selected: 0, result: "" }
    }
}

impl Tree {
    /// The visible rows: folders, and the files of open ones.
    fn rows(&self) -> Vec<&'static str> {
        let docs: &[&str] = if self.state == 1 { &["  (empty)"] } else { &["  guide.md"] };
        let files: [&[&str]; 2] = [&["  main.zig", "  ui.zig"], docs];
        let mut rows = Vec::new();
        for (index, folder) in FOLDERS.iter().enumerate() {
            rows.push(*folder);
            if self.open[index] {
                rows.extend_from_slice(files[index]);
            }
        }
        rows
    }
}

impl Demo for Tree {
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
            self.result = "";
            return Reply::Stay;
        }
        if !control::acts(key) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        let shown = self.rows();
        self.selected = control::cycle(self.selected, shown.len(), key);
        let row = shown[self.selected];
        if key.is(key::ENTER) && !row.starts_with(' ') {
            let folder = if row == "src" { 0 } else { 1 };
            self.open[folder] = !self.open[folder];
            self.selected = self.selected.min(self.rows().len() - 1);
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        for (index, row) in self.rows().iter().enumerate() {
            let rect = Rect::new(4, 44 + index as i32 * 17, 312, 17);
            canvas.list_item(rect, None, row, index == self.selected && self.state != 2);
        }
        let hints = [Hint { key: "z/c", action: "move" }, Hint { key: "ent", action: "open" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Tree", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
