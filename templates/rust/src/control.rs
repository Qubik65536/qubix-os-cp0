//! What the proposed controls share: states along the top that F/X steps through, a line for
//! the result of the last action, and the hint bar. Control is that frame; the functions after
//! it read the keys that change a control.

use std::borrow::Cow;
use std::marker::PhantomData;

use crate::demo::Reply;
use crate::qubix::{key, Element, Hint, Key, Role, Space, TabStyle, TabsOptions, TabsState, Ui};
use crate::ui::{self, Direction};

/// What a key does in the Disabled state, which every control has.
pub const DISABLED_RESULT: &str = "Disabled: no change";

/// The states of a control demo, such as Normal, Mixed and Disabled. The one named Disabled
/// refuses every key. states! writes this for an enum.
pub trait States: Copy + PartialEq + 'static {
    const ALL: &'static [Self];
    /// Their names, in the same order, such as "NoText".
    const NAMES: &'static [&'static str];
}

/// Declares the states of a control demo: `states!(State: Normal, NoText, Disabled);` makes an
/// enum State with these values, in this order. The strip shows them as Normal, No text and
/// Disabled.
macro_rules! states {
    ($name:ident: $($state:ident),+ $(,)?) => {
        #[derive(Clone, Copy, PartialEq, Eq, Debug)]
        enum $name {
            $($state),+
        }

        impl $crate::control::States for $name {
            const ALL: &'static [Self] = &[$($name::$state),+];
            const NAMES: &'static [&'static str] = &[$(stringify!($state)),+];
        }
    };
}
pub(crate) use states;

/// A name such as NoText or Step5 in words, as the strip shows it: "No text", "Step 5".
fn words(name: &str) -> String {
    let mut words = String::new();
    let mut previous = ' ';
    for (index, character) in name.chars().enumerate() {
        let starts_word = character.is_ascii_uppercase() || (character.is_ascii_digit() && !previous.is_ascii_digit());
        if index > 0 && starts_word {
            words.push(' ');
            words.push(character.to_ascii_lowercase());
        } else {
            words.push(character);
        }
        previous = character;
    }
    words
}

/// The frame of a control demo: its states along the top, the control in the middle, the
/// result of the last key under it, and the hints.
pub struct Control<S: States> {
    pub states: TabsState,
    /// What the last key did, or why it did nothing: a text such as "Saved", or one made with
    /// format!, both with .into().
    pub result: Cow<'static, str>,
    /// The last key moved to another state, so a demo can reset what the state starts with.
    pub changed: bool,
    kind: PhantomData<S>,
}

impl<S: States> Default for Control<S> {
    fn default() -> Self {
        Control {
            states: TabsState { vertical: true, ..TabsState::new() },
            result: "".into(),
            changed: false,
            kind: PhantomData,
        }
    }
}

impl<S: States> Control<S> {
    pub fn state(&self) -> S {
        S::ALL[self.states.selected as usize]
    }

    pub fn disabled(&self) -> bool {
        S::NAMES[self.states.selected as usize] == "Disabled"
    }

    /// The keys every control shares: Esc leaves, and F/X moves to another state and clears
    /// the result. None when the key is the control's own.
    pub fn handle_key(&mut self, key: &Key) -> Option<Reply> {
        self.changed = false;
        if !key.down {
            return Some(Reply::Stay);
        }
        // Moving and adjusting repeat while a key is held. Every other key acts once for each
        // press, so a held Enter checks a box once.
        if key.repeat && ui::direction(key).is_none() {
            return Some(Reply::Stay);
        }
        if key.is(key::ESC) {
            return Some(Reply::Leave);
        }
        self.states.handle_key(key, S::NAMES.len())?;
        self.result = "".into();
        self.changed = true;
        Some(Reply::Stay)
    }

    /// In the Disabled state, says that the key changes nothing. Returns whether it did.
    pub fn refused(&mut self) -> bool {
        if self.disabled() {
            self.result = DISABLED_RESULT.into();
        }
        self.disabled()
    }

    /// The screen: the control's own hints, then F/X and Fn+H while they fit. A control that
    /// fills the width, such as a list or a table, lines up with the states above it; a
    /// narrower one sits in the middle.
    pub fn view<'frame>(&self, ui: &Ui<'frame>, hints: &[Hint], control: Element<'frame>) {
        ui.hints(hints);
        ui.hint("f/x", "state");
        ui.hint("fn+h", "help");
        let names: Vec<String> = S::NAMES.iter().map(|name| words(name)).collect();
        let labels: Vec<&str> = names.iter().map(String::as_str).collect();
        ui.add([
            ui.tabs(&self.states, &labels, TabsOptions { style: TabStyle::Segmented, ..TabsOptions::default() }),
            ui.column().grow().center().child(control),
            ui.text(&self.result).color(Role::Highlight).padding(Space::Small),
        ]);
    }
}

/// Z/C, or Fn with them, as -1 or +1. Anything else is 0.
pub fn step(key: &Key) -> i32 {
    match ui::direction(key) {
        Some(Direction::Left) => -1,
        Some(Direction::Right) => 1,
        _ => 0,
    }
}

pub fn acts(key: &Key) -> bool {
    key.is(key::ENTER) || step(key) != 0
}

pub fn cycle(index: usize, count: usize, key: &Key) -> usize {
    (index as i32 + step(key) + count as i32) as usize % count
}

pub fn adjust(value: i32, amount: i32, low: i32, high: i32, key: &Key) -> i32 {
    (value + step(key) * amount).clamp(low, high)
}

#[cfg(test)]
mod tests {
    use super::*;

    states!(State: Normal, Disabled);

    #[test]
    fn the_strip_shows_names_in_words() {
        assert_eq!(words("Normal"), "Normal");
        assert_eq!(words("NoText"), "No text");
        assert_eq!(words("Step5"), "Step 5");
        assert_eq!(words("Jump100"), "Jump 100");
    }

    #[test]
    fn f_and_x_change_the_state_and_disabled_refuses() {
        let mut control = Control::<State> { result: "Saved".into(), ..Control::default() };
        assert_eq!(control.handle_key(&Key::named(key::ENTER)), None);
        assert_eq!(control.handle_key(&Key::typed('x')), Some(Reply::Stay));
        assert_eq!((control.state(), control.result.as_ref()), (State::Disabled, ""));
        assert!(control.refused());
        assert_eq!(control.result, DISABLED_RESULT);
        assert_eq!(control.handle_key(&Key::named(key::ESC)), Some(Reply::Leave));
    }
}
