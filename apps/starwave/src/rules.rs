//! The battle: how the enemies march, dive and shoot, and what the ship, the shields and the gifts do. It knows neither a
//! screen nor a key. Places are pixels of the field, whose top left corner is 0, 0.

use std::f32::consts::{PI, TAU};

use arcade::{Bounded, Random, STEP, STEP_MS};

use crate::shield::{self, Shield};

pub const WIDTH: f32 = 266.0;
pub const HEIGHT: f32 = 134.0;
pub const COLUMNS: usize = 8;
pub const ROWS: usize = 4;
/// How far the enemies are apart, and how large they are.
const APART: (f32, f32) = (20.0, 12.0);
pub const ENEMY: (f32, f32) = (11.0, 8.0);
/// The formation turns around so far from the edge.
const MARGIN: f32 = 6.0;
const DESCENT: f32 = 5.0;
/// The middle of the ship. Its picture is 13 by 8 pixels, and only the middle of that can be hit.
pub const SHIP_Y: f32 = 123.0;
const SHIP_HIT: (f32, f32) = (3.0, 3.0);
const SHIP_REACH: f32 = 8.0;
const SHIELD_Y: i32 = 98;
/// The enemies have landed when one of them is this low in its row.
const LANDED: f32 = 116.0;
const SPEED: f32 = 118.0;
const SLOW_SPEED: f32 = 52.0;
const SHOT_SPEED: f32 = 210.0;
const RELOAD_MS: u32 = 300;
const QUICK_RELOAD_MS: u32 = 170;
pub const POWER_MS: u32 = 12_000;
const SAFE_MS: u32 = 2200;
const GONE_MS: u32 = 1000;
pub const MOST_LIVES: u32 = 5;
/// What one more ship is worth when there is no room for it.
const FULL_POINTS: u32 = 500;
const POINTS_PER_LIFE: u32 = 4000;
/// A dive takes so many seconds down, and then so many back from the top to its place.
const DIVE: f32 = 3.4;
const RETURN: f32 = 1.1;
const SAUCER_SPEED: f32 = 46.0;
pub const SAUCER_Y: f32 = 7.0;
pub const BURST_MS: u32 = 340;
pub const BREAK_MS: u32 = 1300;
/// Why a game is over.
pub const HAVE_LANDED: &str = "They have landed.";
pub const NO_SHIP: &str = "No ship is left.";

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Gift {
    #[default]
    Twin,
    Quick,
    Life,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub enum Event {
    #[default]
    Shot,
    Hit,
    Armour,
    Dive,
    Saucer,
    SaucerHit(u32),
    Gift(Gift),
    /// A ship was given to somebody who has all of them, for so many points.
    Bonus(u32),
    ExtraLife,
    ShipLost,
    Wave,
    Over,
}

/// What the keys ask for.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Input {
    pub steer: i32,
    pub fire: bool,
    pub slow: bool,
}

/// An enemy on its way down, or back to its place from the top.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Dive {
    pub time: f32,
    from: (f32, f32),
    to: f32,
    side: f32,
    shots: u32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Enemy {
    /// 0 for none.
    pub hits: u32,
    pub dive: Option<Dive>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Shot {
    pub x: f32,
    pub y: f32,
    pub right: f32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Falling {
    pub x: f32,
    pub y: f32,
    pub gift: Gift,
}

/// Where something broke, for the picture.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Burst {
    pub x: f32,
    pub y: f32,
    pub age_ms: u32,
    pub is_large: bool,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Saucer {
    pub x: f32,
    pub speed: f32,
}

pub struct Rules {
    pub wave: u32,
    pub score: u32,
    pub lives: u32,
    pub enemies: [[Enemy; COLUMNS]; ROWS],
    /// The middle of the enemy at the top left, also when it is gone.
    pub origin: (f32, f32),
    pub is_going_right: bool,
    /// Changes with each step of the march, for the two pictures of an enemy.
    pub beat: bool,
    pub ship: f32,
    /// The ship is gone for so long, and can't be hit for so long after it.
    pub gone_ms: u32,
    pub safe_ms: u32,
    pub power: Option<(Gift, u32)>,
    pub shots: Bounded<Shot, 10>,
    pub pellets: Bounded<Shot, 24>,
    pub gifts: Bounded<Falling, 4>,
    pub bursts: Bounded<Burst, 12>,
    pub saucer: Option<Saucer>,
    pub shields: [Shield; shield::COUNT],
    /// The time until the next wave comes, after the last enemy of one.
    pub break_ms: u32,
    /// Why it is over.
    pub end: Option<&'static str>,
    pub events: Bounded<Event, 16>,
    random: Random,
    march_ms: f32,
    reload_ms: u32,
    until_pellet: f32,
    until_dive: f32,
    until_saucer: f32,
}

/// The top left pixel of a picture around its middle.
pub fn corner((x, y): (f32, f32), width: i32, height: i32) -> (i32, i32) {
    (x.round() as i32 - width / 2, y.round() as i32 - height / 2)
}

/// How a dive goes: a small loop at first, then a curve down through the field.
fn dive_place(dive: &Dive) -> (f32, f32) {
    let part = (dive.time / DIVE).clamp(0.0, 1.0);
    let ease = part * part * (3.0 - 2.0 * part);
    let up = 9.0 * (PI * (part * 5.0).min(1.0)).sin();
    let x = dive.from.0 + (dive.to - dive.from.0) * ease + dive.side * 40.0 * (TAU * part).sin();
    let y = dive.from.1 + (HEIGHT + 14.0 - dive.from.1) * part.powf(1.3) - up;
    (x.clamp(ENEMY.0, WIDTH - ENEMY.0), y)
}

fn new_shields() -> [Shield; shield::COUNT] {
    let gap = WIDTH as i32 / shield::COUNT as i32;
    [0, 1, 2].map(|index| Shield::new(index * gap + (gap - shield::WIDTH) / 2, SHIELD_Y))
}

impl Rules {
    pub fn new(seed: u64) -> Rules {
        let mut rules = Rules {
            wave: 0,
            score: 0,
            lives: 3,
            enemies: Default::default(),
            origin: (0.0, 0.0),
            is_going_right: true,
            beat: false,
            ship: WIDTH / 2.0,
            gone_ms: 0,
            safe_ms: SAFE_MS,
            power: None,
            shots: Bounded::default(),
            pellets: Bounded::default(),
            gifts: Bounded::default(),
            bursts: Bounded::default(),
            saucer: None,
            shields: new_shields(),
            break_ms: 0,
            end: None,
            events: Bounded::default(),
            random: Random::new(seed),
            march_ms: 0.0,
            reload_ms: 0,
            until_pellet: 0.0,
            until_dive: 0.0,
            until_saucer: 0.0,
        };
        rules.until_saucer = rules.random.range(12.0, 18.0);
        rules.begin_wave();
        rules
    }

    /// The enemies of the next wave. They start lower and shoot more often, up to a limit, so that every wave can be won.
    fn begin_wave(&mut self) {
        self.wave += 1;
        let hits = |row: usize| 1 + (row == 0 && self.wave >= 3) as u32 + (row == 1 && self.wave >= 8) as u32;
        self.enemies = [0, 1, 2, 3].map(|row| [Enemy { hits: hits(row), dive: None }; COLUMNS]);
        self.is_going_right = self.wave % 2 == 1;
        let across = (COLUMNS - 1) as f32 * APART.0;
        let left = MARGIN + ENEMY.0 / 2.0 + 4.0;
        self.origin.0 = if self.is_going_right { left } else { WIDTH - left - across };
        self.origin.1 = 20.0 + (self.wave - 1).min(4) as f32 * 4.0;
        self.shields = new_shields();
        self.march_ms = 0.0;
        self.until_pellet = 1.6;
        self.until_dive = self.random.range(3.0, 5.0);
        self.pellets.clear();
    }

    /// How hard the wave is, from 0 to nearly 1. It grows with each wave, by less and less.
    fn pressure(&self) -> f32 {
        1.0 - 0.88f32.powi(self.wave.saturating_sub(1).min(60) as i32)
    }

    pub fn alive(&self) -> usize {
        self.enemies.iter().flatten().filter(|enemy| enemy.hits > 0).count()
    }

    fn slot(&self, row: usize, column: usize) -> (f32, f32) {
        (self.origin.0 + column as f32 * APART.0, self.origin.1 + row as f32 * APART.1)
    }

    /// The middle of an enemy, in its row or on its dive.
    pub fn place(&self, row: usize, column: usize) -> (f32, f32) {
        let slot = self.slot(row, column);
        match self.enemies[row][column].dive {
            None => slot,
            Some(dive) if dive.time < DIVE => dive_place(&dive),
            Some(dive) => {
                let part = ((dive.time - DIVE) / RETURN).min(1.0);
                (slot.0, -10.0 + (slot.1 + 10.0) * part)
            }
        }
    }

    fn in_row(&self) -> impl Iterator<Item = (usize, usize)> + '_ {
        (0..ROWS).flat_map(|row| (0..COLUMNS).map(move |column| (row, column))).filter(|(row, column)| {
            let enemy = &self.enemies[*row][*column];
            enemy.hits > 0 && enemy.dive.is_none()
        })
    }

    fn add(&mut self, points: u32) {
        let lives = self.score / POINTS_PER_LIFE;
        self.score = self.score.saturating_add(points);
        if self.score / POINTS_PER_LIFE > lives && self.lives < MOST_LIVES {
            self.lives += 1;
            self.events.push(Event::ExtraLife);
        }
    }

    fn burst(&mut self, x: f32, y: f32, is_large: bool) {
        if self.bursts.is_full() {
            self.bursts.take_first();
        }
        self.bursts.push(Burst { x, y, age_ms: 0, is_large });
    }

    /// The time between two steps of the march. Few enemies are quick, as each has less to wait for.
    fn march_every(&self) -> f32 {
        let part = self.alive() as f32 / (ROWS * COLUMNS) as f32;
        (60.0 + 260.0 * part) * (1.0 - 0.45 * self.pressure())
    }

    fn march(&mut self) {
        self.march_ms += STEP_MS as f32;
        if self.march_ms < self.march_every() {
            return;
        }
        self.march_ms = 0.0;
        self.beat = !self.beat;
        // One that dives keeps its place, so the others turn around for it too.
        let mut columns = (0..COLUMNS).filter(|column| self.enemies.iter().any(|row| row[*column].hits > 0));
        let (Some(first), Some(last)) = (columns.clone().next(), columns.next_back()) else { return };
        let way = if self.is_going_right { 3.0 } else { -3.0 };
        let (left, right) = (self.slot(0, first).0 + way, self.slot(0, last).0 + way);
        if left < MARGIN + ENEMY.0 / 2.0 || right > WIDTH - MARGIN - ENEMY.0 / 2.0 {
            self.is_going_right = !self.is_going_right;
            self.origin.1 += DESCENT;
        } else {
            self.origin.0 += way;
        }
        for (row, column) in (0..ROWS).flat_map(|row| (0..COLUMNS).map(move |column| (row, column))) {
            let enemy = self.enemies[row][column];
            if enemy.hits == 0 || enemy.dive.is_some() {
                continue;
            }
            let (x, y) = self.slot(row, column);
            // The same pixels as in the picture.
            let (width, height) = (ENEMY.0 as i32, ENEMY.1 as i32);
            let (left, top) = corner((x, y), width, height);
            self.shields.iter_mut().for_each(|shield| shield.crush(left, top, width, height));
            if y + ENEMY.1 / 2.0 >= LANDED {
                self.finish(HAVE_LANDED);
                return;
            }
        }
    }

    fn finish(&mut self, reason: &'static str) {
        self.end = Some(reason);
        self.events.push(Event::Over);
    }

    fn drop_pellet(&mut self, x: f32, y: f32) {
        // Aimed a little, but never straight at a ship that keeps still.
        let right = ((self.ship - x) * 0.25 + self.random.range(-14.0, 14.0)).clamp(-26.0, 26.0);
        self.pellets.push(Shot { x, y, right });
    }

    fn shoot_down(&mut self) {
        self.until_pellet -= STEP;
        if self.until_pellet > 0.0 || self.gone_ms > 0 {
            return;
        }
        self.until_pellet = self.random.range(0.7, 1.3) * (1.5 - 0.95 * self.pressure());
        let count = self.in_row().count() as u32;
        let chosen = self.random.below(count) as usize;
        let Some((_, column)) = self.in_row().nth(chosen) else { return };
        // Only the lowest one of a column has a free way.
        let lowest = self.in_row().filter(|(_, other)| *other == column).last();
        if let Some((row, column)) = lowest {
            let (x, y) = self.slot(row, column);
            self.drop_pellet(x, y + 5.0);
        }
    }

    fn dive(&mut self) {
        self.until_dive -= STEP;
        let diving = self.enemies.iter().flatten().filter(|enemy| enemy.hits > 0 && enemy.dive.is_some()).count();
        let most = (1 + self.wave as usize / 3).min(4);
        if self.until_dive <= 0.0 && diving < most && self.gone_ms == 0 {
            self.until_dive = self.random.range(2.2, 4.2) * (1.2 - 0.7 * self.pressure());
            let count = self.in_row().count() as u32;
            let index = self.random.below(count) as usize;
            let chosen = self.in_row().nth(index);
            if let Some((row, column)) = chosen {
                let from = self.slot(row, column);
                let to = (self.ship + self.random.range(-50.0, 50.0)).clamp(20.0, WIDTH - 20.0);
                let side = if from.0 < WIDTH / 2.0 { 1.0 } else { -1.0 };
                self.enemies[row][column].dive = Some(Dive { time: 0.0, from, to, side, shots: 0 });
                self.events.push(Event::Dive);
            }
        }
        let most_shots = 2 + (self.wave >= 5) as u32;
        for (row, column) in (0..ROWS).flat_map(|row| (0..COLUMNS).map(move |column| (row, column))) {
            let Some(mut dive) = self.enemies[row][column].dive.filter(|_| self.enemies[row][column].hits > 0) else {
                continue;
            };
            dive.time += STEP;
            let is_back = dive.time >= DIVE + RETURN;
            let (x, y) = self.place(row, column);
            // Only on its way down. What it hasn't fired until then is lost, as on its way back nobody would see it aim.
            let is_down = dive.time < DIVE && y < 84.0;
            if is_down && dive.shots < most_shots && dive.time > 0.7 + dive.shots as f32 * 0.55 {
                dive.shots += 1;
                self.drop_pellet(x, y + 5.0);
            }
            self.enemies[row][column].dive = (!is_back).then_some(dive);
        }
    }

    fn fly_saucer(&mut self) {
        if let Some(saucer) = &mut self.saucer {
            saucer.x += saucer.speed * STEP;
            if !(-10.0..=WIDTH + 10.0).contains(&saucer.x) {
                self.saucer = None;
            }
            return;
        }
        self.until_saucer -= STEP;
        if self.until_saucer <= 0.0 {
            self.until_saucer = self.random.range(16.0, 24.0);
            let is_from_left = self.random.chance(50);
            let (x, speed) = if is_from_left { (-10.0, SAUCER_SPEED) } else { (WIDTH + 10.0, -SAUCER_SPEED) };
            self.saucer = Some(Saucer { x, speed });
            self.events.push(Event::Saucer);
        }
    }

    fn give(&mut self, x: f32, y: f32) {
        let gift = match self.random.below(10) {
            0..=3 => Gift::Twin,
            4..=7 => Gift::Quick,
            _ => Gift::Life,
        };
        self.gifts.push(Falling { x, y, gift });
    }

    fn move_ship(&mut self, input: Input) {
        self.safe_ms = self.safe_ms.saturating_sub(STEP_MS);
        self.reload_ms = self.reload_ms.saturating_sub(STEP_MS);
        self.power = self.power.and_then(|(gift, left)| Some((gift, left.checked_sub(STEP_MS)?)));
        if self.gone_ms > 0 {
            self.gone_ms = self.gone_ms.saturating_sub(STEP_MS);
            if self.gone_ms == 0 {
                (self.ship, self.safe_ms) = (WIDTH / 2.0, SAFE_MS);
            }
            return;
        }
        let speed = if input.slow { SLOW_SPEED } else { SPEED };
        self.ship = (self.ship + input.steer.signum() as f32 * speed * STEP).clamp(8.0, WIDTH - 8.0);
        if !input.fire || self.reload_ms > 0 || self.break_ms > 0 {
            return;
        }
        let gift = self.power.map(|(gift, _)| gift);
        self.reload_ms = if gift == Some(Gift::Quick) { QUICK_RELOAD_MS } else { RELOAD_MS };
        let barrels: &[f32] = if gift == Some(Gift::Twin) { &[-4.0, 4.0] } else { &[0.0] };
        for right in barrels {
            self.shots.push(Shot { x: self.ship + right, y: SHIP_Y - 5.0, right: 0.0 });
        }
        self.events.push(Event::Shot);
    }

    /// What a shot of the ship hits at a place. The reach is a little larger than the picture.
    fn hit(&mut self, x: f32, y: f32) -> bool {
        if self.saucer.is_some_and(|saucer| (saucer.x - x).abs() <= 8.5 && (SAUCER_Y - y).abs() <= 5.0) {
            let points = 50 * self.random.between(2, 6) as u32;
            self.saucer = None;
            self.burst(x, SAUCER_Y, true);
            self.events.push(Event::SaucerHit(points));
            self.add(points);
            self.give(x, SAUCER_Y + 6.0);
            return true;
        }
        for (row, column) in (0..ROWS).flat_map(|row| (0..COLUMNS).map(move |column| (row, column))) {
            if self.enemies[row][column].hits == 0 {
                continue;
            }
            let place = self.place(row, column);
            if (place.0 - x).abs() > ENEMY.0 / 2.0 + 1.0 || (place.1 - y).abs() > ENEMY.1 / 2.0 + 1.0 {
                continue;
            }
            let enemy = &mut self.enemies[row][column];
            enemy.hits -= 1;
            if enemy.hits > 0 {
                self.events.push(Event::Armour);
                return true;
            }
            let is_diving = enemy.dive.take().is_some();
            self.burst(place.0, place.1, false);
            self.events.push(Event::Hit);
            let points = [30, 20, 10, 10][row] + 2 * (self.wave - 1).min(20);
            self.add(points * if is_diving { 3 } else { 1 });
            if is_diving && self.random.chance(14) {
                self.give(place.0, place.1);
            }
            return true;
        }
        false
    }

    fn move_shots(&mut self) {
        let mut index = 0;
        while index < self.shots.len() {
            let shot = self.shots[index];
            let to = shot.y - SHOT_SPEED * STEP;
            let is_stopped = self.shields.iter_mut().any(|shield| shield.stop((shot.x, shot.y), (shot.x, to)));
            if is_stopped || to < 0.0 || self.hit(shot.x, to) {
                self.shots.remove(index);
            } else {
                self.shots[index].y = to;
                index += 1;
            }
        }
    }

    fn is_ship_at(&self, x: f32, y: f32, reach: (f32, f32)) -> bool {
        (x - self.ship).abs() <= SHIP_HIT.0 + reach.0 && (y - SHIP_Y).abs() <= SHIP_HIT.1 + reach.1
    }

    fn lose_ship(&mut self) {
        self.burst(self.ship, SHIP_Y, true);
        self.events.push(Event::ShipLost);
        self.lives -= 1;
        self.power = None;
        self.pellets.clear();
        if self.lives == 0 {
            return self.finish(NO_SHIP);
        }
        self.gone_ms = GONE_MS;
    }

    fn move_pellets(&mut self) {
        let speed = 58.0 + 40.0 * self.pressure();
        let mut index = 0;
        let mut is_hit = false;
        while index < self.pellets.len() {
            let pellet = self.pellets[index];
            let (x, y) = (pellet.x + pellet.right * STEP, pellet.y + speed * STEP);
            let is_stopped = self.shields.iter_mut().any(|shield| shield.stop((pellet.x, pellet.y), (x, y)));
            let is_at_ship = self.is_ship_at(x, y, (0.5, 1.5));
            is_hit |= is_at_ship;
            if is_stopped || is_at_ship || y > HEIGHT - 3.0 || !(2.0..WIDTH - 2.0).contains(&x) {
                self.pellets.remove(index);
            } else {
                (self.pellets[index].x, self.pellets[index].y) = (x, y);
                index += 1;
            }
        }
        for (row, column) in (0..ROWS).flat_map(|row| (0..COLUMNS).map(move |column| (row, column))) {
            let enemy = self.enemies[row][column];
            if enemy.hits > 0 && enemy.dive.is_some_and(|dive| dive.time < DIVE) {
                let (x, y) = self.place(row, column);
                is_hit |= self.is_ship_at(x, y, (3.0, 2.0));
            }
        }
        if is_hit && self.gone_ms == 0 && self.safe_ms == 0 {
            self.lose_ship();
        }
    }

    fn move_gifts(&mut self) {
        let mut index = 0;
        while index < self.gifts.len() {
            self.gifts[index].y += 36.0 * STEP;
            let Falling { x, y, gift } = self.gifts[index];
            let is_caught = self.gone_ms == 0 && (x - self.ship).abs() <= SHIP_REACH + 3.0 && (y - SHIP_Y).abs() <= 7.0;
            if is_caught {
                let is_full = gift == Gift::Life && self.lives >= MOST_LIVES;
                self.events.push(if is_full { Event::Bonus(FULL_POINTS) } else { Event::Gift(gift) });
                match gift {
                    Gift::Life if is_full => self.add(FULL_POINTS),
                    Gift::Life => self.lives += 1,
                    _ => self.power = Some((gift, POWER_MS)),
                }
            }
            if is_caught || y > HEIGHT {
                self.gifts.remove(index);
            } else {
                index += 1;
            }
        }
    }

    pub fn step(&mut self, input: Input) {
        if self.end.is_some() {
            return;
        }
        self.bursts.iter_mut().for_each(|burst| burst.age_ms += STEP_MS);
        self.bursts.retain(|burst| burst.age_ms < BURST_MS);
        self.move_ship(input);
        self.move_gifts();
        self.fly_saucer();
        if self.break_ms > 0 {
            self.move_shots();
            self.break_ms = self.break_ms.saturating_sub(STEP_MS);
            if self.break_ms == 0 {
                self.begin_wave();
            }
            return;
        }
        self.march();
        self.shoot_down();
        self.dive();
        if self.end.is_some() {
            return;
        }
        self.move_shots();
        self.move_pellets();
        if self.alive() == 0 && self.end.is_none() {
            self.break_ms = BREAK_MS;
            self.pellets.clear();
            self.add(100 * self.wave.min(20));
            self.events.push(Event::Wave);
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;

    const NOTHING: Input = Input { steer: 0, fire: false, slow: false };

    /// A battle in which nobody shoots, dives or flies by.
    fn calm() -> Rules {
        let mut rules = Rules::new(1);
        quiet(&mut rules);
        rules
    }

    fn quiet(rules: &mut Rules) {
        (rules.until_pellet, rules.until_dive, rules.until_saucer) = (1e9, 1e9, 1e9);
    }

    /// Goes under the nearest enemy, away from what comes down, and always fires.
    pub fn player(rules: &Rules) -> Input {
        let danger = rules.pellets.iter().filter(|pellet| pellet.y > 70.0 && (pellet.x - rules.ship).abs() < 9.0);
        let nearest = danger.max_by(|a, b| a.y.total_cmp(&b.y));
        let steer = match nearest {
            Some(pellet) if pellet.x < rules.ship => 1,
            Some(_) => -1,
            None => {
                let places = (0..ROWS).flat_map(|row| (0..COLUMNS).map(move |column| (row, column)));
                let away = places
                    .filter(|(row, column)| rules.enemies[*row][*column].hits > 0)
                    .map(|(row, column)| rules.place(row, column).0 - rules.ship)
                    .min_by(|a, b| a.abs().total_cmp(&b.abs()));
                away.filter(|away| away.abs() > 2.0).map_or(0, |away| away.signum() as i32)
            }
        };
        Input { steer, fire: true, slow: false }
    }

    #[test]
    fn the_formation_turns_around_at_the_edge_and_comes_lower() {
        let mut rules = calm();
        let (mut turns, mut last) = (0, (rules.is_going_right, rules.origin));
        while turns < 6 {
            rules.step(NOTHING);
            let (left, right) = (rules.slot(0, 0).0, rules.slot(0, COLUMNS - 1).0);
            assert!(left - ENEMY.0 / 2.0 >= MARGIN - 0.1 && right + ENEMY.0 / 2.0 <= WIDTH - MARGIN + 0.1);
            if rules.is_going_right != last.0 {
                turns += 1;
                assert_eq!(rules.origin.1, last.1 .1 + DESCENT);
            } else {
                assert_eq!(rules.origin.1, last.1 .1);
            }
            last = (rules.is_going_right, rules.origin);
        }
        // Without its outer columns the formation goes further.
        rules.enemies.iter_mut().for_each(|row| row[0].hits = 0);
        rules.is_going_right = false;
        let start = rules.is_going_right;
        while rules.is_going_right == start {
            rules.step(NOTHING);
        }
        assert!(rules.slot(0, 0).0 < MARGIN);
    }

    #[test]
    fn no_pixel_of_a_shield_is_left_under_a_ship_that_marches_through() {
        for sprite in crate::art::ENEMIES.iter().flatten() {
            assert_eq!((sprite.width() as f32, sprite.height() as f32), ENEMY);
        }
        // The formation begins at whole and at half pixels, and goes both ways.
        for (offset, is_going_right) in [(0.0, true), (0.5, true), (0.0, false), (0.5, false)] {
            let mut rules = calm();
            rules.is_going_right = is_going_right;
            rules.origin = (60.0 + offset, SHIELD_Y as f32 - 34.0 + offset);
            let whole: u32 = rules.shields.iter().map(Shield::left).sum();
            for _ in 0..40 {
                rules.march_ms = 1e9;
                rules.march();
                for place in rules.in_row().map(|(row, column)| rules.slot(row, column)) {
                    let (left, top) = corner(place, ENEMY.0 as i32, ENEMY.1 as i32);
                    for (x, y) in
                        (0..ENEMY.0 as i32).flat_map(|x| (0..ENEMY.1 as i32).map(move |y| (left + x, top + y)))
                    {
                        assert!(!rules.shields.iter().any(|shield| shield.is_there(x, y)), "{place:?}: {x} {y}");
                    }
                }
            }
            assert!(rules.shields.iter().map(Shield::left).sum::<u32>() < whole);
        }
    }

    #[test]
    fn a_formation_that_nobody_stops_lands() {
        let mut rules = calm();
        for _ in 0..200_000 {
            rules.step(NOTHING);
        }
        assert_eq!((rules.end, rules.lives), (Some("They have landed."), 3));
        assert!(rules.shields.iter().any(|shield| shield.left() < 100), "it went through the shields");
    }

    #[test]
    fn one_that_dives_stays_in_sight_and_comes_back_to_its_place() {
        for seed in 0..30 {
            let mut rules = Rules::new(seed);
            quiet(&mut rules);
            rules.until_dive = 0.0;
            rules.safe_ms = u32::MAX;
            rules.step(NOTHING);
            rules.until_dive = 1e9;
            let (row, column) = (0..ROWS)
                .flat_map(|row| (0..COLUMNS).map(move |column| (row, column)))
                .find(|(row, column)| rules.enemies[*row][*column].dive.is_some())
                .expect("one dives");
            let mut last = rules.place(row, column);
            let mut lowest = 0.0f32;
            while let Some(dive) = rules.enemies[row][column].dive {
                rules.step(NOTHING);
                let (x, y) = rules.place(row, column);
                assert!((ENEMY.0 / 2.0..=WIDTH - ENEMY.0 / 2.0).contains(&x) && y <= HEIGHT + 14.5, "{x} {y}");
                let has_jumped = (x - last.0).hypot(y - last.1) > 8.0;
                assert!(!has_jumped || (dive.time - DIVE).abs() < 0.05, "{last:?} to {x} {y} at {}", dive.time);
                lowest = lowest.max(y);
                last = (x, y);
            }
            assert!(lowest > HEIGHT);
            assert_eq!(rules.place(row, column), rules.slot(row, column));
        }
    }

    #[test]
    fn one_that_dives_fires_only_on_its_way_down() {
        for seed in 0..40 {
            let mut rules = Rules::new(seed);
            rules.wave = 5;
            quiet(&mut rules);
            rules.until_dive = 0.0;
            rules.safe_ms = u32::MAX;
            rules.step(NOTHING);
            rules.until_dive = 1e9;
            let mut fired = 0;
            while let Some(dive) = rules.enemies.iter().flatten().find_map(|enemy| enemy.dive) {
                rules.pellets.clear();
                rules.step(NOTHING);
                assert!(rules.pellets.is_empty() || dive.time + STEP < DIVE, "{}", dive.time);
                assert!(rules.pellets.iter().all(|pellet| pellet.y > 0.0));
                fired += rules.pellets.len();
            }
            assert!((1..=3).contains(&fired), "{fired}");
        }
    }

    #[test]
    fn one_that_dives_gives_three_times_the_points_in_every_wave() {
        for (wave, row, points) in [(1, 0, 30), (1, 3, 10), (2, 3, 12), (2, 0, 32), (30, 1, 60)] {
            let hit = |time: Option<f32>| {
                let mut rules = calm();
                rules.wave = wave;
                let from = rules.slot(row, 2);
                let dive = time.map(|time| Dive { time, from, to: 100.0, side: 1.0, shots: 0 });
                rules.enemies = Default::default();
                rules.enemies[row][2] = Enemy { hits: 1, dive };
                let (x, y) = rules.place(row, 2);
                assert!(rules.hit(x, y));
                rules.score
            };
            assert_eq!((hit(None), hit(Some(1.5))), (points, 3 * points), "{wave} {row}");
        }
    }

    #[test]
    fn a_shot_takes_a_piece_of_the_shield_above_the_ship() {
        let mut rules = calm();
        rules.ship = (rules.shields[1].x + 3) as f32;
        let whole = rules.shields[1].left();
        for _ in 0..40 {
            rules.step(Input { fire: rules.shots.is_empty() && rules.shields[1].left() == whole, ..NOTHING });
        }
        assert!(rules.shields[1].left() < whole && rules.shields[1].left() > whole - 15);
        assert_eq!((rules.alive(), rules.score), (ROWS * COLUMNS, 0));
        // From above it goes the same way.
        let left = rules.shields[2].left();
        rules.pellets.push(Shot { x: (rules.shields[2].x + 11) as f32, y: 80.0, right: 0.0 });
        (0..60).for_each(|_| rules.step(NOTHING));
        assert!(rules.shields[2].left() < left && rules.pellets.is_empty() && rules.lives == 3);
    }

    #[test]
    fn a_wave_that_is_gone_brings_the_next_one_with_whole_shields() {
        let mut rules = calm();
        let x = (rules.shields[0].x + 5) as f32;
        assert!(rules.shields[0].stop((x, 90.0), (x, 120.0)));
        for enemy in rules.enemies.iter_mut().flatten() {
            enemy.hits = 0;
        }
        rules.enemies[3][2].hits = 1;
        let (x, y) = rules.place(3, 2);
        assert!(rules.hit(x, y));
        rules.step(NOTHING);
        assert!(rules.break_ms > 0 && rules.events.contains(&Event::Wave) && rules.score == 110);
        (0..=BREAK_MS / STEP_MS + 1).for_each(|_| rules.step(NOTHING));
        assert_eq!((rules.wave, rules.alive(), rules.break_ms), (2, ROWS * COLUMNS, 0));
        assert_eq!(rules.shields, new_shields());
    }

    #[test]
    fn a_pellet_that_only_brushes_the_ship_does_no_harm() {
        for (away, is_hit) in [(0.0, true), (3.0, true), (4.0, false), (6.0, false)] {
            let mut rules = calm();
            rules.safe_ms = 0;
            rules.ship = 46.0 + 44.0;
            rules.pellets.push(Shot { x: rules.ship + away, y: 112.0, right: 0.0 });
            (0..30).for_each(|_| rules.step(NOTHING));
            assert_eq!(rules.lives, if is_hit { 2 } else { 3 }, "{away}");
        }
    }

    #[test]
    fn a_new_ship_is_safe_for_a_moment_and_the_last_one_ends_the_game() {
        let mut rules = calm();
        rules.safe_ms = 0;
        for lives in [2, 1, 0] {
            rules.lose_ship();
            assert_eq!(rules.lives, lives);
            if lives > 0 {
                assert!(rules.gone_ms > 0 && rules.end.is_none());
                (0..=GONE_MS / STEP_MS + 1).for_each(|_| rules.step(NOTHING));
                assert!(rules.gone_ms == 0 && rules.safe_ms > 0);
                rules.pellets.push(Shot { x: rules.ship, y: SHIP_Y - 4.0, right: 0.0 });
                (0..10).for_each(|_| rules.step(NOTHING));
                assert_eq!(rules.lives, lives);
            }
        }
        assert_eq!(rules.end, Some("No ship is left."));
    }

    #[test]
    fn gifts_change_the_shots_for_a_while_or_bring_a_ship() {
        let mut rules = calm();
        let catch = |rules: &mut Rules, gift| {
            rules.gifts.push(Falling { x: rules.ship + 9.0, y: SHIP_Y - 8.0, gift });
            (0..10).for_each(|_| rules.step(NOTHING));
            assert!(rules.gifts.is_empty());
        };
        catch(&mut rules, Gift::Twin);
        rules.step(Input { fire: true, ..NOTHING });
        assert_eq!(rules.shots.len(), 2);
        (0..=POWER_MS / STEP_MS).for_each(|_| rules.step(NOTHING));
        assert_eq!(rules.power, None);
        for (lives, points, event) in
            [(4, 0, Event::Gift(Gift::Life)), (5, 0, Event::Gift(Gift::Life)), (5, 500, Event::Bonus(500))]
        {
            rules.events.clear();
            catch(&mut rules, Gift::Life);
            assert_eq!((rules.lives, rules.score, rules.events[0]), (lives, points, event));
        }
        rules.score = POINTS_PER_LIFE - 1;
        rules.lives = 1;
        rules.add(1);
        assert!(rules.lives == 2 && rules.events.contains(&Event::ExtraLife));
    }

    #[test]
    fn slow_fire_moves_the_ship_less() {
        let way = |slow| {
            let mut rules = calm();
            let start = rules.ship;
            (0..30).for_each(|_| rules.step(Input { steer: 1, fire: false, slow }));
            rules.ship - start
        };
        assert!(way(true) > 20.0 && way(true) * 2.0 < way(false));
        let mut rules = calm();
        (0..300).for_each(|_| rules.step(Input { steer: -1, ..NOTHING }));
        assert_eq!(rules.ship, 8.0);
    }

    #[test]
    fn a_simple_player_gets_through_waves_that_get_harder_and_every_list_stays_small() {
        let mut furthest = 0;
        for seed in 0..12 {
            let mut rules = Rules::new(seed);
            let mut last = rules.pressure();
            for _ in 0..60_000 {
                let input = player(&rules);
                rules.step(input);
                rules.events.clear();
                assert!(rules.pressure() >= last && rules.pressure() < 1.0);
                last = rules.pressure();
                if rules.end.is_some() {
                    break;
                }
            }
            furthest = furthest.max(rules.wave);
            assert!(rules.end.is_some(), "nobody plays forever");
        }
        assert!((3..60).contains(&furthest), "{furthest}");
    }

    #[test]
    fn a_new_battle_has_nothing_of_the_last_one() {
        let mut rules = Rules::new(3);
        (0..3000).for_each(|_| rules.step(player(&rules)));
        assert!(rules.score > 0);
        rules = Rules::new(3);
        assert_eq!((rules.score, rules.wave, rules.lives, rules.alive()), (0, 1, 3, ROWS * COLUMNS));
        assert!(rules.shots.is_empty() && rules.pellets.is_empty() && rules.gifts.is_empty() && rules.power.is_none());
        assert_eq!(rules.shields, new_shields());
    }
}
