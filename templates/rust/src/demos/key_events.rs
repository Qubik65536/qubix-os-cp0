//! Key events: every press, repeat and release as the app gets it, with its modifiers.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Key events",
    category: Category::Input,
    kind: Kind::Helper,
    api: &["KeyEvent", "KeyEvent.is", "NamedKey"],
    terms: &["handleKey", "modifiers", "repeat", "release", "ctrl", "Fn"],
    use_case: "What an app gets for a key: the key, its phase and its modifiers.",
    keys: "Type fxzc, then Fn with the same keys, then Ctrl+C. Hold a key down.",
    result: "Fn+F/X/Z/C arrive as up, down, left and right. A held key repeats until it comes up.",
};

const KEPT: usize = 6;

/// A key event in words, such as "down  ctrl+c". The modifiers come in the order of the event
/// protocol.
fn describe(key: &Key) -> String {
    let phase = match (key.down, key.repeat) {
        (false, _) => "up  ",
        (true, true) => "rep ",
        (true, false) => "down",
    };
    let flag = |on: bool, name: &'static str| if on { name } else { "" };
    let modifiers = [
        flag(key.ctrl, "ctrl+"),
        flag(key.alt, "alt+"),
        flag(key.shift, "shift+"),
        flag(key.sym, "sym+"),
        flag(key.function, "fn+"),
    ]
    .concat();
    match key.character() {
        Some(character) => format!("{phase}  {modifiers}{character}"),
        None => format!("{phase}  {modifiers}{}", key::name(key.named)),
    }
}

#[derive(Default)]
pub struct KeyEvents {
    /// The newest event first.
    events: Vec<Key>,
}

impl Demo for KeyEvents {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && !key.repeat && key.is(key::ESC) {
            return Reply::Leave;
        }
        self.events.insert(0, *key);
        self.events.truncate(KEPT);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hint("esc", "back");
        let lines = ui.column().padding(Space::Small).gap(Space::Medium);
        if self.events.is_empty() {
            lines.child(
                ui.text("Press any key. Try f x z c, then Fn with them, then Ctrl+C. Hold one down.")
                    .wrap()
                    .color(Role::Name),
            );
        }
        for (index, key) in self.events.iter().enumerate() {
            lines.child(ui.text(&describe(key)).color(if index == 0 { Role::Highlight } else { Role::Text }));
        }
        ui.add(lines);
    }
}
