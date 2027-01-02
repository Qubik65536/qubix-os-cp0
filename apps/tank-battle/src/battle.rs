//! The rules of a battle, as a simulation that runs the same on every device: whole numbers only, no clock, and
//! random numbers from its own seed. Two devices that give it the same setup and the same orders see the same.

mod checksum;
mod computer;
pub mod field;
pub mod maps;
pub mod pickup;
pub mod shell;
pub mod tank;
pub mod waves;

#[cfg(test)]
pub mod tests;

use arcade::{Direction, Random};

use checksum::Checksum;
use field::{Cell, Field, CELL, PIXEL, TANK};
use pickup::{Pickup, PickupKind, DUEL_PAUSE};
use shell::{Shell, PARTS};
use tank::{Kind, Tank, FAST_SHELLS, STRONG_SHELLS, TWO_SHELLS};

pub const STEPS_PER_SECOND: u32 = 30;
/// Who has so many points in a duel, and more than the other, wins.
pub const DUEL_POINTS: u32 = 5;
/// The base falls with this many hits.
pub const BASE_ARMOUR: u8 = 3;
/// The tanks before this number belong to players.
pub const FIRST_ENEMY: usize = 2;
const TANKS: usize = 8;
/// Two for each player and one for each tank of the computer.
const SHELLS: usize = 10;
const PICKUPS: usize = 2;

/// Where the players start in the waves, and the three places on each side in a duel. The first is for the start.
pub const WAVE_STARTS: [(usize, usize); 2] = [(3, 3), (3, 11)];
pub const DUEL_STARTS: [[(usize, usize); 3]; 2] = [[(1, 7), (1, 1), (1, 13)], [(31, 7), (31, 13), (31, 1)]];

const START_SHIELD: u16 = 3 * STEPS_PER_SECOND as u16;
/// From the explosion until the tank comes back.
const WAIT: u16 = 3 * STEPS_PER_SECOND as u16 / 2;
const RETURN: u8 = 15;
/// Between two shells of a player.
const RELOAD: u8 = 8;
const FAST_SHELL: i32 = 6 * PIXEL;
/// How long a tank slides on after the key is let go on ice.
const SLIDE: u8 = 9;
/// A shell starts this far from the middle of its tank, so still above it.
const MUZZLE: i32 = 5 * PIXEL;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    /// One player against waves of the computer.
    Waves,
    /// Two players against the waves.
    Coop,
    /// Two players against each other.
    Duel,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Setup {
    pub mode: Mode,
    /// The number of the map. One that is too large starts over.
    pub map: u8,
    pub seed: u32,
}

/// What a player wants in one step.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Order {
    pub direction: Option<Direction>,
    pub fire: bool,
}

impl Order {
    const FIRE: u8 = 8;

    /// Four bits: 0 to 4 for the direction, and 8 for fire.
    pub fn to_bits(self) -> u8 {
        self.direction.map_or(0, |direction| direction as u8 + 1) + if self.fire { Order::FIRE } else { 0 }
    }

    /// Takes any byte. A direction that doesn't exist is none.
    pub fn from_bits(bits: u8) -> Order {
        let direction = (bits & 7).checked_sub(1).and_then(|index| Direction::ALL.get(index as usize)).copied();
        Order { direction, fire: bits & Order::FIRE != 0 }
    }
}

/// How a battle ended. The waves never end, so nobody wins there.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// The computer won: the base fell, or no tank was left.
    Lost,
    /// This player won the duel, 0 or 1.
    Winner(usize),
}

/// What happened, for the drawing and the sounds.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum What {
    Shot {
        owner: u8,
        direction: Direction,
    },
    /// Shells hit something, by what it is.
    Brick,
    Steel,
    BaseHit,
    Shield,
    Armour,
    /// Two shells met.
    Meeting,
    Explosion {
        of_player: bool,
    },
    PlayerDown {
        player: u8,
    },
    /// A player's tank came back.
    Return {
        player: u8,
    },
    /// A tank of the computer appears.
    Arrival,
    PickupAppears,
    Pickup {
        kind: PickupKind,
        player: u8,
    },
    WaveStarted,
    WaveCleared,
    Over,
}

/// An event and its place, in pixels from the corner of the field.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Event {
    pub what: What,
    pub x: i32,
    pub y: i32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
struct Player {
    /// With the tank on the field. A duel doesn't count them.
    lives: u8,
    score: u32,
    /// The steps until the next tank comes.
    wait: u16,
}

impl Player {
    /// The waves have no end, so the points stay at the largest number instead of starting over.
    fn add(&mut self, points: u32) {
        self.score = self.score.saturating_add(points);
    }
}

/// What a tank does in a step. A tank of the computer can also turn without driving.
#[derive(Clone, Copy, Debug, Default)]
struct Command {
    turn: Option<Direction>,
    drive: bool,
    fire: bool,
}

#[derive(Clone, Debug)]
pub struct Battle {
    setup: Setup,
    random: Random,
    field: Field,
    /// The players first, then the computer.
    tanks: [Option<Tank>; TANKS],
    shells: [Option<Shell>; SHELLS],
    pickups: [Option<Pickup>; PICKUPS],
    players: [Player; FIRST_ENEMY],
    /// How long each side stands still.
    frozen: [u16; 2],
    base: u8,
    wave: u32,
    /// Tanks of the wave that aren't on the field yet, and the steps until the next one.
    to_come: u8,
    until_next: u16,
    /// The steps until the next wave begins.
    rest: u16,
    until_pickup: u16,
    steps: u32,
    outcome: Option<Outcome>,
    events: Vec<Event>,
}

impl Battle {
    pub fn new(setup: Setup) -> Battle {
        let is_duel = setup.mode == Mode::Duel;
        let mut battle = Battle {
            setup,
            random: Random::new(setup.seed as u64),
            field: Field::new(setup.map, !is_duel),
            tanks: [None; TANKS],
            shells: [None; SHELLS],
            pickups: [None; PICKUPS],
            players: [Player::default(); FIRST_ENEMY],
            frozen: [0; 2],
            base: if is_duel { 0 } else { BASE_ARMOUR },
            wave: 0,
            to_come: 0,
            until_next: 0,
            rest: 1,
            until_pickup: DUEL_PAUSE,
            steps: 0,
            outcome: None,
            events: Vec::with_capacity(16),
        };
        for player in 0..if setup.mode == Mode::Waves { 1 } else { 2 } {
            battle.players[player].lives = waves::FIRST_LIVES;
            battle.tanks[player] = Some(battle.fresh_tank(player, battle.first_start(player)));
        }
        battle
    }

    pub fn setup(&self) -> Setup {
        self.setup
    }

    pub fn field(&self) -> &Field {
        &self.field
    }

    /// All tanks. Those of the players are 0 and 1, and none stands for one that isn't on the field.
    pub fn tanks(&self) -> &[Option<Tank>] {
        &self.tanks
    }

    pub fn shells(&self) -> impl Iterator<Item = &Shell> {
        self.shells.iter().flatten()
    }

    pub fn pickups(&self) -> impl Iterator<Item = &Pickup> {
        self.pickups.iter().flatten()
    }

    /// What happened in the last step.
    pub fn events(&self) -> &[Event] {
        &self.events
    }

    /// The points of the waves, or of the duel.
    pub fn score(&self, player: usize) -> u32 {
        self.players[player].score
    }

    /// The points of both players together, as they count for the best score of the waves.
    pub fn total(&self) -> u32 {
        self.score(0).saturating_add(self.score(1))
    }

    /// The tanks that a player has left, with the one on the field.
    pub fn lives(&self, player: usize) -> u8 {
        self.players[player].lives
    }

    /// Keeps the first wave away for one more step, as in the guide.
    pub fn hold_wave(&mut self) {
        if self.wave == 0 {
            self.rest = 2;
        }
    }

    /// The number of the wave, from 1. A duel has none, and says 0.
    pub fn wave(&self) -> u32 {
        if self.setup.mode == Mode::Duel {
            0
        } else {
            self.wave.max(1)
        }
    }

    /// The tanks of the wave that are left, on the field or not.
    pub fn enemies_left(&self) -> usize {
        self.to_come as usize + self.tanks[FIRST_ENEMY..].iter().flatten().count()
    }

    /// How many hits the base still takes.
    pub fn base(&self) -> u8 {
        self.base
    }

    /// Whether the side of a tank stands still.
    pub fn is_frozen(&self, slot: usize) -> bool {
        self.frozen[self.team(slot)] > 0
    }

    pub fn steps(&self) -> u32 {
        self.steps
    }

    pub fn outcome(&self) -> Option<Outcome> {
        self.outcome
    }

    /// A number made of the whole state that matters. The events are only for show, and don't count.
    pub fn checksum(&self) -> u32 {
        // Taken apart in full, so that a new field can't be forgotten here.
        let Battle {
            setup,
            random,
            field,
            tanks,
            shells,
            pickups,
            players,
            frozen,
            base,
            wave,
            to_come,
            until_next,
            rest,
            until_pickup,
            steps,
            outcome,
            events: _,
        } = self;
        let mut sum = Checksum::new();
        sum.add(setup.seed);
        sum.add((setup.mode as u32) << 8 | setup.map as u32);
        // The next number stands for the state of the generator.
        sum.add({ *random }.bits());
        field.add_to(&mut sum);
        // An empty place counts too, so that a thing in another slot gives another sum.
        for tank in tanks {
            sum.add(tank.is_some() as u32);
            tank.iter().for_each(|tank| tank.add_to(&mut sum));
        }
        for shell in shells {
            sum.add(shell.is_some() as u32);
            shell.iter().for_each(|shell| shell.add_to(&mut sum));
        }
        for pickup in pickups {
            sum.add(pickup.is_some() as u32);
            pickup.iter().for_each(|pickup| pickup.add_to(&mut sum));
        }
        for Player { lives, score, wait } in players {
            sum.add(*score);
            sum.add((*wait as u32) << 8 | *lives as u32);
        }
        sum.add((frozen[0] as u32) << 16 | frozen[1] as u32);
        sum.add(*wave);
        sum.add((*to_come as u32) << 8 | *base as u32);
        sum.add((*until_next as u32) << 16 | *rest as u32);
        sum.add(*until_pickup as u32);
        sum.add(*steps);
        sum.add(match outcome {
            None => 0,
            Some(Outcome::Lost) => 1,
            Some(Outcome::Winner(player)) => 2 + *player as u32,
        });
        sum.value()
    }

    /// The side of a tank: 0 or 1.
    fn team(&self, slot: usize) -> usize {
        if self.setup.mode == Mode::Duel {
            slot.min(1)
        } else {
            (slot >= FIRST_ENEMY) as usize
        }
    }

    /// Tells the drawing and the sounds. The place is in parts of a pixel.
    fn say(&mut self, what: What, x: i32, y: i32) {
        self.events.push(Event { what, x: x / PIXEL, y: y / PIXEL });
    }

    fn first_start(&self, player: usize) -> (usize, usize) {
        if self.setup.mode == Mode::Duel {
            DUEL_STARTS[player][0]
        } else {
            WAVE_STARTS[player]
        }
    }

    fn fresh_tank(&self, player: usize, place: (usize, usize)) -> Tank {
        let faces_left = self.setup.mode == Mode::Duel && player == 1;
        let mut tank = Tank::new(Kind::Player, place, if faces_left { Direction::Left } else { Direction::Right });
        tank.shield = START_SHIELD;
        tank
    }

    /// Puts back the bricks and the steel, or only the wall of the base.
    fn rebuild(&mut self, only_wall: bool) {
        let original = Field::new(self.setup.map, self.setup.mode != Mode::Duel);
        let tanks = self.tanks.iter().flatten().map(|tank| (tank.x, tank.y));
        let pickups = self.pickups.iter().flatten().map(|pickup| (pickup.x, pickup.y));
        // Shells too, or one would fly inside of a brick.
        let shells = self.shells.iter().flatten().map(|shell| (shell.x - TANK / 2, shell.y - TANK / 2));
        self.field.rebuild(&original, only_wall, tanks.chain(pickups).chain(shells));
    }

    /// Whether a tank could stand at a place. One that it touches already doesn't hold it, so that it can get away.
    fn is_free(&self, slot: usize, x: i32, y: i32) -> bool {
        let own = self.tanks[slot];
        self.field.fits(x, y)
            && self.tanks.iter().enumerate().all(|(other_slot, other)| {
                other_slot == slot
                    || other.is_none_or(|other| {
                        !other.overlaps(x, y) || own.is_some_and(|own| other.overlaps(own.x, own.y))
                    })
            })
    }

    fn speed(&self, tank: &Tank) -> i32 {
        let hurry = if tank.kind == Kind::Player { 0 } else { (self.wave / 3).min(4) as i32 };
        tank.kind.speed() + hurry
    }

    /// Moves a tank by up to `length` in a direction, as far as there is room.
    fn push(&self, slot: usize, tank: &mut Tank, direction: Direction, length: i32) -> bool {
        let (across, down) = direction.step();
        let (mut part, mut moved) = (length, false);
        while part > 0 {
            let (x, y) = (tank.x + across * part, tank.y + down * part);
            if self.is_free(slot, x, y) {
                (tank.x, tank.y) = (x, y);
                moved = true;
                if part == length {
                    break;
                }
            }
            part /= 2;
        }
        moved
    }

    /// Drives a tank ahead for one step. It slides into the nearest line of the grid, or into the other line beside it when
    /// only that one is open, so that it gets around corners by itself.
    fn drive(&self, slot: usize, tank: &mut Tank) {
        let direction = tank.facing;
        let speed = self.speed(tank);
        let (across, down) = direction.step();
        let line = if across != 0 { tank.y } else { tank.x };
        let below = line.div_euclid(CELL) * CELL;
        let offset = line - below;
        let before = (tank.x, tank.y);
        if offset != 0 {
            let (near, far) = if offset <= CELL / 2 { (below, below + CELL) } else { (below + CELL, below) };
            let is_open = |line: i32| {
                let (x, y) = if across != 0 { (tank.x + across * speed, line) } else { (line, tank.y + down * speed) };
                self.is_free(slot, x, y)
            };
            let wanted = if !is_open(near) && is_open(far) { far } else { near };
            let aside = match (across != 0, wanted > line) {
                (true, true) => Direction::Down,
                (true, false) => Direction::Up,
                (false, true) => Direction::Right,
                (false, false) => Direction::Left,
            };
            self.push(slot, tank, aside, (wanted - line).abs().min(speed));
        }
        self.push(slot, tank, direction, speed);
        let moved = (tank.x - before.0).abs() + (tank.y - before.1).abs();
        tank.is_stuck = moved == 0;
        tank.track = tank.track.wrapping_add((moved + PIXEL / 2).div_euclid(PIXEL) as u8);
    }

    fn move_tank(&mut self, slot: usize, command: Command) {
        let Some(mut tank) = self.tanks[slot] else { return };
        if let Some(direction) = command.turn {
            tank.facing = direction;
        }
        if command.drive && command.turn.is_some() {
            self.drive(slot, &mut tank);
            tank.slide = if self.field.is_ice(tank.x, tank.y) { SLIDE } else { 0 };
        } else if tank.slide > 0 {
            tank.slide -= 1;
            self.drive(slot, &mut tank);
        }
        self.tanks[slot] = Some(tank);
    }

    fn fire(&mut self, slot: usize) {
        let Some(tank) = self.tanks[slot] else { return };
        let is_player = slot < FIRST_ENEMY;
        let allowed = if is_player && tank.level >= TWO_SHELLS { 2 } else { 1 };
        let flying = self.shells.iter().flatten().filter(|shell| shell.owner as usize == slot).count();
        let Some(free) = self.shells.iter().position(Option::is_none) else { return };
        if tank.reload > 0 || flying >= allowed {
            return;
        }
        let ((x, y), (across, down)) = (tank.center(), tank.facing.step());
        let speed = if tank.level >= FAST_SHELLS { FAST_SHELL } else { tank.kind.shell_speed() };
        self.shells[free] = Some(Shell {
            x: x + across * MUZZLE,
            y: y + down * MUZZLE,
            direction: tank.facing,
            speed,
            is_strong: tank.level >= STRONG_SHELLS,
            owner: slot as u8,
        });
        let pause = if is_player { RELOAD } else { 70 - 4 * self.wave.min(10) as u8 };
        self.tanks[slot] = Some(Tank { reload: pause, aim: 0, ..tank });
        self.say(What::Shot { owner: slot as u8, direction: tank.facing }, x + across * TANK / 2, y + down * TANK / 2);
    }

    /// Takes armour off a tank, or destroys it. `by` is the tank that did it.
    fn damage(&mut self, slot: usize, by: usize, amount: u8) {
        let Some(mut tank) = self.tanks[slot] else { return };
        let (x, y) = tank.center();
        if tank.shield > 0 {
            self.say(What::Shield, x, y);
            return;
        }
        tank.armour = tank.armour.saturating_sub(amount);
        if tank.armour > 0 {
            self.tanks[slot] = Some(tank);
            self.say(What::Armour, x, y);
            return;
        }
        self.tanks[slot] = None;
        let of_player = slot < FIRST_ENEMY;
        self.say(What::Explosion { of_player }, x, y);
        if of_player {
            self.players[slot].wait = WAIT;
            if self.setup.mode == Mode::Duel {
                self.players[1 - slot].add(1);
            } else {
                self.players[slot].lives = self.players[slot].lives.saturating_sub(1);
            }
            self.say(What::PlayerDown { player: slot as u8 }, x, y);
        } else {
            if by < FIRST_ENEMY {
                self.players[by].add(tank.kind.points());
            }
            if tank.carries {
                self.drop_pickup();
            }
        }
    }

    /// Lets a shell hit what it touches. True when it is gone.
    fn strike(&mut self, shell: Shell) -> bool {
        let owner = shell.owner as usize;
        let team = self.team(owner);
        let hit = (0..TANKS).find(|slot| {
            // It flies past the tanks of its own side, so nobody has to watch for friends.
            self.team(*slot) != team && self.tanks[*slot].is_some_and(|tank| tank.arriving == 0 && shell.hits(&tank))
        });
        if let Some(slot) = hit {
            self.damage(slot, owner, 1);
            return true;
        }
        let Some((x, y, cell)) =
            shell.tips().into_iter().find_map(|(x, y)| self.field.stops_shell(x, y).map(|cell| (x, y, cell)))
        else {
            return false;
        };
        if cell == Cell::Base {
            // The shells of the players do it no harm.
            if team == 1 {
                self.base = self.base.saturating_sub(1);
            }
            self.say(if team == 1 { What::BaseHit } else { What::Steel }, x, y);
            return true;
        }
        let (across, down) = shell.direction.step();
        // The line of the shell, and the depth of its tip.
        let (at_x, at_y) = if across != 0 { (x, shell.y) } else { (shell.x, y) };
        let damage = self.field.blast(at_x, at_y, shell.direction, shell.is_strong);
        let what = if damage.brick || damage.steel { What::Brick } else { What::Steel };
        self.say(what, shell.x + across * PIXEL, shell.y + down * PIXEL);
        true
    }

    fn move_shells(&mut self) {
        for _ in 0..PARTS {
            for shell in self.shells.iter_mut().flatten() {
                shell.advance();
            }
            for first in 0..SHELLS {
                for second in first + 1..SHELLS {
                    let (Some(one), Some(other)) = (self.shells[first], self.shells[second]) else { continue };
                    if self.team(one.owner as usize) != self.team(other.owner as usize) && one.meets(&other) {
                        self.shells[first] = None;
                        self.shells[second] = None;
                        self.say(What::Meeting, (one.x + other.x) / 2, (one.y + other.y) / 2);
                    }
                }
            }
            for slot in 0..SHELLS {
                if self.shells[slot].is_some_and(|shell| self.strike(shell)) {
                    self.shells[slot] = None;
                }
            }
        }
    }

    /// Where a player comes back: in a duel as far from the other as possible. None while the place is taken.
    fn way_back(&self, player: usize) -> Option<(usize, usize)> {
        let is_free = |place: &(usize, usize)| self.is_free(player, place.0 as i32 * CELL, place.1 as i32 * CELL);
        if self.setup.mode != Mode::Duel {
            return Some(self.first_start(player)).filter(is_free);
        }
        let away = |place: &(usize, usize)| {
            self.tanks[1 - player].map_or(0, |other| {
                let other = other.place();
                other.0.abs_diff(place.0) + other.1.abs_diff(place.1)
            })
        };
        // The last of equals wins with max_by_key, so the first place goes last.
        DUEL_STARTS[player].into_iter().rev().filter(is_free).max_by_key(away)
    }

    fn bring_back(&mut self) {
        for player in 0..FIRST_ENEMY {
            if self.tanks[player].is_some() || self.players[player].lives == 0 {
                continue;
            }
            self.players[player].wait = self.players[player].wait.saturating_sub(1);
            if self.players[player].wait > 0 {
                continue;
            }
            if let Some(place) = self.way_back(player) {
                let mut tank = self.fresh_tank(player, place);
                tank.arriving = RETURN;
                tank.shield += RETURN as u16;
                self.tanks[player] = Some(tank);
                self.say(What::Return { player: player as u8 }, tank.center().0, tank.center().1);
            }
        }
    }

    fn count_down(&mut self) {
        for tank in self.tanks.iter_mut().flatten() {
            tank.shield = tank.shield.saturating_sub(1);
            tank.arriving = tank.arriving.saturating_sub(1);
            tank.reload = tank.reload.saturating_sub(1);
        }
        for frozen in &mut self.frozen {
            *frozen = frozen.saturating_sub(1);
        }
    }

    fn judge(&mut self) {
        let [one, two] = self.players;
        self.outcome = if self.setup.mode == Mode::Duel {
            // Both may be hit in one step. Then the next hit decides.
            let is_won = one.score.max(two.score) >= DUEL_POINTS && one.score != two.score;
            is_won.then_some(Outcome::Winner((two.score > one.score) as usize))
        } else {
            (self.base == 0 || one.lives + two.lives == 0).then_some(Outcome::Lost)
        };
        if self.outcome.is_some() {
            let (x, y) = if self.base == 0 { Battle::base_center() } else { (field::WIDTH / 2, field::HEIGHT / 2) };
            if self.outcome == Some(Outcome::Lost) && self.base == 0 {
                self.say(What::Explosion { of_player: true }, x, y);
            }
            self.say(What::Over, x, y);
        }
    }

    /// Advances by one step. After the end nothing changes any more.
    pub fn step(&mut self, orders: [Order; 2]) {
        self.events.clear();
        if self.outcome.is_some() {
            return;
        }
        self.steps = self.steps.wrapping_add(1);
        self.count_down();
        for slot in 0..TANKS {
            let can_act = self.tanks[slot].is_some_and(|tank| tank.arriving == 0) && !self.is_frozen(slot);
            if !can_act {
                continue;
            }
            let command = match orders.get(slot) {
                Some(order) => Command { turn: order.direction, drive: true, fire: order.fire },
                None => self.decide(slot),
            };
            self.move_tank(slot, command);
            if command.fire {
                self.fire(slot);
            }
        }
        self.move_shells();
        self.run_pickups();
        self.bring_back();
        if self.setup.mode != Mode::Duel {
            self.run_waves();
        }
        self.judge();
    }
}
