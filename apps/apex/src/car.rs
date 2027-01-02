//! The cars: what each class can do, and how a car moves. The tires have to hold the car on the bend of the road, and what they
//! can't hold carries it outwards.

use arcade::STEP;

use crate::track::Track;

const GRAVITY: f32 = 9.81;
/// How fast the car turns to where the wheel points, in parts of the way each second.
const ANSWER: f32 = 6.0;
/// On the grass a car keeps this much of its grip, and loses speed down to the second number, in m/s.
const GRASS_GRIP: f32 = 0.6;
const GRASS_SPEED: f32 = 19.0;
const GRASS_DRAG: f32 = 13.0;
/// The handbrake lets the car turn by this much more, and costs speed.
const HANDBRAKE_TURN: f32 = 1.5;
const HANDBRAKE_DRAG: f32 = 5.0;
/// A boost lasts so many seconds when it is full, and a second of braking fills so much of it.
pub const BOOST: f32 = 4.0;
const CHARGE: f32 = 0.8;
const BOOST_POWER: f32 = 1.45;
/// How much of the air a car ahead takes away at most.
const TOW: f32 = 0.42;
/// A car behind another one feels it from so many metres on.
const TOW_LENGTH: f32 = 38.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Class {
    F1,
    Gt3,
    Rally,
    Lmp,
    Hypercar,
}

/// What a class can do, in metres and seconds.
pub struct Spec {
    pub name: &'static str,
    pub key: &'static str,
    pub about: &'static str,
    pub top: f32,
    /// The most that it accelerates and brakes.
    launch: f32,
    brake: f32,
    /// The grip to the side when it is slow, and how much the air adds at the top speed.
    grip: f32,
    aero: f32,
    /// How fast it moves to the side when it steers.
    pub side: f32,
    pub width: f32,
    pub length: f32,
    pub has_boost: bool,
}

pub const CLASSES: [Class; 5] = [Class::F1, Class::Gt3, Class::Rally, Class::Lmp, Class::Hypercar];

impl Class {
    pub fn spec(self) -> &'static Spec {
        match self {
            Class::F1 => &Spec {
                name: "F1",
                key: "f1",
                about: "The wings hold it in fast bends.",
                top: 91.0,
                launch: 15.0,
                brake: 30.0,
                grip: 17.0,
                aero: 27.0,
                side: 9.5,
                width: 2.0,
                length: 5.2,
                has_boost: true,
            },
            Class::Gt3 => &Spec {
                name: "GT3",
                key: "gt3",
                about: "Heavy and honest. Good to begin with.",
                top: 75.0,
                launch: 8.5,
                brake: 18.0,
                grip: 14.5,
                aero: 5.0,
                side: 7.5,
                width: 2.0,
                length: 4.6,
                has_boost: false,
            },
            Class::Rally => &Spec {
                name: "Rally",
                key: "rally",
                about: "From place to place, with a handbrake.",
                top: 54.0,
                launch: 10.0,
                brake: 14.0,
                grip: 13.5,
                aero: 1.5,
                side: 6.5,
                width: 1.85,
                length: 4.1,
                has_boost: false,
            },
            Class::Lmp => &Spec {
                name: "LMP",
                key: "lmp",
                about: "Light, and quick in every bend.",
                top: 86.0,
                launch: 11.5,
                brake: 24.0,
                grip: 16.0,
                aero: 16.0,
                side: 8.5,
                width: 1.95,
                length: 4.8,
                has_boost: false,
            },
            Class::Hypercar => &Spec {
                name: "Hypercar",
                key: "hypercar",
                about: "The fastest one, with a boost.",
                top: 95.0,
                launch: 13.0,
                brake: 20.0,
                grip: 15.0,
                aero: 9.0,
                side: 8.0,
                width: 2.05,
                length: 4.9,
                has_boost: true,
            },
        }
    }
}

impl Spec {
    /// The most that the tires hold to the side at a speed.
    pub fn grip_at(&self, speed: f32, surface: f32) -> f32 {
        (self.grip + self.aero * (speed / self.top).powi(2)) * surface
    }

    pub fn brake_at(&self, speed: f32, surface: f32) -> f32 {
        // The air helps to brake too.
        (self.brake + 0.5 * self.aero * (speed / self.top).powi(2)) * surface.max(0.5)
    }

    /// The speed at which the tires just hold the car on a bend.
    pub fn corner_speed(&self, bend: f32, surface: f32) -> f32 {
        let rest = bend.abs() / surface - self.aero / self.top.powi(2);
        if rest <= 0.0 {
            return self.top;
        }
        (self.grip / rest).sqrt().min(self.top)
    }

    /// Strong at first, and nothing at the top speed.
    pub fn push_at(&self, speed: f32, surface: f32, tow: f32, power: f32) -> f32 {
        let engine = self.launch * (self.top * 0.33) * power;
        let drag = self.launch * 0.33 / self.top.powi(2) * (1.0 - TOW * tow);
        (engine / speed.max(1.0)).min(self.launch * surface.max(0.6)) - drag * speed.powi(2)
    }
}

/// What the driver does. The rivals turn the wheel by a part, and a key turns it fully.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Input {
    /// From -1, which is left, to 1, which is right.
    pub steer: f32,
    pub gas: f32,
    pub brake: f32,
    /// The handbrake of a rally car, and the boost of a class that has one.
    pub extra: bool,
}

/// The thumbs of the player. A key is down or up, but a pedal goes down in a moment, so a short tap brakes only a little.
#[derive(Clone, Copy, Debug, Default)]
pub struct Hands {
    brake: f32,
}

impl Hands {
    /// How much of the way the pedal goes each second, from 40 % on.
    const PRESS: f32 = 3.0;

    pub fn follow(&mut self, keys: Input) -> Input {
        self.brake = if keys.brake > 0.0 { (self.brake + Hands::PRESS * STEP).clamp(0.4, 1.0) } else { 0.0 };
        Input { brake: self.brake, gas: if keys.brake > 0.0 { 0.0 } else { keys.gas }, ..keys }
    }
}

/// What a step has done to the car.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Touch {
    Nothing,
    /// It hit a wall, this fast to the side.
    Wall(f32),
    /// It came down after a jump, this fast.
    Landing(f32),
}

#[derive(Clone, Copy, Debug)]
pub struct Car {
    /// In metres from the start line, over all laps.
    pub place: f32,
    /// In metres from the middle of the road. Right is more than 0.
    pub offset: f32,
    pub speed: f32,
    /// Where the car goes, against the direction of the road, in radians.
    pub heading: f32,
    /// How far the tires are over their limit: 0 is not at all.
    pub slide: f32,
    /// How high the car is, and how fast it rises.
    pub height: f32,
    pub rise: f32,
    /// Seconds of boost that are left.
    pub boost: f32,
    pub is_boosting: bool,
    pub is_braking: bool,
    pub has_handbrake: bool,
    /// The steering, a little behind the wheel, for the picture.
    pub lean: f32,
}

impl Car {
    pub fn new(track: &Track, place: f32, offset: f32, speed: f32) -> Car {
        Car {
            place,
            offset,
            speed,
            heading: 0.0,
            slide: 0.0,
            height: track.height(place),
            rise: 0.0,
            boost: BOOST / 2.0,
            is_boosting: false,
            is_braking: false,
            has_handbrake: false,
            lean: 0.0,
        }
    }

    pub fn is_in_air(&self, track: &Track) -> bool {
        self.height > track.height(self.place) + 0.06
    }

    /// Whether all wheels are beside the road and its kerb.
    pub fn is_off(&self, track: &Track, spec: &Spec) -> bool {
        self.offset.abs() - spec.width / 2.0 > track.layout.half + 0.8
    }

    /// Whether the middle of the car is beside the road, kerb and all.
    fn is_on_grass(&self, track: &Track) -> bool {
        self.offset.abs() > track.layout.half + 0.6
    }

    /// One step. `tow` is how much air a car ahead takes away, from 0 to 1, and `grip` how good the road is today.
    pub fn step(&mut self, input: Input, track: &Track, spec: &Spec, tow: f32, grip: f32) -> Touch {
        let is_rally = !track.is_ring;
        let in_air = self.is_in_air(track);
        let on_grass = self.is_on_grass(track);
        let surface = track.layout.surface.grip() * grip * if on_grass { GRASS_GRIP } else { 1.0 };
        self.has_handbrake = is_rally && input.extra && self.speed > 4.0 && !in_air;
        self.is_boosting = spec.has_boost && input.extra && self.boost > 0.0 && input.brake == 0.0 && !on_grass;
        self.is_braking = input.brake > 0.0 || self.has_handbrake;
        self.lean += (input.steer - self.lean) * (8.0 * STEP);

        // Along the road.
        let mut push = 0.0;
        if !in_air {
            if input.brake > 0.0 {
                push -= spec.brake_at(self.speed, surface) * input.brake;
                self.boost = (self.boost + CHARGE * STEP * input.brake * (self.speed > 15.0) as u8 as f32).min(BOOST);
            } else {
                let power = if self.is_boosting { BOOST_POWER } else { 1.0 };
                // Without gas the engine brakes a little.
                push += match input.gas {
                    gas if gas > 0.0 => spec.push_at(self.speed, surface, tow, power).min(spec.launch) * gas,
                    _ => -2.5,
                };
            }
            push -= GRAVITY * track.slope(self.place);
            push -= if self.has_handbrake { HANDBRAKE_DRAG } else { 0.0 };
            push -= self.slide.min(1.0) * 7.0;
            if on_grass && self.speed > GRASS_SPEED {
                push -= GRASS_DRAG;
            }
        }
        if self.is_boosting {
            self.boost = (self.boost - STEP).max(0.0);
        }
        self.speed = (self.speed + push * STEP).clamp(0.0, spec.top * 1.12);

        // To the side. First the tires hold the car on the bend of the road, and what is left is for the wheel.
        let bend = track.bend(self.place);
        let turn = if self.has_handbrake { HANDBRAKE_TURN } else { 1.0 };
        // Who brakes at full strength has less grip for a bend.
        let share = (1.0 - 0.35 * input.brake * input.brake).max(0.5);
        let most = spec.grip_at(self.speed, surface) * share * turn;
        let speed = self.speed.max(3.0);
        let needed = speed * speed * bend;
        let held = needed.clamp(-most, most);
        let wanted_heading = input.steer * (spec.side * turn / speed).min(0.42);
        let wanted = (wanted_heading - self.heading) * ANSWER * speed;
        let steered = if in_air { -held } else { wanted.clamp(-most - held, most - held) };
        self.slide = if in_air { 0.0 } else { ((needed.abs() - most) / most).max(0.0) };
        self.heading += ((held + steered) / speed - speed * bend) * STEP;
        self.heading = self.heading.clamp(-0.8, 0.8);
        if self.speed > 0.0 {
            self.offset += self.speed * self.heading.sin() * STEP;
            // The inside of a bend is shorter.
            self.place += self.speed * self.heading.cos() * STEP / (1.0 - self.offset * bend).max(0.35);
        }
        let landing = self.fall(track);
        self.touch_wall(track, spec).unwrap_or(landing)
    }

    /// Over a crest the road falls away faster than the car does.
    fn fall(&mut self, track: &Track) -> Touch {
        let was_in_air = self.is_in_air(track);
        let (ground, rises) = (track.height(self.place), track.slope(self.place) * self.speed);
        self.rise -= GRAVITY * STEP;
        self.height += self.rise * STEP;
        if self.height > ground {
            return Touch::Nothing;
        }
        let fell = rises - self.rise;
        (self.height, self.rise) = (ground, rises);
        if was_in_air && fell > 1.5 {
            Touch::Landing(fell)
        } else {
            Touch::Nothing
        }
    }

    fn touch_wall(&mut self, track: &Track, spec: &Spec) -> Option<Touch> {
        let most = track.layout.half + track.layout.verge - spec.width / 2.0;
        if self.offset.abs() <= most {
            return None;
        }
        let outwards = self.speed * self.heading.sin() * self.offset.signum();
        self.offset = most * self.offset.signum();
        if outwards <= 0.0 {
            return None;
        }
        // It takes the speed towards it, and some of the rest, and turns the car back along the road.
        self.speed *= (1.0 - 0.05 * outwards).clamp(0.45, 0.985);
        self.heading *= -0.25;
        (outwards > 1.5).then_some(Touch::Wall(outwards))
    }
}

/// How much air a car ahead takes away, from 0 to 1, by the metres between both, along the road and to the side.
pub fn tow(ahead: f32, aside: f32) -> f32 {
    if !(3.0..TOW_LENGTH).contains(&ahead) || aside.abs() > 1.8 {
        return 0.0;
    }
    1.0 - ahead / TOW_LENGTH
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::track::{CIRCUITS, STAGES};

    const GAS: Input = Input { steer: 0.0, gas: 1.0, brake: 0.0, extra: false };
    const BRAKE: Input = Input { steer: 0.0, gas: 0.0, brake: 1.0, extra: false };

    fn run(car: &mut Car, input: Input, track: &Track, class: Class, steps: usize) {
        for _ in 0..steps {
            car.step(input, track, class.spec(), 0.0, 1.0);
        }
    }

    #[test]
    fn each_class_drives_in_its_own_way() {
        // The longest straight, from a place where it is flat.
        let track = Track::new(&CIRCUITS[0]);
        let on_straight = |class: Class, input: Input, speed: f32| {
            let mut car = Car::new(&track, 0.0, 0.0, speed);
            run(&mut car, input, &track, class, 120);
            car.speed
        };
        let start = |class| on_straight(class, GAS, 0.0);
        assert!(start(Class::F1) > start(Class::Hypercar) && start(Class::Hypercar) > start(Class::Lmp));
        assert!(start(Class::Lmp) > start(Class::Gt3) && start(Class::Gt3) > 12.0);
        let stop = |class: Class| 70.0 - on_straight(class, BRAKE, 70.0);
        assert!(stop(Class::F1) > stop(Class::Lmp) && stop(Class::Lmp) > stop(Class::Hypercar));
        assert!(stop(Class::Hypercar) > stop(Class::Gt3));
        // In a fast bend the wings decide, and in a slow one the tires.
        let corner = |class: Class, radius: f32| class.spec().corner_speed(1.0 / radius, 1.0);
        assert!(corner(Class::F1, 120.0) > 1.3 * corner(Class::Gt3, 120.0));
        assert!(corner(Class::F1, 15.0) < 1.15 * corner(Class::Gt3, 15.0));
        assert!(CLASSES.iter().all(|class| class.spec().top <= Class::Hypercar.spec().top));
    }

    #[test]
    fn who_is_too_fast_is_carried_outwards_and_who_brakes_is_not() {
        let track = Track::new(&CIRCUITS[0]);
        let corner = track.corners.iter().find(|corner| corner.grade >= 4).unwrap();
        let class = Class::Gt3;
        let limit = class.spec().corner_speed(track.bend((corner.start + corner.end) / 2.0), 1.0);
        let outwards = |speed: f32| {
            let mut car = Car::new(&track, corner.start, 0.0, speed);
            let mut most = 0.0f32;
            while car.place < corner.end {
                car.step(Input { gas: 0.35, ..GAS }, &track, class.spec(), 0.0, 1.0);
                most = most.max(-car.offset * corner.side as f32);
            }
            most
        };
        assert!(outwards(limit * 0.9) < 0.5, "{}", outwards(limit * 0.9));
        assert!(outwards(limit * 1.4) > 3.0, "{}", outwards(limit * 1.4));
    }

    #[test]
    fn steering_moves_the_car_aside_and_both_sides_are_the_same() {
        let track = Track::new(&CIRCUITS[0]);
        for class in CLASSES {
            let aside = |steer: f32| {
                let mut car = Car::new(&track, 20.0, 0.0, 50.0);
                run(&mut car, Input { steer, ..GAS }, &track, class, 30);
                car.offset
            };
            assert!((1.5..6.0).contains(&aside(1.0)), "{} {}", class.spec().name, aside(1.0));
            assert!((aside(1.0) + aside(-1.0)).abs() < 0.05);
        }
    }

    #[test]
    fn the_handbrake_gets_a_rally_car_around_a_hairpin_that_is_too_tight_without_it() {
        let track = Track::new(&STAGES[1]);
        let spec = Class::Rally.spec();
        let corner = track.corners.iter().find(|corner| corner.grade == 1).unwrap();
        let speed = spec.corner_speed(track.bend((corner.start + corner.end) / 2.0), 1.0) * 1.2;
        let worst = |extra: bool| {
            let mut car = Car::new(&track, corner.start - 2.0, 0.0, speed);
            let mut most = 0.0f32;
            while car.place < corner.end {
                car.step(Input { extra, gas: 0.6, ..GAS }, &track, spec, 0.0, 1.0);
                most = most.max(-car.offset * corner.side as f32);
            }
            most
        };
        assert!(worst(true) < 0.6 * worst(false), "{} and {}", worst(true), worst(false));
    }

    #[test]
    fn walls_and_grass_cost_speed_but_never_hold_the_car() {
        for layout in CIRCUITS.iter().chain(&STAGES) {
            let track = Track::new(layout);
            let class = if track.is_ring { Class::F1 } else { Class::Rally };
            for steer in [-1.0, 0.0, 1.0] {
                let mut car = Car::new(&track, 30.0, 0.0, 40.0);
                let most = layout.half + layout.verge;
                let mut before = car.place;
                for step in 0..6000 {
                    car.step(Input { steer, ..GAS }, &track, class.spec(), 0.0, 1.0);
                    assert!(car.offset.abs() < most && car.speed.is_finite() && car.place.is_finite());
                    if step % 600 == 599 && car.place < track.finish() {
                        assert!(car.place > before + 20.0, "{} holds the car at {}", layout.name, car.place);
                        before = car.place;
                    }
                }
            }
        }
    }

    #[test]
    fn a_fast_car_jumps_over_a_crest_and_a_slow_one_does_not() {
        let track = Track::new(&STAGES[0]);
        let jumps = |speed: f32| {
            let mut car = Car::new(&track, track.length * 0.03, 0.0, speed);
            let (mut in_air, mut landed) = (0, false);
            while car.place < track.length * 0.075 {
                car.speed = speed;
                landed |= matches!(car.step(GAS, &track, Class::Rally.spec(), 0.0, 1.0), Touch::Landing(_));
                in_air += car.is_in_air(&track) as u32;
            }
            (in_air, landed)
        };
        let (steps, landed) = jumps(46.0);
        assert!(steps > 20 && landed, "{steps} steps in the air");
        assert_eq!(jumps(15.0), (0, false));
    }

    #[test]
    fn braking_fills_the_boost_and_the_boost_helps() {
        let track = Track::new(&CIRCUITS[0]);
        let spec = Class::Hypercar.spec();
        let mut car = Car::new(&track, 0.0, 0.0, 80.0);
        car.boost = 0.0;
        run(&mut car, BRAKE, &track, Class::Hypercar, 60);
        assert!(car.boost > 0.5);
        let speed = |extra: bool| {
            let mut car = Car::new(&track, 0.0, 0.0, 60.0);
            run(&mut car, Input { extra, ..GAS }, &track, Class::Hypercar, 120);
            (car.speed, car.boost)
        };
        assert!(speed(true).0 > speed(false).0 + 2.0 && speed(true).1 < speed(false).1);
        // The air behind another car helps too, and a class without a boost has none.
        let mut towed = Car::new(&track, 0.0, 0.0, 85.0);
        let mut alone = towed;
        for _ in 0..120 {
            towed.step(GAS, &track, spec, 1.0, 1.0);
            alone.step(GAS, &track, spec, 0.0, 1.0);
        }
        assert!(towed.speed > alone.speed + 1.5, "{} and {}", towed.speed, alone.speed);
        let mut heavy = Car::new(&track, 0.0, 0.0, 40.0);
        run(&mut heavy, Input { extra: true, ..GAS }, &track, Class::Gt3, 10);
        assert!(!heavy.is_boosting);
    }
}
