//! Tiles: a full Home grid, six tiles a page, with the same movement as Home.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{icon, key, Canvas, Context, Hint, Key};
use crate::ui;

static INFO: Info = Info {
    name: "Tiles",
    category: Category::Widgets,
    file: "tiles",
    terms: &["drawTile", "grid", "home"],
    use_case: "A launcher-style grid: big targets that four keys reach.",
    keys: "F/X/Z/C move, also across the page edge. Enter opens a placeholder, Esc returns.",
    result: "A short last row ends at its last tile. The selection survives the placeholder.",
};

const APPS: [(i32, &str); 10] = [
    (icon::SETTINGS, "settings"),
    (icon::FILES, "files"),
    (icon::TERMINAL, "terminal"),
    (icon::NETWORK, "network"),
    (icon::SSH, "ssh"),
    (icon::KEYBOARD, "keyboard"),
    (icon::GPS, "gps"),
    (icon::MESSAGES, "messages"),
    (icon::LISTENER, "listener"),
    (icon::NFC, "nfc"),
];

#[derive(Default)]
pub struct Tiles {
    selected: usize,
    opened: bool,
}

impl Demo for Tiles {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if self.opened {
            if key.is(key::ESC) {
                self.opened = false;
            }
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::ENTER) {
            self.opened = true;
        }
        if let Some(to) = ui::direction(key) {
            self.selected = ui::turn_page(self.selected, to, APPS.len());
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        if self.opened {
            canvas.title_bar(APPS[self.selected].1);
            ui::paragraph(canvas, 40, "A placeholder for the app. Esc returns to the same tile.", theme.name);
            canvas.hint_bar(&[Hint { key: "esc", action: "back" }], 0, 0);
            return;
        }
        let page = self.selected / ui::PER_PAGE;
        let first = page * ui::PER_PAGE;
        for (slot, (icon, name)) in APPS.iter().enumerate().skip(first).take(ui::PER_PAGE) {
            canvas.tile(ui::tile_rect(slot - first), *icon, name, slot == self.selected);
        }
        canvas.title_bar("qubix@cp0:~$");
        let hints = [
            Hint { key: "ent", action: "open" },
            Hint { key: "fxzc", action: "move" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, APPS.len().div_ceil(ui::PER_PAGE) as u32, page as u32);
    }
}
