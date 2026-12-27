//! A simple driver for the tests, which shows that the game can be won over and over: it looks for the lane that is free
//! the farthest, brakes behind a car, and takes the fuel cars. The tests of whole races are here too.

use arcade::Random;

use crate::race::{Input, Motion, Phase, Race, CAR_LENGTH, CAR_WIDTH, FULL, STEP};
use crate::road::{Road, LANE, SHOULDER};
use crate::stage::{Level, Stage, LEVELS, STAGES};
use crate::traffic::{Kind, Thing, PIXELS};

/// Drives by one look at the race.
struct Driver {
    lane: i32,
    /// Seconds until it may choose another lane.
    wait: f32,
}

impl Driver {
    fn new() -> Driver {
        Driver { lane: 0, wait: 0.0 }
    }

    /// Whether a thing takes a lane now or soon.
    fn takes(thing: &Thing, lane: i32) -> bool {
        thing.lane == lane || thing.to == lane
    }

    /// Seconds until the car would touch something in a lane at a speed.
    fn time(race: &Race, lane: i32, speed: f32) -> f32 {
        let y = race.place.y;
        let ahead = race.traffic.things.iter().filter(|thing| {
            thing.kind != Kind::Fuel && !thing.is_hit && Driver::takes(thing, lane) && thing.top() > y - CAR_LENGTH
        });
        ahead
            .map(|thing| {
                let space = thing.bottom() - y - CAR_LENGTH / 2.0 - 6.0;
                space.max(0.0) / ((speed - thing.speed) * PIXELS).max(8.0)
            })
            .fold(9.0, f32::min)
    }

    /// The worst lane between here and there, without the one that the car is in.
    fn way(race: &Race, from: i32, to: i32) -> f32 {
        let (mut lane, mut worst) = (from, f32::MAX);
        while lane != to {
            lane += (to - lane).signum();
            worst = worst.min(Driver::time(race, lane, race.speed));
        }
        worst
    }

    fn look(&mut self, race: &Race) -> Input {
        let Race { place, road, .. } = race;
        let shape = road.at(place.y);
        if let Motion::Skid { side, .. } = race.motion {
            return Input { gas: true, brake: false, steer: -side };
        }
        let here = ((place.x - shape.axis) / LANE).floor() as i32;
        self.wait -= STEP;
        if self.wait <= 0.0 {
            let fuel = race
                .traffic
                .things
                .iter()
                .filter(|thing| thing.kind == Kind::Fuel && thing.y > place.y - 5.0 && thing.y < place.y + 230.0)
                // Only one with nothing before it, or it would follow a slow car for the fuel in front.
                .find(|fuel| {
                    !race.traffic.things.iter().any(|thing| {
                        thing.kind != Kind::Fuel
                            && Driver::takes(thing, fuel.to)
                            && thing.y > place.y - 20.0
                            && thing.y < fuel.y
                    })
                })
                .map(|thing| thing.to);
            let worth = |lane: i32| {
                if !road.is_open(lane, place.y, place.y + 90.0) {
                    return -9.0;
                }
                if lane != here && Driver::way(race, here, lane) < 0.45 * (lane - here).abs() as f32 {
                    return -1.0;
                }
                let bonus = if fuel == Some(lane) && race.fuel < FULL - 8.0 { 6.0 } else { 0.0 };
                // How it would be at full speed, or it would be content behind a slow car.
                Driver::time(race, lane, 390.0).min(4.0) + bonus - 0.35 * (lane - here).abs() as f32
            };
            let best = (-3..3).max_by(|a, b| worth(*a).total_cmp(&worth(*b))).unwrap_or(0);
            if best != self.lane {
                self.lane = best;
                self.wait = 0.25;
            }
        }
        let away = road.at(place.y + 6.0).lane_x(self.lane as f32) - place.x;
        let time = Driver::time(race, here, race.speed).min(if self.lane == here {
            9.0
        } else {
            Driver::time(race, self.lane, race.speed) + 0.3
        });
        Input {
            gas: time > 0.9,
            brake: time < 0.65 && race.speed > 60.0,
            steer: if away.abs() < 2.0 { 0 } else { away.signum() as i32 },
        }
    }
}

/// Lets the driver race to the end, or to a number of stages.
fn drive(seed: u64, level: &'static Level, stages: usize) -> Race {
    let mut race = Race::new(seed, level);
    let mut driver = Driver::new();
    while race.phase != Phase::Over && race.stage < stages {
        let input = driver.look(&race);
        race.step(input);
    }
    race
}

/// Whether the player's car could get through everything on the road from behind the picture to far ahead, as it is
/// now. It moves aside by two pixels at most for each pixel forward, as a car that brakes can.
fn has_way(road: &Road, things: &[Thing], from: f32, length: i32) -> bool {
    const LEFT: usize = 60;
    const WIDTH: usize = 200;
    // The middle and the reach of each thing that is in the way.
    let boxes: Vec<(f32, f32, f32, f32)> = things
        .iter()
        .filter(|thing| thing.kind != Kind::Fuel)
        .map(|thing| {
            let (width, length) = (thing.kind.width() + CAR_WIDTH, thing.kind.length() + CAR_LENGTH);
            (thing.x(road), thing.y, width / 2.0, length / 2.0)
        })
        .collect();
    let mut can = [true; WIDTH];
    for step in 0..length {
        let y = from + step as f32;
        let shape = road.at(y);
        let (low, high) = (shape.left_edge() + CAR_WIDTH / 2.0 - 3.0, shape.right_edge() - CAR_WIDTH / 2.0 + 3.0);
        let before = can;
        for (index, place) in can.iter_mut().enumerate() {
            let x = (LEFT + index) as f32;
            let is_free = x >= low
                && x <= high
                && boxes
                    .iter()
                    .all(|(middle, along, width, length)| (along - y).abs() >= *length || (middle - x).abs() >= *width);
            *place = is_free && (index.saturating_sub(2)..(index + 3).min(WIDTH)).any(|next| before[next]);
        }
        if !can.contains(&true) {
            return false;
        }
    }
    true
}

#[test]
fn there_is_always_a_way_through() {
    for (level, levels) in LEVELS.iter().enumerate() {
        for seed in 0..6 {
            // It starts in every stage, and also far on, where the traffic is densest.
            for stage in (0..STAGES.len()).chain([30]) {
                let mut race = Race::new(seed * 100 + level as u64, levels);
                (race.stage, race.phase) = (stage, Phase::Running);
                race.stage_end = 1.0e6;
                let mut driver = Driver::new();
                for step in 0..6000 {
                    race.fuel = FULL;
                    let input = driver.look(&race);
                    race.step(input);
                    assert!(race.traffic.is_fair());
                    if step % 20 == 0 {
                        assert!(
                            has_way(&race.road, &race.traffic.things, race.place.y - 50.0, 420),
                            "{}, seed {seed}, stage {stage}, step {step}: {:#?}",
                            levels.name,
                            race.traffic.things
                        );
                    }
                }
            }
        }
    }
}

#[test]
fn a_blocked_road_would_be_noticed() {
    let road = Road::new(1);
    let mut things: Vec<Thing> = (-2..2).map(|lane| Thing::new(Kind::Car, 100.0, lane, 0.0)).collect();
    assert!(!has_way(&road, &things, 0.0, 300));
    things.remove(1);
    assert!(has_way(&road, &things, 0.0, 300));
}

#[test]
fn a_simple_driver_gets_through_all_stages_at_the_easiest_level() {
    for seed in 0..12 {
        let race = drive(seed, &LEVELS[0], STAGES.len() + 1);
        assert!(race.stage > STAGES.len(), "seed {seed} ends in {}", Stage::number(race.stage).name);
        assert!(race.score > 40_000, "{}", race.score);
    }
}

#[test]
fn every_race_ends_and_the_harder_levels_end_earlier() {
    let ends = LEVELS.each_ref().map(|level| {
        let stages: usize = (0..10).map(|seed| drive(seed, level, 200).stage).sum();
        assert!(stages < 1000, "{} never ends", level.name);
        stages
    });
    assert!(ends[0] > ends[1] && ends[1] > ends[2] && ends[2] >= 10, "{ends:?}");
}

#[test]
fn a_seed_and_the_same_keys_give_the_same_race() {
    let run = |seed| {
        let race = drive(seed, &LEVELS[1], 3);
        (race.score, race.metres(), race.time.to_bits(), race.place.x.to_bits())
    };
    assert_eq!(run(4), run(4));
    assert_ne!(run(4), run(5));
}

#[test]
fn random_input_breaks_no_rule() {
    for seed in 0..60 {
        let mut random = Random::new(seed);
        let mut race = Race::new(seed, &LEVELS[seed as usize % 3]);
        let mut input = Input::default();
        for step in 0..12_000 {
            if step % 9 == 0 {
                input = Input {
                    gas: random.chance(80),
                    brake: random.chance(10),
                    steer: if random.chance(50) { 0 } else { random.between(-1, 1) },
                };
            }
            let (metres, score) = (race.metres(), race.score);
            race.step(input);
            let shape = race.road.at(race.place.y);
            assert!((0.0..=450.0).contains(&race.speed) && (0.0..=FULL).contains(&race.fuel));
            assert!(race.place.x > shape.left_edge() - SHOULDER && race.place.x < shape.right_edge() + SHOULDER);
            assert!(race.metres() >= metres && race.score >= score);
            assert!((0.0..=1.0).contains(&race.progress()));
            assert!(race.traffic.things.len() < 30 && race.traffic.is_fair());
            race.events.clear();
            if race.phase == Phase::Over {
                break;
            }
        }
    }
}
