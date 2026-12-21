//! Theme files: one line per colour role. A missing or repeated role is an error.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, parse_theme, Font, Hint, Key, Nav, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Theme files",
    category: Category::Style,
    kind: Kind::Helper,
    api: &["Theme.parse"],
    terms: &["theme", ".theme", "MissingRole", "DuplicateRole"],
    use_case: "A theme is a text file, so a new look needs no code. Errors show early.",
    keys: "Z/C shows a complete file, a missing role, a repeated role and a bad colour.",
    result: "Only the complete file parses. The others name what is wrong.",
};

const COMPLETE: &str = "main = #56728B
text-on-main = #FFFFFF
highlight = #FF7E30
background = #081018
tile = #182029
selected-tile = #56728B
icon = #7490A9
name = #CFDAE2
text = #94A9BA
wallpaper = #2F4252
selected = fill";

const SAMPLES: usize = 4;
/// The file shows in two columns of six lines.
const PER_COLUMN: usize = 6;

/// A sample by its number: its name and the file.
fn sample(index: usize) -> (&'static str, String) {
    match index {
        0 => ("complete", COMPLETE.to_string()),
        // The lines are 15, 23 and 20 bytes long: this leaves out the third.
        1 => ("no highlight", format!("{}{}", &COMPLETE[..38], &COMPLETE[58..])),
        2 => ("main twice", format!("{COMPLETE}\nmain = #000000")),
        _ => ("not a colour", format!("main = blue\n{}", &COMPLETE[15..])),
    }
}

#[derive(Default)]
pub struct ThemeFiles {
    chosen: usize,
}

impl Demo for ThemeFiles {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match nav(key) {
            Some(Nav::Left | Nav::Up) => self.chosen = (self.chosen + SAMPLES - 1) % SAMPLES,
            Some(Nav::Right | Nav::Down) => self.chosen = (self.chosen + 1) % SAMPLES,
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "z/c", action: "sample" }, Hint { key: "esc", action: "back" }]);
        let (name, source) = sample(self.chosen);
        // The file's lines in two columns, then the result of parsing it.
        let lines: Vec<&str> = source.split('\n').filter(|line| !line.is_empty()).take(2 * PER_COLUMN).collect();
        let columns = ui.row().gap(Space::Large);
        for part in lines.chunks(PER_COLUMN) {
            let column = ui.column().grow().font(Font::Small);
            for line in part {
                column.child(ui.text(line));
            }
            columns.child(column);
        }
        let result = match parse_theme(&source) {
            Ok(_) => ui.print(format_args!("parse: ok")),
            Err(error) => ui.print(format_args!("parse: {error}")),
        };
        ui.add(ui.column().grow().padding(Space::Small).gap(Space::Medium).children([
            ui.text(name).color(Role::Highlight),
            columns,
            ui.spacer(),
            ui.text(&result).color(Role::Name),
        ]));
    }
}
