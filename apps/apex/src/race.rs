//! A session on a track: the cars, the lights, the laps, the order and the rivals. It knows no screen and no keys, and for the same
//! seed and the same input it is always the same.

use arcade::{Bounded, Random, STEP};

use crate::car::{tow, Car, Class, Input, Spec, Touch};
use crate::line::Line;
use crate::track::Track;

/// The player and the most rivals.
pub const MOST_CARS: usize = 8;
/// The driver at the keys.
pub const PLAYER: usize = 0;
/// Each of the three lamps burns for so long before the next one, and the last ones for a time that nobody knows.
pub const LAMP: f32 = 0.6;
const HOLD: (f32, f32) = (0.3, 1.1);
/// A session with a flying start begins so many metres before the line.
const FLYING: f32 = 170.0;
/// The qualifying of a rally is the first part of the stage.
const SHAKEDOWN: f32 = 0.4;
/// Loose stones lie on the road of a stage for the first ones. The last one of the start order has all its grip.
const DIRT: f32 = 0.05;
/// Who takes this many times as long as the racing line needs is out of time.
const PATIENCE: f32 = 2.2;
/// So much of the speed of a hit goes from one car to the other.
const SHOVE: f32 = 0.75;
/// The best lap has so many marks, for the comparison and the outline of its car.
pub const MARKS: usize = 40;

pub const NAMES: [&str; 16] = [
    "Aalto", "Becker", "Costa", "Dufour", "Egan", "Fabbri", "Gomez", "Hansen", "Ivanov", "Jansen", "Kato", "Lindh",
    "Moreau", "Novak", "Okafor", "Petit",
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Practice,
    Qualifying,
    Race,
}

impl Kind {
    pub fn laps(self) -> u32 {
        match self {
            Kind::Practice | Kind::Race => 3,
            Kind::Qualifying => 2,
        }
    }
}

/// How much of the grip the rivals use, and how often they miss a braking point, in percent of the corners.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Skill {
    pub name: &'static str,
    pub key: &'static str,
    pub about: &'static str,
    speed: f32,
    mistakes: u32,
}

pub const SKILLS: [Skill; 4] = [
    Skill { name: "Easy", key: "easy", about: "Slow rivals. The line is on the road.", speed: 0.74, mistakes: 7 },
    Skill { name: "Normal", key: "normal", about: "Rivals who leave you some room.", speed: 0.81, mistakes: 5 },
    Skill { name: "Hard", key: "hard", about: "Rivals who know each corner.", speed: 0.875, mistakes: 3 },
    Skill { name: "Ace", key: "ace", about: "Rivals at the limit of their tires.", speed: 0.935, mistakes: 2 },
];

/// What a session starts with.
#[derive(Clone, Copy, Debug)]
pub struct Setup {
    pub class: Class,
    pub kind: Kind,
    pub rivals: usize,
    pub skill: Skill,
    /// Who starts where: the numbers of the drivers, from the first place on.
    pub grid: [u8; MOST_CARS],
}

/// What happened in a step, for the sounds and the texts.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub enum Event {
    /// Another lamp.
    #[default]
    Lamp,
    Go,
    /// A lap of the player in milliseconds, and whether it counts as one.
    Lap(u32, bool),
    LastLap,
    /// The player has another place now: a better one if this is true.
    Place(bool),
    OffTrack,
    Wall,
    Hit,
    Landing,
    /// The player has finished.
    Finish,
}

/// The marks of a lap: the milliseconds since its start, and the offset in tenths of a metre.
pub type Marks = [(u32, i8); MARKS];

pub struct Driver {
    pub car: Car,
    pub name: u8,
    /// The laps that are behind this car, and when the one that it drives began. Nothing before the first one of a flying start.
    pub laps: u32,
    lap_start: Option<f64>,
    /// In milliseconds, or 0.
    pub best: u32,
    pub last: u32,
    /// When it finished.
    pub finish: Option<f64>,
    /// How much of the grip this driver uses.
    speed: f32,
    /// How far beside the line this driver wants to be, to pass somebody.
    lane: f32,
    /// The number of the corner that the driver thought about, and whether they brake too late for it.
    corner: u32,
    is_late: bool,
}

pub struct Race {
    pub setup: Setup,
    pub track: Track,
    pub line: Line,
    /// The player first.
    pub drivers: Vec<Driver>,
    /// The seconds since the lights went out. Below 0 they burn.
    pub time: f64,
    hold: f32,
    /// The numbers of the drivers in their order.
    pub order: [u8; MOST_CARS],
    place: u8,
    /// The lap of the player was on the road all the time.
    pub is_clean: bool,
    /// The marks of the lap of the player, and how many there are.
    marks: Marks,
    marked: usize,
    /// The best lap before, and the best one of this session if it is better.
    pub ghost: Option<Marks>,
    pub new_best: Option<Marks>,
    random: Random,
    pub events: Bounded<Event, 12>,
}

fn milliseconds(seconds: f64) -> u32 {
    (seconds * 1000.0).round().max(1.0) as u32
}

impl Race {
    /// `best` is the best lap of the player so far in milliseconds, or 0, and `ghost` its marks.
    pub fn new(track: Track, setup: Setup, seed: u64, ghost: Option<Marks>) -> Race {
        let mut random = Random::new(seed);
        let spec = setup.class.spec();
        let line = Line::new(&track, spec);
        let count = 1 + setup.rivals.min(MOST_CARS - 1);
        let is_flying = track.is_ring && setup.kind != Kind::Race;
        let mut names: [u8; NAMES.len()] = std::array::from_fn(|index| index as u8);
        for index in (1..names.len()).rev() {
            names.swap(index, random.below(index as u32 + 1) as usize);
        }
        let mut drivers = Vec::with_capacity(MOST_CARS);
        for (index, name) in names.into_iter().enumerate().take(count) {
            let slot = setup.grid.iter().position(|driver| *driver as usize == index).unwrap_or(index);
            let car = if is_flying {
                // Over the whole lap, so that nobody is in the way at first.
                let place = track.length * index as f32 / count as f32 - FLYING;
                let place = if index == PLAYER { place } else { place - 0.001 };
                Car::new(&track, place, line.offset(&track, place), line.pace(&track, place) * 0.8)
            } else if track.is_ring {
                Car::new(&track, track.start(slot), if slot % 2 == 0 { -2.0 } else { 2.0 }, 0.0)
            } else {
                Car::new(&track, track.start(0), 0.0, 0.0)
            };
            drivers.push(Driver {
                car,
                name,
                laps: 0,
                lap_start: if is_flying { None } else { Some(0.0) },
                best: 0,
                last: 0,
                finish: None,
                speed: setup.skill.speed * random.range(0.975, 1.015),
                lane: 0.0,
                corner: u32::MAX,
                is_late: false,
            });
        }
        let hold = random.range(HOLD.0, HOLD.1);
        let mut race = Race {
            time: if is_flying { 0.0 } else { -f64::from(3.0 * LAMP + hold) },
            hold,
            setup,
            track,
            line,
            drivers,
            order: std::array::from_fn(|index| index as u8),
            place: 0,
            is_clean: true,
            marks: [(0, 0); MARKS],
            marked: 0,
            ghost,
            new_best: None,
            random,
            events: Bounded::default(),
        };
        race.rank();
        race.place = race.place_of(PLAYER);
        race
    }

    pub fn spec(&self) -> &'static Spec {
        self.setup.class.spec()
    }

    pub fn player(&self) -> &Driver {
        &self.drivers[PLAYER]
    }

    /// In a rally nobody is in the way of another one: the clock decides.
    pub fn is_rally(&self) -> bool {
        !self.track.is_ring
    }

    /// How many lamps burn.
    pub fn lamps(&self) -> usize {
        if self.time >= 0.0 {
            return 0;
        }
        ((3.0 * LAMP + self.hold + self.time as f32) / LAMP).floor().clamp(0.0, 2.0) as usize + 1
    }

    /// Where the session ends, in metres from the line.
    pub fn goal(&self) -> f32 {
        match (self.track.is_ring, self.setup.kind) {
            (true, kind) => self.track.length * kind.laps() as f32,
            (false, Kind::Qualifying) => self.track.length * SHAKEDOWN,
            (false, _) => self.track.finish(),
        }
    }

    /// The seconds that a lap or a stage takes at the limit of the tires, from a flying start.
    pub fn par(&self) -> f32 {
        let end = if self.track.is_ring { self.track.length } else { self.goal() };
        self.line.time(&self.track, self.spec(), end)
    }

    pub fn is_over(&self) -> bool {
        self.player().finish.is_some() || self.is_late()
    }

    /// The marshals close the track some time.
    pub fn is_late(&self) -> bool {
        let laps = if self.track.is_ring { self.setup.kind.laps() as f32 } else { 1.0 };
        self.time as f32 > self.par() * laps * PATIENCE + 15.0
    }

    /// The place of a driver, from 1 on.
    pub fn place_of(&self, driver: usize) -> u8 {
        let index = self.order[..self.drivers.len()].iter().position(|other| *other as usize == driver);
        index.unwrap_or(0) as u8 + 1
    }

    /// Ranks the drivers: by their best lap in practice and qualifying, and else by who is ahead.
    fn rank(&mut self) {
        let by_lap = self.track.is_ring && self.setup.kind != Kind::Race;
        let drivers = &self.drivers;
        let key = |index: u8| {
            let driver = &drivers[index as usize];
            let best = if driver.best == 0 { f64::MAX } else { f64::from(driver.best) };
            match driver.finish {
                _ if by_lap => (0, 0, best),
                // Who has more laps comes first. With as many, who is through comes before those who still drive.
                Some(time) => (-(driver.laps as i32), 0, time),
                None => (-(driver.laps as i32), 1, -f64::from(driver.car.place)),
            }
        };
        self.order[..drivers.len()].sort_by(|one, two| {
            let (one, two) = (key(*one), key(*two));
            (one.0, one.1).cmp(&(two.0, two.1)).then(one.2.total_cmp(&two.2))
        });
    }

    fn tow_of(&self, index: usize) -> f32 {
        if self.is_rally() {
            return 0.0;
        }
        let own = &self.drivers[index].car;
        let others = self.drivers.iter().enumerate().filter(|(other, _)| *other != index);
        others.map(|(_, other)| tow(self.gap(own, &other.car), other.car.offset - own.offset)).fold(0.0, f32::max)
    }

    /// The metres from one car to another along the road. On a circuit a car that was lapped can be ahead too.
    pub fn gap(&self, from: &Car, to: &Car) -> f32 {
        let gap = to.place - from.place;
        if !self.track.is_ring {
            return gap;
        }
        let half = self.track.length / 2.0;
        (gap + half).rem_euclid(self.track.length) - half
    }

    /// The grip that a driver finds on a stage. Who starts first sweeps the loose stones off the road.
    fn grip_of(&self, index: usize) -> f32 {
        let count = self.drivers.len();
        if !self.is_rally() || self.setup.kind != Kind::Race || count < 2 {
            return 1.0;
        }
        let slot = self.setup.grid[..count].iter().position(|driver| *driver as usize == index).unwrap_or(0);
        // The winner of the qualifying starts last.
        1.0 - DIRT * slot as f32 / (count - 1) as f32
    }

    /// What a rival does now.
    fn drive(&mut self, index: usize) -> Input {
        let (track, line) = (&self.track, &self.line);
        let Driver { car, speed, lane, corner, is_late, .. } = &self.drivers[index];
        let (car, skill, mut lane, mut corner, mut is_late) = (*car, *speed, *lane, *corner, *is_late);
        let spec = self.setup.class.spec();
        // Before each corner the driver may misjudge it.
        if let Some((next, metres)) = track.corner_ahead(car.place) {
            let number = next.start as u32;
            if number != corner && metres < 90.0 {
                corner = number;
                is_late = self.random.chance(self.setup.skill.mistakes);
            }
        }
        let look = 5.0 + car.speed * 0.32;
        let ideal = line.offset(track, car.place + look);
        let room = track.layout.half - spec.width / 2.0;
        // Somebody ahead who is slower: past them, on the side with more room.
        let mut wanted_lane = 0.0;
        let mut hold_back = f32::MAX;
        if !self.is_rally() {
            for (other_index, other) in self.drivers.iter().enumerate() {
                let ahead = self.gap(&car, &other.car);
                let aside = other.car.offset - car.offset;
                let reach = 7.0 + 0.45 * car.speed;
                if other_index == index || !(0.0..reach).contains(&ahead) {
                    continue;
                }
                let needed = spec.width + 0.7;
                if (ideal + lane - other.car.offset).abs() < needed || aside.abs() < needed {
                    let (left, right) = (other.car.offset - needed, other.car.offset + needed);
                    let is_left =
                        if left < -room || right > room { right > room } else { car.offset < other.car.offset };
                    wanted_lane = if is_left { left } else { right } - ideal;
                }
                // Not through the other car.
                if aside.abs() < spec.width && ahead < spec.length + 2.0 + 0.12 * car.speed {
                    // Around a car that stands it still creeps.
                    hold_back = hold_back.min((other.car.speed - 0.5).max(3.0));
                }
            }
        }
        lane += (wanted_lane - lane).clamp(-5.0 * STEP, 5.0 * STEP);
        let target = (ideal + lane).clamp(-room, room);
        let aim = (target - car.offset) / look;
        let most = (spec.side / car.speed.max(3.0)).min(0.42);
        let steer = (aim / most).clamp(-1.0, 1.0);
        // Who leaves the line has less room for the bend.
        let care = 1.0 - 0.02 * (lane.abs().min(3.0));
        let late = if is_late { 1.07 } else { 1.0 };
        let pace = (line.pace(track, car.place + car.speed * 0.06) * skill * care * late).min(hold_back);
        let over = car.speed - pace;
        let Driver { lane: own_lane, corner: own_corner, is_late: own_late, .. } = &mut self.drivers[index];
        (*own_lane, *own_corner, *own_late) = (lane, corner, is_late);
        let is_straight = pace >= spec.top * skill * 0.9;
        Input {
            steer,
            gas: if over > 0.3 { 0.0 } else { (0.35 - over).clamp(0.0, 1.0) },
            brake: if over > 0.3 { (over / 2.5).clamp(0.2, 1.0) } else { 0.0 },
            extra: spec.has_boost && is_straight && car.boost > 0.5,
        }
    }

    /// Cars that touch push each other aside, and the one behind loses the speed that the one ahead gains.
    fn bump(&mut self) {
        let spec = self.spec();
        for one in 0..self.drivers.len() {
            for two in one + 1..self.drivers.len() {
                let ahead = self.gap(&self.drivers[one].car, &self.drivers[two].car);
                let aside = self.drivers[two].car.offset - self.drivers[one].car.offset;
                let (along, across) = (spec.length - ahead.abs(), spec.width - aside.abs());
                if along <= 0.0 || across <= 0.0 {
                    continue;
                }
                let (front, back) = if ahead >= 0.0 { (two, one) } else { (one, two) };
                let faster = self.drivers[back].car.speed - self.drivers[front].car.speed;
                if along < 1.6 && faster > 0.0 {
                    self.drivers[back].car.speed -= faster * SHOVE;
                    self.drivers[front].car.speed += faster * (1.0 - SHOVE) * 0.5;
                    self.drivers[back].car.place -= along * 0.5;
                    // And it slides to where it points, or it would push for ever.
                    self.drivers[back].car.offset += 0.05 * self.drivers[back].car.heading.signum();
                } else {
                    let side = if aside >= 0.0 { 1.0 } else { -1.0 };
                    for (driver, side) in [(two, side), (one, -side)] {
                        self.drivers[driver].car.offset += side * across * 0.5;
                        self.drivers[driver].car.heading += side * 0.02;
                    }
                }
                if one == PLAYER && (faster.abs() > 2.0 || across > 0.15) {
                    self.events.push(Event::Hit);
                }
            }
        }
    }

    /// Counts a lap when a car crosses the line.
    fn count_laps(&mut self, index: usize, before: f32) {
        let goal = self.goal();
        let length = if self.track.is_ring { self.track.length } else { goal };
        // As soon as somebody has won, the race is over for each one at the line.
        let has_winner = self.setup.kind == Kind::Race && self.drivers.iter().any(|driver| driver.finish.is_some());
        let driver = &mut self.drivers[index];
        let car = &driver.car;
        let (was, now) = ((before / length).floor(), (car.place / length).floor());
        // Who is through rolls on, and nothing counts any more.
        if now <= was || now < 0.0 || driver.finish.is_some() {
            return;
        }
        // Not at the step, but at the moment in it.
        let over = (car.place - now * length) / (car.place - before).max(0.001);
        let moment = self.time - f64::from(over * STEP);
        let lap = driver.lap_start.map(|start| milliseconds(moment - start));
        if let Some(lap) = lap.filter(|_| now > 0.0) {
            driver.laps += 1;
            driver.last = lap;
            let counts = index != PLAYER || self.is_clean || !self.track.is_ring;
            if counts && (driver.best == 0 || lap < driver.best) {
                driver.best = lap;
                if index == PLAYER && self.marked == MARKS {
                    self.new_best = Some(self.marks);
                }
            }
            if index == PLAYER {
                self.events.push(Event::Lap(lap, counts));
            }
        }
        // The first lap of a race began with the lights, and not at the line.
        if now > 0.0 || driver.lap_start.is_none() {
            driver.lap_start = Some(moment);
        }
        let laps = self.setup.kind.laps();
        let is_through =
            if self.track.is_ring { driver.laps >= laps || has_winner && driver.laps > 0 } else { car.place >= goal };
        if is_through {
            driver.finish = driver.finish.or(Some(moment));
        }
        if index == PLAYER {
            (self.is_clean, self.marked) = (true, 0);
            if is_through {
                self.events.push(Event::Finish);
            } else if self.track.is_ring && driver.laps + 1 == laps {
                self.events.push(Event::LastLap);
            }
        }
    }

    /// The part of the lap or the stage that is behind the player, from 0 to 1.
    pub fn part(&self) -> f32 {
        let place = self.player().car.place;
        match self.track.is_ring {
            true if place < 0.0 => 0.0,
            true => place.rem_euclid(self.track.length) / self.track.length,
            false => (place / self.goal()).clamp(0.0, 1.0),
        }
    }

    fn mark(&mut self) {
        let part = self.part();
        let Some(start) = self.player().lap_start else { return };
        while self.marked < MARKS && part >= (self.marked + 1) as f32 / (MARKS + 1) as f32 {
            let offset = (self.player().car.offset * 10.0).round().clamp(-127.0, 127.0) as i8;
            self.marks[self.marked] = (milliseconds(self.time - start), offset);
            self.marked += 1;
        }
    }

    /// The milliseconds of the lap that the player drives.
    pub fn lap_time(&self) -> u32 {
        self.player().lap_start.map_or(0, |start| ((self.time - start).max(0.0) * 1000.0) as u32)
    }

    /// The seconds behind the best lap at the last mark. Below 0 the player is ahead.
    pub fn behind(&self) -> Option<f32> {
        let ghost = self.ghost.as_ref()?;
        let last = self.marked.checked_sub(1)?;
        Some((self.marks[last].0 as f32 - ghost[last].0 as f32) / 1000.0)
    }

    /// Where the car of the best lap is now: its part of the lap and its offset.
    pub fn ghost_at(&self) -> Option<(f32, f32)> {
        let ghost = self.ghost.as_ref()?;
        self.player().lap_start.filter(|_| self.time > 0.0)?;
        let now = self.lap_time();
        let next = ghost.iter().position(|mark| mark.0 > now)?;
        let from = if next == 0 { (0, ghost[0].1) } else { ghost[next - 1] };
        let to = ghost[next];
        let way = (now - from.0) as f32 / (to.0 - from.0).max(1) as f32;
        let offset = f32::from(from.1) + (f32::from(to.1) - f32::from(from.1)) * way;
        Some(((next as f32 + way) / (MARKS + 1) as f32, offset / 10.0))
    }

    /// The step of a car, with what the player gets to hear of it.
    fn move_car(&mut self, index: usize, input: Input) {
        let (spec, air, grip) = (self.spec(), self.tow_of(index), self.grip_of(index));
        let before = self.drivers[index].car.place;
        let was_off = self.drivers[index].car.is_off(&self.track, spec);
        let touch = self.drivers[index].car.step(input, &self.track, spec, air, grip);
        if index == PLAYER {
            match touch {
                Touch::Wall(speed) if speed > 2.5 => _ = self.events.push(Event::Wall),
                Touch::Landing(_) => _ = self.events.push(Event::Landing),
                _ => {}
            }
            if !was_off && self.drivers[index].car.is_off(&self.track, spec) && self.drivers[index].finish.is_none() {
                self.is_clean = false;
                self.events.push(Event::OffTrack);
            }
        }
        self.count_laps(index, before);
    }

    pub fn step(&mut self, input: Input) {
        let lamps = self.lamps();
        let was_waiting = self.time < 0.0;
        self.time += f64::from(STEP);
        if self.time < 0.0 {
            if self.lamps() != lamps {
                self.events.push(Event::Lamp);
            }
            return;
        }
        if was_waiting {
            self.events.push(Event::Go);
        }
        for index in 0..self.drivers.len() {
            // A car that has finished rolls on by itself.
            let is_rolling = self.drivers[index].finish.is_some();
            let mut input = if index == PLAYER && !is_rolling { input } else { self.drive(index) };
            if is_rolling {
                (input.gas, input.extra) = (input.gas * 0.4, false);
            }
            self.move_car(index, input);
        }
        if !self.is_rally() {
            self.bump();
        }
        self.mark();
        self.rank();
        let place = self.place_of(PLAYER);
        // In practice and qualifying a place changes only with a lap.
        if place != self.place && self.player().finish.is_none() {
            self.events.push(Event::Place(place < self.place));
        }
        self.place = place;
    }

    /// Lets the others drive on after the player has finished, so that the board has their times.
    pub fn run_out(&mut self) {
        let by_lap = self.track.is_ring && self.setup.kind != Kind::Race;
        for _ in 0..(20.0 / STEP) as u32 {
            let is_done = |driver: &Driver| if by_lap { driver.best > 0 } else { driver.finish.is_some() };
            if self.drivers.iter().skip(1).all(is_done) {
                break;
            }
            self.time += f64::from(STEP);
            for index in 1..self.drivers.len() {
                let input = self.drive(index);
                self.move_car(index, input);
            }
        }
        self.events.clear();
        self.rank();
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::car::{Hands, CLASSES};
    use crate::track::{CIRCUITS, STAGES};

    pub fn setup(class: Class, kind: Kind, rivals: usize, skill: usize) -> Setup {
        Setup { class, kind, rivals, skill: SKILLS[skill], grid: std::array::from_fn(|index| index as u8) }
    }

    /// A driver with two thumbs: the wheel is straight or turned fully, the gas is on by itself, and the brake is a key. They look at
    /// the road only each `pause` steps, as a person does.
    pub struct Thumbs {
        pause: u32,
        input: Input,
        hands: Hands,
        steps: u32,
        /// How much of the grip they dare to use.
        nerve: f32,
    }

    impl Thumbs {
        pub fn new(pause: u32, nerve: f32) -> Thumbs {
            Thumbs { pause, input: Input::default(), hands: Hands::default(), steps: 0, nerve }
        }

        pub fn drive(&mut self, race: &Race) -> Input {
            self.steps += 1;
            if self.steps % self.pause == 1 {
                let car = &race.player().car;
                let place = car.place + 4.0 + car.speed * 0.4;
                let aim = race.line.offset(&race.track, place) - car.offset - car.heading * car.speed * 0.3;
                let pace = race.line.pace(&race.track, car.place + car.speed * 0.15) * self.nerve;
                self.input = Input {
                    steer: if aim.abs() > 0.7 { aim.signum() } else { 0.0 },
                    gas: 1.0,
                    brake: (car.speed > pace) as u8 as f32,
                    extra: race.spec().has_boost && car.speed < pace * 0.9 && car.boost > 1.0,
                };
            }
            self.hands.follow(self.input)
        }
    }

    fn run(race: &mut Race, mut drive: impl FnMut(&Race) -> Input) {
        while !race.is_over() {
            let input = drive(race);
            race.step(input);
        }
    }

    #[test]
    fn a_driver_with_two_keys_finishes_every_track_in_every_class() {
        for class in CLASSES {
            let tracks: &'static [crate::track::Layout] = if class == Class::Rally { &STAGES } else { &CIRCUITS };
            for layout in tracks {
                let mut race = Race::new(Track::new(layout), setup(class, Kind::Practice, 0, 1), 3, None);
                let mut thumbs = Thumbs::new(8, 0.84);
                let (mut walls, mut off) = (0, 0);
                while !race.is_over() {
                    let input = thumbs.drive(&race);
                    race.step(input);
                    while let Some(event) = race.events.take_first() {
                        walls += (event == Event::Wall) as u32;
                        off += (event == Event::OffTrack) as u32;
                    }
                }
                let par = race.par();
                let player = race.player();
                // The last lap, whether it counts or not.
                let (best, name) = (player.last as f32 / 1000.0, class.spec().name);
                assert!(player.finish.is_some() && best > 0.0, "{name} on {}", layout.name);
                assert!(best < par * 1.35 && best > par, "{name} on {}: {best} for {par}", layout.name);
                // Between the walls of the harbour even a good driver touches them.
                let most = if layout.verge < 2.0 { 18 } else { 4 };
                assert!(walls <= most && off <= 6, "{name} on {}: {walls} walls, {off} times off", layout.name);
            }
        }
    }

    #[test]
    fn rivals_finish_and_better_ones_are_faster() {
        for (class, layout) in [
            (Class::F1, &CIRCUITS[1]),
            (Class::Gt3, &CIRCUITS[2]),
            (Class::Lmp, &CIRCUITS[5]),
            (Class::Rally, &STAGES[1]),
        ] {
            let mut before = f32::MAX;
            for (skill, kind) in SKILLS.iter().enumerate() {
                let mut race = Race::new(Track::new(layout), setup(class, Kind::Race, 7, skill), 5, None);
                // The player stands still, and the others go round.
                while race.drivers[1..].iter().any(|driver| driver.finish.is_none()) {
                    race.step(Input { brake: 1.0, ..Input::default() });
                    assert!(race.time < 900.0, "{} never ends", layout.name);
                }
                let laps = if race.track.is_ring { 3.0 } else { 1.0 };
                let times: Vec<f32> =
                    race.drivers[1..].iter().map(|driver| driver.finish.unwrap() as f32 / laps).collect();
                let mean = times.iter().sum::<f32>() / 7.0;
                assert!(mean < before * 0.995, "{} {}", layout.name, kind.name);
                before = mean;
            }
        }
    }

    #[test]
    fn a_good_driver_beats_normal_rivals_and_a_slow_one_does_not() {
        let place = |class, layout, nerve: f32, skill| {
            let mut race = Race::new(Track::new(layout), setup(class, Kind::Race, 7, skill), 7, None);
            race.setup.grid = [7, 1, 2, 3, 0, 4, 5, 6];
            let mut thumbs = Thumbs::new(8, nerve);
            run(&mut race, |race| thumbs.drive(race));
            race.place_of(PLAYER)
        };
        for (class, layout) in [(Class::Gt3, &CIRCUITS[0]), (Class::F1, &CIRCUITS[3]), (Class::Rally, &STAGES[2])] {
            let (good, slow) = (place(class, layout, 0.87, 1), place(class, layout, 0.66, 1));
            assert!(good <= 3 && slow >= 5, "{}: {good} and {slow}", layout.name);
        }
    }

    #[test]
    fn nobody_drives_through_another_car_and_the_order_has_everybody_once() {
        let mut race = Race::new(Track::new(&CIRCUITS[2]), setup(Class::Gt3, Kind::Race, 7, 2), 9, None);
        let mut thumbs = Thumbs::new(8, 0.8);
        let mut deepest = 0.0f32;
        while !race.is_over() {
            let input = thumbs.drive(&race);
            race.step(input);
            let mut seen = [false; MOST_CARS];
            race.order.iter().for_each(|driver| seen[*driver as usize] = true);
            assert!(seen.iter().all(|seen| *seen));
            for one in 0..MOST_CARS {
                for two in one + 1..MOST_CARS {
                    let (a, b) = (&race.drivers[one].car, &race.drivers[two].car);
                    let inside = (4.6 - race.gap(a, b).abs()).min(2.0 - (a.offset - b.offset).abs());
                    deepest = deepest.max(inside);
                }
            }
        }
        assert!(deepest < 1.9, "{deepest} m into each other");
    }

    #[test]
    fn a_lap_beside_the_road_does_not_count_as_the_best_one() {
        let track = Track::new(&CIRCUITS[0]);
        let mut race = Race::new(track, setup(Class::Gt3, Kind::Practice, 0, 1), 3, None);
        let mut thumbs = Thumbs::new(8, 0.84);
        run(&mut race, |race| {
            let input = thumbs.drive(race);
            // Once in the first lap it goes onto the grass.
            let is_there = race.player().laps == 0 && (300.0..380.0).contains(&race.player().car.place);
            if is_there {
                Input { steer: 1.0, brake: 0.0, ..input }
            } else {
                input
            }
        });
        let player = race.player();
        assert!(player.finish.is_some() && player.best > 0 && player.laps == 3);
        let mut marks = race.new_best.unwrap().windows(2).map(|pair| pair[1].0 > pair[0].0).collect::<Vec<_>>();
        marks.dedup();
        assert_eq!(marks, [true], "the marks go on in time");
    }

    #[test]
    fn the_ghost_drives_the_lap_that_it_was_and_the_comparison_follows_it() {
        let lap = |ghost: Option<Marks>, nerve: f32| {
            let mut race = Race::new(Track::new(&CIRCUITS[7]), setup(Class::Lmp, Kind::Practice, 0, 1), 3, ghost);
            let mut thumbs = Thumbs::new(8, nerve);
            let (mut behind, mut farthest) = (0.0, 0.0f32);
            run(&mut race, |race| {
                behind = race.behind().unwrap_or(behind);
                if let Some((part, _)) = race.ghost_at().filter(|_| race.player().laps == 1) {
                    farthest = farthest.max((part - race.part()).abs());
                }
                thumbs.drive(race)
            });
            (race.new_best.unwrap(), behind, farthest)
        };
        let (marks, ..) = lap(None, 0.8);
        let (_, slower, _) = lap(Some(marks), 0.7);
        let (_, faster, _) = lap(Some(marks), 0.9);
        assert!(slower > 0.5 && faster < -0.5, "{slower} and {faster}");
    }

    #[test]
    fn the_lights_hold_everybody_and_a_flying_start_has_none() {
        let mut race = Race::new(Track::new(&CIRCUITS[0]), setup(Class::F1, Kind::Race, 7, 1), 2, None);
        let mut lamps = vec![race.lamps()];
        while race.time < 0.0 {
            assert!(race.drivers.iter().all(|driver| driver.car.speed == 0.0));
            race.step(Input { gas: 1.0, ..Input::default() });
            if race.lamps() != lamps[lamps.len() - 1] {
                lamps.push(race.lamps());
            }
        }
        assert_eq!(lamps, [1, 2, 3, 0]);
        // The clock runs on over the line.
        while race.player().car.place < 5.0 {
            race.step(Input { gas: 1.0, ..Input::default() });
        }
        assert_eq!(race.lap_time(), (race.time * 1000.0) as u32);
        let race = Race::new(Track::new(&CIRCUITS[0]), setup(Class::F1, Kind::Qualifying, 7, 1), 2, None);
        assert!(race.time == 0.0 && race.player().car.speed > 20.0);
    }

    #[test]
    fn qualifying_has_a_time_of_everybody_and_a_car_that_stands_runs_out_of_time() {
        let mut race = Race::new(Track::new(&CIRCUITS[4]), setup(Class::Hypercar, Kind::Qualifying, 7, 1), 2, None);
        let mut thumbs = Thumbs::new(8, 0.84);
        run(&mut race, |race| thumbs.drive(race));
        race.run_out();
        let times: Vec<u32> = race.order.iter().map(|driver| race.drivers[*driver as usize].best).collect();
        assert!(times.iter().all(|time| *time > 0) && times.is_sorted(), "{times:?}");
        let mut race = Race::new(Track::new(&STAGES[0]), setup(Class::Rally, Kind::Race, 1, 1), 2, None);
        run(&mut race, |_| Input::default());
        assert!(race.is_late() && race.player().finish.is_none());
        assert_eq!(race.place_of(PLAYER), 2);
    }

    #[test]
    fn who_was_lapped_is_through_after_the_winner_and_comes_last() {
        let mut race = Race::new(Track::new(&CIRCUITS[0]), setup(Class::F1, Kind::Race, 7, 3), 2, None);
        let mut thumbs = Thumbs::new(8, 0.45);
        run(&mut race, |race| Input { gas: 0.3, ..thumbs.drive(race) });
        assert!(race.player().finish.is_some() && race.player().laps < Kind::Race.laps());
        race.run_out();
        assert_eq!(race.place_of(PLAYER), 8);
    }

    #[test]
    fn the_same_seed_gives_the_same_race() {
        let race = |seed: u64| {
            let mut race = Race::new(Track::new(&CIRCUITS[6]), setup(Class::Lmp, Kind::Race, 7, 2), seed, None);
            let mut thumbs = Thumbs::new(8, 0.84);
            run(&mut race, |race| thumbs.drive(race));
            (race.order, race.player().best, race.drivers.iter().map(|driver| driver.name).collect::<Vec<_>>())
        };
        assert_eq!(race(4), race(4));
        assert_ne!(race(4), race(5));
    }
}
