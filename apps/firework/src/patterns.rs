//! What a shell bursts into: ten patterns for the keys 1 to 0, and the digits of a year for a finale. A pattern only
//! adds particles, and their later stages come from here too.

use std::f32::consts::{PI, TAU};

use arcade::Random;

use crate::particles::{Look, Particle, Pool, Then, STEP};

/// The colours that a shell may have are the first ones of a palette. After them come three with a job, and then the
/// two colours of Qubix: the slate blue with a step that shines like a star, and both as they are in the heat of a burst.
pub const SHELL_TONES: u8 = 6;
pub const GOLD: u8 = 6;
pub const WHITE: u8 = 7;
pub const EMBER: u8 = 8;
pub const BLUE: u8 = 9;
pub const LIGHT_BLUE: u8 = 10;
pub const HOT_BLUE: u8 = 11;
pub const ORANGE: u8 = 12;
pub const HOT_ORANGE: u8 = 13;
pub const TONES: usize = 14;

/// How strong a trail of another colour is at least, so that both colours show.
const LEAST_TRAIL: f32 = 0.6;
/// More flashes at once than these are left out.
const MAX_FLASHES: usize = 32;
/// A flash is over after so many seconds.
pub const FLASH_SECONDS: f32 = 0.55;

/// The colours of one shell.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Colours {
    pub first: u8,
    pub second: u8,
    /// All its stars leave a trail of this colour, in place of their own.
    pub trail: Option<u8>,
}

impl Colours {
    /// The same shell with the other colour first.
    pub fn swapped(self) -> Colours {
        Colours { first: self.second, second: self.first, ..self }
    }

    /// Whether it has the two colours of Qubix and no other.
    pub fn is_qubix(self) -> bool {
        self.first >= BLUE
    }

    /// The colour of its rocket. One with the colours of Qubix shows on the way up what comes.
    pub fn rocket(self) -> u8 {
        if self.is_qubix() {
            self.first
        } else {
            EMBER
        }
    }
}

/// The colour of the trail of a star.
pub fn trail_of(tone: u8) -> u8 {
    match tone {
        LIGHT_BLUE | HOT_BLUE => BLUE,
        HOT_ORANGE => ORANGE,
        _ => tone,
    }
}

/// The colour of a star in the heat of its burst, and of the short sparks at its end. The colours of Qubix stay what they
/// are, and all others are white then.
pub fn heat_of(tone: u8) -> u8 {
    match tone {
        BLUE | LIGHT_BLUE | HOT_BLUE => HOT_BLUE,
        ORANGE | HOT_ORANGE => HOT_ORANGE,
        _ => WHITE,
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Pattern {
    Peony,
    Chrysanthemum,
    Willow,
    Ring,
    Palm,
    Crossette,
    Crackle,
    Strobe,
    Heart,
    TwoStages,
    /// The digits of a year. No key has it.
    Year(u16),
}

impl Pattern {
    /// In the order of the keys 1 to 9 and 0.
    pub const ALL: [Pattern; 10] = [
        Pattern::Peony,
        Pattern::Chrysanthemum,
        Pattern::Willow,
        Pattern::Ring,
        Pattern::Palm,
        Pattern::Crossette,
        Pattern::Crackle,
        Pattern::Strobe,
        Pattern::Heart,
        Pattern::TwoStages,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Pattern::Peony => "Peony",
            Pattern::Chrysanthemum => "Chrysanthemum",
            Pattern::Willow => "Willow",
            Pattern::Ring => "Ring",
            Pattern::Palm => "Palm",
            Pattern::Crossette => "Crossette",
            Pattern::Crackle => "Crackle",
            Pattern::Strobe => "Strobe",
            Pattern::Heart => "Heart",
            Pattern::TwoStages => "Two Stages",
            Pattern::Year(_) => "Year",
        }
    }
}

/// The light of a burst, which lights the sky, the city and the water for a moment.
#[derive(Clone, Copy, Debug)]
pub struct Flash {
    pub x: f32,
    pub y: f32,
    pub age: f32,
    pub tone: u8,
    pub power: f32,
}

/// What a step did besides moving things: flashes to draw, and what there is to hear.
pub struct Effects {
    pub flashes: Vec<Flash>,
    pub launches: u32,
    pub bursts: u32,
    pub crackles: u32,
}

impl Effects {
    pub fn new() -> Effects {
        Effects { flashes: Vec::with_capacity(MAX_FLASHES), launches: 0, bursts: 0, crackles: 0 }
    }

    fn burst(&mut self, x: f32, y: f32, tone: u8, power: f32) {
        self.bursts += 1;
        if self.flashes.len() < MAX_FLASHES {
            self.flashes.push(Flash { x, y, age: 0.0, tone, power });
        }
    }

    pub fn step(&mut self) {
        self.flashes.retain_mut(|flash| {
            flash.age += STEP;
            flash.age < FLASH_SECONDS
        });
    }
}

/// How the stars of a pattern fly, before each gets its direction.
struct Flight {
    /// How far they get, in pixels.
    reach: f32,
    /// How strongly the air stops them. More of it opens the burst faster.
    drag: f32,
    gravity: f32,
    /// The shortest and the longest life, in seconds.
    life: (f32, f32),
}

impl Flight {
    /// A star that flies in a direction, where a length of 1 gets it as far as `reach`.
    fn star(&self, random: &mut Random, (x, y): (f32, f32), (dx, dy): (f32, f32), tone: u8) -> Particle {
        let speed = self.reach * self.drag;
        Particle {
            keep: (-self.drag * STEP).exp(),
            gravity: self.gravity,
            phase: random.unit(),
            ..Particle::new(x, y, dx * speed, dy * speed, random.range(self.life.0, self.life.1), tone)
        }
    }
}

/// Directions spread evenly over a ball, as seen from the side: the way a round shell opens. `each` gets the
/// direction, and how near the star is, from 0 to 1.
fn ball(random: &mut Random, count: u32, mut each: impl FnMut(&mut Random, (f32, f32), f32)) {
    let (start, tilt) = (random.range(0.0, TAU), random.range(0.0, PI));
    let (sine, cosine) = tilt.sin_cos();
    // The golden angle leaves no gaps and no rows.
    let golden = PI * (3.0 - 5.0f32.sqrt());
    for number in 0..count {
        let height = 1.0 - (2 * number + 1) as f32 / count as f32;
        let around = (1.0 - height * height).sqrt();
        let (z, x) = (start + golden * number as f32).sin_cos();
        let (x, z) = (x * around, z * around);
        let push = random.range(0.93, 1.05);
        each(random, (x * push, (height * cosine - z * sine) * push), (height * sine + z * cosine) * 0.5 + 0.5);
    }
}

/// The digits as 5 by 7 dots, a row in each number.
pub const DIGITS: [[u8; 7]; 10] = [
    [0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
    [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
    [0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111],
    [0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110],
    [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
    [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
    [0b01110, 0b10000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110],
    [0b11111, 0b00001, 0b00010, 0b00100, 0b00100, 0b01000, 0b01000],
    [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
    [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110],
];

/// A shell bursts at a place.
pub fn burst(
    pool: &mut Pool,
    random: &mut Random,
    effects: &mut Effects,
    pattern: Pattern,
    at: (f32, f32),
    colours: Colours,
) {
    let (x, y) = at;
    let (tone, later) = (colours.first, colours.second);
    // Some patterns are gold or white in every palette, but not when the shell has the colours of Qubix.
    let (gold, white) = if colours.is_qubix() { (later, later) } else { (GOLD, WHITE) };
    let before = pool.len();
    let size = random.range(0.9, 1.12);
    let mut power = 1.0;
    let mut flash_tone = tone;
    match pattern {
        Pattern::Peony => {
            let flight = Flight { reach: 40.0 * size, drag: 3.0, gravity: 15.0, life: (1.2, 1.7) };
            ball(random, 120, |random, direction, near| {
                let star = flight.star(random, at, direction, tone);
                pool.add(Particle { later, turn: 0.45, bright: 0.75 + 0.5 * near, trail: 0.3, ..star });
            });
            let core = Flight { reach: 15.0 * size, life: (0.9, 1.2), ..flight };
            ball(random, 26, |random, direction, _| pool.add(core.star(random, at, direction, later)));
        }
        Pattern::Chrysanthemum => {
            let flight = Flight { reach: 50.0 * size, drag: 2.1, gravity: 13.0, life: (1.7, 2.3) };
            ball(random, 84, |random, direction, near| {
                let star = flight.star(random, at, direction, tone);
                let trail = 0.55 + 0.35 * near;
                pool.add(Particle { later, turn: 0.72, trail, look: Look::Glitter, ..star });
            });
        }
        Pattern::Willow => {
            let flight = Flight { reach: 38.0 * size, drag: 2.2, gravity: 40.0, life: (3.0, 4.2) };
            ball(random, 62, |random, direction, near| {
                let star = flight.star(random, at, (direction.0, direction.1 * 0.8 - 0.25), gold);
                let trail = 0.75 + 0.25 * near;
                let later = if colours.is_qubix() { tone } else { gold };
                pool.add(Particle { later, turn: 0.4, bright: 1.0, trail, look: Look::Glitter, ..star });
            });
            (power, flash_tone) = (0.8, gold);
        }
        Pattern::Ring => {
            let flight = Flight { reach: 44.0 * size, drag: 2.8, gravity: 12.0, life: (1.4, 1.7) };
            // A circle that is seen from the side, and turned a little.
            let (flat, turn) = (random.range(0.28, 0.5), random.range(-0.6, 0.6));
            let (sine, cosine) = turn.sin_cos();
            for number in 0..56 {
                let (up, along) = (TAU * number as f32 / 56.0).sin_cos();
                let direction = (along * cosine - up * flat * sine, along * sine + up * flat * cosine);
                let star = flight.star(random, at, direction, tone);
                pool.add(Particle { bright: 1.3, trail: 0.3, ..star });
            }
            let core = Flight { reach: 17.0 * size, ..flight };
            ball(random, 44, |random, direction, _| {
                pool.add(Particle { trail: 0.2, ..core.star(random, at, direction, later) });
            });
        }
        Pattern::Palm => {
            let flight = Flight { reach: 52.0 * size, drag: 1.9, gravity: 36.0, life: (1.7, 2.1) };
            let start = random.range(-0.15, 0.15);
            for arm in 0..9 {
                // The leaves reach up and to the sides, and leave room for the trunk.
                let angle = start - PI / 2.0 + (arm as f32 - 4.0) * 0.52;
                let push = random.range(0.85, 1.05);
                for leaf in 0..5 {
                    let near = 1.0 - leaf as f32 * 0.075;
                    let wide = angle + (leaf as f32 - 2.0) * 0.028;
                    let direction = (wide.cos() * push * near, wide.sin() * push * near);
                    let star = flight.star(random, at, direction, if leaf == 0 { tone } else { gold });
                    pool.add(Particle { trail: 0.95, bright: if leaf == 0 { 1.5 } else { 0.9 }, ..star });
                }
            }
            flash_tone = gold;
        }
        Pattern::Crossette => {
            let flight = Flight { reach: 46.0 * size, drag: 1.7, gravity: 14.0, life: (0.8, 0.9) };
            let start = random.range(0.0, TAU);
            for number in 0..13 {
                // Eight stars go far, and five stay inside.
                let (around, reach) = if number < 8 { (number as f32 / 8.0, 1.0) } else { (number as f32 / 5.0, 0.42) };
                let (up, along) = (start + TAU * around).sin_cos();
                let star = flight.star(random, at, (along * reach, up * reach), tone);
                pool.add(Particle { later, bright: 1.5, trail: 0.85, then: Then::Cross, ..star });
            }
            power = 0.7;
        }
        Pattern::Crackle => {
            let flight = Flight { reach: 40.0 * size, drag: 2.6, gravity: 16.0, life: (0.8, 2.0) };
            ball(random, 96, |random, direction, _| {
                let star = flight.star(random, at, direction, gold);
                // In the colours of Qubix it breaks into sparks of the other one.
                let later = if colours.is_qubix() { tone } else { gold };
                pool.add(Particle { later, turn: 0.9, bright: 0.7, trail: 0.35, then: Then::Crackle, ..star });
            });
            power = 0.7;
        }
        Pattern::Strobe => {
            let flight = Flight { reach: 44.0 * size, drag: 2.8, gravity: 9.0, life: (2.4, 3.6) };
            ball(random, 104, |random, direction, _| {
                let star = flight.star(random, at, direction, white);
                pool.add(Particle { look: Look::Strobe, ..star });
            });
            let shell = Flight { reach: 28.0 * size, life: (0.7, 0.9), ..flight };
            ball(random, 40, |random, direction, _| pool.add(shell.star(random, at, direction, tone)));
        }
        Pattern::Heart => {
            let flight = Flight { reach: 2.4 * size, drag: 3.4, gravity: 7.0, life: (1.9, 2.2) };
            for number in 0..60 {
                let (sine, cosine) = (TAU * number as f32 / 60.0).sin_cos();
                let twice = 2.0 * cosine * cosine - 1.0;
                let thrice = 4.0 * cosine * cosine * cosine - 3.0 * cosine;
                let four = 2.0 * twice * twice - 1.0;
                let direction = (16.0 * sine * sine * sine, 5.0 * twice + 2.0 * thrice + four - 13.0 * cosine);
                let star = flight.star(random, at, direction, tone);
                pool.add(Particle { bright: 1.5, trail: 0.3, look: Look::Glitter, ..star });
            }
        }
        Pattern::TwoStages => {
            let flight = Flight { reach: 50.0 * size, drag: 2.7, gravity: 12.0, life: (1.7, 2.0) };
            ball(random, 84, |random, direction, near| {
                let star = flight.star(random, at, direction, tone);
                pool.add(Particle { bright: 0.8 + 0.5 * near, trail: 0.45, ..star });
            });
            // It waits in the middle until the first stage is open.
            let core = Particle { gravity: 6.0, ..Particle::new(x, y, 0.0, 0.0, 0.7, later) };
            pool.add(Particle { look: Look::Hidden, then: Then::Ball, ..core });
        }
        Pattern::Year(year) => {
            // In pixels, from the middle of the four digits.
            const DOT: f32 = 5.0;
            let flight = Flight { reach: 1.0, drag: 4.0, gravity: 4.0, life: (3.9, 4.4) };
            for digit in 0..4u32 {
                let rows = DIGITS[(year as usize / 10usize.pow(3 - digit)) % 10];
                for (row, bits) in rows.into_iter().enumerate() {
                    for column in (0..5u32).filter(|column| bits >> (4 - column) & 1 == 1) {
                        let left = (digit * 6 + column) as f32 - 11.0;
                        let direction = (left * DOT, (row as f32 - 3.0) * DOT);
                        let star = flight.star(random, at, direction, if digit % 2 == 0 { tone } else { later });
                        pool.add(Particle { bright: 1.7, trail: 0.1, ..star });
                    }
                }
            }
            power = 1.6;
        }
    }
    if let Some(trail) = colours.trail {
        for star in pool.iter_mut().skip(before) {
            star.trail_tone = Some(trail);
            star.trail = star.trail.max(LEAST_TRAIL);
        }
    }
    effects.burst(x, y, flash_tone, power);
}

/// The second stage of a particle that came to its end.
fn next_stage(pool: &mut Pool, random: &mut Random, effects: &mut Effects, last: Particle) {
    let at = (last.x, last.y);
    match last.then {
        Then::Nothing => {}
        Then::Cross => {
            let spark = heat_of(last.later);
            let flight = Flight { reach: 15.0, drag: 3.2, gravity: 14.0, life: (0.7, 0.95) };
            // The cross stands in the direction of the flight, as the shell is made.
            let angle = last.vy.atan2(last.vx) + PI / 4.0;
            for arm in 0..4 {
                let (sine, cosine) = (angle + arm as f32 * PI / 2.0).sin_cos();
                let star = flight.star(random, at, (cosine, sine), last.later);
                pool.add(Particle { bright: 1.3, trail: 0.8, trail_tone: last.trail_tone, ..star });
            }
            pool.add(Particle { bright: 1.8, ..Particle::new(last.x, last.y, 0.0, 0.0, 0.08, spark) });
            effects.crackles += 1;
        }
        Then::Crackle => {
            let spark = heat_of(last.later);
            let flight = Flight { reach: 7.0, drag: 6.0, gravity: 10.0, life: (0.12, 0.35) };
            for _ in 0..4 {
                let (sine, cosine) = random.range(0.0, TAU).sin_cos();
                let push = random.range(0.4, 1.0);
                pool.add(flight.star(random, at, (cosine * push, sine * push), spark));
            }
            pool.add(Particle { bright: 1.9, ..Particle::new(last.x, last.y, 0.0, 0.0, 0.07, spark) });
            effects.crackles += 1;
        }
        Then::Ball => {
            let flight = Flight { reach: 31.0, drag: 3.0, gravity: 14.0, life: (1.1, 1.5) };
            ball(random, 76, |random, direction, near| {
                let star = flight.star(random, at, direction, last.tone);
                let trail = if last.trail_tone.is_some() { LEAST_TRAIL } else { 0.35 };
                let star = Particle { trail, trail_tone: last.trail_tone, ..star };
                pool.add(Particle { bright: 0.95 + 0.4 * near, look: Look::Glitter, ..star });
            });
            effects.burst(last.x, last.y, last.tone, 0.9);
        }
    }
}

/// Moves all particles by one step, with the stages that begin in it.
pub fn step(pool: &mut Pool, random: &mut Random, effects: &mut Effects) {
    pool.step(|pool, last| {
        // What fell into the water is out.
        if last.age >= last.life {
            next_stage(pool, random, effects, last);
        }
    });
    effects.step();
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::particles::MAX_PARTICLES;

    fn colours(first: u8, second: u8) -> Colours {
        Colours { first, second, trail: None }
    }

    /// The particles of a pattern at each step until the last one is out, and what it did.
    fn play(pattern: Pattern) -> (Vec<usize>, Effects) {
        let (mut pool, mut random, mut effects) = (Pool::new(), Random::new(5), Effects::new());
        burst(&mut pool, &mut random, &mut effects, pattern, (160.0, 50.0), colours(0, 3));
        let mut counts = vec![pool.len()];
        while !pool.is_empty() {
            step(&mut pool, &mut random, &mut effects);
            assert!(pool.iter().all(|star| (star.tone_now() as usize) < TONES && star.light().is_finite()));
            counts.push(pool.len());
            assert!(counts.len() < 600, "{pattern:?} never ends");
        }
        (counts, effects)
    }

    #[test]
    fn every_pattern_makes_particles_and_ends() {
        for pattern in Pattern::ALL.into_iter().chain([Pattern::Year(2027)]) {
            let (counts, effects) = play(pattern);
            let seconds = counts.len() as f32 * STEP;
            assert!(counts[0] > 10 && counts[0] < 200, "{pattern:?} starts with {}", counts[0]);
            assert!((0.8..5.0).contains(&seconds), "{pattern:?} takes {seconds} s");
            assert!(effects.bursts >= 1);
        }
    }

    #[test]
    fn the_patterns_with_stages_burst_again() {
        for pattern in [Pattern::Crossette, Pattern::Crackle, Pattern::TwoStages] {
            let (counts, _) = play(pattern);
            assert!(counts.windows(2).any(|pair| pair[1] > pair[0]), "{pattern:?} has one stage only");
        }
        assert_eq!(play(Pattern::TwoStages).1.bursts, 2);
        assert_eq!(play(Pattern::Crossette).1.crackles, 13);
        assert_eq!(play(Pattern::Crackle).1.crackles, 96);
    }

    #[test]
    fn a_shell_in_the_two_colours_has_no_other_one() {
        for pattern in Pattern::ALL.into_iter().chain([Pattern::Year(2027)]) {
            for (first, second, trail) in
                [(LIGHT_BLUE, LIGHT_BLUE, None), (ORANGE, LIGHT_BLUE, None), (LIGHT_BLUE, LIGHT_BLUE, Some(ORANGE))]
            {
                let (mut pool, mut random, mut effects) = (Pool::new(), Random::new(5), Effects::new());
                burst(&mut pool, &mut random, &mut effects, pattern, (160.0, 50.0), Colours { first, second, trail });
                while !pool.is_empty() {
                    for star in pool.iter() {
                        // Neither the heat of the burst nor a spark is white.
                        let tones = [star.tone, star.later, heat_of(star.tone_now()), trail_of(star.tone_now())];
                        assert!(tones.iter().all(|tone| *tone >= BLUE), "{pattern:?} {tones:?}");
                        let is_spark = [HOT_BLUE, HOT_ORANGE].contains(&star.tone);
                        assert!(is_spark || star.trail_tone == trail);
                        assert!(trail.is_none() || is_spark || star.trail >= LEAST_TRAIL);
                    }
                    step(&mut pool, &mut random, &mut effects);
                }
                assert!(effects.flashes.iter().all(|flash| flash.tone >= BLUE));
            }
        }
    }

    #[test]
    fn a_willow_hangs_and_falls_below_all_others() {
        let lowest = |pattern| {
            let (mut pool, mut random, mut effects) = (Pool::new(), Random::new(5), Effects::new());
            burst(&mut pool, &mut random, &mut effects, pattern, (160.0, 40.0), colours(0, 1));
            let mut lowest = 0.0f32;
            while !pool.is_empty() {
                step(&mut pool, &mut random, &mut effects);
                lowest = pool.iter().fold(lowest, |lowest, star| lowest.max(star.y));
            }
            lowest
        };
        let willow = lowest(Pattern::Willow);
        assert!(Pattern::ALL.into_iter().all(|pattern| lowest(pattern) <= willow));
    }

    #[test]
    fn a_heart_and_a_year_stand_upright() {
        let shape = |pattern| {
            let (mut pool, mut random, mut effects) = (Pool::new(), Random::new(5), Effects::new());
            burst(&mut pool, &mut random, &mut effects, pattern, (160.0, 60.0), colours(0, 1));
            for _ in 0..60 {
                step(&mut pool, &mut random, &mut effects);
            }
            pool
        };
        // The point of the heart is below its middle, and its two halves are wide above.
        let heart = shape(Pattern::Heart);
        let lowest = heart.iter().max_by(|a, b| a.y.total_cmp(&b.y)).unwrap();
        assert!((lowest.x - 160.0).abs() < 3.0);
        // Four digits of 5 by 7 dots, with a dot between them.
        let year = shape(Pattern::Year(1111));
        let left = year.iter().map(|star| star.x).fold(f32::MAX, f32::min);
        let right = year.iter().map(|star| star.x).fold(f32::MIN, f32::max);
        assert!((85.0..110.0).contains(&(right - left)), "{}", right - left);
        assert_eq!(year.len(), 4 * 10);
    }

    #[test]
    fn a_hundred_bursts_at_once_fit() {
        let (mut pool, mut random, mut effects) = (Pool::new(), Random::new(8), Effects::new());
        let room = (pool.capacity(), effects.flashes.capacity());
        for number in 0..100 {
            burst(&mut pool, &mut random, &mut effects, Pattern::ALL[number % 10], (160.0, 50.0), colours(1, 2));
        }
        assert_eq!(pool.len(), MAX_PARTICLES);
        for _ in 0..600 {
            step(&mut pool, &mut random, &mut effects);
            assert!(pool.len() <= MAX_PARTICLES);
        }
        assert!(pool.is_empty() && effects.flashes.is_empty());
        assert_eq!((pool.capacity(), effects.flashes.capacity()), room);
    }

    #[test]
    fn names_are_unique_and_colours_are_in_the_palette() {
        for (index, pattern) in Pattern::ALL.into_iter().enumerate() {
            assert!(Pattern::ALL[..index].iter().all(|other| other.name() != pattern.name()));
        }
        assert!((SHELL_TONES as usize) < TONES && FLASH_SECONDS > STEP);
    }
}
