//! The keys that are down. The device tells when a key goes down and up, so a tank can drive for as long as its
//! key is held.

use qubix::{key, Key};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Direction {
    Up,
    Right,
    Down,
    Left,
}

impl Direction {
    pub const ALL: [Direction; 4] = [Direction::Up, Direction::Right, Direction::Down, Direction::Left];

    /// F, X, Z and C, on which the arrows are printed, or the arrows that Fn makes of them.
    pub fn of(key: &Key) -> Option<Direction> {
        if key.ctrl || key.alt {
            return None;
        }
        match (key.character().map(|character| character.to_ascii_lowercase()), key.named) {
            (Some('f'), _) | (None, key::UP) => Some(Direction::Up),
            (Some('c'), _) | (None, key::RIGHT) => Some(Direction::Right),
            (Some('x'), _) | (None, key::DOWN) => Some(Direction::Down),
            (Some('z'), _) | (None, key::LEFT) => Some(Direction::Left),
            _ => None,
        }
    }

    pub fn opposite(self) -> Direction {
        Direction::ALL[(self as usize + 2) % 4]
    }

    /// The step to the neighbour, down being larger.
    pub fn step(self) -> (i32, i32) {
        [(0, -1), (1, 0), (0, 1), (-1, 0)][self as usize]
    }
}

/// The directions that are down, the last one pressed first.
#[derive(Clone, Default, Debug)]
pub struct Held {
    order: Vec<Direction>,
}

impl Held {
    /// Takes a key. True when it is one of the directions.
    pub fn handle(&mut self, key: &Key) -> bool {
        // Letting go counts with Ctrl or Alt too, or the key would stay down.
        let plain = Key { ctrl: false, alt: false, ..*key };
        let Some(direction) = Direction::of(if key.down { key } else { &plain }) else { return false };
        if !key.down {
            self.order.retain(|held| *held != direction);
        } else if !key.repeat {
            self.order.retain(|held| *held != direction);
            self.order.insert(0, direction);
        }
        true
    }

    /// The direction pressed last among those still down.
    pub fn direction(&self) -> Option<Direction> {
        self.order.first().copied()
    }

    pub fn is_down(&self, direction: Direction) -> bool {
        self.order.contains(&direction)
    }

    /// Lets go of all, as when the game leaves the front and won't hear of the release.
    pub fn clear(&mut self) {
        self.order.clear();
    }
}

#[cfg(test)]
mod tests {
    use super::{Direction, Held};
    use qubix::{key, Key};

    #[test]
    fn the_last_key_pressed_counts_until_it_is_let_go() {
        let mut held = Held::default();
        assert!(held.handle(&Key::typed('F')));
        held.handle(&Key::named(key::RIGHT));
        held.handle(&Key { repeat: true, ..Key::typed('f') });
        assert_eq!(held.direction(), Some(Direction::Right));
        held.handle(&Key { down: false, ctrl: true, ..Key::typed('c') });
        assert_eq!(held.direction(), Some(Direction::Up));
        assert!(!held.handle(&Key::typed('q')));
        held.clear();
        assert_eq!(held.direction(), None);
    }

    #[test]
    fn opposites_and_steps_agree() {
        for direction in Direction::ALL {
            let ((x, y), (back_x, back_y)) = (direction.step(), direction.opposite().step());
            assert_eq!((x + back_x, y + back_y), (0, 0));
        }
    }
}
