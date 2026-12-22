//! Modifiers: which of Ctrl, Alt, Shift, Sym and Fn came with the last key, and whether it
//! repeats because it is held.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Element, Key, Role, Space, Ui, ROW_HEIGHT, SCREEN_GAP};

pub static INFO: Info = Info {
    name: "Modifiers",
    category: Category::Input,
    kind: Kind::Helper,
    api: &["KeyEvent"],
    terms: &["ctrl", "alt", "shift", "sym", "fn"],
    use_case: "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
    keys: "Press Ctrl+C, Alt+X, Shift+A, Sym+1 and Fn+Space, then hold a key.",
    result: "Each modifier lights with its key. Shift+A is a capital A, Sym+1 is !. A held key says Held.",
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
    /// Presses and repeats show; a release would turn the lamps off before you could read them.
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) && !key.repeat {
            return Reply::Leave;
        }
        self.last = Some(*key);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hint("Esc", "Back");
        let name = match self.last {
            Some(key) => {
                let held = if key.repeat { "  Held" } else { "" };
                match key.character() {
                    Some(character) => ui.print(format_args!("Key: {character}{held}")),
                    None => {
                        let name = key::name(key.named);
                        let (first, rest) = name.split_at(name.len().min(1));
                        ui.print(format_args!("Key: {}{rest}{held}", first.to_uppercase()))
                    }
                }
            }
            None => ui.print(format_args!("Press a key.")),
        };
        // Before the first key every lamp is off.
        let on = |flag: fn(&Key) -> bool| self.last.as_ref().is_some_and(flag);
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            ui.row().gap(Space::Px(SCREEN_GAP)).children([
                lamp(ui, "Ctrl", on(|key| key.ctrl)),
                lamp(ui, "Alt", on(|key| key.alt)),
                lamp(ui, "Shift", on(|key| key.shift)),
                lamp(ui, "Sym", on(|key| key.sym)),
                lamp(ui, "Fn", on(|key| key.function)),
            ]),
            ui.text(&name).color(Role::Name),
            ui.text("Try Ctrl+C, Alt+X, Shift+A, Sym+1 and Fn+Space. Hold one down.").wrap(),
        ]));
    }
}
