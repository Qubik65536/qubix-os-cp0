//! The keyboard of the device: where each key is, and what it sends on each layer.
//!
//! The labels on the device show the layers: white or black is the key itself, orange is
//! with Fn, blue is with Sym. Names like `pgup` are the ones the kit knows, see
//! kit/message.zig.

/// Where things are on the body, in the units of the body pictures.
pub const BODY: (f32, f32) = (1108.0, 718.0);
pub const SCREEN: (f32, f32, f32, f32) = (274.0, 42.0, 559.0, 297.0);

/// Keys that change the next key instead of sending something.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Modifier {
    Shift,
    Fn,
    Sym,
    Ctrl,
    Alt,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Does {
    Modifies(Modifier),
    /// What the key sends plain, with Fn and with Sym. Empty means nothing extra.
    Sends(&'static str, &'static str, &'static str),
}

#[derive(Clone, Copy, Debug)]
pub struct Key {
    /// The middle of the key.
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
    pub does: Does,
}

/// The modifiers that count for the next key.
#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
pub struct Held {
    pub shift: bool,
    pub function: bool,
    pub symbol: bool,
    pub ctrl: bool,
    pub alt: bool,
}

impl Held {
    pub fn toggle(&mut self, modifier: Modifier) {
        let state = match modifier {
            Modifier::Shift => &mut self.shift,
            Modifier::Fn => &mut self.function,
            Modifier::Sym => &mut self.symbol,
            Modifier::Ctrl => &mut self.ctrl,
            Modifier::Alt => &mut self.alt,
        };
        *state = !*state;
    }

    pub fn has(&self, modifier: Modifier) -> bool {
        match modifier {
            Modifier::Shift => self.shift,
            Modifier::Fn => self.function,
            Modifier::Sym => self.symbol,
            Modifier::Ctrl => self.ctrl,
            Modifier::Alt => self.alt,
        }
    }
}

use Does::{Modifies, Sends};

const ROWS: [[Does; 11]; 4] = [
    [
        Sends("1", "f1", "!"),
        Sends("2", "f2", "@"),
        Sends("3", "f3", "#"),
        Sends("4", "f4", "$"),
        Sends("5", "f5", "%"),
        Sends("6", "f6", "^"),
        Sends("7", "f7", "&"),
        Sends("8", "f8", "*"),
        Sends("9", "f9", "("),
        Sends("0", "f10", ")"),
        Sends("backspace", "delete", ""),
    ],
    [
        Modifies(Modifier::Sym),
        Sends("q", "play", "~"),
        Sends("w", "previous", "`"),
        Sends("e", "next", "_"),
        Sends("r", "", "-"),
        Sends("t", "", "+"),
        Sends("y", "", "="),
        Sends("u", "darker", "["),
        Sends("i", "brighter", "]"),
        Sends("o", "f11", "{"),
        Sends("p", "f12", "}"),
    ],
    [
        Modifies(Modifier::Shift),
        Sends("a", "mute", ";"),
        Sends("s", "quieter", ":"),
        Sends("d", "louder", "'"),
        Sends("f", "up", ""),
        Sends("g", "", "\""),
        Sends("h", "help", "<"),
        Sends("j", "screenshot", ">"),
        Sends("k", "home", "\\"),
        Sends("l", "pgup", "|"),
        Sends("enter", "", ""),
    ],
    [
        Modifies(Modifier::Fn),
        Modifies(Modifier::Ctrl),
        Modifies(Modifier::Alt),
        Sends("z", "left", ""),
        Sends("x", "down", ""),
        Sends("c", "right", ""),
        Sends("v", "", ","),
        Sends("b", "insert", "."),
        Sends("n", "end", "/"),
        Sends("m", "pgdn", "?"),
        Sends("space", "", ""),
    ],
];

/// All 46 keys: the four rows, then the two beside the screen.
pub fn keys() -> Vec<Key> {
    let mut keys = Vec::with_capacity(46);
    for (does, y) in ROWS.iter().zip([412.0, 498.0, 583.0, 667.0]) {
        for (column, does) in does.iter().enumerate() {
            let x = 61.0 + 98.4 * column as f32;
            keys.push(Key { x, y, width: 63.0, height: 37.0, does: *does });
        }
    }
    let side = |x, does| Key { x, y: 326.6, width: 62.0, height: 36.0, does };
    keys.push(side(60.9, Sends("esc", "", "")));
    keys.push(side(1045.2, Sends("tab", "", "")));
    keys
}

/// What a key sends with the modifiers that are held, or nothing for a modifier.
pub fn name(does: Does, held: Held) -> Option<String> {
    let Sends(plain, function, symbol) = does else {
        return None;
    };
    let mut name = if held.function && !function.is_empty() {
        function.to_string()
    } else if held.symbol && !symbol.is_empty() {
        symbol.to_string()
    } else if held.shift && plain.len() == 1 {
        plain.to_uppercase()
    } else {
        plain.to_string()
    };
    if held.alt {
        name.insert_str(0, "alt+");
    }
    if held.ctrl {
        name.insert_str(0, "ctrl+");
    }
    Some(name)
}

/// The kit's name for a key of this computer. `key` is the key, `typed` the character it
/// would write.
pub fn from_computer(key: &str, typed: Option<&str>, ctrl: bool, alt: bool) -> Option<String> {
    let named = match key {
        "escape" => Some("esc"),
        "pageup" => Some("pgup"),
        "pagedown" => Some("pgdn"),
        "enter" | "tab" | "backspace" | "space" | "delete" | "insert" | "up" | "down" | "left" | "right" | "home"
        | "end" | "f1" | "f2" | "f3" | "f4" | "f5" | "f6" | "f7" | "f8" | "f9" | "f10" | "f11" | "f12" => Some(key),
        _ => None,
    };
    let is_character = |text: &str| text.len() == 1 && text.as_bytes()[0].is_ascii_graphic();
    let mut name = match (named, typed) {
        (Some(named), _) => named.to_string(),
        // With Ctrl or Alt the computer often writes something else, so take the key.
        (None, Some(typed)) if !ctrl && !alt && is_character(typed) => typed.to_string(),
        (None, _) if is_character(key) => key.to_string(),
        _ => return None,
    };
    if alt {
        name.insert_str(0, "alt+");
    }
    if ctrl {
        name.insert_str(0, "ctrl+");
    }
    Some(name)
}

/// The key on the device that writes this name, so that it can move when you type.
pub fn find(keys: &[Key], name: &str) -> Option<usize> {
    let name = if name.len() > 1 { name.trim_start_matches("ctrl+").trim_start_matches("alt+") } else { name };
    let lower = name.to_lowercase();
    keys.iter().position(|key| match key.does {
        Sends(plain, function, symbol) => plain == lower || function == name || symbol == name,
        Modifies(_) => false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn named(wanted: &str) -> Does {
        let keys = keys();
        keys[find(&keys, wanted).expect("the key exists")].does
    }

    #[test]
    fn there_are_46_keys_on_the_body() {
        let keys = keys();
        assert_eq!(keys.len(), 46);
        for key in keys {
            assert!(key.x > key.width / 2.0 && key.x + key.width / 2.0 < BODY.0);
            assert!(key.y > key.height / 2.0 && key.y + key.height / 2.0 < BODY.1);
        }
    }

    #[test]
    fn layers_send_what_the_labels_say() {
        let function = Held { function: true, ..Held::default() };
        let symbol = Held { symbol: true, ..Held::default() };
        let shift = Held { shift: true, ..Held::default() };
        assert_eq!(name(named("f"), Held::default()).as_deref(), Some("f"));
        assert_eq!(name(named("f"), function).as_deref(), Some("up"));
        assert_eq!(name(named("f"), symbol).as_deref(), Some("f"));
        assert_eq!(name(named("h"), symbol).as_deref(), Some("<"));
        assert_eq!(name(named("h"), shift).as_deref(), Some("H"));
        assert_eq!(name(named("enter"), shift).as_deref(), Some("enter"));
        assert_eq!(name(Modifies(Modifier::Fn), function), None);
    }

    #[test]
    fn every_printable_character_can_be_typed() {
        let keys = keys();
        for code in 33u8..127 {
            let character = (code as char).to_string();
            assert!(find(&keys, &character).is_some(), "no key writes {character}");
        }
    }

    #[test]
    fn computer_keys_become_kit_names() {
        assert_eq!(from_computer("escape", None, false, false).as_deref(), Some("esc"));
        assert_eq!(from_computer("1", Some("!"), false, false).as_deref(), Some("!"));
        assert_eq!(from_computer("c", Some("\u{3}"), true, false).as_deref(), Some("ctrl+c"));
        assert_eq!(from_computer("space", Some(" "), false, false).as_deref(), Some("space"));
        assert_eq!(from_computer("é", Some("é"), false, false), None);
    }

    #[test]
    fn a_plus_is_a_key_and_not_a_modifier() {
        let keys = keys();
        assert_eq!(find(&keys, "+"), find(&keys, "t"));
        assert_eq!(find(&keys, "ctrl+c"), find(&keys, "c"));
    }
}
