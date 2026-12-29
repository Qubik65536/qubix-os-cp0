//! The keys of a game: which are down, and which went down since the last step of the game. It knows the keys by their
//! place on the keyboard. So F that comes up as the arrow of Fn+F is let go all the same, and no key stays down.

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

fn bit(letter: char) -> u32 {
    1 << (letter as u32 - 'a' as u32)
}

/// The keys that do what a button says, as bits.
fn mask(button: Button) -> u32 {
    match button {
        Button::Space => 1 << SPACE,
        Button::Enter => 1 << ENTER,
        Button::Up => bit('f') | bit('w'),
        Button::Right => bit('c') | bit('d'),
        Button::Down => bit('x') | bit('s'),
        Button::Left => bit('z') | bit('a'),
        Button::Letter(letter) if letter.is_ascii_lowercase() => bit(letter),
        Button::Letter(_) => 0,
    }
}

/// The place of a key, as a bit. The arrows are printed on F, X, Z and C.
fn place(key: &Key) -> Option<u32> {
    match key.named {
        key::UP => Some(bit('f')),
        key::DOWN => Some(bit('x')),
        key::LEFT => Some(bit('z')),
        key::RIGHT => Some(bit('c')),
        key::SPACE => Some(1 << SPACE),
        key::ENTER => Some(1 << ENTER),
        _ => key.character().map(|letter| letter.to_ascii_lowercase()).filter(char::is_ascii_lowercase).map(bit),
    }
}

/// The key that comes up with the name that Fn or Sym gives it, when one of them went down in the meantime.
fn place_behind(key: &Key) -> Option<u32> {
    place(key).or(match (key.named, key.character()) {
        (key::PGUP, _) | (_, Some('|')) => Some(bit('l')),
        (key::HOME, _) | (_, Some('\\')) => Some(bit('k')),
        (key::NEXT, _) | (_, Some('_')) => Some(bit('e')),
        (key::PREVIOUS, _) | (_, Some('`')) => Some(bit('w')),
        (key::MUTE, _) | (_, Some(';')) => Some(bit('a')),
        (key::QUIETER, _) | (_, Some(':')) => Some(bit('s')),
        (key::LOUDER, _) | (_, Some('\'')) => Some(bit('d')),
        _ => None,
    })
}

#[derive(Clone, Debug, Default)]
pub struct Pad {
    down: u32,
    /// They went down since the last step, and may be up again. A short tap counts for one step.
    tapped: u32,
    presses: Bounded<Button, 8>,
}

impl Pad {
    /// Takes a key. A press with Ctrl or Alt is none for a game, but letting go always counts.
    pub fn handle(&mut self, key: &Key) {
        if !key.down {
            self.down &= !place_behind(key).unwrap_or(0);
            return;
        }
        if key.repeat || key.ctrl || key.alt {
            return;
        }
        let Some(place) = place(key) else { return };
        self.down |= place;
        self.tapped |= place;
        let button = match (Direction::of(key), key.named) {
            (Some(direction), _) => Button::of(direction),
            (None, key::SPACE) => Button::Space,
            (None, key::ENTER) => Button::Enter,
            _ => Button::Letter(key.character().unwrap_or(' ').to_ascii_lowercase()),
        };
        if self.presses.is_full() {
            self.presses.take_first();
        }
        self.presses.push(button);
    }

    /// The next key that went down, the oldest one first.
    pub fn take(&mut self) -> Option<Button> {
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
    fn a_key_that_comes_up_on_another_layer_does_not_stay_down() {
        let mut pad = Pad::default();
        for (press, release) in [
            (Key::typed('f'), Key::named(key::UP)),
            (Key::named(key::LEFT), Key::typed('z')),
            (Key::typed('l'), Key::named(key::PGUP)),
            (Key::typed('a'), Key::typed(';')),
            (Key::named(key::SPACE), Key { ctrl: true, ..Key::named(key::SPACE) }),
        ] {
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
