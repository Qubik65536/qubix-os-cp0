//! Fonts: the three sizes of the kit's monospaced font.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{advance, cap_height, key, nav, Font, Hint, Key, Nav, Role, Space, Ui, WIDTH};

pub static INFO: Info = Info {
    name: "Fonts",
    category: Category::Style,
    kind: Kind::Helper,
    api: &["mono", "small", "clock", "Font"],
    terms: &["measure", "text"],
    use_case: "Write with one typeface in three sizes: small labels, body text and the big clock.",
    keys: "Z/C switches between small, mono and clock.",
    result: "Mono fits 40 characters a line. Clock has digits and : only.",
};

/// A font, a sample that it can draw whole, and the characters it has.
const FONTS: [(&str, Font, &str, &str); 3] = [
    ("kit.small", Font::Small, "14:07 Qubix", "has ASCII and Chinese."),
    ("kit.mono", Font::Mono, "14:07 Qubix", "has ASCII and Chinese."),
    ("kit.clock", Font::Clock, "14:07", "has 0 to 9 and : only."),
];

pub struct Fonts {
    chosen: usize,
}

impl Default for Fonts {
    fn default() -> Self {
        Fonts { chosen: 1 }
    }
}

impl Demo for Fonts {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match nav(key) {
            Some(Nav::Left | Nav::Up) => self.chosen = (self.chosen + FONTS.len() - 1) % FONTS.len(),
            Some(Nav::Right | Nav::Down) => self.chosen = (self.chosen + 1) % FONTS.len(),
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "Z/C", action: "Font" }, Hint { key: "Esc", action: "Back" }]);
        let (name, font, sample, has) = FONTS[self.chosen];
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            ui.text(sample).font(font).color(Role::Name),
            ui.column().gap(Space::Small).children([
                ui.textf(format_args!("{name}, {has}")).color(Role::Highlight),
                ui.textf(format_args!("Advance {}  Cap Height {}", advance(font), cap_height(font))),
                ui.textf(format_args!("{} Characters a Line", WIDTH / advance(font))),
            ]),
        ]));
    }
}
