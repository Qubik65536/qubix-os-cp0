//! The sounds of a battle, short and quiet.

use arcade::{Note, Wave};

use crate::battle::{What, FIRST_ENEMY};

const SHOT: [Note; 1] = [Note::new(Wave::Square, 520.0, 170.0, 70, 0.22)];
const FAR_SHOT: [Note; 1] = [Note::new(Wave::Square, 300.0, 120.0, 60, 0.12)];
const BRICK: [Note; 1] = [Note::new(Wave::Noise, 2600.0, 700.0, 70, 0.3)];
const STEEL: [Note; 1] = [Note::new(Wave::Triangle, 1500.0, 1300.0, 45, 0.22)];
const MEETING: [Note; 1] = [Note::new(Wave::Triangle, 900.0, 1800.0, 50, 0.2)];
const ARMOUR: [Note; 1] = [Note::new(Wave::Noise, 1400.0, 500.0, 120, 0.4)];
const EXPLOSION: [Note; 2] =
    [Note::new(Wave::Noise, 1800.0, 500.0, 90, 0.55), Note::new(Wave::Noise, 500.0, 120.0, 260, 0.45)];
const DOWN: [Note; 3] = [
    Note::new(Wave::Noise, 1500.0, 200.0, 220, 0.6),
    Note::new(Wave::Square, 330.0, 220.0, 130, 0.2),
    Note::new(Wave::Square, 220.0, 110.0, 220, 0.2),
];
const APPEARS: [Note; 2] =
    [Note::new(Wave::Triangle, 880.0, 880.0, 60, 0.3), Note::new(Wave::Triangle, 1320.0, 1320.0, 90, 0.3)];
const PICKUP: [Note; 3] = [
    Note::new(Wave::Triangle, 660.0, 660.0, 55, 0.4),
    Note::new(Wave::Triangle, 880.0, 880.0, 55, 0.4),
    Note::new(Wave::Triangle, 1320.0, 1320.0, 110, 0.4),
];
const WAVE: [Note; 2] =
    [Note::new(Wave::Square, 220.0, 220.0, 90, 0.16), Note::new(Wave::Square, 330.0, 330.0, 140, 0.16)];
const CLEARED: [Note; 4] = [
    Note::new(Wave::Triangle, 523.0, 523.0, 80, 0.4),
    Note::new(Wave::Triangle, 659.0, 659.0, 80, 0.4),
    Note::new(Wave::Triangle, 784.0, 784.0, 80, 0.4),
    Note::new(Wave::Triangle, 1047.0, 1047.0, 180, 0.4),
];
const OVER: [Note; 3] = [
    Note::new(Wave::Square, 392.0, 392.0, 140, 0.18),
    Note::new(Wave::Square, 311.0, 311.0, 140, 0.18),
    Note::new(Wave::Square, 262.0, 196.0, 360, 0.18),
];

/// The sound of an event. Most events have one.
pub fn of(what: What) -> &'static [Note] {
    match what {
        What::Shot { owner, .. } if (owner as usize) < FIRST_ENEMY => &SHOT,
        What::Shot { .. } => &FAR_SHOT,
        What::Brick => &BRICK,
        What::Steel | What::Shield => &STEEL,
        What::Meeting => &MEETING,
        What::Armour | What::BaseHit => &ARMOUR,
        What::Explosion { of_player: false } => &EXPLOSION,
        What::PlayerDown { .. } => &DOWN,
        What::PickupAppears => &APPEARS,
        What::Pickup { .. } => &PICKUP,
        What::WaveStarted => &WAVE,
        What::WaveCleared => &CLEARED,
        What::Over => &OVER,
        What::Explosion { of_player: true } | What::Return { .. } | What::Arrival => &[],
    }
}
