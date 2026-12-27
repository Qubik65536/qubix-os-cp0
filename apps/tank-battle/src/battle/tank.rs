//! A tank: whose it is, where it is, and what its kind can do.

use arcade::Direction;

use super::checksum::Checksum;
use super::field::{CELL, PIXEL, PLACES_ACROSS, PLACES_DOWN, TANK};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Player,
    /// The usual one.
    Patrol,
    /// Fast.
    Scout,
    /// Slow, and it takes several hits.
    Heavy,
    /// It waits for a clear line, and its shells are fast.
    Sharpshooter,
}

/// The armour of a player's tank at its start, and the most that a repair gives.
pub const USUAL_ARMOUR: u8 = 2;
pub const MOST_ARMOUR: u8 = 3;
/// What the shells learn: to fly faster, to be two at a time, and to break steel.
pub const FAST_SHELLS: u8 = 1;
pub const TWO_SHELLS: u8 = 2;
pub const STRONG_SHELLS: u8 = 3;

impl Kind {
    pub fn speed(self) -> i32 {
        match self {
            Kind::Player => 24,
            Kind::Patrol => 14,
            Kind::Scout => 26,
            Kind::Heavy => 9,
            Kind::Sharpshooter => 13,
        }
    }

    pub fn shell_speed(self) -> i32 {
        match self {
            Kind::Player => 4 * PIXEL,
            Kind::Patrol | Kind::Scout => 3 * PIXEL,
            Kind::Heavy => 7 * PIXEL / 2,
            Kind::Sharpshooter => 6 * PIXEL,
        }
    }

    pub fn armour(self) -> u8 {
        match self {
            Kind::Player => USUAL_ARMOUR,
            Kind::Heavy => 3,
            _ => 1,
        }
    }

    pub fn points(self) -> u32 {
        match self {
            Kind::Player => 0,
            Kind::Patrol => 100,
            Kind::Scout => 200,
            Kind::Sharpshooter => 300,
            Kind::Heavy => 400,
        }
    }
}

/// All counters are in steps.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Tank {
    pub kind: Kind,
    /// The top left corner.
    pub x: i32,
    pub y: i32,
    pub facing: Direction,
    pub armour: u8,
    /// Hits do nothing for so long.
    pub shield: u16,
    /// It appears for so long. Until then it stands still, and shells miss it.
    pub arriving: u8,
    /// What its shells have learnt.
    pub level: u8,
    /// Until it can fire again.
    pub reload: u8,
    /// How long it still slides on ice.
    pub slide: u8,
    /// How far its tracks have turned, in pixels.
    pub track: u8,
    /// It leaves a pickup when it is destroyed.
    pub carries: bool,
    /// The plans of the computer: when to choose a new way, how long to hunt, how long it aims, and whether the
    /// last step got nowhere.
    pub think: u8,
    pub hunt: u16,
    pub aim: u8,
    pub is_stuck: bool,
}

impl Tank {
    pub fn new(kind: Kind, place: (usize, usize), facing: Direction) -> Tank {
        Tank {
            kind,
            x: place.0 as i32 * CELL,
            y: place.1 as i32 * CELL,
            facing,
            armour: kind.armour(),
            shield: 0,
            arriving: 0,
            level: 0,
            reload: 0,
            slide: 0,
            track: 0,
            carries: false,
            think: 0,
            hunt: 0,
            aim: 0,
            is_stuck: false,
        }
    }

    pub fn center(&self) -> (i32, i32) {
        (self.x + TANK / 2, self.y + TANK / 2)
    }

    /// The nearest place on the grid.
    pub fn place(&self) -> (usize, usize) {
        let nearest = |at: i32, count: usize| ((at + CELL / 2) / CELL).clamp(0, count as i32 - 1) as usize;
        (nearest(self.x, PLACES_ACROSS), nearest(self.y, PLACES_DOWN))
    }

    /// Whether it would cover a part of a tank at another place.
    pub fn overlaps(&self, x: i32, y: i32) -> bool {
        (self.x - x).abs() < TANK && (self.y - y).abs() < TANK
    }

    pub fn add_to(&self, sum: &mut Checksum) {
        // Taken apart in full, so that a new field can't be forgotten here.
        let Tank {
            kind,
            x,
            y,
            facing,
            armour,
            shield,
            arriving,
            level,
            reload,
            slide,
            track,
            carries,
            think,
            hunt,
            aim,
            is_stuck,
        } = *self;
        sum.add(x as u32);
        sum.add(y as u32);
        sum.add(u32::from_le_bytes([kind as u8, facing as u8, armour, level]));
        sum.add(u32::from_le_bytes([arriving, reload, slide, track]));
        sum.add((shield as u32) << 16 | hunt as u32);
        sum.add(u32::from_le_bytes([think, aim, carries as u8, is_stuck as u8]));
    }
}
