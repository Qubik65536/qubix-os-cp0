//! The keyboard of the device: the position of each key and its input on each layer.
//!
//! The legends on the device show the layers: white or black is the base layer, orange is
//! Fn, blue is Sym. Key names such as `pgup` are those of the event protocol, see
//! kit/event.zig.

/// The size of the device skin, and the position and size of the display on it. All
/// positions are in the units of the skin images in assets.
pub const SKIN: (f32, f32) = (1108.0, 718.0);
pub const DISPLAY: (f32, f32, f32, f32) = (274.0, 42.0, 559.0, 297.0);

/// Keys that select a layer or modify the next key.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Modifier {
    Shift,
    Fn,
    Sym,
    Ctrl,
    Alt,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum KeyAction {
    Modify(Modifier),
    /// The key names on the base, Fn and Sym layers. Empty means that the layer has none.
    Input(&'static str, &'static str, &'static str),
}

#[derive(Clone, Copy, Debug)]
pub struct Key {
    /// The centre of the key.
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
    pub action: KeyAction,
}

/// Sticky modifiers: on the device, a tapped modifier applies to the next key only.
#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
pub struct StickyModifiers {
    pub shift: bool,
    pub function: bool,
    pub symbol: bool,
    pub ctrl: bool,
    pub alt: bool,
}

impl StickyModifiers {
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

use KeyAction::{Input, Modify};

const ROWS: [[KeyAction; 11]; 4] = [
    [
        Input("1", "f1", "!"),
        Input("2", "f2", "@"),
        Input("3", "f3", "#"),
        Input("4", "f4", "$"),
        Input("5", "f5", "%"),
        Input("6", "f6", "^"),
        Input("7", "f7", "&"),
        Input("8", "f8", "*"),
        Input("9", "f9", "("),
        Input("0", "f10", ")"),
        Input("backspace", "delete", ""),
    ],
    [
        Modify(Modifier::Sym),
        Input("q", "play", "~"),
        Input("w", "previous", "`"),
        Input("e", "next", "_"),
        Input("r", "", "-"),
        Input("t", "", "+"),
        Input("y", "", "="),
        Input("u", "darker", "["),
        Input("i", "brighter", "]"),
        Input("o", "f11", "{"),
        Input("p", "f12", "}"),
    ],
    [
        Modify(Modifier::Shift),
        Input("a", "mute", ";"),
        Input("s", "quieter", ":"),
        Input("d", "louder", "'"),
        Input("f", "up", ""),
        Input("g", "", "\""),
        Input("h", "help", "<"),
        Input("j", "screenshot", ">"),
        Input("k", "home", "\\"),
        Input("l", "pgup", "|"),
        Input("enter", "", ""),
    ],
    [
        Modify(Modifier::Fn),
        Modify(Modifier::Ctrl),
        Modify(Modifier::Alt),
        Input("z", "left", ""),
        Input("x", "down", ""),
        Input("c", "right", ""),
        Input("v", "", ","),
        Input("b", "insert", "."),
        Input("n", "end", "/"),
        Input("m", "pgdn", "?"),
        Input("space", "", ""),
    ],
];

/// All 46 keys: the four rows, then the two beside the screen.
pub fn keys() -> Vec<Key> {
    let mut keys = Vec::with_capacity(46);
    for (action, y) in ROWS.iter().zip([412.0, 498.0, 583.0, 667.0]) {
        for (column, action) in action.iter().enumerate() {
            let x = 61.0 + 98.4 * column as f32;
            keys.push(Key { x, y, width: 63.0, height: 37.0, action: *action });
        }
    }
    let side = |x, action| Key { x, y: 326.6, width: 62.0, height: 36.0, action };
    keys.push(side(60.9, Input("esc", "", "")));
    keys.push(side(1045.2, Input("tab", "", "")));
    keys
}

/// The key name that an action produces with these modifiers. A modifier produces none. Fn with
/// a named key that has nothing on the Fn layer, such as Tab, keeps the Fn: `fn+tab`.
pub fn key_name(action: KeyAction, modifiers: StickyModifiers) -> Option<String> {
    let Input(base, function, symbol) = action else {
        return None;
    };
    let mut name = if modifiers.function && !function.is_empty() {
        function.to_string()
    } else if modifiers.function && base.len() > 1 {
        format!("fn+{base}")
    } else if modifiers.symbol && !symbol.is_empty() {
        symbol.to_string()
    } else if modifiers.shift && base.len() == 1 {
        base.to_uppercase()
    } else {
        base.to_string()
    };
    if modifiers.alt {
        name.insert_str(0, "alt+");
    }
    if modifiers.ctrl {
        name.insert_str(0, "ctrl+");
    }
    Some(name)
}

/// The key name for a keystroke on the host computer. `key` is the key itself and `typed` the
/// character that it produces.
pub fn from_host_key(key: &str, typed: Option<&str>, ctrl: bool, alt: bool) -> Option<String> {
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
        // With Ctrl or Alt the host often produces another character, so use the key itself.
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

/// The key of the device that produces this name, so that it moves when you type on the host.
pub fn find(keys: &[Key], name: &str) -> Option<usize> {
    let name = if name.len() > 1 { name.trim_start_matches("ctrl+").trim_start_matches("alt+") } else { name };
    let lower = name.to_lowercase();
    keys.iter().position(|key| match key.action {
        Input(base, function, symbol) => base == lower || function == name || symbol == name,
        Modify(_) => false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn named(wanted: &str) -> KeyAction {
        let keys = keys();
        keys[find(&keys, wanted).expect("the key exists")].action
    }

    #[test]
    fn there_are_46_keys_on_the_skin() {
        let keys = keys();
        assert_eq!(keys.len(), 46);
        for key in keys {
            assert!(key.x > key.width / 2.0 && key.x + key.width / 2.0 < SKIN.0);
            assert!(key.y > key.height / 2.0 && key.y + key.height / 2.0 < SKIN.1);
        }
    }

    #[test]
    fn layers_match_the_legends() {
        let function = StickyModifiers { function: true, ..StickyModifiers::default() };
        let symbol = StickyModifiers { symbol: true, ..StickyModifiers::default() };
        let shift = StickyModifiers { shift: true, ..StickyModifiers::default() };
        assert_eq!(key_name(named("f"), StickyModifiers::default()).as_deref(), Some("f"));
        assert_eq!(key_name(named("f"), function).as_deref(), Some("up"));
        assert_eq!(key_name(named("f"), symbol).as_deref(), Some("f"));
        assert_eq!(key_name(named("h"), symbol).as_deref(), Some("<"));
        assert_eq!(key_name(named("h"), shift).as_deref(), Some("H"));
        assert_eq!(key_name(named("enter"), shift).as_deref(), Some("enter"));
        assert_eq!(key_name(Modify(Modifier::Fn), function), None);
        assert_eq!(key_name(named("tab"), function).as_deref(), Some("fn+tab"));
        assert_eq!(key_name(named("space"), function).as_deref(), Some("fn+space"));
        assert_eq!(key_name(named("g"), function).as_deref(), Some("g"));
    }

    #[test]
    fn every_printable_character_has_a_key() {
        let keys = keys();
        for code in 33u8..127 {
            let character = (code as char).to_string();
            assert!(find(&keys, &character).is_some(), "no key produces {character}");
        }
    }

    #[test]
    fn host_keys_become_key_names() {
        assert_eq!(from_host_key("escape", None, false, false).as_deref(), Some("esc"));
        assert_eq!(from_host_key("1", Some("!"), false, false).as_deref(), Some("!"));
        assert_eq!(from_host_key("c", Some("\u{3}"), true, false).as_deref(), Some("ctrl+c"));
        assert_eq!(from_host_key("space", Some(" "), false, false).as_deref(), Some("space"));
        assert_eq!(from_host_key("é", Some("é"), false, false), None);
    }

    #[test]
    fn a_plus_is_a_key_and_not_a_modifier() {
        let keys = keys();
        assert_eq!(find(&keys, "+"), find(&keys, "t"));
        assert_eq!(find(&keys, "ctrl+c"), find(&keys, "c"));
    }
}
