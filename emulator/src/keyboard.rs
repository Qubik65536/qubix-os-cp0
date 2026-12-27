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

/// What a key does. Linux sends the values 1, 2 and 0; the event protocol has the words.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum KeyState {
    Down,
    /// Held, and sent again by the keyboard's auto-repeat.
    Repeat,
    Up,
}

impl KeyState {
    pub fn word(self) -> &'static str {
        match self {
            KeyState::Down => "down",
            KeyState::Repeat => "repeat",
            KeyState::Up => "up",
        }
    }

    /// The value of a `struct input_event` of Linux, which only the stock interface sends.
    #[cfg(unix)]
    pub fn value(self) -> i32 {
        match self {
            KeyState::Down => 1,
            KeyState::Repeat => 2,
            KeyState::Up => 0,
        }
    }
}

/// Puts the modifiers in front of a key name, in the order the protocol reads them:
/// `ctrl+alt+shift+sym+a`. `fn+` stands right before the key already.
fn with_modifiers(mut name: String, ctrl: bool, alt: bool, shift: bool, sym: bool) -> String {
    for (prefix, is_down) in [("sym+", sym), ("shift+", shift), ("alt+", alt), ("ctrl+", ctrl)] {
        if is_down {
            name.insert_str(0, prefix);
        }
    }
    name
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

    /// These and those of another keyboard.
    pub fn with(self, other: Self) -> Self {
        Self {
            shift: self.shift || other.shift,
            function: self.function || other.function,
            symbol: self.symbol || other.symbol,
            ctrl: self.ctrl || other.ctrl,
            alt: self.alt || other.alt,
        }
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

/// What Shift types with a number, as on a PC keyboard: `!` for `1`.
fn shifted_digit(base: &str) -> Option<char> {
    "1234567890".find(base).filter(|_| base.len() == 1).and_then(|index| "!@#$%^&*()".chars().nth(index))
}

/// The key name that an action produces with these modifiers. A modifier produces none. Fn with
/// a key that has nothing on the Fn layer, such as Tab or R, keeps the Fn: `fn+tab`, `fn+r`. Shift
/// is sent as `shift+`, and the app types a letter with it as its capital. Sym is sent as
/// `sym+` with the character of its layer, such as `sym+!`, as the device reports it.
pub fn key_name(action: KeyAction, modifiers: StickyModifiers) -> Option<String> {
    let Input(base, function, symbol) = action else {
        return None;
    };
    let is_on_layer = modifiers.function && !function.is_empty();
    let name = if is_on_layer {
        function.to_string()
    } else if modifiers.symbol && !symbol.is_empty() {
        symbol.to_string()
    } else if let (true, Some(typed)) = (modifiers.shift, shifted_digit(base)) {
        typed.to_string()
    } else {
        base.to_string()
    };
    let name = if modifiers.function && !is_on_layer { format!("fn+{name}") } else { name };
    Some(with_modifiers(name, modifiers.ctrl, modifiers.alt, modifiers.shift, modifiers.symbol))
}

/// The key name for a keystroke on the host computer. `key` is the key itself and `typed` the
/// character that it produces. A letter typed with Shift is sent as `shift+a`.
pub fn from_host_key(key: &str, typed: Option<&str>, ctrl: bool, alt: bool, shift: bool) -> Option<String> {
    let named = match key {
        "escape" => Some("esc"),
        "pageup" => Some("pgup"),
        "pagedown" => Some("pgdn"),
        "enter" | "tab" | "backspace" | "space" | "delete" | "insert" | "up" | "down" | "left" | "right" | "home"
        | "end" | "f1" | "f2" | "f3" | "f4" | "f5" | "f6" | "f7" | "f8" | "f9" | "f10" | "f11" | "f12" => Some(key),
        _ => None,
    };
    let is_character = |text: &str| text.len() == 1 && text.as_bytes()[0].is_ascii_graphic();
    let name = match (named, typed) {
        (Some(named), _) => named.to_string(),
        // With Ctrl or Alt the host often produces another character, so use the key itself.
        (None, Some(typed)) if !ctrl && !alt && is_character(typed) => typed.to_string(),
        (None, _) if is_character(key) => key.to_string(),
        _ => return None,
    };
    let name = if shift { name.to_lowercase() } else { name };
    Some(with_modifiers(name, ctrl, alt, shift, false))
}

/// The key name for a keystroke on the host computer while modifiers of the device are clicked:
/// the key then does what the key of the device with its legend does.
pub fn from_both(
    keys: &[Key],
    key: &str,
    typed: Option<&str>,
    host: StickyModifiers,
    clicked: StickyModifiers,
) -> Option<String> {
    if clicked == StickyModifiers::default() {
        return from_host_key(key, typed, host.ctrl, host.alt, host.shift);
    }
    let all = clicked.with(host);
    // Without what the host's own layers make of it.
    let base = from_host_key(key, None, false, false, false)?;
    let on_device = keys.iter().find(|key| matches!(key.action, Input(own, ..) if own == base));
    match on_device {
        Some(on_device) => key_name(on_device.action, all),
        // The device has it on a layer of its own, such as an arrow, or not at all. Fn stays with a character, as it does
        // there: see keepsFunction in kit/keyboard.zig.
        None if all.function && base.len() == 1 => {
            Some(with_modifiers(format!("fn+{base}"), all.ctrl, all.alt, all.shift, all.symbol))
        }
        None => Some(with_modifiers(base, all.ctrl, all.alt, all.shift, all.symbol)),
    }
}

/// The protocol's line for the modifiers that are down, such as `modifiers shift fn`.
pub fn modifiers_line(modifiers: StickyModifiers) -> String {
    let named = [
        ("ctrl", modifiers.ctrl),
        ("alt", modifiers.alt),
        ("shift", modifiers.shift),
        ("sym", modifiers.symbol),
        ("fn", modifiers.function),
    ];
    let down: Vec<&str> = named.iter().filter(|(_, is_down)| *is_down).map(|(name, _)| *name).collect();
    format!("modifiers {}", if down.is_empty() { "none".to_string() } else { down.join(" ") })
}

/// A key name without its modifiers: `ctrl+shift+a` is `a`. A `+` alone is a key.
pub fn without_modifiers(name: &str) -> &str {
    let mut name = name;
    for prefix in ["ctrl+", "alt+", "shift+", "sym+", "fn+"] {
        if name.len() > prefix.len() {
            name = name.strip_prefix(prefix).unwrap_or(name);
        }
    }
    name
}

/// A key name for a list that others may see: a key that types says only that it does. With Ctrl or
/// Alt it is a command, and shows. So does Fn+Space, but not Fn with a letter, as a form types that letter.
pub fn without_character(name: &str) -> &str {
    let key = without_modifiers(name);
    let types = key.chars().count() == 1 || (key == "space" && !name.contains("fn+"));
    if types && !name.starts_with("ctrl+") && !name.starts_with("alt+") { "Character" } else { name }
}

/// The key of the device that produces this name, so that it moves when you type on the host.
pub fn find(keys: &[Key], name: &str) -> Option<usize> {
    let name = without_modifiers(name);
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
        assert_eq!(key_name(named("f"), symbol).as_deref(), Some("sym+f"));
        assert_eq!(key_name(named("h"), symbol).as_deref(), Some("sym+<"));
        assert_eq!(key_name(named("1"), StickyModifiers { shift: true, ..symbol }).as_deref(), Some("shift+sym+!"));
        assert_eq!(key_name(named("h"), shift).as_deref(), Some("shift+h"));
        assert_eq!(key_name(named("1"), shift).as_deref(), Some("shift+!"));
        assert_eq!(key_name(named("0"), shift).as_deref(), Some("shift+)"));
        assert_eq!(key_name(named("enter"), shift).as_deref(), Some("shift+enter"));
        let all = StickyModifiers { ctrl: true, alt: true, ..shift };
        assert_eq!(
            key_name(named("tab"), StickyModifiers { function: true, ..all }).as_deref(),
            Some("ctrl+alt+shift+fn+tab")
        );
        assert_eq!(key_name(Modify(Modifier::Fn), function), None);
        assert_eq!(key_name(named("tab"), function).as_deref(), Some("fn+tab"));
        assert_eq!(key_name(named("space"), function).as_deref(), Some("fn+space"));
        // The keys with nothing on their Fn layer keep the Fn, as Linux says it on the device.
        for name in ["r", "t", "y", "g", "v"] {
            assert_eq!(key_name(named(name), function), Some(format!("fn+{name}")));
        }
        assert_eq!(key_name(named("r"), StickyModifiers { shift: true, ..function }).as_deref(), Some("shift+fn+r"));
        assert_eq!(key_name(named("r"), StickyModifiers { symbol: true, ..function }).as_deref(), Some("sym+fn+-"));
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
        assert_eq!(from_host_key("escape", None, false, false, false).as_deref(), Some("esc"));
        assert_eq!(from_host_key("1", Some("!"), false, false, true).as_deref(), Some("shift+!"));
        assert_eq!(from_host_key("c", Some("\u{3}"), true, false, false).as_deref(), Some("ctrl+c"));
        assert_eq!(from_host_key("space", Some(" "), false, false, false).as_deref(), Some("space"));
        assert_eq!(from_host_key("a", Some("A"), false, false, true).as_deref(), Some("shift+a"));
        assert_eq!(from_host_key("tab", None, true, false, true).as_deref(), Some("ctrl+shift+tab"));
        assert_eq!(from_host_key("é", Some("é"), false, false, false), None);
    }

    #[test]
    fn a_clicked_modifier_counts_for_a_key_of_the_host() {
        let keys = keys();
        let none = StickyModifiers::default();
        let function = StickyModifiers { function: true, ..none };
        let symbol = StickyModifiers { symbol: true, ..none };
        let shift = StickyModifiers { shift: true, ..none };
        let ctrl = StickyModifiers { ctrl: true, ..none };
        let name = |key, typed, host, clicked| from_both(&keys, key, typed, host, clicked);
        assert_eq!(name("h", Some("h"), none, function).as_deref(), Some("help"));
        assert_eq!(name("tab", None, none, function).as_deref(), Some("fn+tab"));
        assert_eq!(name("r", Some("r"), none, function).as_deref(), Some("fn+r"));
        assert_eq!(name("v", Some("V"), shift, function).as_deref(), Some("shift+fn+v"));
        assert_eq!(name("[", Some("["), none, function).as_deref(), Some("fn+["));
        assert_eq!(name("up", None, none, function).as_deref(), Some("up"));
        assert_eq!(name("1", Some("1"), none, shift).as_deref(), Some("shift+!"));
        assert_eq!(name("a", Some("a"), none, symbol).as_deref(), Some("sym+;"));
        assert_eq!(name("a", Some("a"), none, shift).as_deref(), Some("shift+a"));
        // One clicked and one held.
        assert_eq!(name("c", Some("C"), shift, ctrl).as_deref(), Some("ctrl+shift+c"));
        assert_eq!(name("f", Some("F"), shift, function).as_deref(), Some("shift+up"));
        // A key that the device has on a layer only.
        assert_eq!(name("up", None, none, shift).as_deref(), Some("shift+up"));
        assert_eq!(name("[", Some("["), none, ctrl).as_deref(), Some("ctrl+["));
        // Without a click nothing changes.
        assert_eq!(name("1", Some("!"), shift, none).as_deref(), Some("shift+!"));
        assert_eq!(name("é", Some("é"), none, function), None);
    }

    #[test]
    fn a_list_names_no_character_that_was_typed() {
        for name in ["a", "shift+a", "sym+!", "+", "shift++", "space", "shift+space", "fn+r", "shift+fn+r", "fn++"] {
            assert_eq!(without_character(name), "Character", "{name}");
        }
        for name in ["enter", "shift+tab", "ctrl+c", "alt+x", "f1", "up", "backspace", "fn+space"] {
            assert_eq!(without_character(name), name);
        }
    }

    #[test]
    fn a_plus_is_a_key_and_not_a_modifier() {
        let keys = keys();
        assert_eq!(find(&keys, "+"), find(&keys, "t"));
        assert_eq!(find(&keys, "ctrl+c"), find(&keys, "c"));
        assert_eq!(find(&keys, "ctrl+shift+a"), find(&keys, "a"));
        assert_eq!(without_modifiers("shift++"), "+");
        assert_eq!(find(&keys, "sym+!"), find(&keys, "1"));
        assert_eq!(without_modifiers("sym++"), "+");
        // The key on the skin still goes down with it.
        assert_eq!(find(&keys, "fn+r"), find(&keys, "r"));
    }
}
