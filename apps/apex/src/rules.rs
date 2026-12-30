//! A rally: the clock, the checkpoints, the points and the boost for drifts, and the ghost of the best run. It knows neither a
//! screen nor a key.

use arcade::{Bounded, Ring, STEP, STEP_MS};

use crate::car::{Car, Input};
use crate::track::{pressure, stage_at, Track, CHECKPOINT, STAGE};

/// The time at the start, and the most that the clock can hold.
const START_TIME: f32 = 14.0;
const MOST_TIME: f32 = 30.0;
/// Whoever finishes this stage has won the rally. The road goes on, for more points.
pub const GOAL: u32 = 5;
/// A drift counts from this slip angle and speed on.
const LEAST_SLIP: f32 = 0.2;
const LEAST_SPEED: f32 = 45.0;
/// The next drift has to begin within this time, or the chain ends and its points count.
pub const CHAIN_TIME: f32 = 1.2;
const POINTS_PER_CHAIN: f32 = 160.0;
pub const MOST_CHAIN: u32 = 5;
/// Each corner of a chain after the first one is worth so many seconds of boost, when the chain ends without a hard hit.
const BOOST_PER_CORNER: f32 = 1.0;
pub const MOST_BOOST: f32 = 3.0;
/// A wall that is only touched doesn't end a chain.
const HARD_HIT: f32 = 22.0;
/// The ghost of a stage: when it was at each mark, and how far from the middle of the road.
pub const MARKS: usize = 25;
const MARK: f32 = STAGE / (MARKS - 1) as f32;
const PUFF_MS: u32 = 520;

/// Hundredths of a second since the start of the stage, and pixels to the right.
pub type Ghost = [(u16, i8); MARKS];

/// What a hard hit took.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Loss {
    Nothing,
    Chain,
    /// The boost that ran or that the chain would have brought, and the points of the chain too.
    Boost,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub enum Event {
    #[default]
    Slide,
    Wall(Loss),
    /// So many seconds more, as far as the clock can hold them.
    Checkpoint(f32),
    /// The last checkpoint of a stage. The number of the stage that begins, the seconds that the checkpoint gave, and how much
    /// sooner than the ghost the last stage ended.
    Stage(u32, f32, Option<f32>),
    /// The points of a chain, and whether it brought a boost.
    Banked(u32, bool),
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
    /// How many corners the chain has linked, and the last one of them.
    corners: u32,
    last_corner: i32,
    /// The seconds of boost that are left.
    pub boost: f32,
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
            corners: 0,
            last_corner: 0,
            boost: 0.0,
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

    /// How far the car is in the stage that counts, from 0 to 1. A car that crosses the end too late stays at the end.
    pub fn progress(&self) -> f32 {
        ((self.car.y - self.stage_start()) / STAGE).clamp(0.0, 1.0)
    }

    pub fn is_won(&self) -> bool {
        self.stage > GOAL
    }

    /// The seconds of boost that the chain brings if it ends without a hard hit.
    pub fn pending_boost(&self) -> f32 {
        (self.corners.saturating_sub(1) as f32 * BOOST_PER_CORNER).min(MOST_BOOST)
    }

    fn stage_start(&self) -> f32 {
        (self.stage - 1) as f32 * STAGE
    }

    pub fn is_drifting(&self) -> bool {
        self.car.slip().abs() >= LEAST_SLIP && self.car.speed() >= LEAST_SPEED && self.car.is_sliding
    }

    /// The speed that a stage asks for: whoever drives at it gets back at each checkpoint what the way there took.
    fn target_speed(stage: u32) -> f32 {
        66.0 + 42.0 * pressure(stage)
    }

    /// The time for the way to the next checkpoint. It gets shorter with each stage, but always leaves some to spare.
    fn extension(stage: u32) -> f32 {
        CHECKPOINT / Rules::target_speed(stage)
    }

    /// How many seconds the car is behind the ghost at this place, or behind the target speed in a stage without one. Below
    /// zero it is ahead.
    pub fn behind(&self) -> f32 {
        let place = (self.car.y - self.stage_start()).clamp(0.0, STAGE);
        let time = match &self.ghost {
            Some(ghost) => {
                let last = ((place / MARK) as usize).min(MARKS - 2);
                let (from, to) = (f32::from(ghost[last].0), f32::from(ghost[last + 1].0));
                (from + (to - from) * (place / MARK - last as f32)) / 100.0
            }
            None => place / Rules::target_speed(self.stage),
        };
        self.stage_time - time
    }

    /// Where the ghost is now: its distance, and how far from the middle of the road.
    pub fn ghost_place(&self) -> Option<(f32, f32)> {
        let ghost = self.ghost.as_ref()?;
        let now = self.stage_time * 100.0;
        let next = ghost.iter().position(|(time, _)| f32::from(*time) > now)?.max(1);
        let ((from, a), (to, b)) = (ghost[next - 1], ghost[next]);
        let part = ((now - f32::from(from)) / f32::from(to - from).max(1.0)).clamp(0.0, 1.0);
        let start = self.stage_start();
        let offset = f32::from(a) + (f32::from(b) - f32::from(a)) * part;
        Some((start + (next as f32 - 1.0 + part) * MARK, offset))
    }

    /// How old a puff of smoke is, from 0 to 1, when it is gone.
    pub fn age(&self, puff: &Puff) -> f32 {
        ((self.ticks.wrapping_sub(puff.born) * STEP_MS) as f32 / PUFF_MS as f32).min(1.0)
    }

    fn bank(&mut self) {
        let points = (self.drift * self.multiplier() as f32) as u32;
        let boost = self.pending_boost();
        (self.drift, self.corners, self.last_corner) = (0.0, 0, 0);
        self.boost = self.boost.max(boost);
        if points > 0 {
            self.score = self.score.saturating_add(points);
            self.events.push(Event::Banked(points, boost > 0.0));
        }
    }

    /// Counts a corner once, and only for a slide to its side. So nobody gets a boost for sliding about on a straight road.
    fn link_corner(&mut self) {
        let corner = self.track.at(self.car.y).corner;
        // A car that slides to the right points to the right of where it goes.
        if corner != self.last_corner && corner as f32 * self.car.slip() < 0.0 {
            self.last_corner = corner;
            self.corners += 1;
        }
    }

    fn count_drift(&mut self, wall: f32) {
        self.since_wall += STEP;
        if wall > HARD_HIT && self.since_wall > 0.4 {
            self.since_wall = 0.0;
            let loss = if self.boost > 0.0 || self.pending_boost() > 0.0 {
                Loss::Boost
            } else if self.drift >= 1.0 {
                Loss::Chain
            } else {
                Loss::Nothing
            };
            self.events.push(Event::Wall(loss));
            (self.drift, self.chain_left, self.boost) = (0.0, 0.0, 0.0);
            (self.corners, self.last_corner) = (0, 0);
            return;
        }
        if self.is_drifting() {
            if !self.was_sliding {
                self.events.push(Event::Slide);
            }
            self.was_sliding = true;
            self.link_corner();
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
        let place = self.car.y - self.stage_start();
        while self.marks < MARKS && place >= self.marks as f32 * MARK {
            let offset = self.car.offset(&self.track).clamp(-100.0, 100.0) as i8;
            self.run[self.marks] = ((self.stage_time * 100.0).min(65_000.0) as u16, offset);
            self.marks += 1;
        }
    }

    /// `more` is the time that the checkpoint at its end gave.
    fn finish_stage(&mut self, more: f32) {
        self.mark();
        // A run that never passed the start of its stage can't be a record. This one did, as every stage follows another.
        let time = self.run[MARKS - 1].0;
        let ahead = self.ghost.map(|ghost| (f32::from(ghost[MARKS - 1].0) - f32::from(time)) / 100.0);
        self.best_run = ahead.is_none_or(|ahead| ahead > 0.0).then_some((self.stage, self.run));
        self.score = self.score.saturating_add(250 * self.stage.min(20));
        self.stage += 1;
        (self.stage_time, self.marks, self.ghost) = (0.0, 0, None);
        self.events.push(Event::Stage(self.stage, more, ahead));
    }

    /// Gives time and points for a checkpoint between where the car was and where it is now. When the clock runs out in this
    /// step before the car is there, it is too late.
    fn pass_checkpoints(&mut self, from: f32) {
        let mut more = 0.0;
        while self.car.y >= (self.checkpoints + 1) as f32 * CHECKPOINT {
            let line = (self.checkpoints + 1) as f32 * CHECKPOINT;
            let part = ((line - from) / (self.car.y - from).max(f32::EPSILON)).clamp(0.0, 1.0);
            if part * STEP >= self.time {
                return;
            }
            self.checkpoints += 1;
            more = Rules::extension(stage_at(self.car.y)).min(MOST_TIME - self.time);
            self.time += more;
            self.score = self.score.saturating_add(100);
            self.events.push(Event::Checkpoint(more));
        }
        if self.car.y >= self.stage as f32 * STAGE {
            self.finish_stage(more);
        }
    }

    pub fn step(&mut self, input: Input) {
        if self.is_over {
            return;
        }
        self.ticks = self.ticks.wrapping_add(1);
        self.track.reach(self.car.y);
        let from = self.car.y;
        self.car.is_boosted = self.boost > 0.0;
        self.boost = (self.boost - STEP).max(0.0);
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
        assert!(lost.drift == 0.0 && lost.score == 0 && lost.events.contains(&Event::Wall(Loss::Chain)));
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
            (rules.checkpoints, rules.is_won())
        };
        for rally in 1..10 {
            let (nobody, clumsy) = (reached(rally, None), reached(rally, Some(20)));
            assert!(nobody.0 < 3, "nobody finishes a stage without steering in Rally {rally}: {nobody:?}");
            assert!(clumsy.1, "a few touches still leave the goal in reach in Rally {rally}: {clumsy:?}");
        }
    }

    /// The steps to the goal, the checkpoints and the boosts of somebody who taps the handbrake at each corner.
    fn slide_through(rally: u64, may_boost: bool) -> (u32, u32, u32) {
        let mut rules = Rules::new(rally);
        let (mut corner, mut tap, mut goal, mut boosts) = (0, 0, 0, 0);
        for step in 0..60 * 1800 {
            let mut input = driver(&rules);
            let next = rules.track.at(rules.car.y + 15.0).corner;
            if next != corner {
                (corner, tap) = (next, 12);
            }
            if tap > 0 {
                tap -= 1;
                (input.steer, input.handbrake) = (corner.signum() as f32, true);
            }
            rules.step(input);
            boosts += rules.events.iter().filter(|event| matches!(event, Event::Banked(_, true))).count() as u32;
            rules.events.clear();
            if !may_boost {
                rules.boost = 0.0;
            }
            if rules.is_won() && goal == 0 {
                goal = step;
            }
            if rules.is_over {
                break;
            }
        }
        assert!(goal > 0 && rules.is_over);
        (goal, rules.checkpoints, boosts)
    }

    #[test]
    fn linked_corners_bring_a_boost_that_is_worth_it() {
        for rally in 1..10 {
            let (with, without) = (slide_through(rally, true), slide_through(rally, false));
            assert!(with.2 > 10, "Rally {rally}: {with:?}");
            assert!(with.0 < without.0 && with.1 > without.1, "Rally {rally}: {with:?} {without:?}");
        }
    }

    #[test]
    fn a_corner_counts_once_and_only_for_a_slide_to_its_side() {
        let mut rules = Rules::new(1);
        let corner = (0..).map(|step| step as f32 * 4.0).find(|y| {
            rules.track.reach(*y);
            rules.track.at(*y).corner != 0
        });
        // On the straight start there is no corner.
        (rules.car.velocity, rules.car.heading) = ((0.0, 100.0), 0.5);
        rules.link_corner();
        assert_eq!(rules.corners, 0);
        rules.car.y = corner.unwrap() + 8.0;
        let side = rules.track.at(rules.car.y).corner.signum() as f32;
        for (heading, wanted) in [(-0.5, 0), (0.5, 1), (0.5, 1)] {
            rules.car.heading = heading * side;
            rules.link_corner();
            assert_eq!(rules.corners, wanted, "{heading}");
        }
        for (corners, wanted) in [(0, 0.0), (1, 0.0), (2, 1.0), (3, 2.0), (4, 3.0), (9, MOST_BOOST)] {
            rules.corners = corners;
            assert_eq!(rules.pending_boost(), wanted);
        }
    }

    #[test]
    fn a_chain_brings_its_boost_only_without_a_hard_hit() {
        let chain = || {
            let mut rules = Rules::new(1);
            (rules.drift, rules.chain_left, rules.corners) = (100.0, STEP / 2.0, 3);
            rules
        };
        let mut clean = chain();
        clean.count_drift(HARD_HIT - 1.0);
        assert_eq!((clean.boost, clean.corners, clean.pending_boost()), (2.0, 0, 0.0));
        assert!(clean.events.contains(&Event::Banked(100, true)));
        clean.step(Input { gas: true, ..Input::default() });
        assert!(clean.car.is_boosted && clean.boost < 2.0);
        // A hard hit takes the one that runs and the one that was to come.
        for mut hit in [chain(), clean] {
            hit.events.clear();
            hit.since_wall = 9.0;
            hit.count_drift(HARD_HIT + 1.0);
            assert_eq!((hit.boost, hit.pending_boost(), hit.drift), (0.0, 0.0, 0.0));
            assert_eq!(hit.events[0], Event::Wall(Loss::Boost));
        }
    }

    #[test]
    fn the_rally_is_won_with_the_goal_and_goes_on() {
        let mut rules = Rules::new(1);
        while rules.stage <= GOAL {
            assert!(!rules.is_won() && !rules.is_over);
            rules.events.clear();
            drive(&mut rules, 1);
        }
        assert!(rules.is_won() && !rules.is_over);
        // The message for the goal still knows what the last checkpoint gave.
        let more = rules.events.iter().find_map(|event| match event {
            Event::Stage(stage, more, _) => Some((*stage, *more)),
            _ => None,
        });
        assert!(more.is_some_and(|(stage, more)| stage == GOAL + 1 && more > 0.0), "{more:?}");
        assert!(rules.events.contains(&Event::Checkpoint(more.unwrap().1)));
    }

    #[test]
    fn the_way_stays_at_its_end_when_the_car_gets_there_too_late() {
        let mut rules = before_a_line(STAGE, 0.5);
        assert!(rules.progress() > 0.99);
        rules.time = 0.4 * STEP;
        rules.step(Input { gas: true, ..Input::default() });
        assert!(rules.is_over && rules.car.y >= STAGE);
        assert_eq!((rules.stage, rules.progress()), (1, 1.0));
        let mut rules = before_a_line(STAGE, 0.5);
        rules.step(Input { gas: true, ..Input::default() });
        assert!(rules.stage == 2 && rules.progress() < 0.01);
    }

    #[test]
    fn the_comparison_is_with_the_ghost_or_else_with_the_target() {
        let mut rules = Rules::new(2);
        while rules.stage == 1 {
            drive(&mut rules, 1);
            if rules.stage == 1 {
                let target = rules.car.y / Rules::target_speed(1);
                assert!((rules.behind() - (rules.stage_time - target)).abs() < 0.001);
            }
        }
        let run = rules.best_run.unwrap().1;
        let mut again = Rules::new(2);
        again.ghost = Some(run);
        // The same run is as fast as itself, all the way. Between two marks it is only nearly so.
        while again.stage == 1 {
            assert!(again.behind().abs() < 0.35, "{} {}", again.car.y, again.behind());
            drive(&mut again, 1);
        }
        let mut late = Rules::new(2);
        (late.ghost, late.car.y) = (Some(run), 10.0 * MARK);
        late.stage_time = f32::from(run[10].0) / 100.0 + 1.5;
        assert!((late.behind() - 1.5).abs() < 0.001);
        late.stage_time -= 2.0;
        assert!((late.behind() + 0.5).abs() < 0.001);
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
