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
        // The last part of a stage goes back to straight, as the next one begins so.
        let target = if place > STAGE - 340.0 { 0.0 } else { self.target };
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

    /// The next bend, for a sign: which way it goes, and how sharp it is from 1 to 3. 0 when it goes straight on.
    pub fn next_bend(&self, y: f32) -> i32 {
        let now = self.at(y + 60.0).angle;
        let change = (3..10).map(|step| self.at(y + 60.0 + step as f32 * 20.0).angle - now);
        let most = change.max_by(|a, b| a.abs().total_cmp(&b.abs())).unwrap_or(0.0);
        let sharp = match most.abs() {
            change if change < 0.22 => 0,
            change if change < 0.55 => 1,
            change if change < 0.95 => 2,
            _ => 3,
        };
        sharp * most.signum() as i32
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
    fn a_sign_shows_the_side_of_the_bend() {
        let mut track = Track::new(5);
        let mut signs = 0;
        for step in 0..3000 {
            let y = step as f32 * SPACING;
            track.reach(y);
            let sign = track.next_bend(y);
            if sign.abs() >= 2 {
                let now = track.at(y + 60.0).angle;
                let mut ahead = (3..10).map(|step| track.at(y + 60.0 + step as f32 * 20.0).angle - now);
                assert!(ahead.any(|change| change * sign.signum() as f32 >= 0.5));
                signs += 1;
            }
        }
        assert!(signs > 100);
    }
}
