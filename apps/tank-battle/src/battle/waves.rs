//! The waves: how many tanks of the computer come, which ones, and when.

use arcade::Direction;

use super::tank::{Kind, Tank};
use super::{Battle, Mode, What, FIRST_ENEMY, STEPS_PER_SECOND};

/// Where the tanks of the computer enter, on the right.
pub const GATES: [(usize, usize); 3] = [(32, 0), (32, 7), (32, 14)];
/// How long a tank takes to appear, and until it may fire for the first time.
pub const ARRIVAL: u8 = STEPS_PER_SECOND as u8;
const FIRST_RELOAD: u8 = 2 * STEPS_PER_SECOND as u8;
/// The rest between two waves.
const REST: u16 = 5 * STEPS_PER_SECOND as u16 / 2;
/// Until the first tank of a wave.
const FIRST_PAUSE: u16 = STEPS_PER_SECOND as u16;
/// One of so many tanks carries a pickup.
const CARRIERS: u8 = 4;
pub const FIRST_LIVES: u8 = 3;
const MOST_LIVES: u8 = 5;
/// Each third wave gives a life.
const LIFE_WAVES: u32 = 3;
const WAVE_POINTS: u32 = 100;
/// The numbers here reach their limits by this wave at the latest, however many still come.
const HARDEST: u32 = 20;

/// How many tanks a wave has.
fn tanks_in(wave: u32, is_coop: bool) -> u8 {
    let alone = (3 + 2 * wave.min(HARDEST)).min(20);
    (if is_coop { alone + alone / 2 } else { alone }) as u8
}

/// How many of them are on the field at once.
fn at_once(wave: u32, is_coop: bool) -> usize {
    let alone = match wave {
        0..=2 => 3,
        3..=5 => 4,
        _ => 5,
    };
    alone + is_coop as usize
}

impl Battle {
    /// The kind of the next tank: harder ones come sooner and more often with each wave.
    fn next_kind(&mut self) -> Kind {
        let wave = self.wave.min(HARDEST);
        let scouts = (10 + 5 * wave).min(30);
        let heavies = if wave < 2 { 0 } else { (5 * wave).min(25) };
        let sharpshooters = if wave < 3 { 0 } else { (5 * wave - 5).min(25) };
        let roll = self.random.below(100);
        if roll < scouts {
            Kind::Scout
        } else if roll < scouts + heavies {
            Kind::Heavy
        } else if roll < scouts + heavies + sharpshooters {
            Kind::Sharpshooter
        } else {
            Kind::Patrol
        }
    }

    fn enter(&mut self, slot: usize) -> bool {
        let first = self.random.below(GATES.len() as u32) as usize;
        let free = (0..GATES.len()).map(|step| GATES[(first + step) % GATES.len()]).find(|gate| {
            let tank = Tank::new(Kind::Patrol, *gate, Direction::Left);
            self.tanks.iter().flatten().all(|other| !other.overlaps(tank.x, tank.y))
        });
        let Some(gate) = free else { return false };
        let kind = self.next_kind();
        let mut tank = Tank::new(kind, gate, Direction::Left);
        tank.arriving = ARRIVAL;
        tank.reload = ARRIVAL + FIRST_RELOAD;
        tank.carries = self.to_come % CARRIERS == 1;
        let (x, y) = tank.center();
        self.tanks[slot] = Some(tank);
        self.say(What::Arrival, x, y);
        true
    }

    fn begin_wave(&mut self) {
        let is_coop = self.setup.mode == Mode::Coop;
        self.wave = self.wave.saturating_add(1);
        self.to_come = tanks_in(self.wave, is_coop);
        self.until_next = FIRST_PAUSE;
        if self.wave > 1 {
            self.rebuild(false);
        }
        self.say(What::WaveStarted, 0, 0);
    }

    fn end_wave(&mut self) {
        self.rest = REST;
        for player in 0..FIRST_ENEMY {
            let is_playing = self.players[player].lives > 0;
            if is_playing {
                self.players[player].add(WAVE_POINTS.saturating_mul(self.wave));
                if self.wave.is_multiple_of(LIFE_WAVES) {
                    self.players[player].lives = (self.players[player].lives + 1).min(MOST_LIVES);
                }
            }
        }
        self.say(What::WaveCleared, 0, 0);
    }

    pub(super) fn run_waves(&mut self) {
        if self.rest > 0 {
            self.rest -= 1;
            if self.rest == 0 {
                self.begin_wave();
            }
            return;
        }
        let on_field = self.tanks[FIRST_ENEMY..].iter().flatten().count();
        if self.to_come == 0 {
            if on_field == 0 {
                self.end_wave();
            }
            return;
        }
        self.until_next = self.until_next.saturating_sub(1);
        if self.until_next > 0 || on_field >= at_once(self.wave, self.setup.mode == Mode::Coop) {
            return;
        }
        let free = (FIRST_ENEMY..self.tanks.len()).find(|slot| self.tanks[*slot].is_none());
        if free.is_some_and(|slot| self.enter(slot)) {
            self.to_come -= 1;
            self.until_next = (75 - 4 * self.wave.min(10)) as u16;
        }
    }
}
