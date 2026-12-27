//! What flies and flashes for a moment: explosions, sparks, chips of brick and smoke. It follows the events of a
//! battle, and has no say in it.

use arcade::{Direction, Picture, Random};
use qubix::Color;

use crate::battle::{Event, What};
use crate::draw::palette::Palette;
use crate::draw::sprites;

/// More at once than these are left out.
const MOST: usize = 96;
/// Parts of a pixel in the places of chips.
const PART: i32 = 16;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Shape {
    /// At a gun, pointing in a direction.
    Flash(Direction),
    Spark,
    Small,
    Large,
    Smoke,
    /// A ring that grows, as when a tank takes a pickup.
    Ring,
    Chip {
        speed: (i32, i32),
        of_brick: bool,
    },
}

#[derive(Clone, Copy, Debug)]
struct Effect {
    shape: Shape,
    /// The middle, in parts of a pixel.
    x: i32,
    y: i32,
    age: i32,
}

impl Shape {
    /// In steps.
    fn life(self) -> i32 {
        match self {
            Shape::Flash(_) => 3,
            Shape::Spark => 5,
            Shape::Small => 13,
            Shape::Large => 24,
            Shape::Smoke => 16,
            Shape::Ring => 10,
            Shape::Chip { .. } => 12,
        }
    }
}

pub struct Effects {
    effects: Vec<Effect>,
    random: Random,
    /// The field shakes for so many steps.
    shake: i32,
}

/// Fills the pixels whose distance from a point is more than `hole` and at most `radius`.
fn ring(picture: &mut Picture, (x, y): (i32, i32), radius: i32, hole: i32, color: Color) {
    for down in -radius..=radius {
        for across in -radius..=radius {
            let distance = across * across + down * down;
            // Half a pixel more makes small circles round.
            if distance <= radius * radius + radius && (hole <= 0 || distance > hole * hole + hole) {
                picture.set(x + across, y + down, color);
            }
        }
    }
}

/// A cloud of fire, `part` of 100 through its life.
fn explosion(picture: &mut Picture, (x, y): (i32, i32), size: i32, part: i32, palette: &Palette) {
    let left = 100 - part;
    let radius = size * (10_000 - left * left) / 10_000 + 2;
    if part < 20 {
        ring(picture, (x, y), radius, 0, palette.flash);
    } else if part < 55 {
        ring(picture, (x, y), radius, 0, palette.ember);
        ring(picture, (x, y), radius * 3 / 4, 0, palette.fire);
        ring(picture, (x, y), radius * (60 - part) / 70, 0, palette.flash);
    } else {
        // Small clouds on a circle that shrink until they are gone.
        for (across, down) in [(0, -10), (9, -4), (6, 8), (-6, 8), (-9, -4)] {
            let place = (x + across * radius / 13, y + down * radius / 13);
            let puff = size * left / 130;
            ring(picture, place, puff, 0, if part < 75 { palette.ember } else { palette.smoke });
            if part < 70 {
                ring(picture, place, puff / 2, 0, palette.fire);
            }
        }
    }
}

impl Default for Effects {
    fn default() -> Effects {
        Effects { effects: Vec::with_capacity(MOST), random: Random::new(1), shake: 0 }
    }
}

impl Effects {
    fn add(&mut self, shape: Shape, x: i32, y: i32) {
        if self.effects.len() < MOST {
            self.effects.push(Effect { shape, x: x * PART, y: y * PART, age: 0 });
        }
    }

    fn chips(&mut self, count: i32, of_brick: bool, x: i32, y: i32) {
        for _ in 0..count {
            let speed = (self.random.between(-34, 34), self.random.between(-34, 34));
            self.add(Shape::Chip { speed, of_brick }, x, y);
        }
    }

    /// Smoke over a tank that took a hit.
    pub fn smoke(&mut self, x: i32, y: i32) {
        let aside = self.random.between(-3, 3);
        self.add(Shape::Smoke, x + aside, y);
    }

    pub fn follow(&mut self, event: &Event) {
        let (x, y) = (event.x, event.y);
        match event.what {
            What::Shot { direction, .. } => self.add(Shape::Flash(direction), x, y),
            What::Brick => {
                self.add(Shape::Spark, x, y);
                self.chips(6, true, x, y);
            }
            What::Steel | What::Meeting | What::Shield => self.add(Shape::Spark, x, y),
            What::Armour => {
                self.add(Shape::Small, x, y);
                self.chips(4, false, x, y);
            }
            What::BaseHit => {
                self.add(Shape::Small, x, y);
                self.chips(8, false, x, y);
                self.shake = 5;
            }
            What::Explosion { of_player } => {
                self.add(Shape::Large, x, y);
                self.chips(12, false, x, y);
                self.shake = if of_player { 9 } else { 4 };
            }
            What::Pickup { .. } | What::Return { .. } => self.add(Shape::Ring, x, y),
            _ => {}
        }
    }

    /// Advances by one step.
    pub fn step(&mut self) {
        self.shake = (self.shake - 1).max(0);
        for effect in &mut self.effects {
            effect.age += 1;
            match &mut effect.shape {
                Shape::Chip { speed, .. } => {
                    effect.x += speed.0;
                    effect.y += speed.1;
                    *speed = (speed.0 * 7 / 8, speed.1 * 7 / 8);
                }
                Shape::Smoke => effect.y -= PART / 2,
                _ => {}
            }
        }
        self.effects.retain(|effect| effect.age < effect.shape.life());
    }

    /// Whether nothing moves any more.
    pub fn is_quiet(&self) -> bool {
        self.effects.is_empty() && self.shake == 0
    }

    /// How far the field is off its place.
    pub fn shift(&self) -> (i32, i32) {
        [(0, 0), (1, 0), (-1, 1), (0, -1)][self.shake as usize % 4]
    }

    pub fn draw(&self, picture: &mut Picture, (left, top): (i32, i32), palette: &Palette) {
        for effect in &self.effects {
            let place = (left + effect.x.div_euclid(PART), top + effect.y.div_euclid(PART));
            let part = effect.age * 100 / effect.shape.life();
            match effect.shape {
                Shape::Flash(direction) => {
                    let sprite = &sprites::FLASH;
                    let (across, down) = direction.step();
                    let is_upright = across == 0;
                    let (width, height) =
                        if is_upright { (sprite.width(), sprite.height()) } else { (sprite.height(), sprite.width()) };
                    let corner = (place.0 + across * 2 - width / 2, place.1 + down * 2 - height / 2);
                    let color = if effect.age < 2 { palette.flash } else { palette.fire };
                    picture.sprite(sprite, corner.0, corner.1, direction as u8, |_| Some(color));
                }
                Shape::Spark => {
                    let radius = 2 + effect.age;
                    ring(picture, place, radius, radius - 2, if part < 50 { palette.flash } else { palette.fire });
                }
                Shape::Small => explosion(picture, place, 7, part, palette),
                Shape::Large => explosion(picture, place, 14, part, palette),
                Shape::Smoke => {
                    let radius = if part < 60 { 2 } else { 1 };
                    ring(picture, place, radius, if part < 80 { 0 } else { radius - 1 }, palette.smoke);
                }
                Shape::Ring => {
                    let radius = 8 + effect.age;
                    ring(picture, place, radius, radius - 1, palette.flash);
                }
                Shape::Chip { of_brick, .. } => {
                    let color = if of_brick { palette.brick_light } else { palette.fire };
                    let size = if part < 60 { 2 } else { 1 };
                    picture.fill(place.0, place.1, size, size, color);
                }
            }
        }
    }
}
