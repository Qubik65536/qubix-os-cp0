//! The road of a rally: where its middle is, where it goes, and what lies on it. It leads up the screen, and never turns
//! around, so left is always left. It comes from a number, so a stage is the same each time.

use arcade::Random;

/// A sample of the road for each few pixels.
pub const SPACING: f32 = 4.0;
/// How many samples are kept: the road in sight, some behind it, and enough ahead for the pace notes.
const KEPT: usize = 128;
/// How far a stage goes, and how far it is between two checkpoints.
pub const STAGE: f32 = 2400.0;
pub const CHECKPOINT: f32 = 800.0;
/// Where the sign begins to look ahead of the car, so that a bend that is nearly over gives way to the next one, and at how
/// many samples it looks.
const SIGN_FROM: f32 = 20.0;
const SIGN_STEPS: usize = 55;
/// A bend that turns less than this, in radians, needs no sign.
const LEAST_BEND: f32 = 0.22;
/// The last part of a stage goes back to straight.
const STRAIGHT: f32 = 340.0;
/// The road turns away from straight up by at most so much, in radians.
const STEEPEST: f32 = 0.82;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Surface {
    #[default]
    Tarmac,
    Wet,
    Gravel,
}

impl Surface {
    pub fn name(self) -> &'static str {
        ["Tarmac", "Wet", "Gravel"][self as usize]
    }

    /// The sideways pull that the tires can hold.
    pub fn grip(self) -> f32 {
        [240.0, 145.0, 125.0][self as usize]
    }

    pub fn top_speed(self) -> f32 {
        [112.0, 106.0, 96.0][self as usize]
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Sample {
    pub middle: f32,
    /// Where the road goes, in radians from straight up. To the right is more.
    pub angle: f32,
    /// Half of its width, measured across the road.
    pub half: f32,
    pub surface: Surface,
    /// The number of the corner that began last. A corner to the left has it below zero, and 0 is none.
    pub corner: i32,
}

pub struct Track {
    samples: [Sample; KEPT],
    /// How many samples there have been.
    count: u32,
    seed: u64,
    random: Random,
    /// What the road does now: the angle that it goes to, how quickly, and for how long.
    target: f32,
    bend: f32,
    left: u32,
    surface_left: u32,
}

/// The number of the stage at a distance, from 1.
pub fn stage_at(y: f32) -> u32 {
    (y.max(0.0) / STAGE) as u32 + 1
}

/// How hard a stage is, from 0 to nearly 1.
pub fn pressure(stage: u32) -> f32 {
    1.0 - 0.85f32.powi(stage.saturating_sub(1).min(60) as i32)
}

impl Track {
    pub fn new(seed: u64) -> Track {
        let mut track = Track {
            samples: [Sample::default(); KEPT],
            count: 0,
            seed,
            random: Random::new(seed),
            target: 0.0,
            bend: 0.0,
            left: 0,
            surface_left: 0,
        };
        track.reach(0.0);
        track
    }

    fn add(&mut self) {
        let y = self.count as f32 * SPACING;
        let stage = stage_at(y);
        let hard = pressure(stage);
        let mut sample = if self.count == 0 { Sample::default() } else { self.sample(self.count - 1) };
        let place = y % STAGE;
        if place == 0.0 {
            // Each stage begins the same way, whatever was before it.
            self.random = Random::new(self.seed.wrapping_mul(1009).wrapping_add(u64::from(stage)));
            (self.target, self.bend, self.left, self.surface_left) = (0.0, 0.01, 40, 60);
            sample.surface = Surface::Tarmac;
        }
        if self.left == 0 {
            // Mostly it turns to the other side now, so it comes back to where it was.
            let side =
                if self.target == 0.0 { [-1.0, 1.0][self.random.below(2) as usize] } else { -self.target.signum() };
            let side = if self.random.chance(18) { -side } else { side };
            let sharp = self.random.range(0.25, 0.55) + 0.3 * hard;
            self.target = (side * sharp).clamp(-STEEPEST, STEEPEST);
            // A change that needs no sign is no corner, and neither is one that the end of the stage straightens out.
            let turn = self.target - sample.angle;
            if turn.abs() >= LEAST_BEND && place <= STAGE - STRAIGHT {
                sample.corner = (sample.corner.abs() + 1) * turn.signum() as i32;
            }
            self.bend = self.random.range(0.006, 0.011) + 0.005 * hard;
            self.left = self.random.between(26, 60) as u32 - (14.0 * hard) as u32;
        }
        self.left -= 1;
        if self.surface_left == 0 {
            let is_slippery = sample.surface == Surface::Tarmac;
            sample.surface = match self.random.below(2) {
                _ if !is_slippery => Surface::Tarmac,
                0 => Surface::Wet,
                _ => Surface::Gravel,
            };
            let long = if is_slippery { 40.0 + 40.0 * hard } else { 110.0 - 60.0 * hard };
            self.surface_left = (long * self.random.range(0.7, 1.3)) as u32;
        }
        self.surface_left -= 1;
        let turn = self.bend * SPACING;
        // The next stage begins straight.
        let target = if place > STAGE - STRAIGHT { 0.0 } else { self.target };
        sample.angle += (target - sample.angle).clamp(-turn, turn);
        sample.middle += sample.angle.tan() * SPACING;
        sample.half = 39.0 - 8.0 * hard;
        self.samples[self.count as usize % KEPT] = sample;
        self.count += 1;
    }

    /// Makes the road up to some way behind and ahead of a distance.
    pub fn reach(&mut self, y: f32) {
        while (self.count as f32) * SPACING < y + 330.0 {
            self.add();
        }
    }

    fn sample(&self, number: u32) -> Sample {
        let oldest = self.count.saturating_sub(KEPT as u32);
        self.samples[number.clamp(oldest, self.count - 1) as usize % KEPT]
    }

    /// The road at a distance, between two samples.
    pub fn at(&self, y: f32) -> Sample {
        let place = y.max(0.0) / SPACING;
        let (first, second) = (self.sample(place as u32), self.sample(place as u32 + 1));
        let part = place.fract();
        Sample {
            middle: first.middle + (second.middle - first.middle) * part,
            angle: first.angle + (second.angle - first.angle) * part,
            ..first
        }
    }

    /// The next bend, for a sign: which way it goes, and how sharp it is from 1 to 3. 0 when it goes straight on. It is the
    /// nearest one, up to where the road turns back, also when a sharper one follows.
    pub fn next_bend(&self, y: f32) -> i32 {
        let first = self.at(y + SIGN_FROM).angle;
        // The angles between which the road has gone so far. The bend begins at one of them, and ends at the other one.
        let (mut lowest, mut highest) = (first, first);
        let mut side = 0;
        for step in 1..=SIGN_STEPS {
            let angle = self.at(y + SIGN_FROM + step as f32 * SPACING).angle;
            let (right, left) = (angle - lowest, highest - angle);
            // A bend to the right ends when the road turns to the left, and the other way around.
            if (side > 0 && left >= LEAST_BEND) || (side < 0 && right >= LEAST_BEND) {
                break;
            }
            if side == 0 {
                side = (right >= LEAST_BEND) as i32 - (left >= LEAST_BEND) as i32;
            }
            // Only the end of a bend moves on, and not its beginning.
            if side <= 0 {
                lowest = lowest.min(angle);
            }
            if side >= 0 {
                highest = highest.max(angle);
            }
        }
        let sharp = match highest - lowest {
            turn if turn < 0.55 => 1,
            turn if turn < 0.95 => 2,
            _ => 3,
        };
        sharp * side
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_stage_is_the_same_each_time_and_no_two_rallies_are() {
        let road = |seed| {
            let mut track = Track::new(seed);
            (0..1500)
                .map(|step| {
                    let y = step as f32 * SPACING;
                    track.reach(y);
                    track.at(y)
                })
                .collect::<Vec<Sample>>()
        };
        assert!(road(3) == road(3) && road(3) != road(4));
    }

    #[test]
    fn the_road_never_jumps_turns_too_sharply_or_gets_too_narrow() {
        for seed in 1..10 {
            let mut track = Track::new(seed);
            let mut last = track.at(0.0);
            let (mut wet, mut gravel, mut straight) = (0, 0, 0);
            for step in 1..12_000 {
                let y = step as f32 * SPACING;
                track.reach(y);
                let now = track.at(y);
                assert!(now.angle.abs() <= STEEPEST + 0.01 && (now.middle - last.middle).abs() < 4.6);
                assert!((now.angle - last.angle).abs() <= 0.017 * SPACING, "{y}");
                assert!((30.0..=39.0).contains(&now.half));
                assert!(y % STAGE != 0.0 || now.angle.abs() < 0.1);
                wet += (now.surface == Surface::Wet) as u32;
                gravel += (now.surface == Surface::Gravel) as u32;
                straight += (track.next_bend(y) == 0) as u32;
                last = now;
            }
            assert!(wet > 800 && gravel > 800 && wet + gravel < 9000, "{wet} {gravel}");
            assert!(straight < 7000, "{straight}");
        }
    }

    #[test]
    fn each_corner_has_a_number_and_the_side_to_which_the_road_turns() {
        for seed in 1..10 {
            let mut track = Track::new(seed);
            let mut last = track.at(0.0);
            assert_eq!(last.corner, 0);
            let mut from = 0.0;
            for step in 1..6000 {
                let y = step as f32 * SPACING;
                track.reach(y);
                let now = track.at(y);
                if now.corner != last.corner {
                    assert_eq!(now.corner.abs(), last.corner.abs() + 1);
                    from = last.angle;
                }
                // It turns only to its side, except where a stage goes back to straight.
                let is_straight = y % STAGE > STAGE - STRAIGHT || y % STAGE < 200.0;
                let turn = (now.angle - from) * now.corner.signum() as f32;
                assert!(is_straight || turn > -LEAST_BEND, "{seed} {y}: {turn}");
                last = now;
            }
            assert!(last.corner.abs() > 60, "{}", last.corner);
        }
    }

    #[test]
    fn a_sign_shows_the_side_of_the_nearest_bend_and_how_sharp_it_is() {
        for seed in 1..10 {
            let mut track = Track::new(seed);
            let mut counts = [0; 4];
            for step in 0..6000 {
                let y = step as f32 * SPACING;
                track.reach(y);
                let sign = track.next_bend(y);
                let angles: Vec<f32> =
                    (0..=SIGN_STEPS).map(|step| track.at(y + SIGN_FROM + step as f32 * SPACING).angle).collect();
                // The first place that is turned far enough from any before it says the side.
                let angles = &angles;
                let turns = |to: usize| (0..to).map(move |from| angles[to] - angles[from]);
                let mut enough = (1..angles.len()).flat_map(turns).filter(|turn| turn.abs() >= LEAST_BEND);
                let side = enough.next().map_or(0, |turn| turn.signum() as i32);
                assert_eq!(sign.signum(), side, "{seed} {y}");
                // No bend on that side is sharper than the sharpest one in sight.
                let most = (1..angles.len()).flat_map(turns).map(|turn| turn * side as f32).fold(0.0, f32::max);
                assert!(sign.abs() < 2 || most >= [0.55, 0.95][sign.unsigned_abs() as usize - 2], "{seed} {y}");
                counts[sign.unsigned_abs() as usize] += 1;
            }
            assert!(counts.iter().all(|count| *count > 100), "{counts:?}");
        }
    }

    #[test]
    fn a_sharper_bend_behind_the_next_one_does_not_take_its_sign() {
        // In Rally 6 a left bend of half a radian comes first here, and then a right one of more than one.
        let mut track = Track::new(6);
        let start = 6.0 * STAGE;
        track.reach(start + 160.0);
        for y in (76..=124).step_by(4) {
            assert_eq!(track.next_bend(start + y as f32), -1, "{y}");
        }
    }
}
