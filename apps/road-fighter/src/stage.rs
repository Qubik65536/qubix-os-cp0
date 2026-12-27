//! The stages of the road and the levels of difficulty, as numbers that you can change here. After the last stage the road
//! goes on without end, with stages that each race makes for itself.

use arcade::Random;

/// What the land beside the road looks like.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Land {
    City,
    Coast,
    Forest,
    Desert,
    Snow,
    Night,
}

/// What lies on the road and doesn't move.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Hazard {
    Oil,
    Rock,
    Works,
}

#[derive(Clone, Copy, Debug)]
pub struct Stage {
    pub name: &'static str,
    pub land: Land,
    /// In metres.
    pub length: f32,
    /// Pixels between two cars, as the player sees them, before the level of difficulty.
    pub spacing: f32,
    /// Of 100 cars, how many change lanes, and how many are trucks.
    pub weavers: u32,
    pub trucks: u32,
    /// Pixels of road between two hazards, and which ones there are.
    pub hazard_every: f32,
    pub hazards: &'static [Hazard],
    /// Pixels of road between two fuel cars.
    pub fuel_every: f32,
    /// How far the road moves aside at most, in pixels for each pixel of its length.
    pub bend: f32,
    /// The lanes, fewest and most.
    pub lanes: (i32, i32),
    /// How fast the car follows the wheel. 1 is a dry road.
    pub grip: f32,
}

pub const STAGES: [Stage; 6] = [
    Stage {
        name: "City",
        land: Land::City,
        length: 4000.0,
        spacing: 122.0,
        weavers: 5,
        trucks: 10,
        hazard_every: 2600.0,
        hazards: &[Hazard::Works],
        fuel_every: 1800.0,
        bend: 0.13,
        lanes: (4, 5),
        grip: 1.0,
    },
    Stage {
        name: "Coast",
        land: Land::Coast,
        length: 4500.0,
        spacing: 110.0,
        weavers: 15,
        trucks: 8,
        hazard_every: 2000.0,
        hazards: &[Hazard::Oil, Hazard::Works],
        fuel_every: 1800.0,
        bend: 0.2,
        lanes: (3, 4),
        grip: 1.0,
    },
    Stage {
        name: "Forest",
        land: Land::Forest,
        length: 5000.0,
        spacing: 102.0,
        weavers: 18,
        trucks: 20,
        hazard_every: 1500.0,
        hazards: &[Hazard::Rock, Hazard::Oil],
        fuel_every: 1800.0,
        bend: 0.24,
        lanes: (3, 4),
        grip: 1.0,
    },
    Stage {
        name: "Desert",
        land: Land::Desert,
        length: 5500.0,
        spacing: 94.0,
        weavers: 30,
        trucks: 14,
        hazard_every: 1200.0,
        hazards: &[Hazard::Rock, Hazard::Oil],
        fuel_every: 1800.0,
        bend: 0.27,
        lanes: (3, 5),
        grip: 0.9,
    },
    Stage {
        name: "Snow",
        land: Land::Snow,
        length: 5500.0,
        spacing: 94.0,
        weavers: 26,
        trucks: 20,
        hazard_every: 1100.0,
        hazards: &[Hazard::Oil, Hazard::Rock, Hazard::Works],
        fuel_every: 1800.0,
        bend: 0.24,
        lanes: (3, 4),
        grip: 0.5,
    },
    Stage {
        name: "Night",
        land: Land::Night,
        length: 6000.0,
        spacing: 84.0,
        weavers: 34,
        trucks: 18,
        hazard_every: 1000.0,
        hazards: &[Hazard::Works, Hazard::Oil],
        fuel_every: 1800.0,
        bend: 0.28,
        lanes: (3, 5),
        grip: 1.0,
    },
];

/// The stages get harder for so many rounds. From then on they only differ, so that the road stays one that a good driver
/// can go on for ever.
const HARDER_ROUNDS: f32 = 5.0;
/// What they grow to: the space between two cars, the cars that change lanes, the road between two hazards, and the bends.
/// The car can still follow the last one at its highest speed.
const LEAST_SPACING: f32 = 80.0;
const MOST_WEAVERS: f32 = 38.0;
const LEAST_HAZARD_EVERY: f32 = 900.0;
pub const MOST_BEND: f32 = 0.29;
/// The car gets thirstier and the dense traffic takes time, so the fuel cars come closer together.
const LEAST_FUEL_EVERY: f32 = 900.0;
/// What can lie on the road of a later stage.
const MIXES: [&[Hazard]; 5] = [
    &[Hazard::Oil, Hazard::Rock],
    &[Hazard::Oil, Hazard::Works],
    &[Hazard::Rock, Hazard::Works],
    &[Hazard::Oil, Hazard::Rock, Hazard::Works],
    &[Hazard::Rock, Hazard::Oil, Hazard::Oil],
];

/// How many rounds of six stages there were before this one.
pub fn round(index: usize) -> usize {
    index / STAGES.len()
}

/// The stages of one race. The first six are those above. Each round after them goes through the same lands in an order
/// of its own, and each stage has a length, bends, lanes and traffic of its own. They come from the seed alone, so a stage
/// is the same whenever somebody asks for it.
#[derive(Clone, Copy, Debug)]
pub struct Stages {
    seed: u64,
}

impl Stages {
    pub fn new(seed: u64) -> Stages {
        Stages { seed }
    }

    fn shuffled(self, round: usize) -> [usize; STAGES.len()] {
        let mut order = std::array::from_fn(|index| index);
        if round > 0 {
            let mut random = Random::new(self.seed.wrapping_add(2 * round as u64));
            for index in (1..order.len()).rev() {
                order.swap(index, random.below(index as u32 + 1) as usize);
            }
        }
        order
    }

    /// Which of the six a stage takes its land from. No land comes twice in a row.
    fn origin(self, index: usize) -> &'static Stage {
        let round = round(index);
        let mut order = self.shuffled(round);
        if round > 0 && order[0] == self.shuffled(round - 1)[STAGES.len() - 1] {
            order.swap(0, 1);
        }
        &STAGES[order[index % STAGES.len()]]
    }

    /// The stage with a number, from 0 on.
    pub fn number(self, index: usize) -> Stage {
        let stage = *self.origin(index);
        let round = round(index);
        if round == 0 {
            return stage;
        }
        let mut random = Random::new(self.seed.wrapping_add((index as u64).wrapping_mul(2).wrapping_add(1)));
        let part = (round as f32 / HARDER_ROUNDS).min(1.0);
        let grown = |from: f32, to: f32| from + (to - from) * part;
        Stage {
            length: (stage.length * random.range(0.85, 1.2) / 100.0).round() * 100.0,
            spacing: (grown(stage.spacing, LEAST_SPACING) * random.range(0.95, 1.1)).max(LEAST_SPACING),
            weavers: (grown(stage.weavers as f32, MOST_WEAVERS) * random.range(0.7, 1.0)) as u32,
            trucks: random.between(8, 24) as u32,
            hazard_every: (grown(stage.hazard_every, LEAST_HAZARD_EVERY) * random.range(0.9, 1.2))
                .max(LEAST_HAZARD_EVERY),
            hazards: MIXES[random.below(MIXES.len() as u32) as usize],
            fuel_every: grown(stage.fuel_every, LEAST_FUEL_EVERY),
            bend: grown(stage.bend, MOST_BEND) * random.range(0.8, 1.0),
            lanes: [(3, 4), (3, 5), (4, 5)][random.below(3) as usize],
            ..stage
        }
    }
}

#[derive(Debug)]
pub struct Level {
    pub name: &'static str,
    /// In the file of the game.
    pub key: &'static str,
    pub best_key: &'static str,
    /// Fuel of 100 that a second takes, beside what the speed takes.
    pub thirst: f32,
    /// It grows with each round, but no higher than this: a driver who catches the fuel cars must be able to go on.
    pub most_thirst: f32,
    /// What a fuel car gives, a checkpoint gives, and a crash takes.
    pub fuel_car: f32,
    pub checkpoint: f32,
    pub crash: f32,
    /// Makes the spaces between cars and between hazards longer.
    pub room: f32,
    /// Makes the score larger, in percent.
    pub worth: u32,
}

pub const LEVELS: [Level; 3] = [
    Level {
        name: "Easy",
        key: "easy",
        best_key: "best-easy",
        thirst: 0.72,
        most_thirst: 1.5,
        fuel_car: 22.0,
        checkpoint: 30.0,
        crash: 6.0,
        room: 1.4,
        worth: 100,
    },
    Level {
        name: "Normal",
        key: "normal",
        best_key: "best-normal",
        thirst: 0.95,
        most_thirst: 1.15,
        fuel_car: 18.0,
        checkpoint: 22.0,
        crash: 9.0,
        room: 1.0,
        worth: 150,
    },
    Level {
        name: "Hard",
        key: "hard",
        best_key: "best-hard",
        thirst: 1.1,
        most_thirst: 1.1,
        fuel_car: 17.0,
        checkpoint: 16.0,
        crash: 12.0,
        room: 0.8,
        worth: 200,
    },
];

#[cfg(test)]
mod tests {
    use super::{round, Stages, LEAST_HAZARD_EVERY, LEAST_SPACING, LEVELS, MOST_BEND, STAGES};

    #[test]
    fn each_stage_and_level_is_harder_than_the_one_before() {
        for pair in STAGES.windows(2) {
            assert!(pair[1].spacing <= pair[0].spacing && pair[1].hazard_every <= pair[0].hazard_every);
            assert!(pair[1].length >= pair[0].length);
        }
        for pair in LEVELS.windows(2) {
            assert!(pair[1].thirst > pair[0].thirst && pair[1].fuel_car < pair[0].fuel_car);
            assert!(pair[1].room < pair[0].room && pair[1].crash > pair[0].crash);
        }
        assert!(STAGES.iter().all(|stage| stage.lanes.0 >= 3 && stage.lanes.1 <= 5 && !stage.hazards.is_empty()));
    }

    #[test]
    fn the_road_goes_on_after_the_last_stage_and_is_never_the_same_six_again() {
        assert_eq!((round(0), round(5), round(6), round(13)), (0, 0, 1, 2));
        for seed in 0..40 {
            let stages = Stages::new(seed);
            for (index, stage) in STAGES.iter().enumerate() {
                assert_eq!(format!("{stage:?}"), format!("{:?}", stages.number(index)));
            }
            for index in 0..600 {
                let (stage, next) = (stages.number(index), stages.number(index + 1));
                assert_ne!(stage.land, next.land, "seed {seed}, stage {index}");
                assert_eq!(format!("{stage:?}"), format!("{:?}", stages.number(index)), "it is the same each time");
                assert!((3000.0..=7500.0).contains(&stage.length) && stage.bend <= MOST_BEND);
                assert!(stage.spacing >= LEAST_SPACING && stage.hazard_every >= LEAST_HAZARD_EVERY);
                assert!(stage.weavers + stage.trucks <= 70 && stage.lanes.0 >= 3 && stage.lanes.1 <= 5);
            }
            // Each round has all lands, and two rounds differ.
            for round in 0..50 {
                let lands = |round: usize| (0..6).map(|at| stages.number(round * 6 + at).land).collect::<Vec<_>>();
                assert!(STAGES.iter().all(|stage| lands(round).contains(&stage.land)));
            }
            let lengths = |round: usize| (0..6).map(|at| stages.number(round * 6 + at).length).collect::<Vec<_>>();
            assert_ne!(lengths(7), lengths(8));
        }
        assert_ne!(format!("{:?}", Stages::new(1).number(9)), format!("{:?}", Stages::new(2).number(9)));
        assert!(Stages::new(1).number(usize::MAX).lanes.0 >= 3);
    }

    #[test]
    fn later_rounds_are_harder_up_to_a_limit() {
        let mean = |round: usize, of: fn(&super::Stage) -> f32| {
            let sum: f32 =
                (0..300u64).flat_map(|seed| (0..6).map(move |at| of(&Stages::new(seed).number(round * 6 + at)))).sum();
            sum / 1800.0
        };
        for of in [(|stage| stage.spacing) as fn(&super::Stage) -> f32, |stage| stage.hazard_every] {
            assert!(mean(1, of) > mean(3, of) && mean(3, of) > mean(5, of));
            assert!((mean(5, of) / mean(90, of) - 1.0).abs() < 0.02);
        }
        assert!(mean(1, |stage| stage.weavers as f32) < mean(5, |stage| stage.weavers as f32));
    }
}
