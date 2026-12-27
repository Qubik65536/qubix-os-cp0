//! The stars and sparks of the fireworks: how one moves, fades and ends, and the pool that holds them all. The pool
//! takes its memory once, so a frame never asks for more.

/// All that moves goes in steps of this length, in seconds.
pub const STEP: f32 = 1.0 / 60.0;
/// The most particles at once. When the pool is full, new ones are left out, and the sky is so full that nobody sees it.
pub const MAX_PARTICLES: usize = 2400;
/// A particle that falls to this line of the screen goes out in the water.
pub const WATER_LINE: f32 = 137.0;
/// The part of its life at which a particle starts to fade.
const FADES_FROM: f32 = 0.6;
/// A star is white at first, for so many seconds.
const HOT_SECONDS: f32 = 0.18;

/// How a particle shines.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Look {
    Steady,
    /// It sparkles in the second half of its life.
    Glitter,
    /// It is dark, with short bright flashes.
    Strobe,
    /// It carries a second stage, and can't be seen.
    Hidden,
}

/// What a particle does at the end of its life.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Then {
    Nothing,
    /// It splits into four stars that fly apart as a cross.
    Cross,
    /// It breaks into a few white sparks.
    Crackle,
    /// It bursts into a whole new ball of stars.
    Ball,
}

#[derive(Clone, Copy, Debug)]
pub struct Particle {
    pub x: f32,
    pub y: f32,
    /// In pixels a second.
    pub vx: f32,
    pub vy: f32,
    /// Where it was in the frame before, so that its trail has no gaps.
    pub drawn_x: f32,
    pub drawn_y: f32,
    /// In seconds.
    pub age: f32,
    pub life: f32,
    /// The part of its speed that the air leaves it in one step.
    pub keep: f32,
    /// In pixels a second, for each second.
    pub gravity: f32,
    /// How bright it is. 1 is a usual star.
    pub bright: f32,
    /// How much light it leaves behind itself.
    pub trail: f32,
    /// Its colour, as a number in the palette, and the one that it has later.
    pub tone: u8,
    pub later: u8,
    /// The part of its life at which the colour changes.
    pub turn: f32,
    /// The colour of its trail, when it isn't its own.
    pub trail_tone: Option<u8>,
    /// So that not all of them sparkle together.
    pub phase: f32,
    pub look: Look,
    pub then: Then,
}

impl Particle {
    /// A steady star that flies from a place.
    pub fn new(x: f32, y: f32, vx: f32, vy: f32, life: f32, tone: u8) -> Particle {
        Particle {
            x,
            y,
            vx,
            vy,
            drawn_x: x,
            drawn_y: y,
            age: 0.0,
            life,
            keep: 1.0,
            gravity: 0.0,
            bright: 1.0,
            trail: 0.0,
            tone,
            later: tone,
            turn: 1.0,
            trail_tone: None,
            phase: 0.0,
            look: Look::Steady,
            then: Then::Nothing,
        }
    }

    /// Moves it by one step. False at the end of its life.
    pub fn step(&mut self) -> bool {
        self.age += STEP;
        self.vx *= self.keep;
        self.vy = self.vy * self.keep + self.gravity * STEP;
        self.x += self.vx * STEP;
        self.y += self.vy * STEP;
        self.age < self.life && self.y < WATER_LINE
    }

    /// How bright it is now.
    pub fn light(&self) -> f32 {
        let part = self.age / self.life;
        let left = ((1.0 - part) / (1.0 - FADES_FROM)).clamp(0.0, 1.0);
        let shine = match self.look {
            Look::Steady => 1.0,
            Look::Glitter if part > 0.45 && (self.age * 13.0 + self.phase).fract() < 0.55 => 0.2,
            Look::Glitter => 1.15,
            Look::Strobe if (self.age * 2.9 + self.phase).fract() < 0.17 => return self.bright * 1.9,
            Look::Strobe => 0.22,
            Look::Hidden => return 0.0,
        };
        self.bright * left * shine
    }

    /// The colour that it has now.
    pub fn tone_now(&self) -> u8 {
        if self.age < self.life * self.turn {
            self.tone
        } else {
            self.later
        }
    }

    /// How white it is, from the heat of the burst: 1 at first, and soon 0.
    pub fn heat(&self) -> f32 {
        (1.0 - self.age / HOT_SECONDS).max(0.0)
    }
}

pub struct Pool {
    particles: Vec<Particle>,
}

impl Pool {
    pub fn new() -> Pool {
        Pool { particles: Vec::with_capacity(MAX_PARTICLES) }
    }

    /// Takes a particle, unless the pool is full.
    pub fn add(&mut self, particle: Particle) {
        if self.particles.len() < MAX_PARTICLES {
            self.particles.push(particle);
        }
    }

    pub fn len(&self) -> usize {
        self.particles.len()
    }

    pub fn is_empty(&self) -> bool {
        self.particles.is_empty()
    }

    pub fn iter(&self) -> std::slice::Iter<'_, Particle> {
        self.particles.iter()
    }

    pub fn iter_mut(&mut self) -> std::slice::IterMut<'_, Particle> {
        self.particles.iter_mut()
    }

    /// Moves all of them by one step. `ended` gets each one that came to its end, and the pool, to add what comes of
    /// it. What it adds moves from the next step on.
    pub fn step(&mut self, mut ended: impl FnMut(&mut Pool, Particle)) {
        let mut at = 0;
        let mut left = self.particles.len();
        while at < left {
            if self.particles[at].step() {
                at += 1;
                continue;
            }
            // The last one that hasn't moved yet takes its place, and the last of all takes that one's.
            left -= 1;
            self.particles.swap(at, left);
            let particle = self.particles.swap_remove(left);
            ended(self, particle);
        }
    }

    #[cfg(test)]
    pub fn capacity(&self) -> usize {
        self.particles.capacity()
    }
}

#[cfg(test)]
mod tests {
    use super::{Look, Particle, Pool, MAX_PARTICLES, STEP, WATER_LINE};

    fn star(life: f32) -> Particle {
        Particle::new(100.0, 50.0, 10.0, 0.0, life, 0)
    }

    #[test]
    fn a_full_pool_leaves_new_ones_out_and_takes_no_more_memory() {
        let mut pool = Pool::new();
        let room = pool.capacity();
        for _ in 0..MAX_PARTICLES + 100 {
            pool.add(star(1.0));
        }
        assert_eq!((pool.len(), pool.capacity()), (MAX_PARTICLES, room));
    }

    #[test]
    fn each_particle_moves_once_a_step_and_ends_once() {
        let mut pool = Pool::new();
        for number in 0..50 {
            // Every third one lives for a step, and is replaced by one that lives longer.
            pool.add(Particle { phase: number as f32, ..star(if number % 3 == 0 { STEP * 0.5 } else { 1.0 }) });
        }
        let mut ended = 0;
        pool.step(|pool, particle| {
            assert_eq!(particle.phase as u32 % 3, 0);
            ended += 1;
            pool.add(star(1.0));
        });
        assert_eq!((ended, pool.len()), (17, 50));
        assert_eq!(pool.iter().filter(|particle| particle.age == STEP).count(), 33);
        assert_eq!(pool.iter().filter(|particle| particle.age == 0.0).count(), 17);
    }

    #[test]
    fn a_particle_slows_down_falls_and_goes_out() {
        let mut particle = Particle { keep: 0.95, gravity: 30.0, ..star(1.0) };
        let mut lights = Vec::new();
        while particle.step() {
            lights.push(particle.light());
        }
        assert!(particle.vx < 1.0 && particle.y > 50.0);
        assert_eq!(lights[0], 1.0);
        assert!(*lights.last().unwrap() < 0.1);
        let mut falling = Particle { gravity: 900.0, ..star(60.0) };
        while falling.step() {}
        assert!(falling.y >= WATER_LINE && falling.age < 1.0);
    }

    #[test]
    fn a_strobe_is_dark_most_of_the_time() {
        let mut strobe = Particle { look: Look::Strobe, ..star(3.0) };
        let mut bright = 0;
        let mut steps = 0;
        while strobe.step() {
            steps += 1;
            bright += (strobe.light() > 1.0) as u32;
        }
        assert!(bright * 100 / steps > 5 && bright * 100 / steps < 30, "{bright} of {steps}");
    }
}
