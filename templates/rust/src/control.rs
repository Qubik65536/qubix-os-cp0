//! What the components share: states along the top, which the guide picks, a line for
//! the result of the last action, and the hint bar. Control is that frame; the functions after
//! it read the keys that change a control. The demo keeps every key but Esc, so F/X can move
//! through a menu and letters can type into a field.

use std::borrow::Cow;
use std::marker::PhantomData;

use crate::demo::Reply;
use crate::ui::{self, Direction};
use qubix::{key, Element, Hint, Key, Role, Space, TabStyle, TabsOptions, TabsState, Ui, COMPACT_HEIGHT};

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

/// The states along the top, `selected` marked, as the demo and its guide show them.
pub fn strip<'frame>(ui: &Ui<'frame>, selected: &TabsState, names: &[&str]) -> Element<'frame> {
    let names: Vec<String> = names.iter().map(|name| words(name)).collect();
    let labels: Vec<&str> = names.iter().map(String::as_str).collect();
    ui.tabs(selected, &labels, TabsOptions { style: TabStyle::Segmented, ..TabsOptions::default() })
}

/// Lets the guide pick the states of the demo's field `control`: write
/// `guide_picks_states!();` in its `impl Demo`. After a pick, the demo's state_changed sets
/// what the new state starts with.
macro_rules! guide_picks_states {
    () => {
        fn states(&self) -> &'static [&'static str] {
            self.control.names()
        }

        fn state(&self) -> usize {
            self.control.index()
        }

        fn pick(&mut self, index: usize) {
            self.control.select(index);
            self.state_changed();
        }
    };
}
pub(crate) use guide_picks_states;

/// The frame of a control demo: its states along the top, the control in the middle, the
/// result of the last key under it, and the hints. The guide picks the state (see
/// guide_picks_states).
pub struct Control<S: States> {
    pub states: TabsState,
    /// What the last key did, or why it did nothing: a text such as "Saved", or one made with
    /// format!, both with .into().
    pub result: Cow<'static, str>,
    kind: PhantomData<S>,
}

impl<S: States> Default for Control<S> {
    fn default() -> Self {
        Control { states: TabsState::new(), result: "".into(), kind: PhantomData }
    }
}

impl<S: States> Control<S> {
    pub fn state(&self) -> S {
        S::ALL[self.states.selected as usize]
    }

    pub fn index(&self) -> usize {
        self.states.selected as usize
    }

    pub fn names(&self) -> &'static [&'static str] {
        S::NAMES
    }

    /// Moves to another state, as the guide does, and clears the result.
    pub fn select(&mut self, index: usize) {
        self.states.selected = index.min(S::NAMES.len() - 1) as u32;
        self.result = "".into();
    }

    pub fn disabled(&self) -> bool {
        S::NAMES[self.states.selected as usize] == "Disabled"
    }

    /// The keys every control shares: Esc leaves. None when the key is the control's own.
    pub fn handle_key(&self, key: &Key) -> Option<Reply> {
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
        None
    }

    /// In the Disabled state, says that the key changes nothing. Returns whether it did.
    pub fn refused(&mut self) -> bool {
        if self.disabled() {
            self.result = DISABLED_RESULT.into();
        }
        self.disabled()
    }

    /// The control's own hints, then Fn+H while it fits, and the parts of the screen: the
    /// states above the control, or at the bottom under a room kept clear at the top.
    fn frame<'frame>(&self, ui: &Ui<'frame>, hints: &[Hint], control: Element<'frame>, states_below: bool) {
        ui.hints(hints);
        ui.hint("fn+h", "state");
        let strip = strip(ui, &self.states, S::NAMES);
        let body = ui.column().grow().center().child(control);
        let result = ui.text(&self.result).color(Role::Highlight).padding(Space::Small);
        if states_below {
            ui.add([ui.column().height(COMPACT_HEIGHT), body, result, strip]);
        } else {
            ui.add([strip, body, result]);
        }
    }

    /// The screen: the control's own hints, then Fn+H while it fits. A control that fills the
    /// width, such as a list or a table, lines up with the states above it; a narrower one
    /// sits in the middle.
    pub fn view<'frame>(&self, ui: &Ui<'frame>, hints: &[Hint], control: Element<'frame>) {
        self.frame(ui, hints, control, false);
    }

    /// The same screen for a control whose layer covers the top of the content, as a
    /// notification does: the layer's room stays clear, and the states go to the bottom.
    pub fn view_states_below<'frame>(&self, ui: &Ui<'frame>, hints: &[Hint], control: Element<'frame>) {
        self.frame(ui, hints, control, true);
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

/// F/X, or Fn with them, as -1 or +1: a move up or down a column of choices. Anything else
/// is 0.
pub fn row_step(key: &Key) -> i32 {
    match ui::direction(key) {
        Some(Direction::Up) => -1,
        Some(Direction::Down) => 1,
        _ => 0,
    }
}

/// Whether a key would act on the control: Enter, Z or C.
pub fn acts(key: &Key) -> bool {
    key.is(key::ENTER) || step(key) != 0
}

/// Whether a key would act on a column of choices: Enter, F or X.
pub fn acts_on_rows(key: &Key) -> bool {
    key.is(key::ENTER) || row_step(key) != 0
}

/// An index moved by one within count, wrapping at both ends.
fn wrapped(index: usize, count: usize, by: i32) -> usize {
    (index as i32 + by + count as i32) as usize % count
}

/// Moves an index by Z/C within count, wrapping at both ends.
pub fn cycle(index: usize, count: usize, key: &Key) -> usize {
    wrapped(index, count, step(key))
}

/// Moves an index by F/X within count, wrapping at both ends, for rows down the screen.
pub fn cycle_rows(index: usize, count: usize, key: &Key) -> usize {
    wrapped(index, count, row_step(key))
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
    fn f_and_x_are_the_controls_own_and_disabled_refuses() {
        let mut control = Control::<State> { result: "Saved".into(), ..Control::default() };
        assert_eq!(control.handle_key(&Key::named(key::ENTER)), None);
        // A held Enter acts once, and moving repeats.
        assert_eq!(control.handle_key(&Key { repeat: true, ..Key::named(key::ENTER) }), Some(Reply::Stay));
        assert_eq!(control.handle_key(&Key { repeat: true, ..Key::typed('x') }), None);
        assert_eq!(control.index(), 0);
        control.select(5);
        assert_eq!((control.state(), control.result.as_ref()), (State::Disabled, ""));
        assert!(control.refused());
        assert_eq!(control.result, DISABLED_RESULT);
        assert_eq!(control.handle_key(&Key::named(key::ESC)), Some(Reply::Leave));
    }
}
