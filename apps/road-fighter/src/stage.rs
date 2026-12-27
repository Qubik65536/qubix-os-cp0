//! The stages of the road and the levels of difficulty, as numbers that you can change here.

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

#[derive(Debug)]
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
        bend: 0.28,
        lanes: (3, 5),
        grip: 1.0,
    },
];

impl Stage {
    /// The stage with a number. After the last one they begin again.
    pub fn number(index: usize) -> &'static Stage {
        &STAGES[index % STAGES.len()]
    }
}

/// How often all stages were driven before this one.
pub fn round(index: usize) -> usize {
    index / STAGES.len()
}

#[derive(Debug)]
pub struct Level {
    pub name: &'static str,
    /// In the file of the game.
    pub key: &'static str,
    pub best_key: &'static str,
    /// Fuel of 100 that a second takes, beside what the speed takes.
    pub thirst: f32,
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
        fuel_car: 17.0,
        checkpoint: 16.0,
        crash: 12.0,
        room: 0.8,
        worth: 200,
    },
];

#[cfg(test)]
mod tests {
    use super::{round, Stage, LEVELS, STAGES};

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
    fn the_stages_begin_again() {
        assert_eq!(Stage::number(STAGES.len()).name, STAGES[0].name);
        assert_eq!((round(0), round(5), round(6), round(13)), (0, 0, 1, 2));
    }
}
