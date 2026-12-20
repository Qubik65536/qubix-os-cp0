//! Theme files: one line per colour role. A missing or repeated role is an error.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, parse_theme, Canvas, Context, Font, Hint, Key};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Theme files",
    category: Category::Style,
    file: "theme_files",
    terms: &["Theme.parse", "theme", ".theme", "MissingRole", "DuplicateRole"],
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
const NAMES: [&str; 4] = ["complete", "no highlight", "main twice", "not a colour"];

/// The file of each sample: the complete one, then one mistake each.
fn source(index: usize) -> String {
    match index {
        0 => COMPLETE.to_string(),
        // Without the line "highlight = #FF7E30".
        1 => format!("{}{}", &COMPLETE[..38], &COMPLETE[58..]),
        2 => format!("{COMPLETE}\nmain = #000000"),
        _ => format!("main = blue\n{}", &COMPLETE[15..]),
    }
}

#[derive(Default)]
pub struct ThemeFiles {
    chosen: usize,
}

impl Demo for ThemeFiles {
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
        match ui::direction(key) {
            Some(Direction::Left | Direction::Up) => self.chosen = (self.chosen + NAMES.len() - 1) % NAMES.len(),
            Some(Direction::Right | Direction::Down) => self.chosen = (self.chosen + 1) % NAMES.len(),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let source = source(self.chosen);
        canvas.text(ui::LEFT, 28, NAMES[self.chosen], theme.highlight);
        // Two columns of the file's lines, then the result of parsing it.
        let lines = source.split('\n').filter(|line| !line.is_empty());
        for (index, line) in lines.take(12).enumerate() {
            let index = index as i32;
            canvas.text_in(Font::Small, ui::LEFT + index / 6 * 164, 44 + index % 6 * 13, line, theme.text);
        }
        let result = match parse_theme(&source) {
            Ok(_) => "parse: ok".to_string(),
            Err(error) => format!("parse: {error}"),
        };
        canvas.text(ui::LEFT, 130, &result, theme.name);
        canvas.title_bar("theme files");
        canvas.hint_bar(&[Hint { key: "z/c", action: "sample" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
