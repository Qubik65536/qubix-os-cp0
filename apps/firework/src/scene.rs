//! What stands still behind the fireworks: the night with its stars, hills, a city with lit windows on the shore, and
//! the water. It is drawn once for each palette, and then only copied.

use arcade::{Random, HEIGHT, WIDTH};

use crate::light::{shown, Light, HORIZON};
use crate::palette::{mix, Palette, Rgb};

const W: usize = WIDTH as usize;
const H: usize = HEIGHT as usize;
const PIXELS: usize = W * H;
/// The first row that something other than the sky may have.
const SKYLINE_TOP: usize = 72;
const STARS: usize = 110;
/// The city is the same each time.
const SEED: u64 = 31;

/// What a pixel is part of.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Part {
    Sky,
    Hills,
    House,
    /// The top row of a house, which catches the light of a burst.
    Roof,
    /// A lit window, and how bright it is, of 255.
    Window(u8),
    Shore,
    Lamp,
    Water,
}

struct Star {
    x: i32,
    y: i32,
    bright: f32,
    speed: f32,
    phase: f32,
}

pub struct Scene {
    parts: Vec<Part>,
    stars: Vec<Star>,
    /// The palette that `picture` was drawn with.
    palette: Option<Palette>,
    picture: Vec<u8>,
    /// How much of the glow each byte takes, from SKYLINE_TOP down.
    takes: Vec<u8>,
}

/// Puts a house with windows on the shore.
fn build(parts: &mut [Part], random: &mut Random, left: i32, width: i32, height: i32) {
    let bottom = HORIZON as i32 - 2;
    let top = bottom - height;
    for y in top..bottom {
        for x in left.max(0)..(left + width).min(WIDTH) {
            parts[y as usize * W + x as usize] = if y == top { Part::Roof } else { Part::House };
        }
    }
    let mut y = top + 3;
    while y < bottom - 2 {
        // On some floors nobody is at home.
        let lit = if random.chance(20) { 0 } else { 45 };
        for x in (left + 2..left + width - 2).step_by(3).filter(|x| (0..WIDTH).contains(x)) {
            if random.chance(lit) {
                parts[y as usize * W + x as usize] = Part::Window(random.between(90, 230) as u8);
            }
        }
        y += 4;
    }
}

/// How high the houses are along the shore: two hills of towers with low houses between them.
fn usual_height(x: f32) -> f32 {
    let hill = |middle: f32, width: f32| (-((x - middle) / width).powi(2)).exp();
    7.0 + 17.0 * hill(76.0, 42.0) + 21.0 * hill(236.0, 38.0)
}

fn lay_out(random: &mut Random) -> Vec<Part> {
    let mut parts = vec![Part::Sky; PIXELS];
    for x in 0..W {
        let along = x as f32;
        let hills = 117.0 - 7.0 * (along / 47.0 + 0.6).sin() - 3.5 * (along / 19.0).sin();
        for y in hills as usize..HORIZON {
            parts[y * W + x] = Part::Hills;
        }
        for y in HORIZON - 2..HORIZON {
            parts[y * W + x] = Part::Shore;
        }
        for y in HORIZON..H {
            parts[y * W + x] = Part::Water;
        }
    }
    let mut left = -3;
    while left < WIDTH {
        let width = random.between(8, 19);
        let height = usual_height(left as f32 + width as f32 / 2.0) * random.range(0.62, 1.2);
        let height = height as i32;
        build(&mut parts, random, left, width, height);
        if width > 11 && random.chance(45) {
            // A smaller storey on top.
            let height = height + random.between(3, 6);
            build(&mut parts, random, left + 3, width - 6, height);
        }
        left += width + if random.chance(30) { random.between(1, 5) } else { 0 };
    }
    // A slim tower on each side, with a mast.
    for (middle, height, mast) in [(82, 34, 9), (241, 40, 12)] {
        build(&mut parts, random, middle - 4, 9, height);
        build(&mut parts, random, middle - 2, 5, height + 4);
        for y in 0..mast {
            parts[(HORIZON - 2 - height as usize - 4 - y) * W + middle as usize] = Part::House;
        }
        parts[(HORIZON - 2 - height as usize - 4 - mast) * W + middle as usize] = Part::Window(255);
    }
    for x in (9..W).step_by(22) {
        parts[(HORIZON - 2) * W + x] = Part::Lamp;
    }
    parts
}

impl Scene {
    pub fn new() -> Scene {
        let mut random = Random::new(SEED);
        let parts = lay_out(&mut random);
        let stars = (0..STARS)
            .map(|number| Star {
                x: random.between(0, WIDTH - 1),
                // More of them high up, where the light of the city doesn't reach.
                y: (random.unit() * random.range(0.4, 1.0) * 112.0) as i32,
                bright: if number % 9 == 0 { random.range(0.55, 0.9) } else { random.range(0.1, 0.4) },
                speed: random.range(0.6, 2.4),
                phase: random.range(0.0, std::f32::consts::TAU),
            })
            .filter(|star| parts[star.y as usize * W + star.x as usize] == Part::Sky)
            .collect();
        let takes = vec![255; (H - SKYLINE_TOP) * W * 3];
        Scene { parts, stars, palette: None, picture: vec![0; PIXELS * 3], takes }
    }

    /// Draws the picture anew when the palette is another one.
    pub fn paint(&mut self, palette: &Palette) {
        if self.palette.as_ref() == Some(palette) {
            return;
        }
        self.palette = Some(*palette);
        for (at, part) in self.parts.iter().enumerate() {
            let (x, y) = (at % W, at / W);
            let sky = || mix(palette.night, palette.horizon, (y as f32 / HORIZON as f32).powf(1.8));
            let (color, takes): (Rgb, u8) = match part {
                Part::Sky => (sky(), 255),
                Part::Hills => (palette.hills, 130),
                Part::House => (palette.city, 105),
                Part::Roof => (mix(palette.city, palette.horizon, 0.7), 255),
                Part::Window(bright) => (mix(palette.city, palette.window, *bright as f32 / 255.0 * 0.8), 100),
                Part::Shore => (palette.city, 120),
                Part::Lamp => (palette.window, 120),
                Part::Water => {
                    let depth = (y - HORIZON) as f32 / (H - HORIZON) as f32;
                    (mix(palette.horizon, palette.water, (depth * 2.2).min(1.0) * 0.6 + 0.4), 70)
                }
            };
            self.picture[at * 3..at * 3 + 3].copy_from_slice(&shown(color, x, y));
            if y >= SKYLINE_TOP {
                let at = (at - SKYLINE_TOP * W) * 3;
                self.takes[at..at + 3].fill(takes);
            }
        }
    }

    /// Puts the light over the picture, and the stars that twinkle behind it.
    pub fn draw(&self, light: &mut Light, time: f32) {
        light.compose(&self.picture, &self.takes, SKYLINE_TOP);
        let Some(palette) = &self.palette else { return };
        for star in &self.stars {
            let strength = star.bright * (0.7 + 0.3 * (time * star.speed + star.phase).sin());
            light.add(star.x, star.y, palette.star, strength);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Part, Scene, H, SKYLINE_TOP, W};
    use crate::light::{Light, HORIZON};
    use crate::palette::{palette, tests::themes, COUNT};

    #[test]
    fn the_city_stands_on_the_shore_below_the_bursts() {
        let scene = Scene::new();
        assert!(scene.parts[..SKYLINE_TOP * W].iter().all(|part| *part == Part::Sky));
        assert!(scene.parts[HORIZON * W..].iter().all(|part| *part == Part::Water));
        let count = |wanted: fn(&Part) -> bool| scene.parts.iter().filter(|part| wanted(part)).count();
        assert!(count(|part| matches!(part, Part::Window(_))) > 60);
        assert!(count(|part| *part == Part::House) > 3000);
        assert_eq!(scene.parts.len(), W * H);
    }

    #[test]
    fn each_palette_has_a_picture_of_its_own() {
        let theme = &themes()[0];
        let mut scene = Scene::new();
        let mut before = Vec::new();
        for index in 0..COUNT {
            scene.paint(&palette(index, theme));
            assert_ne!(scene.picture, before);
            // Windows shine out of dark houses.
            let brightest = scene.picture[..HORIZON * W * 3].iter().max().unwrap();
            assert!(*brightest > 100, "{index}: {brightest}");
            before.clone_from(&scene.picture);
            scene.draw(&mut Light::new(), 1.0);
        }
    }
}
