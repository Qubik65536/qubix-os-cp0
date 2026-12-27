//! A shell in flight. It moves in small parts of a step, so that it never jumps over a brick or another shell.

use arcade::Direction;

use super::checksum::Checksum;
use super::field::{PIXEL, TANK};
use super::tank::Tank;

/// Into how many parts the flight of one step is cut.
pub const PARTS: i32 = 4;
/// Half the side of a shell.
pub const HALF: i32 = 2 * PIXEL;
/// Two shells that come closer than this meet.
const MEETING: i32 = 5 * PIXEL;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Shell {
    /// The middle.
    pub x: i32,
    pub y: i32,
    pub direction: Direction,
    /// For one step.
    pub speed: i32,
    /// It breaks steel.
    pub is_strong: bool,
    /// The number of the tank that fired it.
    pub owner: u8,
}

impl Shell {
    pub fn advance(&mut self) {
        let (across, down) = self.direction.step();
        self.x += across * self.speed / PARTS;
        self.y += down * self.speed / PARTS;
    }

    /// Two points at its tip, one on each side of the line that it flies along.
    pub fn tips(&self) -> [(i32, i32); 2] {
        let (across, down) = self.direction.step();
        // The far edge of a shell to the right or down lies one part before the next place.
        let reach = |step: i32| if step > 0 { HALF - 1 } else { -HALF };
        if across != 0 {
            [-PIXEL, PIXEL - 1].map(|side| (self.x + reach(across), self.y + side))
        } else {
            [-PIXEL, PIXEL - 1].map(|side| (self.x + side, self.y + reach(down)))
        }
    }

    pub fn hits(&self, tank: &Tank) -> bool {
        let (x, y) = tank.center();
        (self.x - x).abs() < TANK / 2 + PIXEL && (self.y - y).abs() < TANK / 2 + PIXEL
    }

    pub fn meets(&self, other: &Shell) -> bool {
        (self.x - other.x).abs() < MEETING && (self.y - other.y).abs() < MEETING
    }

    pub fn add_to(&self, sum: &mut Checksum) {
        let Shell { x, y, direction, speed, is_strong, owner } = *self;
        sum.add(x as u32);
        sum.add(y as u32);
        sum.add(speed as u32);
        sum.add(u32::from_le_bytes([direction as u8, is_strong as u8, owner, 0]));
    }
}
