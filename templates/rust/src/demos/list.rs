//! List: the full Search screen. Type to filter, move with Fn and the arrows, open with Enter.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "List",
    category: Category::Widgets,
    file: "list",
    terms: &["drawListItem", "drawTextField", "search", "filter"],
    use_case: "A long list that you narrow down by typing, like Search.",
    keys: "Type to filter. Fn+F and Fn+X move, because plain letters type. Enter opens.",
    result: "Names that start with the text come first. The fifth match scrolls into view.",
};

const NAMES: [&str; 10] =
    ["settings", "files", "terminal", "network", "ssh", "keyboard", "gps", "messages", "listener", "nfc"];
const ROWS: usize = 4;

#[derive(Default)]
pub struct List {
    query: String,
    selected: usize,
    opened: Option<&'static str>,
}

impl List {
    /// The names that contain the query. Names that start with it come first.
    fn matches(&self) -> Vec<&'static str> {
        let starts = NAMES.iter().filter(|name| name.starts_with(&self.query));
        let rest = NAMES.iter().filter(|name| !name.starts_with(&self.query) && name.contains(&self.query));
        starts.chain(rest).copied().collect()
    }
}

impl Demo for List {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if self.opened.is_some() {
            if key.is(key::ESC) {
                self.opened = None;
            }
            return Reply::Stay;
        }
        let found = self.matches();
        if let Some(character) = key.character() {
            if self.query.len() < 24 && !key.ctrl && !key.alt {
                self.query.push(character);
                self.selected = 0;
            }
            return Reply::Stay;
        }
        match key.named {
            key::ESC => return Reply::Leave,
            key::BACKSPACE => {
                self.query.pop();
                self.selected = 0;
            }
            key::UP => self.selected = self.selected.saturating_sub(1),
            key::DOWN if self.selected + 1 < found.len() => self.selected += 1,
            key::ENTER if !found.is_empty() => self.opened = Some(found[self.selected]),
            _ => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        if let Some(name) = self.opened {
            canvas.title_bar(name);
            ui::paragraph(canvas, 40, "A placeholder. Esc returns with the query and the selection kept.", theme.name);
            canvas.hint_bar(&[Hint { key: "esc", action: "back" }], 0, 0);
            return;
        }
        canvas.text_field(Rect::new(4, 22, 312, 23), "~$", &self.query);
        let found = self.matches();
        let first = (self.selected + 1).saturating_sub(ROWS);
        for (position, name) in found.iter().enumerate().skip(first).take(ROWS) {
            canvas.list_item(
                Rect::new(4, 48 + (position - first) as i32 * 26, 312, 26),
                None,
                name,
                position == self.selected,
            );
        }
        if found.is_empty() {
            canvas.text(12, 58, "no app has this in its name", theme.text);
        }
        canvas.title_bar("find");
        let hints = [
            Hint { key: "ent", action: "open" },
            Hint { key: "fn+f/x", action: "move" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
