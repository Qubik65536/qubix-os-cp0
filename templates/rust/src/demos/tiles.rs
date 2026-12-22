//! Tiles: a full Home grid, six tiles a page, with the same movement as Home.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use crate::ui::{direction, turn_page, COLUMNS, PER_PAGE};
use qubix::{icon, key, Element, Hint, Key, Role, Space, Ui, SCREEN_GAP};

pub static INFO: Info = Info {
    name: "Tiles",
    category: Category::Widgets,
    kind: Kind::Component,
    api: &["ui.tile", "drawTile", "ui.pages"],
    terms: &["grid", "home"],
    use_case: "Show a launcher-style grid: big targets that four keys reach.",
    keys: "F/X/Z/C move, across the page edge too. Enter opens, Esc returns.",
    result: "A short last row ends at its last tile. The selection survives the placeholder.",
};

const APPS: [(i32, &str); 10] = [
    (icon::SETTINGS, "Settings"),
    (icon::FILES, "Files"),
    (icon::TERMINAL, "Terminal"),
    (icon::NETWORK, "Network"),
    (icon::SSH, "SSH"),
    (icon::KEYBOARD, "Keyboard"),
    (icon::GPS, "GPS"),
    (icon::MESSAGES, "Messages"),
    (icon::LISTENER, "Listener"),
    (icon::NFC, "NFC"),
];

#[derive(Default)]
pub struct Tiles {
    selected: usize,
    opened: bool,
}

impl Tiles {
    /// Two rows of three, spaced as on Home.
    fn grid<'frame>(&self, ui: &Ui<'frame>) -> Element<'frame> {
        let first = self.selected / PER_PAGE * PER_PAGE;
        let rows = ui.column().gap(Space::Small);
        let page = &APPS[first..(first + PER_PAGE).min(APPS.len())];
        for (row_index, apps) in page.chunks(COLUMNS).enumerate() {
            let row = ui.row().gap(Space::Px(SCREEN_GAP));
            for (column, (icon, name)) in apps.iter().enumerate() {
                row.child(ui.tile(*icon, name, first + row_index * COLUMNS + column == self.selected));
            }
            rows.child(row);
        }
        rows
    }
}

impl Demo for Tiles {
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
        if let Some(to) = direction(key) {
            self.selected = turn_page(self.selected, to, APPS.len());
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        if self.opened {
            ui.title(APPS[self.selected].1);
            ui.hint("Esc", "Back");
            ui.add(
                ui.text("This is a placeholder for the app. Esc returns to the same tile.")
                    .wrap()
                    .color(Role::Name)
                    .padding(Space::Medium),
            );
            return;
        }
        ui.title("qubix@cp0:~$");
        ui.hints(&[
            Hint { key: "Ent", action: "Open" },
            Hint { key: "FXZC", action: "Move" },
            Hint { key: "Esc", action: "Back" },
        ]);
        ui.pages(APPS.len().div_ceil(PER_PAGE) as u32, (self.selected / PER_PAGE) as u32);
        ui.add(self.grid(ui));
    }
}
