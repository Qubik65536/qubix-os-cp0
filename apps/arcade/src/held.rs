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

    /// F, X, Z and C, on which the arrows are printed, or the arrows that Fn makes of them. W, A, S and D do the same:
    /// they are at the edge of the keyboard, where the left thumb lies when both hands hold the device.
    pub fn of(key: &Key) -> Option<Direction> {
        if key.ctrl || key.alt {
            return None;
        }
        match (key.character().map(|character| character.to_ascii_lowercase()), key.named) {
            (Some('f' | 'w'), _) | (None, key::UP) => Some(Direction::Up),
            (Some('c' | 'd'), _) | (None, key::RIGHT) => Some(Direction::Right),
            (Some('x' | 's'), _) | (None, key::DOWN) => Some(Direction::Down),
            (Some('z' | 'a'), _) | (None, key::LEFT) => Some(Direction::Left),
            _ => None,
        }
    }

    /// The key as a list of the kit knows it, so that W and S move there as they do in the games.
    pub fn for_list(key: &Key) -> Key {
        const ARROWS: [u32; 4] = [key::UP, key::RIGHT, key::DOWN, key::LEFT];
        match Direction::of(key) {
            Some(direction) => Key { down: key.down, repeat: key.repeat, ..Key::named(ARROWS[direction as usize]) },
            None => *key,
        }
    }

    /// Whether the key is one of W, A, S and D. Someone may slide from one group to the other without a stop.
    fn is_at_the_edge(key: &Key) -> bool {
        key.character().is_some_and(|letter| matches!(letter.to_ascii_lowercase(), 'w' | 'a' | 's' | 'd'))
    }

    pub fn opposite(self) -> Direction {
        Direction::ALL[(self as usize + 2) % 4]
    }

    /// The step to the neighbour, down being larger.
    pub fn step(self) -> (i32, i32) {
        [(0, -1), (1, 0), (0, 1), (-1, 0)][self as usize]
    }
}

/// The directions that are down, the last one pressed first, and whether each comes from W, A, S and D.
#[derive(Clone, Default, Debug)]
pub struct Held {
    order: Vec<(Direction, bool)>,
}

impl Held {
    /// Takes a key. True when it is one of the directions.
    pub fn handle(&mut self, key: &Key) -> bool {
        // Letting go counts with Ctrl or Alt too, or the key would stay down.
        let plain = Key { ctrl: false, alt: false, ..*key };
        let Some(direction) = Direction::of(if key.down { key } else { &plain }) else { return false };
        let pressed = (direction, Direction::is_at_the_edge(key));
        if !key.down || !key.repeat {
            self.order.retain(|held| *held != pressed);
        }
        if key.down && !key.repeat {
            self.order.insert(0, pressed);
        }
        true
    }

    /// The direction pressed last among those still down.
    pub fn direction(&self) -> Option<Direction> {
        self.order.first().map(|(direction, _)| *direction)
    }

    pub fn is_down(&self, direction: Direction) -> bool {
        self.order.iter().any(|(held, _)| *held == direction)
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
    fn both_groups_of_keys_steer_and_one_can_follow_the_other() {
        for (edge, arrow) in [('w', 'f'), ('a', 'z'), ('s', 'x'), ('D', 'c')] {
            let direction = Direction::of(&Key::typed(arrow));
            assert!(direction.is_some() && Direction::of(&Key::typed(edge)) == direction);
            let mut held = Held::default();
            held.handle(&Key::typed(arrow));
            held.handle(&Key::typed(edge));
            held.handle(&Key { down: false, ..Key::typed(arrow) });
            assert_eq!(held.direction(), direction);
            held.handle(&Key { down: false, ..Key::typed(edge) });
            assert_eq!(held.direction(), None);
        }
    }

    #[test]
    fn opposites_and_steps_agree() {
        for direction in Direction::ALL {
            let ((x, y), (back_x, back_y)) = (direction.step(), direction.opposite().step());
            assert_eq!((x + back_x, y + back_y), (0, 0));
        }
    }
}
