//! Key events: every press and release as the app gets it, with its modifiers.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Key events",
    category: Category::Input,
    terms: &["KeyEvent", "handleKey", "modifiers", "ctrl", "Fn"],
    use_case: "What an app receives for a key: the key, down or up, and Ctrl and Alt.",
    keys: "Type fxzc, then Fn with the same keys, then Ctrl+C.",
    result: "Plain letters arrive as characters, Fn+F/X/Z/C as up, down, left and right.",
};

const KEPT: usize = 6;

/// A key event in words, such as "down  ctrl+c".
fn describe(key: &Key) -> String {
    let state = if key.down { "down" } else { "up  " };
    let ctrl = if key.ctrl { "ctrl+" } else { "" };
    let alt = if key.alt { "alt+" } else { "" };
    match key.character() {
        Some(character) => format!("{state}  {ctrl}{alt}{character}"),
        None => format!("{state}  {ctrl}{alt}{}", key::name(key.named)),
    }
}

#[derive(Default)]
pub struct KeyEvents {
    /// The newest event first.
    events: Vec<Key>,
}

impl Demo for KeyEvents {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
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
            lines
                .child(ui.text("Press any key. Try f x z c, then Fn with them, then Ctrl+C.").wrap().color(Role::Name));
        }
        for (index, key) in self.events.iter().enumerate() {
            lines.child(ui.text(&describe(key)).color(if index == 0 { Role::Highlight } else { Role::Text }));
        }
        ui.add(lines);
    }
}
