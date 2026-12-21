//! Alignment: text from the left, centred, or from the right.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Align, Hint, Justify, Key, Nav, Role, Space, Ui, ROW_HEIGHT};

pub static INFO: Info = Info {
    name: "Alignment",
    category: Category::Style,
    kind: Kind::Helper,
    api: &["Justify", "Align"],
    terms: &["drawRightAligned", "measure", "centre", "center"],
    use_case: "Numbers line up on the right, titles on the left, single words in the middle.",
    keys: "Z/C moves the text left, centre and right.",
    result: "measure gives the width, so centring is plain arithmetic.",
};

const SAMPLE: &str = "Battery 82%";

#[derive(Default)]
pub struct Alignment {
    side: Justify,
}

impl Demo for Alignment {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match nav(key) {
            Some(Nav::Left) => self.side = if self.side == Justify::End { Justify::Center } else { Justify::Start },
            Some(Nav::Right) => self.side = if self.side == Justify::Start { Justify::Center } else { Justify::End },
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "z/c", action: "align" }, Hint { key: "esc", action: "back" }]);
        let code = match self.side {
            Justify::Center => "x + (width - text width) / 2",
            Justify::End => "ends at the right edge",
            _ => "starts at x",
        };
        ui.add(
            ui.column().padding(Space::Large).gap(Space::Large).children([
                ui.row()
                    .height(ROW_HEIGHT)
                    .alignment(Align::Center)
                    .justify(self.side)
                    .padding_x(Space::Medium)
                    .border(Role::Main)
                    .child(ui.text(SAMPLE).color(Role::Name)),
                ui.text(code).color(Role::Highlight),
            ]),
        );
    }
}
