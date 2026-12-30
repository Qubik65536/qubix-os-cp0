//! A rally: the clock, the checkpoints, the points for drifts, and the ghost of the best run. It knows neither a screen nor a
//! key.

use arcade::{Bounded, Ring, STEP, STEP_MS};

use crate::car::{Car, Input};
use crate::track::{pressure, stage_at, Track, CHECKPOINT, STAGE};

/// The time at the start, and the most that the clock can hold.
const START_TIME: f32 = 16.0;
const MOST_TIME: f32 = 30.0;
/// A drift counts from this slip angle and speed on.
const LEAST_SLIP: f32 = 0.2;
const LEAST_SPEED: f32 = 45.0;
/// The next drift has to begin within this time, or the chain ends and its points count.
pub const CHAIN_TIME: f32 = 1.2;
const POINTS_PER_CHAIN: f32 = 160.0;
pub const MOST_CHAIN: u32 = 5;
/// A wall that is only touched doesn't end a chain.
const HARD_HIT: f32 = 22.0;
/// The ghost of a stage: when it was at each mark, and how far from the middle of the road.
pub const MARKS: usize = 25;
const MARK: f32 = STAGE / (MARKS - 1) as f32;
const PUFF_MS: u32 = 520;

/// Hundredths of a second since the start of the stage, and pixels to the right.
pub type Ghost = [(u16, i8); MARKS];

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub enum Event {
    #[default]
    Slide,
    /// Whether it took the points of a drift.
    Wall(bool),
    /// So many seconds more, as far as the clock can hold them.
    Checkpoint(f32),
    /// The number of the stage that begins, and how much sooner than the ghost the last one ended.
    Stage(u32, Option<f32>),
    Banked(u32),
    Hurry,
    Over,
}

/// A place where a wheel slid.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Skid {
    pub x: f32,
    pub y: f32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Puff {
    pub x: f32,
    pub y: f32,
    /// The step in which it came.
    born: u32,
}

pub struct Rules {
    pub track: Track,
    pub car: Car,
    pub time: f32,
    pub score: u32,
    pub stage: u32,
    /// The points of the chain that goes on, not counted yet.
    pub drift: f32,
    pub chain_left: f32,
    pub is_over: bool,
    pub skids: Ring<Skid, 192>,
    pub puffs: Ring<Puff, 24>,
    /// The best run of this stage, and this run of it.
    pub ghost: Option<Ghost>,
    run: Ghost,
    /// How many marks this run has passed.
    marks: usize,
    pub stage_time: f32,
    checkpoints: u32,
    pub best_run: Option<(u32, Ghost)>,
    pub events: Bounded<Event, 8>,
    ticks: u32,
    was_sliding: bool,
    since_wall: f32,
}

impl Rules {
    pub fn new(seed: u64) -> Rules {
        Rules {
            track: Track::new(seed),
            car: Car::default(),
            time: START_TIME,
            score: 0,
            stage: 1,
            drift: 0.0,
            chain_left: 0.0,
            is_over: false,
            skids: Ring::default(),
            puffs: Ring::default(),
            ghost: None,
            run: [(0, 0); MARKS],
            marks: 0,
            stage_time: 0.0,
            checkpoints: 0,
            best_run: None,
            events: Bounded::default(),
            ticks: 0,
            was_sliding: false,
            since_wall: 9.0,
        }
    }

    pub fn multiplier(&self) -> u32 {
        (1 + (self.drift / POINTS_PER_CHAIN) as u32).min(MOST_CHAIN)
    }

    /// How far the car is in its stage, from 0 to 1.
    pub fn progress(&self) -> f32 {
        (self.car.y % STAGE) / STAGE
    }

    pub fn is_drifting(&self) -> bool {
        self.car.slip().abs() >= LEAST_SLIP && self.car.speed() >= LEAST_SPEED && self.car.is_sliding
    }

    /// The time for the way to the next checkpoint. It gets shorter with each stage, but always leaves some to spare.
    fn extension(stage: u32) -> f32 {
        CHECKPOINT / (62.0 + 42.0 * pressure(stage))
    }

    /// Where the ghost is now: its distance, and how far from the middle of the road.
    pub fn ghost_place(&self) -> Option<(f32, f32)> {
        let ghost = self.ghost.as_ref()?;
        let now = self.stage_time * 100.0;
        let next = ghost.iter().position(|(time, _)| f32::from(*time) > now)?.max(1);
        let ((from, a), (to, b)) = (ghost[next - 1], ghost[next]);
        let part = ((now - f32::from(from)) / f32::from(to - from).max(1.0)).clamp(0.0, 1.0);
        let start = (self.stage - 1) as f32 * STAGE;
        let offset = f32::from(a) + (f32::from(b) - f32::from(a)) * part;
        Some((start + (next as f32 - 1.0 + part) * MARK, offset))
    }

    /// How old a puff of smoke is, from 0 to 1, when it is gone.
    pub fn age(&self, puff: &Puff) -> f32 {
        ((self.ticks.wrapping_sub(puff.born) * STEP_MS) as f32 / PUFF_MS as f32).min(1.0)
    }

    fn bank(&mut self) {
        let points = (self.drift * self.multiplier() as f32) as u32;
        self.drift = 0.0;
        if points > 0 {
            self.score = self.score.saturating_add(points);
            self.events.push(Event::Banked(points));
        }
    }

    fn count_drift(&mut self, wall: f32) {
        self.since_wall += STEP;
        if wall > HARD_HIT && self.since_wall > 0.4 {
            self.since_wall = 0.0;
            self.events.push(Event::Wall(self.drift >= 1.0));
            (self.drift, self.chain_left) = (0.0, 0.0);
            return;
        }
        if self.is_drifting() {
            if !self.was_sliding {
                self.events.push(Event::Slide);
            }
            self.was_sliding = true;
            self.drift += self.car.slip().abs().min(1.0) * self.car.speed() * STEP * 1.4;
            self.chain_left = CHAIN_TIME;
            return;
        }
        self.was_sliding = false;
        self.chain_left = (self.chain_left - STEP).max(0.0);
        if self.chain_left <= 0.0 && self.drift > 0.0 {
            self.bank();
        }
    }

    fn leave_marks(&mut self) {
        if !self.car.is_sliding || self.car.speed() < LEAST_SPEED {
            return;
        }
        let (sin, cos) = self.car.heading.sin_cos();
        let rear = (self.car.x - sin * 5.0, self.car.y - cos * 5.0);
        if self.ticks.is_multiple_of(2) {
            for side in [-3.0, 3.0] {
                self.skids.push(Skid { x: rear.0 + cos * side, y: rear.1 - sin * side });
            }
        }
        if self.ticks.is_multiple_of(5) {
            self.puffs.push(Puff { x: rear.0, y: rear.1, born: self.ticks });
        }
    }

    /// Writes down when the car passes each mark of the stage.
    fn mark(&mut self) {
        let place = self.car.y - (self.stage - 1) as f32 * STAGE;
        while self.marks < MARKS && place >= self.marks as f32 * MARK {
            let offset = self.car.offset(&self.track).clamp(-100.0, 100.0) as i8;
            self.run[self.marks] = ((self.stage_time * 100.0).min(65_000.0) as u16, offset);
            self.marks += 1;
        }
    }

    fn finish_stage(&mut self) {
        self.mark();
        // A run that never passed the start of its stage can't be a record. This one did, as every stage follows another.
        let time = self.run[MARKS - 1].0;
        let ahead = self.ghost.map(|ghost| (f32::from(ghost[MARKS - 1].0) - f32::from(time)) / 100.0);
        self.best_run = ahead.is_none_or(|ahead| ahead > 0.0).then_some((self.stage, self.run));
        self.score = self.score.saturating_add(250 * self.stage.min(20));
        self.stage += 1;
        (self.stage_time, self.marks, self.ghost) = (0.0, 0, None);
        self.events.push(Event::Stage(self.stage, ahead));
    }

    /// Gives time and points for a checkpoint between where the car was and where it is now. When the clock runs out in this
    /// step before the car is there, it is too late.
    fn pass_checkpoints(&mut self, from: f32) {
        while self.car.y >= (self.checkpoints + 1) as f32 * CHECKPOINT {
            let line = (self.checkpoints + 1) as f32 * CHECKPOINT;
            let part = ((line - from) / (self.car.y - from).max(f32::EPSILON)).clamp(0.0, 1.0);
            if part * STEP >= self.time {
                return;
            }
            self.checkpoints += 1;
            let more = Rules::extension(stage_at(self.car.y)).min(MOST_TIME - self.time);
            self.time += more;
            self.score = self.score.saturating_add(100);
            self.events.push(Event::Checkpoint(more));
        }
        if self.car.y >= self.stage as f32 * STAGE {
            self.finish_stage();
        }
    }

    pub fn step(&mut self, input: Input) {
        if self.is_over {
            return;
        }
        self.ticks = self.ticks.wrapping_add(1);
        self.track.reach(self.car.y);
        let from = self.car.y;
        let contact = self.car.step(input, &self.track);
        self.stage_time += STEP;
        self.count_drift(contact.wall);
        self.leave_marks();
        self.pass_checkpoints(from);
        self.mark();
        let before = self.time;
        self.time = (self.time - STEP).max(0.0);
        if self.time > 0.0 && self.time < 5.0 && before.ceil() != self.time.ceil() {
            self.events.push(Event::Hurry);
        }
        if self.time <= 0.0 {
            // What the last drift is worth still counts.
            self.bank();
            self.is_over = true;
            self.events.push(Event::Over);
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;

    /// Steers to a place on the road some way ahead, as a careful driver does.
    pub fn driver(rules: &Rules) -> Input {
        let car = &rules.car;
        let ahead = rules.track.at(car.y + 34.0);
        let wanted = (ahead.middle - car.x).atan2(34.0);
        let away = wanted - (car.heading + car.slip() * 0.5);
        let steer = if away.abs() < 0.05 { 0.0 } else { away.signum() };
        Input { steer, gas: true, brake: false, handbrake: false }
    }

    fn drive(rules: &mut Rules, steps: u32) {
        for _ in 0..steps {
            let input = driver(rules);
            rules.step(input);
        }
    }

    #[test]
    fn checkpoints_give_time_and_stages_follow_each_other() {
        let mut rules = Rules::new(1);
        while rules.checkpoints == 0 {
            assert!(!rules.is_over);
            drive(&mut rules, 1);
        }
        assert!(rules.car.y >= CHECKPOINT && rules.events.contains(&Event::Checkpoint(Rules::extension(1))));
        let mut seen = 1;
        while rules.stage < 3 {
            assert!(!rules.is_over, "{}", rules.car.y);
            drive(&mut rules, 1);
            if rules.stage != seen {
                seen = rules.stage;
                assert!(rules.stage_time < 0.1 && rules.events.iter().any(|event| matches!(event, Event::Stage(..))));
                assert_eq!(rules.checkpoints % 3, 0);
            }
            rules.events.clear();
            assert!(rules.time <= MOST_TIME);
        }
        assert!(Rules::extension(9) < Rules::extension(1));
    }

    /// A car at full speed that crosses the line of a checkpoint after a part of the next step.
    fn before_a_line(line: f32, part: f32) -> Rules {
        let mut rules = Rules::new(1);
        rules.track.reach(line);
        let road = rules.track.at(line);
        rules.checkpoints = (line / CHECKPOINT) as u32 - 1;
        let (sin, cos) = road.angle.sin_cos();
        (rules.car.x, rules.car.heading, rules.car.velocity) = (road.middle, road.angle, (100.0 * sin, 100.0 * cos));
        // The way of one step from there, as the gas and the tires change the speed.
        rules.car.y = line - 1.0;
        let mut trial = rules.car;
        trial.step(Input { gas: true, ..Input::default() }, &rules.track);
        rules.car.y = line - (trial.y - rules.car.y) * part;
        rules
    }

    #[test]
    fn a_checkpoint_counts_only_if_the_car_is_there_before_the_time_is_up() {
        let gas = Input { gas: true, ..Input::default() };
        for line in [CHECKPOINT, STAGE] {
            for (part, time, is_in_time) in [(0.5, 0.4, false), (0.5, 0.6, true), (0.1, 0.05, false), (0.9, 1.5, true)]
            {
                let mut rules = before_a_line(line, part);
                rules.time = time * STEP;
                rules.step(gas);
                assert!(rules.car.y >= line);
                let has_one = rules.events.iter().any(|event| matches!(event, Event::Checkpoint(_)));
                assert_eq!((has_one, rules.is_over), (is_in_time, !is_in_time), "{line} {part} {time}");
                assert_eq!((rules.score > 0, rules.stage), (is_in_time, 1 + (is_in_time && line == STAGE) as u32));
            }
        }
    }

    #[test]
    fn a_checkpoint_says_how_much_time_it_really_gave() {
        for (time, wanted) in [(5.0, Rules::extension(1)), (MOST_TIME - 7.8, 7.8), (MOST_TIME, 0.0)] {
            let mut rules = before_a_line(CHECKPOINT, 0.5);
            rules.time = time;
            rules.step(Input { gas: true, ..Input::default() });
            let said = rules.events.iter().find_map(|event| match event {
                Event::Checkpoint(seconds) => Some(*seconds),
                _ => None,
            });
            assert!((said.unwrap() - wanted).abs() < 0.001, "{said:?} {wanted}");
            assert!((rules.time - (time + wanted - STEP)).abs() < 0.001);
        }
    }

    #[test]
    fn the_clock_ends_a_rally_and_then_nothing_moves() {
        let mut rules = Rules::new(1);
        rules.drift = 100.0;
        rules.chain_left = 1e9;
        for _ in 0..(START_TIME / STEP) as u32 + 2 {
            rules.step(Input::default());
        }
        assert!(rules.is_over && rules.time == 0.0 && rules.score == 100);
        assert_eq!(rules.events.iter().filter(|event| **event == Event::Hurry).count(), 5);
        let before = rules.car;
        rules.step(Input { gas: true, ..Input::default() });
        assert_eq!(rules.car, before);
    }

    #[test]
    fn a_long_drift_is_worth_more_and_a_wall_takes_it() {
        let mut rules = Rules::new(1);
        drive(&mut rules, 90);
        let slide = Input { steer: 1.0, gas: true, brake: false, handbrake: true };
        (0..20).for_each(|_| rules.step(slide));
        assert!(rules.is_drifting() && rules.drift > 0.0 && rules.score == 0);
        assert!(!rules.skids.is_empty() && !rules.puffs.is_empty());
        rules.drift = POINTS_PER_CHAIN * 2.5;
        assert_eq!(rules.multiplier(), 3);
        let mut lost = Rules::new(1);
        (lost.drift, lost.chain_left) = (rules.drift, 1.0);
        lost.count_drift(HARD_HIT + 1.0);
        assert!(lost.drift == 0.0 && lost.score == 0 && lost.events.contains(&Event::Wall(true)));
        let mut kept = Rules::new(1);
        (kept.drift, kept.chain_left) = (rules.drift, STEP / 2.0);
        kept.count_drift(HARD_HIT - 5.0);
        assert_eq!((kept.drift, kept.score), (0.0, 3 * (POINTS_PER_CHAIN * 2.5) as u32));
        rules.drift = 1e6;
        assert_eq!(rules.multiplier(), MOST_CHAIN);
    }

    #[test]
    fn the_ghost_goes_the_way_of_the_best_run() {
        let mut rules = Rules::new(2);
        let mut places = Vec::new();
        while rules.stage == 1 {
            places.push((rules.stage_time, rules.car.y, rules.car.offset(&rules.track)));
            drive(&mut rules, 1);
            assert!(!rules.is_over);
        }
        let (stage, run) = rules.best_run.expect("the first run is the best one");
        assert!(stage == 1 && run.windows(2).all(|pair| pair[0].0 < pair[1].0), "{run:?}");
        let mut again = Rules::new(2);
        again.ghost = Some(run);
        for (time, y, offset) in places.into_iter().step_by(20) {
            again.stage_time = time;
            let Some(place) = again.ghost_place() else { continue };
            // It starts at once, without the time to get fast.
            assert!((place.0 - y).abs() < 24.0 && (place.1 - offset).abs() < 9.0, "{time}: {place:?} {y} {offset}");
        }
        // A slower run doesn't take its place.
        let mut faster = run;
        faster[MARKS - 1].0 -= 100;
        let mut slower = Rules::new(2);
        slower.ghost = Some(faster);
        while slower.stage == 1 {
            drive(&mut slower, 1);
        }
        assert!(slower.best_run.is_none() && slower.ghost.is_none());
    }

    #[test]
    fn a_careful_driver_gets_far_but_not_forever() {
        for seed in 1..10 {
            let mut rules = Rules::new(seed);
            let mut steps = 0;
            while !rules.is_over && steps < 60 * 1800 {
                drive(&mut rules, 1);
                rules.events.clear();
                steps += 1;
            }
            assert!(rules.is_over && (10..40).contains(&rules.stage), "{seed}: {}", rules.stage);
        }
    }

    #[test]
    fn the_walls_do_not_drive_for_somebody_who_never_steers() {
        // How many checkpoints somebody reaches who looks at the road only every so many steps, or never.
        let reached = |seed, every: Option<u32>| {
            let mut rules = Rules::new(seed);
            let mut input = Input { gas: true, ..Input::default() };
            for step in 0..60 * 1800 {
                if every.is_some_and(|every| step % every == 0) {
                    input = driver(&rules);
                }
                rules.step(input);
                rules.events.clear();
                if rules.is_over {
                    break;
                }
            }
            assert!(rules.is_over);
            rules.checkpoints
        };
        for rally in 1..10 {
            let (nobody, clumsy) = (reached(rally, None), reached(rally, Some(20)));
            assert!(nobody <= 7, "Rally {rally}: {nobody}");
            assert!(clumsy >= 15, "a few touches still cost little in Rally {rally}: {clumsy}");
        }
    }

    #[test]
    fn a_new_rally_has_nothing_of_the_last_one() {
        let mut rules = Rules::new(3);
        drive(&mut rules, 3000);
        assert!(rules.score > 0);
        rules = Rules::new(3);
        assert_eq!((rules.score, rules.stage, rules.drift, rules.time), (0, 1, 0.0, START_TIME));
        assert!(rules.skids.is_empty() && rules.puffs.is_empty() && rules.car == Car::default() && !rules.is_over);
    }
}
