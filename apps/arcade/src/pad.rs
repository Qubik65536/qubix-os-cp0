//! The keys of a game: which are down, and which went down since the last step of the game. Each key counts for itself, so
//! that Z still steers after a tap of the left arrow. The kit gives a release the name of its press, also when Fn changed meanwhile.

use qubix::{key, Key};

use crate::bounded::Bounded;
use crate::held::Direction;

/// What a game hears. F, X, Z and C, and W, A, S and D, always arrive as directions.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Button {
    #[default]
    Space,
    Enter,
    Up,
    Right,
    Down,
    Left,
    /// Any other letter, as a small one.
    Letter(char),
}

impl Button {
    pub fn of(direction: Direction) -> Button {
        [Button::Up, Button::Right, Button::Down, Button::Left][direction as usize]
    }
}

const SPACE: u32 = 26;
const ENTER: u32 = 27;
const UP: u32 = 28;
const RIGHT: u32 = 29;
const DOWN: u32 = 30;
const LEFT: u32 = 31;

fn bit(letter: char) -> u32 {
    1 << (letter as u32 - 'a' as u32)
}

/// The keys that do what a button says, as bits.
fn mask(button: Button) -> u32 {
    match button {
        Button::Space => 1 << SPACE,
        Button::Enter => 1 << ENTER,
        Button::Up => 1 << UP | bit('f') | bit('w'),
        Button::Right => 1 << RIGHT | bit('c') | bit('d'),
        Button::Down => 1 << DOWN | bit('x') | bit('s'),
        Button::Left => 1 << LEFT | bit('z') | bit('a'),
        Button::Letter(letter) if letter.is_ascii_lowercase() => bit(letter),
        Button::Letter(_) => 0,
    }
}

/// The key as a bit. An arrow has one of its own, as a PC keyboard has it beside F, X, Z and C.
fn bit_of(key: &Key) -> Option<u32> {
    match key.named {
        key::UP => Some(1 << UP),
        key::RIGHT => Some(1 << RIGHT),
        key::DOWN => Some(1 << DOWN),
        key::LEFT => Some(1 << LEFT),
        key::SPACE => Some(1 << SPACE),
        key::ENTER => Some(1 << ENTER),
        _ => key.character().map(|letter| letter.to_ascii_lowercase()).filter(char::is_ascii_lowercase).map(bit),
    }
}

#[derive(Clone, Debug, Default)]
pub struct Pad {
    down: u32,
    /// They went down since the last step, and may be up again. A short tap counts for one step.
    tapped: u32,
    /// Each with its letter, for a game that tells F from W.
    presses: Bounded<(Button, Option<char>), 8>,
}

impl Pad {
    /// Takes a key. A press with Ctrl or Alt is none for a game, but letting go always counts.
    pub fn handle(&mut self, key: &Key) {
        if !key.down {
            self.down &= !bit_of(key).unwrap_or(0);
            return;
        }
        if key.repeat || key.ctrl || key.alt {
            return;
        }
        let Some(bit) = bit_of(key) else { return };
        self.down |= bit;
        self.tapped |= bit;
        let letter = key.character().map(|letter| letter.to_ascii_lowercase());
        let button = match (Direction::of(key), key.named) {
            (Some(direction), _) => Button::of(direction),
            (None, key::SPACE) => Button::Space,
            (None, key::ENTER) => Button::Enter,
            _ => Button::Letter(letter.unwrap_or(' ')),
        };
        if self.presses.is_full() {
            self.presses.take_first();
        }
        self.presses.push((button, letter));
    }

    /// The next key that went down, the oldest one first.
    pub fn take(&mut self) -> Option<Button> {
        self.take_with_letter().map(|(button, _)| button)
    }

    /// As `take`, and with the small letter of the key, if it has one.
    pub fn take_with_letter(&mut self) -> Option<(Button, Option<char>)> {
        self.presses.take_first()
    }

    pub fn is_down(&self, button: Button) -> bool {
        (self.down | self.tapped) & mask(button) != 0
    }

    /// -1 for the first button, 1 for the second one, and 0 for none or both.
    pub fn axis(&self, less: Button, more: Button) -> i32 {
        self.is_down(more) as i32 - self.is_down(less) as i32
    }

    /// A step of the game has seen the taps.
    pub fn settle(&mut self) {
        self.tapped = 0;
    }

    /// Lets go of all: nobody tells a game about a key that comes up behind another app.
    pub fn clear(&mut self) {
        *self = Pad::default();
    }

    pub fn is_clear(&self) -> bool {
        self.down | self.tapped == 0 && self.presses.is_empty()
    }
}

/// Repeats a held key, as the device sends no repeats of its own: once after `wait`, and then after each `every`.
#[derive(Clone, Copy, Debug)]
pub struct Repeat {
    wait: u32,
    every: u32,
    /// Milliseconds until the next one.
    left: u32,
}

impl Repeat {
    pub const fn new(wait: u32, every: u32) -> Repeat {
        Repeat { wait, every, left: wait }
    }

    /// Starts over, as when another key goes down.
    pub fn restart(&mut self) {
        self.left = self.wait;
    }

    /// How often the key repeats in this step. The press itself isn't one of them.
    pub fn step(&mut self, is_down: bool, ms: u32) -> u32 {
        if !is_down {
            self.restart();
            return 0;
        }
        let mut count = 0;
        let mut ms = ms;
        while ms >= self.left {
            ms -= self.left;
            self.left = self.every.max(1);
            count += 1;
        }
        self.left -= ms;
        count
    }
}

#[cfg(test)]
mod tests {
    use super::{Button, Pad, Repeat};
    use qubix::{key, Key};

    fn up(key: Key) -> Key {
        Key { down: false, ..key }
    }

    #[test]
    fn both_groups_of_keys_are_directions_and_other_letters_are_letters() {
        let mut pad = Pad::default();
        for (letters, button) in
            [("fwFW", Button::Up), ("cdCD", Button::Right), ("xsXS", Button::Down), ("zaZA", Button::Left)]
        {
            for letter in letters.chars() {
                pad.handle(&Key::typed(letter));
                assert_eq!(pad.take(), Some(button));
                assert!(pad.is_down(button));
                pad.handle(&up(Key::typed(letter)));
                pad.settle();
                assert!(pad.is_clear());
            }
        }
        pad.handle(&Key::typed('K'));
        assert_eq!((pad.take(), pad.take()), (Some(Button::Letter('k')), None));
        pad.handle(&Key::typed('1'));
        assert_eq!(pad.take(), None);
    }

    #[test]
    fn a_short_tap_counts_for_one_step() {
        let mut pad = Pad::default();
        pad.handle(&Key::typed('z'));
        pad.handle(&up(Key::typed('z')));
        assert_eq!(pad.axis(Button::Left, Button::Right), -1);
        pad.settle();
        assert_eq!(pad.axis(Button::Left, Button::Right), 0);
    }

    #[test]
    fn a_held_key_still_steers_after_a_tap_of_another_one() {
        let (z, a, left) = (Key::typed('z'), Key::typed('a'), Key::named(key::LEFT));
        for (held, tapped) in
            [(z, left), (left, z), (a, left), (z, a), (a, Key::typed(';')), (a, Key::named(key::MUTE))]
        {
            let mut pad = Pad::default();
            pad.handle(&held);
            pad.handle(&tapped);
            pad.handle(&up(tapped));
            pad.settle();
            assert_eq!(pad.axis(Button::Left, Button::Right), -1, "{held:?} {tapped:?}");
            pad.handle(&up(held));
            while pad.take().is_some() {}
            assert!(pad.is_clear(), "{held:?} {tapped:?}");
        }
    }

    #[test]
    fn letting_go_counts_with_ctrl_and_without_shift() {
        for (press, release) in
            [(Key::typed('A'), Key::typed('a')), (Key::named(key::SPACE), Key { ctrl: true, ..Key::named(key::SPACE) })]
        {
            let mut pad = Pad::default();
            pad.handle(&press);
            pad.handle(&up(release));
            pad.settle();
            while pad.take().is_some() {}
            assert!(pad.is_clear(), "{press:?}");
        }
    }

    #[test]
    fn repeats_and_keys_with_ctrl_or_alt_are_no_presses_and_the_oldest_is_forgotten() {
        let mut pad = Pad::default();
        let key = Key::typed('k');
        for other in [Key { repeat: true, ..key }, Key { ctrl: true, ..key }, Key { alt: true, ..key }] {
            pad.handle(&other);
        }
        assert!(pad.is_clear());
        pad.handle(&key);
        (0..8).for_each(|_| pad.handle(&Key::typed('l')));
        assert_eq!(pad.take(), Some(Button::Letter('l')));
        pad.clear();
        assert!(pad.is_clear());
    }

    #[test]
    fn a_held_key_waits_and_then_repeats() {
        let mut repeat = Repeat::new(100, 30);
        let counts: Vec<u32> = (0..10).map(|_| repeat.step(true, 20)).collect();
        assert_eq!(counts, [0, 0, 0, 0, 1, 0, 1, 1, 0, 1]);
        assert_eq!((repeat.step(false, 20), repeat.step(true, 99), repeat.step(true, 1)), (0, 0, 1));
    }
}
