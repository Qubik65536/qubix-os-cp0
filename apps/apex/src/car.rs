//! The car. Its tires hold it on its line up to a limit. Over that, or with the handbrake, it slides, and points another way
//! than it goes. The angle between both is the slip angle.

use arcade::STEP;

use crate::track::{Surface, Track};

/// How far the middle of the car keeps from the edge of the road. It is less than half of its length, so that a corner that
/// only looks as if it touches does no harm.
const REACH: f32 = 5.0;
/// The last pixels of the road are a kerb. It slows the car a little and warns of the wall.
pub const KERB: f32 = 6.0;
const ACCELERATION: f32 = 1.1;
/// So many times the top speed with a boost.
const BOOST: f32 = 1.25;
const BRAKE: f32 = 95.0;
const HANDBRAKE: f32 = 26.0;
/// How quickly a car loses speed along a wall. Without gas, half would be left after 0.14 s. A short
/// touch still costs little, but the walls don't steer for you.
const SCRAPE: f32 = 5.0;
/// The turn in a second with the wheel at its end, in radians.
const TURN: f32 = 2.2;
const HANDBRAKE_TURN: f32 = 1.55;
/// The tires hold less while they slide, and the rear ones hardly at all with the handbrake.
const SLIDING_GRIP: f32 = 0.62;
const HANDBRAKE_GRIP: f32 = 0.26;
/// A slide begins and ends at these slip angles.
const SLIDE_BEGINS: f32 = 0.2;
const SLIDE_ENDS: f32 = 0.08;
/// How strongly the car turns back to where it goes.
const ALIGN: f32 = 2.4;
/// It never points further away from straight up, so it can't turn around.
const FURTHEST: f32 = 1.35;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Input {
    /// -1 to the left, 1 to the right.
    pub steer: f32,
    pub gas: bool,
    pub brake: bool,
    pub handbrake: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Car {
    pub x: f32,
    /// How far it has come up the road.
    pub y: f32,
    /// Where it points, in radians from straight up. To the right is more.
    pub heading: f32,
    /// Its speed to the right and up the screen.
    pub velocity: (f32, f32),
    pub is_sliding: bool,
    /// The gas takes it to a higher speed.
    pub is_boosted: bool,
    /// The wheel follows the keys within a moment.
    wheel: f32,
}

/// What a step did besides moving.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Contact {
    /// How hard it hit a wall. 0 for none.
    pub wall: f32,
    pub is_on_kerb: bool,
}

impl Car {
    /// The speed forward and to the right side of the car.
    fn along_and_across(&self) -> (f32, f32) {
        let ((sin, cos), (x, y)) = (self.heading.sin_cos(), self.velocity);
        (x * sin + y * cos, x * cos - y * sin)
    }

    pub fn speed(&self) -> f32 {
        self.velocity.0.hypot(self.velocity.1)
    }

    /// The angle from where it points to where it goes. To the right is more.
    pub fn slip(&self) -> f32 {
        let (along, across) = self.along_and_across();
        if self.speed() < 8.0 {
            0.0
        } else {
            across.atan2(along.max(0.1))
        }
    }

    /// How far it is from the middle of the road, measured across the road. To the right is more.
    pub fn offset(&self, track: &Track) -> f32 {
        let road = track.at(self.y);
        (self.x - road.middle) * road.angle.cos()
    }

    fn turn(&mut self, input: Input, along: f32) {
        self.wheel += (input.steer.clamp(-1.0, 1.0) - self.wheel) * (12.0 * STEP).min(1.0);
        let slip = self.slip();
        let more = if input.handbrake {
            HANDBRAKE_TURN
        } else if self.is_sliding {
            1.15
        } else {
            1.0
        };
        let align = if input.handbrake { ALIGN * 0.35 } else { ALIGN };
        let turn = self.wheel * TURN * more * (along / 45.0).clamp(0.0, 1.0) + slip * align;
        self.heading = (self.heading + turn * STEP).clamp(-FURTHEST, FURTHEST);
    }

    fn pull(&mut self, input: Input, surface: Surface) {
        let (mut along, mut across) = self.along_and_across();
        if input.gas && !input.brake {
            let top_speed = surface.top_speed() * if self.is_boosted { BOOST } else { 1.0 };
            along += (top_speed - along) * ACCELERATION * STEP;
        } else {
            along -= along * 0.45 * STEP;
        }
        let brake = if input.brake { BRAKE } else { 0.0 } + if input.handbrake { HANDBRAKE } else { 0.0 };
        along = (along - brake * surface.grip() / Surface::Tarmac.grip() * STEP).max(0.0);
        let part = if input.handbrake {
            HANDBRAKE_GRIP
        } else if self.is_sliding {
            SLIDING_GRIP
        } else {
            1.0
        };
        let most = surface.grip() * part * STEP;
        across -= across.clamp(-most, most);
        let (sin, cos) = self.heading.sin_cos();
        // It never rolls back down.
        self.velocity = (along * sin + across * cos, (along * cos - across * sin).max(0.0));
        let slip = self.slip().abs();
        self.is_sliding = slip > if self.is_sliding { SLIDE_ENDS } else { SLIDE_BEGINS };
    }

    /// Keeps it on the road. The wall takes the speed towards it, a part of the rest, and more for as long as it touches.
    fn hit_wall(&mut self, track: &Track) -> Contact {
        let road = track.at(self.y);
        let (sin, cos) = road.angle.sin_cos();
        let offset = (self.x - road.middle) * cos;
        let most = road.half - REACH;
        let is_on_kerb = offset.abs() > road.half - KERB - REACH / 2.0;
        if offset.abs() <= most {
            return Contact { wall: 0.0, is_on_kerb };
        }
        self.x = road.middle + offset.signum() * most / cos;
        // The direction out of the road, across it.
        let out = (cos * offset.signum(), -sin * offset.signum());
        let hit = self.velocity.0 * out.0 + self.velocity.1 * out.1;
        if hit > 0.0 {
            let rest = 1.0 - (hit * 0.004).min(0.3);
            self.velocity.0 = (self.velocity.0 - out.0 * hit) * rest;
            self.velocity.1 = ((self.velocity.1 - out.1 * hit) * rest).max(0.0);
            // It turns back along the road, so that nobody gets stuck with the nose at the wall.
            self.heading += (road.angle - self.heading) * (6.0 * STEP);
        }
        let slower = 1.0 - SCRAPE * STEP;
        self.velocity = (self.velocity.0 * slower, self.velocity.1 * slower);
        Contact { wall: hit.max(0.0), is_on_kerb: true }
    }

    pub fn step(&mut self, input: Input, track: &Track) -> Contact {
        let surface = track.at(self.y).surface;
        self.turn(input, self.along_and_across().0);
        self.pull(input, surface);
        self.x += self.velocity.0 * STEP;
        self.y += self.velocity.1 * STEP;
        let contact = self.hit_wall(track);
        if contact.is_on_kerb {
            let slower = 1.0 - 0.25 * STEP;
            self.velocity = (self.velocity.0 * slower, self.velocity.1 * slower);
        }
        contact
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use arcade::Random;

    const GAS: Input = Input { steer: 0.0, gas: true, brake: false, handbrake: false };

    fn fast() -> Car {
        Car { velocity: (0.0, 105.0), y: 40.0, ..Car::default() }
    }

    #[test]
    fn it_holds_its_line_without_the_handbrake_and_slides_with_it() {
        let track = Track::new(1);
        let drive = |handbrake| {
            let mut car = fast();
            let mut most: f32 = 0.0;
            for _ in 0..24 {
                car.step(Input { steer: 1.0, handbrake, ..GAS }, &track);
                most = most.max(car.slip().abs());
            }
            (car, most)
        };
        let ((held, held_slip), (slid, slid_slip)) = (drive(false), drive(true));
        assert!(!held.is_sliding && held_slip < SLIDE_BEGINS, "{held_slip}");
        assert!(slid.is_sliding && slid_slip > 0.4, "{slid_slip}");
        assert!(slid.heading > held.heading * 1.25, "the handbrake turns it in");
        // It points to the right of where it goes.
        assert!(slid.slip() < 0.0 && slid.velocity.0 > 0.0);
    }

    #[test]
    fn a_slide_goes_on_after_the_handbrake_and_ends_when_the_wheel_is_straight() {
        let track = Track::new(1);
        let mut car = fast();
        (0..18).for_each(|_| _ = car.step(Input { steer: -1.0, handbrake: true, ..GAS }, &track));
        (0..12).for_each(|_| _ = car.step(Input { steer: -1.0, ..GAS }, &track));
        assert!(car.is_sliding && car.slip() > SLIDE_BEGINS);
        (0..90).for_each(|_| _ = car.step(GAS, &track));
        assert!(!car.is_sliding && car.slip().abs() < 0.05);
    }

    #[test]
    fn less_grip_slides_sooner() {
        let limit = |surface| {
            let mut car = fast();
            let mut steps = 0;
            while !car.is_sliding && steps < 200 {
                car.turn(Input { steer: 1.0, ..GAS }, 105.0);
                car.pull(Input { steer: 1.0, ..GAS }, surface);
                steps += 1;
            }
            steps
        };
        let (tarmac, wet, gravel) = (limit(Surface::Tarmac), limit(Surface::Wet), limit(Surface::Gravel));
        assert!(gravel <= wet && wet < tarmac, "{gravel} {wet} {tarmac}");
    }

    #[test]
    fn no_wall_lets_it_through_whatever_the_keys_do() {
        let mut random = Random::new(3);
        for seed in 1..8 {
            let mut track = Track::new(seed);
            let mut car = Car::default();
            let mut hits = 0;
            let mut input = GAS;
            for step in 0..20_000 {
                if step % 12 == 0 {
                    input.steer = random.between(-1, 1) as f32;
                    input.handbrake = random.chance(30);
                }
                track.reach(car.y);
                let last = car;
                let contact = car.step(input, &track);
                hits += (contact.wall > 0.0) as u32;
                let road = track.at(car.y);
                assert!(car.offset(&track).abs() <= road.half - REACH + 0.01);
                assert!(car.y >= last.y && car.speed() < 125.0 && car.heading.abs() <= FURTHEST);
                assert!((car.x - last.x).abs() < 6.0, "it is pushed back gently: {last:?} {car:?}");
            }
            assert!(hits > 50 && car.y > 5000.0, "it always gets away again: {hits} {}", car.y);
        }
    }

    #[test]
    fn a_boost_makes_it_faster_and_no_wall_lets_it_through_then_either() {
        let mut track = Track::new(1);
        let mut car = Car { is_boosted: true, ..fast() };
        (0..60).for_each(|_| _ = car.step(GAS, &track));
        assert!(car.speed() > Surface::Tarmac.top_speed() + 2.0, "{}", car.speed());
        for step in 0..20_000 {
            let steer = [-1.0, 1.0, 0.0][step / 40 % 3];
            track.reach(car.y);
            car.step(Input { steer, handbrake: step % 90 < 12, ..GAS }, &track);
            assert!(car.offset(&track).abs() <= track.at(car.y).half - REACH + 0.01 && car.speed() < 150.0);
        }
    }

    #[test]
    fn a_wall_takes_speed_and_the_brake_stops_it() {
        let track = Track::new(1);
        let mut car = Car { heading: 1.2, velocity: (95.0, 40.0), y: 40.0, x: 20.0, ..Car::default() };
        let mut hit = 0.0f32;
        (0..20).for_each(|_| hit = hit.max(car.step(GAS, &track).wall));
        assert!(hit > 40.0 && car.speed() < 80.0);
        let mut car = fast();
        (0..90).for_each(|_| _ = car.step(Input { gas: false, brake: true, ..GAS }, &track));
        assert!(car.speed() < 1.0);
    }
}
