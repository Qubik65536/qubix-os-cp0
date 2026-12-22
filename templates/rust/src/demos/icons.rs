//! Icons: the kit's 24 by 24 icons, one at a time at its real size.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{icon_count, icon_name, key, nav, Align, Hint, Key, Nav, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Icons",
    category: Category::Style,
    kind: Kind::Component,
    api: &["ui.icon", "Icon"],
    terms: &["icon.draw", "kit/assets/icons", "icon.txt"],
    use_case: "Icons are text files where # is a pixel, like your app's icon.txt. The kit's are in kit/assets/icons.",
    keys: "Z/C browses every icon.",
    result: "Each icon is centred at 24 by 24 and drawn in the icon role.",
};

#[derive(Default)]
pub struct Icons {
    shown: i32,
}

impl Demo for Icons {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        let count = icon_count();
        match nav(key) {
            Some(Nav::Left | Nav::Up) => self.shown = (self.shown + count - 1) % count,
            Some(Nav::Right | Nav::Down) => self.shown = (self.shown + 1) % count,
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "Z/C", action: "Browse" }, Hint { key: "Esc", action: "Back" }]);
        // Centred on the screen, not scaled: icons are drawn pixel for pixel. The space above
        // and the names below share the room, so the icon stays in the middle.
        ui.add(ui.column().grow().alignment(Align::Center).children([
            ui.spacer(),
            ui.icon(self.shown).color(Role::Icon),
            ui.column().grow().alignment(Align::Center).padding_top(Space::Medium).gap(Space::Small).children([
                ui.text(icon_name(self.shown)).color(Role::Name),
                ui.textf(format_args!("{} of {}", self.shown + 1, icon_count())),
            ]),
        ]));
    }
}
