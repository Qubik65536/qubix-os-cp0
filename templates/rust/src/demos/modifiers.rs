//! Modifiers: which of Ctrl and Alt came with the last key. Shift arrives as capitals.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Element, Key, Role, Space, Ui, ROW_HEIGHT, SCREEN_GAP};

pub static INFO: Info = Info {
    name: "Modifiers",
    category: Category::Input,
    terms: &["ctrl", "alt", "shift", "KeyEvent"],
    use_case: "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
    keys: "Press Ctrl+C, then Alt+X, then Shift+A.",
    result: "Ctrl and Alt light up. Shift has no flag: the character is a capital.",
};

/// A lamp: filled while on, framed while off, as the parts of a segmented control.
fn lamp<'frame>(ui: &Ui<'frame>, label: &str, on: bool) -> Element<'frame> {
    let part = ui.row().grow().height(ROW_HEIGHT).center().child(ui.text(label));
    if on {
        part.background(Role::Main).color(Role::TextOnMain)
    } else {
        part.border(Role::Main)
    }
}

#[derive(Default)]
pub struct Modifiers {
    last: Option<Key>,
}

impl Demo for Modifiers {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        self.last = Some(*key);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hint("esc", "back");
        let name = match self.last {
            Some(key) => match key.character() {
                Some(character) => ui.print(format_args!("key: {character}")),
                None => ui.print(format_args!("key: {}", key::name(key.named))),
            },
            None => ui.print(format_args!("press a key")),
        };
        let ctrl = self.last.is_some_and(|key| key.ctrl);
        let alt = self.last.is_some_and(|key| key.alt);
        let capital = self.last.and_then(|key| key.character()).is_some_and(|character| character.is_ascii_uppercase());
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            ui.row().gap(Space::Px(SCREEN_GAP)).children([
                lamp(ui, "ctrl", ctrl),
                lamp(ui, "alt", alt),
                lamp(ui, "capital", capital),
            ]),
            ui.text(&name).color(Role::Name),
            ui.text("Try Ctrl+C, Alt+X and Shift+A.").wrap(),
        ]));
    }
}
