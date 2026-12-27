//! The pickups: what they are, where they appear, and what they do.

use super::checksum::Checksum;
use super::field::{Field, BASE, CELL, NO_WAY};
use super::tank::{MOST_ARMOUR, STRONG_SHELLS};
use super::{Battle, Mode, What, BASE_ARMOUR, FIRST_ENEMY, STEPS_PER_SECOND};

/// How long a pickup lies there, and when it starts to blink.
const LIFE: u16 = 14 * STEPS_PER_SECOND as u16;
pub const BLINKS: u16 = 3 * STEPS_PER_SECOND as u16;
const SHIELD: u16 = 10 * STEPS_PER_SECOND as u16;
const FREEZE: u16 = 6 * STEPS_PER_SECOND as u16;
/// Shorter in a duel, where a person waits and not a computer.
const DUEL_FREEZE: u16 = 2 * STEPS_PER_SECOND as u16;
const BOMB_DAMAGE: u8 = 2;
/// In a duel a pickup comes in the middle from time to time.
pub const DUEL_PAUSE: u16 = 11 * STEPS_PER_SECOND as u16;
/// The middle of the field, as far from one player as from the other.
const MIDDLE: usize = 16;
const TRIES: u32 = 40;
const POINTS: u32 = 50;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PickupKind {
    Shield,
    Shells,
    Repair,
    Freeze,
    /// Only against the computer.
    Bomb,
}

impl PickupKind {
    pub const ALL: [PickupKind; 5] =
        [PickupKind::Shield, PickupKind::Shells, PickupKind::Repair, PickupKind::Freeze, PickupKind::Bomb];
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pickup {
    pub kind: PickupKind,
    /// The top left corner. A pickup is as large as a tank.
    pub x: i32,
    pub y: i32,
    /// The steps until it is gone.
    pub left: u16,
}

impl Pickup {
    pub fn add_to(&self, sum: &mut Checksum) {
        let Pickup { kind, x, y, left } = *self;
        sum.add(x as u32);
        sum.add(y as u32);
        sum.add((kind as u32) << 16 | left as u32);
    }
}

/// Whether a pickup may lie at a place: on free ground that a tank from the start can reach.
fn is_open(field: &Field, from_start: &super::field::Distances, column: usize, row: usize) -> bool {
    field.fits(column as i32 * CELL, row as i32 * CELL) && from_start[row][column] != NO_WAY
}

impl Battle {
    /// Puts a random pickup somewhere, unless there is no room for it.
    pub(super) fn drop_pickup(&mut self) {
        let Some(slot) = self.pickups.iter().position(Option::is_none) else { return };
        let is_duel = self.setup.mode == Mode::Duel;
        let kinds = if is_duel { PickupKind::ALL.len() - 1 } else { PickupKind::ALL.len() };
        let kind = PickupKind::ALL[self.random.below(kinds as u32) as usize];
        let from_start = self.field.distances(self.first_start(0));
        for _ in 0..TRIES {
            let row = self.random.below(15) as usize;
            let column = if is_duel { MIDDLE } else { self.random.between(4, 28) as usize };
            let (x, y) = (column as i32 * CELL, row as i32 * CELL);
            let is_taken = self.pickups.iter().flatten().any(|other| (other.x, other.y) == (x, y))
                || self.tanks.iter().flatten().any(|tank| tank.overlaps(x, y));
            if !is_taken && is_open(&self.field, &from_start, column, row) {
                self.pickups[slot] = Some(Pickup { kind, x, y, left: LIFE });
                self.say(What::PickupAppears, x + CELL, y + CELL);
                return;
            }
        }
    }

    fn take(&mut self, player: usize, kind: PickupKind) {
        let is_duel = self.setup.mode == Mode::Duel;
        let Some(tank) = &mut self.tanks[player] else { return };
        match kind {
            PickupKind::Shield => tank.shield = tank.shield.max(SHIELD),
            PickupKind::Shells => tank.level = (tank.level + 1).min(STRONG_SHELLS),
            PickupKind::Repair => {
                tank.armour = MOST_ARMOUR;
                if !is_duel {
                    self.base = BASE_ARMOUR;
                    self.rebuild(true);
                }
            }
            PickupKind::Freeze => {
                self.frozen[1 - self.team(player)] = if is_duel { DUEL_FREEZE } else { FREEZE };
            }
            PickupKind::Bomb => {
                for slot in FIRST_ENEMY..self.tanks.len() {
                    if self.tanks[slot].is_some_and(|tank| tank.arriving == 0) {
                        self.damage(slot, player, BOMB_DAMAGE);
                    }
                }
            }
        }
        if !is_duel {
            self.players[player].score += POINTS;
        }
    }

    /// Lets tanks take what they touch, and takes away what lay there for too long.
    pub(super) fn run_pickups(&mut self) {
        for slot in 0..self.pickups.len() {
            let Some(pickup) = &mut self.pickups[slot] else { continue };
            pickup.left -= 1;
            let pickup = *pickup;
            if pickup.left == 0 {
                self.pickups[slot] = None;
                continue;
            }
            // More than a touch, or a tank would take it through a corner.
            let taker = (0..FIRST_ENEMY).find(|player| {
                self.tanks[*player].is_some_and(|tank| {
                    (tank.x - pickup.x).abs() < 3 * CELL / 2 && (tank.y - pickup.y).abs() < 3 * CELL / 2
                })
            });
            if let Some(player) = taker {
                self.pickups[slot] = None;
                self.say(What::Pickup { kind: pickup.kind, player: player as u8 }, pickup.x + CELL, pickup.y + CELL);
                self.take(player, pickup.kind);
            }
        }
        if self.setup.mode == Mode::Duel {
            self.until_pickup -= 1;
            if self.until_pickup == 0 {
                self.until_pickup = DUEL_PAUSE;
                self.drop_pickup();
            }
        }
    }

    /// The middle of the base, for what happens there.
    pub(super) fn base_center() -> (i32, i32) {
        ((BASE.0 as i32 + 1) * CELL, (BASE.1 as i32 + 1) * CELL)
    }
}
