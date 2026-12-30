//! Draws the show: every star, trail and rocket as light over the scene, then the water, and the boat from which the
//! user launches.

use arcade::{Sprite, WIDTH};

use crate::light::{Light, HORIZON};
use crate::palette::{mix, Palette, Rgb};
use crate::patterns::{heat_of, trail_of, FLASH_SECONDS};
use crate::scene::Scene;
use crate::show::Show;

/// How much a star, a rocket and the flash of a burst light up the sky around them.
const STAR_GLOW: f32 = 0.16;
const ROCKET_GLOW: f32 = 0.8;
const FLASH_GLOW: f32 = 9.0;
/// How much it lights up all that is far around.
const FLASH_LIGHT: f32 = 0.55;

/// The boat: the lantern, the deck and the hull.
const BOAT: Sprite =
    Sprite::new(&["......*......", "......#......", ".###########.", "=============", ".===========."]);
/// It lies in the water, and the lantern is above the shore.
const BOAT_TOP: i32 = HORIZON as i32 + 1;

/// Draws the show into the light. `steps` says how many steps it made since the last time.
pub fn draw(light: &mut Light, scene: &mut Scene, show: &mut Show, palette: &Palette, time: f32, steps: u32) {
    scene.paint(palette);
    light.fade(steps);
    let seen = |tone: u8, heat: f32| -> Rgb {
        mix(palette.tones[tone as usize], palette.tones[heat_of(tone) as usize], heat * 0.85)
    };
    for star in show.pool.iter_mut() {
        let strength = star.light();
        let color = seen(star.tone_now(), star.heat());
        if steps > 0 && star.trail > 0.0 {
            let left = seen(star.trail_tone.unwrap_or(trail_of(star.tone_now())), star.heat());
            light.trail((star.drawn_x, star.drawn_y), (star.x, star.y), left, strength.min(1.0) * star.trail);
        }
        (star.drawn_x, star.drawn_y) = (star.x, star.y);
        light.glow(star.x, star.y, color, strength * STAR_GLOW);
    }
    for rocket in &mut show.rockets {
        let tone = rocket.colours.rocket();
        if steps > 0 {
            light.trail((rocket.drawn_x, rocket.drawn_y), (rocket.x, rocket.y), seen(trail_of(tone), 0.0), 0.75);
        }
        (rocket.drawn_x, rocket.drawn_y) = (rocket.x, rocket.y);
        light.glow(rocket.x, rocket.y, seen(tone, 0.0), ROCKET_GLOW);
    }
    for flash in &show.effects.flashes {
        let left = 1.0 - flash.age / FLASH_SECONDS;
        let color = seen(flash.tone, left * left);
        light.glow(flash.x, flash.y, color, flash.power * FLASH_GLOW * left * left);
        light.flash(flash.x, flash.y, color, flash.power * FLASH_LIGHT * left * left);
    }
    scene.draw(light, time);
    for star in show.pool.iter() {
        light.star(star.x, star.y, seen(star.tone_now(), star.heat()), star.light());
    }
    for rocket in &show.rockets {
        light.star(rocket.x, rocket.y, seen(rocket.colours.rocket(), 0.8), 1.2);
    }
    light.reflect(time);
    draw_boat(light, show.place, palette, time);
}

fn draw_boat(light: &mut Light, place: f32, palette: &Palette, time: f32) {
    let left = place.round() as i32 - BOAT.width() / 2;
    for (y, row) in BOAT.rows.iter().enumerate() {
        for (x, mark) in row.bytes().enumerate() {
            let (x, y) = (left + x as i32, BOAT_TOP + y as i32);
            let color = match mark {
                b'#' => mix(palette.city, palette.window, 0.45),
                b'=' => mix(palette.city, palette.window, 0.16),
                b'*' => palette.window,
                _ => continue,
            };
            light.put(x, y, color);
        }
    }
    let (x, flicker) = (left + BOAT.width() / 2, 0.42 + 0.06 * (time * 7.0).sin());
    for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
        light.add(x + dx, BOAT_TOP + dy, palette.window, flicker);
    }
    // The lantern draws a broken line on the water.
    for row in 1..9 {
        let y = BOAT_TOP + BOAT.height() + row;
        let sway = ((time * 2.0 + row as f32 * 1.3).sin() * 1.2) as i32;
        for dx in -1..=1 {
            light.add((x + sway + dx).clamp(0, WIDTH - 1), y, palette.window, 0.3 - row as f32 * 0.03);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::draw;
    use crate::light::Light;
    use crate::palette::{find, name_of, palette, preferred, tests::themes, COUNT};
    use crate::particles::{MAX_PARTICLES, STEP};
    use crate::patterns::Pattern;
    use crate::scene::Scene;
    use crate::show::{Show, PACES};
    use arcade::{Random, WIDTH};
    use std::ops::Range;
    use std::time::Instant;

    #[test]
    fn a_burst_lights_the_sky_the_city_and_the_water_in_every_palette() {
        let sum = |light: &Light, x0: usize, y0: usize| -> u32 {
            (y0..y0 + 10)
                .flat_map(|y| (x0..x0 + 60).map(move |x| (x, y)))
                .fold(0, |sum, (x, y)| sum + light.at(x, y).iter().map(|value| *value as u32).sum::<u32>())
        };
        for theme in &themes() {
            for index in 0..COUNT {
                let palette = palette(index, theme);
                let (mut light, mut scene) = (Light::new(), Scene::new());
                let mut show = Show::new(Random::new(1));
                show.launch(Some(Pattern::Peony));
                draw(&mut light, &mut scene, &mut show, &palette, 0.0, 1);
                let places = [(130, 40), (130, 118), (130, 158)];
                let dark = places.map(|(x, y)| sum(&light, x, y));
                while show.effects.bursts == 0 {
                    show.step(false, 0);
                    draw(&mut light, &mut scene, &mut show, &palette, 0.0, 1);
                }
                for _ in 0..8 {
                    show.step(false, 0);
                    draw(&mut light, &mut scene, &mut show, &palette, 0.0, 1);
                }
                for ((x, y), dark) in places.into_iter().zip(dark) {
                    assert!(sum(&light, x, y) > dark + 600, "{} at {x}, {y}: {dark}", palette.name);
                }
            }
        }
    }

    /// The hues of a colour in degrees, below 0 for a red that is nearly pink, and how strong it is at least.
    type Band = (Range<f32>, f32);
    const ORANGES: Band = (10.0..36.0, 0.35);
    const SLATE_BLUES: Band = (195.0..222.0, 0.0);
    const REDS: Band = (-12.0..18.0, 0.35);
    const GOLDS: Band = (28.0..52.0, 0.35);

    /// What the lit pixels of the sky show, in parts of 100: the first colour, the second one, any other colour, and no
    /// colour.
    fn seen(palette_index: usize, [first, second]: [Band; 2], seed: u64, seconds: f32) -> [f32; 4] {
        let palette = palette(palette_index, &themes()[0]);
        let (mut light, mut scene, mut show) = (Light::new(), Scene::new(), Show::new(Random::new(seed)));
        show.preferred = preferred(palette_index);
        let mut counts = [0u32; 4];
        for frame in 0..(seconds / STEP) as usize / 2 {
            show.step(true, 2);
            show.step(true, 2);
            draw(&mut light, &mut scene, &mut show, &palette, 0.0, 2);
            if frame % 15 != 0 {
                continue;
            }
            for (x, y) in (0..70).flat_map(|y| (0..WIDTH as usize).map(move |x| (x, y))) {
                let [red, green, blue] = light.at(x, y).map(f32::from);
                let (most, least) = (red.max(green).max(blue), red.min(green).min(blue));
                if most < 110.0 {
                    continue;
                }
                let hue = if most == red {
                    60.0 * (green - blue) / (most - least).max(1.0)
                } else if most == green {
                    120.0 + 60.0 * (blue - red) / (most - least).max(1.0)
                } else {
                    240.0 + 60.0 * (red - green) / (most - least).max(1.0)
                };
                let strength = (most - least) / most;
                let is_in = |(hues, least): &Band| hues.contains(&hue) && strength >= *least;
                let kind = match strength {
                    0.0..0.2 => 3,
                    _ if is_in(&first) => 0,
                    _ if is_in(&second) => 1,
                    _ => 2,
                };
                counts[kind] += 1;
            }
        }
        let all: u32 = counts.iter().sum();
        counts.map(|count| 100.0 * count as f32 / all as f32)
    }

    #[test]
    fn the_sky_of_the_qubix_palette_shows_mostly_orange_and_slate_blue() {
        for seed in 1..3 {
            let [orange, blue, other, none] = seen(0, [ORANGES, SLATE_BLUES], seed, 240.0);
            assert!(orange + blue > 52.0, "{seed}: {orange} orange and {blue} blue of 100");
            assert!(orange > 25.0 && blue > 12.0, "{seed}: {orange} orange and {blue} blue of 100");
            // It is still varied, and not white.
            assert!(other > 10.0 && none < 20.0, "{seed}: {other} others and {none} without a colour of 100");
            let [orange, blue, ..] = seen(1, [ORANGES, SLATE_BLUES], seed, 240.0);
            assert!(orange + blue < 45.0, "{seed}: {} has {orange} orange and {blue} blue of 100", name_of(1));
        }
    }

    #[test]
    fn the_sky_of_red_gold_shows_mostly_red_and_gold() {
        let index = find("Red-Gold").unwrap();
        for seed in 1..3 {
            let [red, gold, other, none] = seen(index, [REDS, GOLDS], seed, 240.0);
            assert!(red + gold > 60.0, "{seed}: {red} red and {gold} gold of 100");
            // Red is the first in the name, and gold still shows.
            assert!(red > gold && gold > 20.0, "{seed}: {red} red and {gold} gold of 100");
            assert!(other > 10.0 && none < 20.0, "{seed}: {other} others and {none} without a colour of 100");
        }
    }

    /// Not a check, but the numbers of the README: run it with
    /// `cargo test --release -- --ignored --nocapture measure`.
    #[test]
    #[ignore = "It measures the time, and checks nothing."]
    fn measure_a_full_sky() {
        let palette = palette(0, &themes()[0]);
        let (mut light, mut scene) = (Light::new(), Scene::new());
        for (name, wanted) in [("A usual sky", 300), ("A full sky", MAX_PARTICLES - 200)] {
            let mut show = Show::new(Random::new(1));
            let (mut steps, mut frames) = (0.0f64, Vec::new());
            let mut counted = 0;
            while frames.len() < 500 {
                // A rocket in the air counts for what it will become.
                while show.pool.len() + show.rockets.len() * 60 < wanted + 60 && show.launch(None).is_some() {}
                let start = Instant::now();
                show.step(false, PACES.len() - 1);
                show.step(false, PACES.len() - 1);
                let moved = start.elapsed();
                let start = Instant::now();
                draw(&mut light, &mut scene, &mut show, &palette, frames.len() as f32 * STEP * 2.0, 2);
                std::hint::black_box(light.finish());
                if show.pool.len() + 200 > wanted && show.pool.len() < wanted + 200 {
                    steps += moved.as_secs_f64() * 1e6;
                    frames.push(start.elapsed().as_secs_f64() * 1e6);
                    counted += show.pool.len();
                }
            }
            let count = frames.len();
            frames.sort_by(f64::total_cmp);
            println!(
                "{name}: {} particles, {:.0} us for two steps, {:.0} us for a drawing, {:.0} us in the slowest of 100",
                counted / count,
                steps / count as f64,
                frames.iter().sum::<f64>() / count as f64,
                frames[count * 99 / 100]
            );
        }
    }
}
