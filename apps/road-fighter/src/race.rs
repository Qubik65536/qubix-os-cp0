//! A race: the car, the fuel, the stages and the score. It knows no screen and no keys, and for the same seed and the
//! same input it is always the same.

use arcade::Random;

use crate::road::{Road, Shape, RUMBLE, SHOULDER};
use crate::stage::{round, Hazard, Level, Stage, Stages};
use crate::traffic::{do_touch, space_beside, Kind, Place, Traffic, PIXELS};

/// The race goes on in steps of this length.
pub const STEP_MS: u32 = 11;
pub const STEP: f32 = STEP_MS as f32 / 1000.0;
/// Metres for each pixel: a second at 360 km/h is 100 metres.
pub const METRES: f32 = 1.0 / 3.6 / PIXELS;
pub const CAR_WIDTH: f32 = 13.0;
pub const CAR_LENGTH: f32 = 21.0;
pub const FULL: f32 = 100.0;
/// The gauge warns below this, and again below the second.
pub const LOW: f32 = 30.0;
const VERY_LOW: f32 = 12.0;
/// In km/h. Each round through all stages adds a little, up to a limit.
const TOP: f32 = 400.0;
const TOP_LIMIT: f32 = 450.0;
/// The grass lets the car go no faster than this for long.
const GRASS: f32 = 110.0;
/// Pixels a second to the side, when the car is fast enough to steer fully.
const SIDEWAYS: f32 = 128.0;
/// How much more fuel a second takes with every round, up to the limit of the level.
const THIRSTIER: f32 = 0.22;
/// More points than this have no room beside the road.
const MOST_SCORE: u32 = 99_999_999;
/// After so many pixels the places along the road count from 0 again, so that they stay exact in a race that goes on for
/// hours. Every pattern of the ground repeats within this length, so nobody sees it.
pub const LAP: i32 = 139_776;
/// The time does the same, in seconds.
const HOUR: f32 = 3600.0;
/// How long the three lights take.
pub const READY: f32 = 1.5;
/// How long a skid gives to catch it, and for how long to steer against it.
const SKID: f32 = 0.85;
const CATCH: f32 = 0.2;
const SPIN: f32 = 0.9;
const CRASH: f32 = 1.2;
/// Nothing touches a car that has just come back.
const SAFE: f32 = 1.8;
/// More fuel cars in a row than these are worth no more.
const MOST_IN_A_ROW: u32 = 5;

/// What the player does now.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Input {
    pub gas: bool,
    pub brake: bool,
    /// -1 is left, 1 is right.
    pub steer: i32,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Phase {
    /// The lights count for so long already.
    Ready(f32),
    Running,
    /// The tank is empty, and the car rolls on. A fuel car or a checkpoint still saves it.
    Rolling,
    Over,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Motion {
    Drive,
    /// It slides to a side, -1 or 1, for so long, and was steered against for so long.
    Skid {
        side: i32,
        time: f32,
        against: f32,
    },
    Spin {
        side: i32,
        time: f32,
    },
    Crash(f32),
}

/// What happened in a step, for the sounds and the texts.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Event {
    Light,
    Go,
    /// The points for it, and whether it was close.
    Passed(u32, bool),
    Skid,
    Caught(u32),
    Spin,
    Crash,
    Fuel(u32),
    Missed,
    /// The points for the stage that ended.
    Checkpoint(u32),
    LowFuel,
    Empty,
    Over,
    /// All places along the road are smaller by LAP from now on.
    Lap,
}

pub struct Race {
    pub level: &'static Level,
    pub stages: Stages,
    pub road: Road,
    pub traffic: Traffic,
    random: Random,
    pub phase: Phase,
    pub motion: Motion,
    pub place: Place,
    /// In km/h.
    pub speed: f32,
    /// To the side, in pixels a second.
    pub drift: f32,
    /// Where the nose points, in radians clockwise from straight ahead.
    pub angle: f32,
    pub fuel: f32,
    pub safe: f32,
    pub score: u32,
    /// How often the places along the road began at 0 again.
    laps: u32,
    /// Metres that are in the score already.
    counted: u32,
    pub stage: usize,
    pub stage_start: f32,
    pub stage_end: f32,
    /// Fuel cars caught without missing one.
    pub in_a_row: u32,
    /// 0 without a warning, then 1 and 2.
    warned: u8,
    pub time: f32,
    pub events: Vec<Event>,
}

/// How fast the car goes at most in a stage.
pub fn top_speed(stage: usize) -> f32 {
    (TOP + 10.0 * round(stage) as f32).min(TOP_LIMIT)
}

/// How well the wheel works at a speed: best at 150 km/h, and a little less at the top. A car that stands can still
/// creep aside, or it could not get away from a rock in front of it.
fn steering(speed: f32) -> f32 {
    SIDEWAYS * (0.3 + 0.7 * speed / 150.0).min(1.0) * (1.0 - 0.15 * speed / TOP)
}

impl Race {
    pub fn new(seed: u64, level: &'static Level) -> Race {
        let mut random = Random::new(seed);
        let road = Road::new(random.bits().into());
        let traffic = Traffic::new(random.bits().into());
        let place = Place { x: road.at(0.0).lane_x(0.0), y: 0.0 };
        let stages = Stages::new(seed);
        let first = stages.number(0);
        let mut race = Race {
            level,
            stages,
            road,
            traffic,
            random,
            phase: Phase::Ready(0.0),
            motion: Motion::Drive,
            place,
            speed: 0.0,
            drift: 0.0,
            angle: 0.0,
            fuel: FULL,
            safe: 0.0,
            score: 0,
            laps: 0,
            counted: 0,
            stage: 0,
            stage_start: 0.0,
            stage_end: first.length / METRES,
            in_a_row: 0,
            warned: 0,
            time: 0.0,
            events: Vec::with_capacity(16),
        };
        race.make_road();
        race.traffic.begin(&race.road, &first);
        race
    }

    pub fn metres(&self) -> u32 {
        ((self.laps as f64 * LAP as f64 + self.place.y as f64) * METRES as f64) as u32
    }

    /// The stage that the car is in.
    pub fn here(&self) -> Stage {
        self.stages.number(self.stage)
    }

    /// How much of the stage is behind the car, from 0 to 1.
    pub fn progress(&self) -> f32 {
        ((self.place.y - self.stage_start) / (self.stage_end - self.stage_start)).clamp(0.0, 1.0)
    }

    /// The stage of a place that isn't far away.
    pub fn stage_at(&self, y: f32) -> usize {
        if y >= self.stage_end {
            self.stage.saturating_add(1)
        } else if y < self.stage_start {
            self.stage.saturating_sub(1)
        } else {
            self.stage
        }
    }

    /// Cars, trucks and hazards come closer together with every round.
    fn room(&self) -> f32 {
        self.level.room * 0.88f32.powi(round(self.stage).min(4) as i32)
    }

    fn make_road(&mut self) {
        while self.road.end() < self.place.y + 1500.0 {
            let stage = self.stage_at(self.road.end());
            self.road.extend(&self.stages.number(stage));
        }
        self.road.forget(self.place.y - 100.0);
    }

    fn earn(&mut self, points: u32) -> u32 {
        let points = points.saturating_mul(self.level.worth) / 100;
        self.score = self.score.saturating_add(points).min(MOST_SCORE);
        points
    }

    fn burn(&mut self, fuel: f32) {
        self.fuel = (self.fuel - fuel).max(0.0);
    }

    fn fill(&mut self, fuel: f32) {
        self.fuel = (self.fuel + fuel).min(FULL);
        if self.phase == Phase::Rolling {
            self.phase = Phase::Running;
        }
        if self.fuel > LOW {
            self.warned = 0;
        }
    }

    pub fn is_on_grass(&self) -> bool {
        let shape = self.road.at(self.place.y);
        let half = CAR_WIDTH / 2.0 - 1.0;
        self.place.x - half < shape.left_edge() - RUMBLE || self.place.x + half > shape.right_edge() + RUMBLE
    }

    /// Keeps the car between the rails. Returns the side of the rail that it touches.
    fn stop_at_rail(&mut self, shape: Shape) -> Option<i32> {
        let reach = SHOULDER - CAR_WIDTH / 2.0;
        let (left, right) = (shape.left_edge() - reach, shape.right_edge() + reach);
        let side = if self.place.x <= left {
            -1
        } else if self.place.x >= right {
            1
        } else {
            return None;
        };
        self.place.x = self.place.x.clamp(left, right);
        Some(side)
    }

    fn skid(&mut self, side: i32) {
        self.motion = Motion::Skid { side, time: 0.0, against: 0.0 };
        self.events.push(Event::Skid);
    }

    fn crash(&mut self) {
        self.motion = Motion::Crash(0.0);
        self.speed = 0.0;
        self.drift = 0.0;
        self.burn(self.level.crash);
        self.events.push(Event::Crash);
    }

    /// The side with more room, so that a push goes there.
    fn roomier_side(&self) -> i32 {
        let shape = self.road.at(self.place.y);
        if self.place.x < (shape.left_edge() + shape.right_edge()) / 2.0 {
            1
        } else {
            -1
        }
    }

    fn change_speed(&mut self, input: Input) {
        let top = top_speed(self.stage);
        let has_engine = self.phase == Phase::Running;
        let change = if input.brake {
            -300.0
        } else if self.motion != Motion::Drive {
            // The wheels slide, and change_course slows the car.
            0.0
        } else if input.gas && has_engine {
            // Strong at first, and hardly at all near the top.
            (150.0 * (1.0 - (self.speed / (top + 12.0)).powf(1.4))).max(0.0)
        } else if has_engine {
            -55.0
        } else {
            -70.0
        };
        self.speed = (self.speed + change * STEP).clamp(0.0, top);
        if self.is_on_grass() && self.speed > GRASS {
            self.speed = (self.speed - 430.0 * STEP).max(GRASS);
        }
    }

    /// Lets the car follow the wheel, or slide.
    fn change_course(&mut self, input: Input) {
        let grip = self.here().grip;
        match self.motion {
            Motion::Drive => {
                let wanted = input.steer as f32 * steering(self.speed);
                let most = 900.0 * grip * STEP;
                self.drift += (wanted - self.drift).clamp(-most, most);
                self.angle = self.drift / SIDEWAYS * 0.24;
            }
            Motion::Skid { side, time, against } => {
                let against = against + if input.steer == -side { STEP } else { 0.0 };
                let time = time + STEP;
                self.drift = side as f32 * 62.0 * (self.speed / 250.0).clamp(0.3, 1.0);
                self.angle = side as f32 * (time / 0.25).min(1.0) * 0.75;
                self.speed = (self.speed - 70.0 * STEP).max(0.0);
                self.motion = Motion::Skid { side, time, against };
                if against >= CATCH {
                    self.motion = Motion::Drive;
                    let points = self.earn(100);
                    self.events.push(Event::Caught(points));
                } else if time >= SKID {
                    self.motion = Motion::Spin { side, time: 0.0 };
                    self.burn(self.level.crash / 2.0);
                    self.events.push(Event::Spin);
                }
            }
            Motion::Spin { side, time } => {
                let time = time + STEP;
                self.drift = side as f32 * 45.0 * (self.speed / 250.0).clamp(0.0, 1.0);
                self.angle = side as f32 * (0.75 + time / SPIN * (std::f32::consts::TAU - 0.75));
                self.speed = (self.speed - 320.0 * STEP).max(self.speed.min(70.0));
                self.motion = if time >= SPIN { Motion::Drive } else { Motion::Spin { side, time } };
            }
            Motion::Crash(_) => {}
        }
    }

    /// Puts the car into the lane that is free the farthest.
    fn come_back(&mut self) {
        let y = self.place.y;
        let shape = self.road.at(y);
        let (x, _) = (-3..3)
            .map(|lane| (shape.lane_x(lane as f32), self.traffic.free_ahead(&self.road, lane, y)))
            .fold((self.place.x, -1.0), |best, next| if next.1 > best.1 { next } else { best });
        self.place.x = x;
        self.motion = Motion::Drive;
        self.speed = 0.0;
        self.drift = 0.0;
        self.angle = 0.0;
        self.safe = SAFE;
    }

    /// The car touches the thing with this number.
    fn touch(&mut self, index: usize) {
        let thing = self.traffic.things[index];
        if thing.kind == Kind::Fuel {
            self.traffic.things.remove(index);
            self.in_a_row = self.in_a_row.saturating_add(1);
            self.fill(self.level.fuel_car);
            let points = self.earn(500 * self.in_a_row.min(MOST_IN_A_ROW));
            self.events.push(Event::Fuel(points));
            return;
        }
        if self.safe > 0.0 || thing.is_hit {
            return;
        }
        self.traffic.things[index].is_hit = true;
        let across = self.place.x - thing.x(&self.road);
        let is_behind = across.abs() < 8.0 && self.place.y < thing.y;
        let is_skidding = self.motion != Motion::Drive;
        match thing.kind {
            Kind::Lying(Hazard::Oil) if is_skidding => {}
            Kind::Lying(Hazard::Oil) => {
                // Either side, but never straight into the rail.
                let side = if self.random.chance(30) { -self.roomier_side() } else { self.roomier_side() };
                self.skid(side);
            }
            Kind::Lying(_) => self.crash(),
            _ if is_skidding || (thing.kind == Kind::Truck && is_behind) => self.crash(),
            _ => {
                let side = if across.abs() < 3.0 { self.roomier_side() } else { across.signum() as i32 };
                if self.place.y < thing.y {
                    // The other car takes the push and drives on.
                    self.speed = self.speed.min(thing.speed + 30.0);
                    self.traffic.things[index].cruise = (thing.cruise + 40.0).min(230.0);
                }
                self.skid(side);
            }
        }
    }

    /// Looks what the car touches and what it has passed.
    fn meet(&mut self) {
        let place = self.place;
        let mut touched = None;
        let mut passed = [None; 4];
        for (index, thing) in self.traffic.things.iter_mut().enumerate() {
            let (across, along) = (thing.x(&self.road) - place.x, thing.y - place.y);
            let (width, length) = (thing.kind.width(), thing.kind.length());
            // A pixel less on each side: what almost touches doesn't. A fuel car is easy to catch instead.
            let ease = if thing.kind == Kind::Fuel { -2.0 } else { 2.0 };
            if do_touch(across, along, width + CAR_WIDTH - ease, length + CAR_LENGTH - ease) {
                touched = touched.or(Some(index));
            }
            if along.abs() < (length + CAR_LENGTH) / 2.0 {
                thing.space = thing.space.min(space_beside(across, width));
            }
            if !thing.is_passed && along < -(length + CAR_LENGTH) / 2.0 {
                thing.is_passed = true;
                if let Some(free) = passed.iter_mut().find(|slot| slot.is_none()) {
                    *free = Some(*thing);
                }
            }
        }
        for thing in passed.into_iter().flatten() {
            if thing.kind == Kind::Fuel {
                self.in_a_row = 0;
                self.events.push(Event::Missed);
            } else if !thing.kind.is_lying() && !thing.is_hit {
                let is_close = thing.space < 5.0 && self.safe <= 0.0;
                let points = self.earn(if is_close { 200 } else { 50 });
                self.events.push(Event::Passed(points, is_close));
            }
        }
        if let Some(index) = touched {
            self.touch(index);
        }
    }

    /// The rail throws a car back into the road, and stops one that slides into it.
    fn meet_rail(&mut self) {
        let shape = self.road.at(self.place.y);
        let Some(side) = self.stop_at_rail(shape) else { return };
        if self.safe > 0.0 {
            return;
        }
        match self.motion {
            Motion::Drive if self.speed > 60.0 => {
                self.speed *= 0.75;
                self.skid(-side);
            }
            // A skid that begins at a rail leads away from it, so this is the other one.
            Motion::Skid { side: to, .. } | Motion::Spin { side: to, .. } if to == side => self.crash(),
            _ => {}
        }
    }

    fn use_fuel(&mut self) {
        let part = self.speed / TOP;
        // Each round takes more, but never more than the fuel cars bring. So a race goes on for as long as the player
        // catches enough of them.
        let thirst = (self.level.thirst + THIRSTIER * round(self.stage) as f32).min(self.level.most_thirst);
        self.burn((thirst + 0.7 * part * part) * STEP);
        for (step, limit) in [(1, LOW), (2, VERY_LOW)] {
            if self.fuel < limit && self.warned < step {
                self.warned = step;
                self.events.push(Event::LowFuel);
            }
        }
    }

    fn pass_checkpoint(&mut self) {
        if self.place.y < self.stage_end {
            return;
        }
        self.stage = self.stage.saturating_add(1);
        self.stage_start = self.stage_end;
        self.stage_end += self.here().length / METRES;
        let left = self.fuel as u32 * 10;
        self.fill(self.level.checkpoint);
        let points = self.earn(1000 * self.stage.min(10) as u32 + left);
        self.events.push(Event::Checkpoint(points));
    }

    /// Lets the places along the road begin at 0 again after a lap.
    fn count_from_here(&mut self) {
        let by = LAP as f32;
        if self.place.y < by {
            return;
        }
        self.place.y -= by;
        self.stage_start -= by;
        self.stage_end -= by;
        self.road.move_back(by);
        self.traffic.move_back(by);
        self.laps = self.laps.saturating_add(1);
        self.events.push(Event::Lap);
    }

    /// Goes on by one step of STEP_MS. It puts what happened into `events`, which the caller empties.
    pub fn step(&mut self, input: Input) {
        match self.phase {
            Phase::Over => return,
            Phase::Ready(time) => {
                let next = time + STEP;
                let light = |time: f32| (time / READY * 3.0) as u32;
                if time == 0.0 || (light(next) != light(time) && next < READY) {
                    self.events.push(Event::Light);
                }
                self.phase = if next < READY {
                    Phase::Ready(next)
                } else {
                    self.events.push(Event::Go);
                    Phase::Running
                };
                return;
            }
            Phase::Running | Phase::Rolling => {}
        }
        self.time = (self.time + STEP) % HOUR;
        self.safe = (self.safe - STEP).max(0.0);
        if let Motion::Crash(time) = self.motion {
            self.motion = Motion::Crash(time + STEP);
            if time >= CRASH {
                self.come_back();
            }
        } else {
            self.change_speed(input);
            self.change_course(input);
            self.place.x += self.drift * STEP;
            self.place.y += self.speed * PIXELS * STEP;
            self.make_road();
            self.meet_rail();
        }
        self.traffic.step(
            STEP,
            self.place,
            self.speed,
            &self.road,
            &self.stages.number(self.stage_at(self.place.y + crate::traffic::AHEAD)),
            self.room(),
        );
        if !matches!(self.motion, Motion::Crash(_)) {
            self.meet();
        }
        let metres = self.metres();
        self.earn(metres.saturating_sub(self.counted));
        self.counted = metres;
        self.pass_checkpoint();
        if self.phase == Phase::Running {
            self.use_fuel();
            if self.fuel <= 0.0 {
                self.phase = Phase::Rolling;
                self.events.push(Event::Empty);
            }
        }
        if self.phase == Phase::Rolling && self.motion == Motion::Drive && self.speed < 2.0 {
            self.phase = Phase::Over;
            self.speed = 0.0;
            self.events.push(Event::Over);
        }
        self.count_from_here();
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::road::LANE;
    use crate::stage::{LEVELS, MOST_BEND, STAGES};
    use crate::traffic::Thing;

    const GAS: Input = Input { gas: true, brake: false, steer: 0 };

    /// A race past its lights, with an empty road.
    pub fn started(seed: u64) -> Race {
        let mut race = Race::new(seed, &LEVELS[0]);
        while race.phase != Phase::Running {
            race.step(Input::default());
        }
        race.events.clear();
        race
    }

    /// Goes on for some time without any traffic.
    fn alone(race: &mut Race, seconds: f32, input: impl Fn(&Race) -> Input) {
        for _ in 0..(seconds / STEP) as u32 {
            race.traffic.things.clear();
            let input = input(race);
            race.step(input);
        }
    }

    /// Follows the middle of a lane.
    fn along(race: &Race) -> Input {
        let away = race.road.at(race.place.y + 10.0).lane_x(0.0) - race.place.x;
        Input { steer: if away.abs() < 2.0 { 0 } else { away.signum() as i32 }, ..GAS }
    }

    fn put(race: &mut Race, kind: Kind, across: f32, ahead: f32) {
        // The road is straight at the start, so the place says the lane.
        let mut thing = Thing::new(kind, race.place.y + ahead, 0, 0.0);
        race.place.x = race.road.at(0.0).lane_x(0.0) - across;
        thing.cruise = 0.0;
        race.traffic.things = vec![thing];
    }

    #[test]
    fn the_lights_count_to_three_and_the_car_waits() {
        let mut race = Race::new(1, &LEVELS[0]);
        while race.phase != Phase::Running {
            race.step(GAS);
        }
        assert_eq!(race.events, [Event::Light, Event::Light, Event::Light, Event::Go]);
        assert_eq!((race.place.y, race.fuel), (0.0, FULL));
    }

    #[test]
    fn the_car_reaches_400_and_no_more_and_brakes_well() {
        let mut race = started(1);
        alone(&mut race, 3.0, along);
        assert!((230.0..330.0).contains(&race.speed), "{}", race.speed);
        alone(&mut race, 9.0, along);
        assert!((390.0..=400.0).contains(&race.speed), "{}", race.speed);
        let metres = race.metres();
        alone(&mut race, 1.0, along);
        assert!((106..=112).contains(&(race.metres() - metres)), "400 km/h is 111 m a second");
        alone(&mut race, 1.4, |race| Input { gas: true, brake: true, ..along(race) });
        assert!(race.speed < 5.0, "{}", race.speed);
        assert!((top_speed(5), top_speed(6), top_speed(600)) == (400.0, 410.0, 450.0));
    }

    #[test]
    fn steering_depends_on_the_speed_and_is_enough_for_every_bend() {
        assert!(steering(400.0) < steering(150.0) && steering(75.0) < steering(150.0));
        assert!((30.0..50.0).contains(&steering(0.0)));
        for (name, bend) in STAGES.iter().map(|stage| (stage.name, stage.bend)).chain([("Later", MOST_BEND)]) {
            let bend = bend * TOP_LIMIT * PIXELS;
            assert!(steering(TOP_LIMIT) > 1.45 * bend, "{name}: {bend}");
        }
    }

    #[test]
    fn grass_slows_and_the_rail_throws_the_car_back() {
        let mut race = started(1);
        alone(&mut race, 0.9, along);
        // Beside the road, but not at the rail.
        race.place.x = race.road.at(race.place.y).right_edge() + 4.0;
        assert!(race.is_on_grass());
        race.speed = 300.0;
        alone(&mut race, 0.6, |_| GAS);
        assert!(race.speed <= GRASS + 2.0, "{}", race.speed);
        race.speed = 200.0;
        race.events.clear();
        alone(&mut race, 0.3, |_| Input { steer: 1, ..GAS });
        assert!(race.events.contains(&Event::Skid), "{:?}", race.events);
        assert!(race.drift < 0.0, "away from the rail on the right");
    }

    #[test]
    fn a_skid_is_caught_by_steering_against_it() {
        for steers in [true, false] {
            let mut race = started(1);
            race.speed = 300.0;
            put(&mut race, Kind::Lying(Hazard::Oil), 0.0, 5.0);
            race.step(GAS);
            let Motion::Skid { side, .. } = race.motion else { panic!("{:?}", race.motion) };
            let fuel = race.fuel;
            alone(&mut race, 1.0, |_| Input { steer: if steers { -side } else { 0 }, ..GAS });
            assert_eq!(race.events.iter().any(|event| matches!(event, Event::Caught(_))), steers);
            assert_eq!(race.events.contains(&Event::Spin), !steers);
            assert_eq!(race.fuel < fuel - 2.9, !steers);
            alone(&mut race, 2.0, along);
            assert_eq!(race.motion, Motion::Drive);
        }
    }

    #[test]
    fn a_car_pushes_and_a_rock_or_a_truck_stops() {
        for (kind, across, ahead, stops) in [
            (Kind::Car, 0.0, 18.0, false),
            (Kind::Car, 10.0, 0.0, false),
            (Kind::Truck, 12.0, 0.0, false),
            (Kind::Truck, 0.0, 26.0, true),
            (Kind::Lying(Hazard::Rock), 6.0, 10.0, true),
            (Kind::Lying(Hazard::Works), 6.0, 10.0, true),
        ] {
            let mut race = started(1);
            race.speed = 250.0;
            put(&mut race, kind, across, ahead);
            race.step(GAS);
            assert_eq!(race.events.contains(&Event::Crash), stops, "{kind:?} {across}: {:?}", race.events);
            assert_eq!(race.events.contains(&Event::Skid), !stops, "{kind:?} {across}: {:?}", race.events);
            if across > 0.0 && !stops {
                assert!(race.drift < 0.0 || matches!(race.motion, Motion::Skid { side: -1, .. }));
            }
        }
    }

    #[test]
    fn what_almost_touches_does_not() {
        let mut race = started(1);
        race.speed = 250.0;
        put(&mut race, Kind::Car, 12.5, 0.0);
        race.step(GAS);
        assert!(race.events.is_empty(), "{:?}", race.events);
    }

    #[test]
    fn after_a_crash_the_car_comes_back_in_a_free_lane_and_is_safe_for_a_moment() {
        let mut race = started(1);
        race.speed = 300.0;
        put(&mut race, Kind::Lying(Hazard::Rock), 0.0, 10.0);
        let fuel = race.fuel;
        for _ in 0..(1.4 / STEP) as u32 {
            race.step(GAS);
        }
        assert!(race.fuel < fuel - LEVELS[0].crash);
        assert_eq!(race.motion, Motion::Drive);
        assert!(race.safe > 1.0);
        let away = (race.place.x - race.road.at(0.0).lane_x(0.0)).abs();
        assert!(away > LANE - 6.0, "not behind the rock again: {away}");
    }

    #[test]
    fn fuel_cars_fill_the_tank_and_are_worth_more_in_a_row() {
        let mut race = started(1);
        race.fuel = 20.0;
        for points in [500, 1000, 1500, 2000, 2500, 2500] {
            race.events.clear();
            put(&mut race, Kind::Fuel, 0.0, 10.0);
            race.step(GAS);
            assert!(race.events.contains(&Event::Fuel(points)), "{:?}", race.events);
        }
        assert_eq!((race.fuel.round(), race.in_a_row), (FULL, 6));
        // One that is passed ends the row.
        put(&mut race, Kind::Fuel, 22.0, 0.0);
        race.speed = 300.0;
        for _ in 0..30 {
            race.step(GAS);
        }
        assert!(race.events.contains(&Event::Missed));
        assert_eq!(race.in_a_row, 0);
    }

    #[test]
    fn passing_close_is_worth_more() {
        for (across, points, is_close) in [(22.0, 50, false), (15.0, 200, true)] {
            let mut race = started(1);
            put(&mut race, Kind::Car, across, 15.0);
            race.speed = 300.0;
            for _ in 0..30 {
                race.step(Input::default());
            }
            assert!(race.events.contains(&Event::Passed(points, is_close)), "{across}: {:?}", race.events);
        }
    }

    #[test]
    fn fuel_falls_with_time_and_faster_with_speed_and_harder_levels() {
        let used = |level: usize, speed: f32| {
            let mut race = started(1);
            race.level = &LEVELS[level];
            for _ in 0..90 {
                race.speed = speed;
                race.use_fuel();
            }
            FULL - race.fuel
        };
        assert!(used(0, 0.0) > 0.5 && used(0, 400.0) > 1.4 * used(0, 0.0));
        assert!(used(1, 200.0) > used(0, 200.0) && used(2, 200.0) > used(1, 200.0));
    }

    #[test]
    fn it_warns_twice_then_rolls_out_and_ends() {
        let mut race = started(1);
        alone(&mut race, 5.0, along);
        race.events.clear();
        race.fuel = LOW + 1.0;
        alone(&mut race, 40.0, along);
        let kept: Vec<Event> =
            race.events.iter().copied().filter(|event| !matches!(event, Event::Checkpoint(_))).collect();
        assert_eq!(kept, [Event::LowFuel, Event::LowFuel, Event::Empty, Event::Over], "{:?}", race.events);
        assert_eq!((race.phase, race.speed, race.fuel), (Phase::Over, 0.0, 0.0));
        let (score, metres) = (race.score, race.metres());
        alone(&mut race, 1.0, |_| GAS);
        assert_eq!((race.score, race.metres()), (score, metres), "nothing goes on after the end");
    }

    #[test]
    fn a_fuel_car_saves_a_car_that_rolls_out() {
        let mut race = started(1);
        race.speed = 300.0;
        race.fuel = 0.001;
        race.step(GAS);
        assert_eq!(race.phase, Phase::Rolling);
        put(&mut race, Kind::Fuel, 0.0, 10.0);
        race.step(GAS);
        assert_eq!((race.phase, race.fuel.round()), (Phase::Running, LEVELS[0].fuel_car));
    }

    #[test]
    fn a_checkpoint_gives_fuel_and_points_and_the_next_stage() {
        let mut race = started(1);
        let mut names = Vec::new();
        for _ in 0..14 {
            names.push(race.here().name);
            let (stage, score) = (race.stage, race.score);
            // Close before the end of the stage, on a road that is made all the way.
            race.place.y = race.stage_end - 5.0;
            race.counted = race.metres();
            race.make_road();
            race.place.x = race.road.at(race.place.y).lane_x(0.0);
            race.fuel = 40.0;
            race.speed = 300.0;
            assert!(race.progress() > 0.99);
            alone(&mut race, 0.2, along);
            assert_eq!(race.stage, stage + 1);
            assert!((race.fuel - 70.0).abs() < 1.0, "{}", race.fuel);
            assert!(race.score >= score + 1000 * (stage as u32 + 1).min(10) + 380);
            assert!(race.progress() < 0.01);
        }
        assert_eq!(names[..6], ["City", "Coast", "Forest", "Desert", "Snow", "Night"]);
        let next = &names[6..12];
        assert!(names[..6].iter().all(|name| next.contains(name)) && *next != names[..6], "{next:?}");
    }

    #[test]
    fn nothing_jumps_when_the_places_count_from_0_again() {
        let mut race = started(3);
        race.speed = 380.0;
        race.place.y = LAP as f32 - 60.0;
        race.stage_start = race.place.y - 100.0;
        race.stage_end = race.place.y + 5000.0;
        race.make_road();
        race.place.x = race.road.at(race.place.y).lane_x(0.0);
        race.counted = race.metres();
        let mut is_new_lap = false;
        for _ in 0..60 {
            race.events.clear();
            let before = (race.place.y, race.metres(), race.progress(), race.road.at(race.place.y + 80.0));
            race.step(along(&race));
            let lap = if race.events.contains(&Event::Lap) { LAP as f32 } else { 0.0 };
            is_new_lap |= lap > 0.0;
            assert!((0.0..4.0).contains(&(race.place.y + lap - before.0)));
            assert!((0..=2).contains(&(race.metres() - before.1)) && race.progress() >= before.2);
            let after = race.road.at(race.place.y + 80.0);
            assert!((after.axis - before.3.axis).abs() < 1.5);
        }
        assert!(is_new_lap && race.place.y < 200.0 && race.metres() > 70_000);
    }

    #[test]
    fn counters_stop_at_their_highest_number() {
        let mut race = started(1);
        (race.stage, race.in_a_row, race.score, race.laps) = (usize::MAX, u32::MAX, u32::MAX - 5, u32::MAX);
        put(&mut race, Kind::Fuel, 0.0, 10.0);
        race.step(GAS);
        race.place.y = race.stage_end;
        race.make_road();
        race.step(GAS);
        assert_eq!((race.stage, race.in_a_row, race.score), (usize::MAX, u32::MAX, MOST_SCORE));
        assert_eq!(race.metres(), u32::MAX);
    }
}
