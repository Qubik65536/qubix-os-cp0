//! Draws the show: every star, trail and rocket as light over the scene, then the water, and the boat from which the
//! user launches.

use arcade::{Sprite, WIDTH};

use crate::light::{Light, HORIZON};
use crate::palette::{mix, Palette, Rgb};
use crate::patterns::{trail_of, EMBER, FLASH_SECONDS, WHITE};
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
    let white = palette.tones[WHITE as usize];
    let ember = palette.tones[EMBER as usize];
    scene.paint(palette);
    light.fade(steps);
    let seen = |tone: u8, heat: f32| -> Rgb { mix(palette.tones[tone as usize], white, heat * 0.85) };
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
        if steps > 0 {
            light.trail((rocket.drawn_x, rocket.drawn_y), (rocket.x, rocket.y), ember, 0.75);
        }
        (rocket.drawn_x, rocket.drawn_y) = (rocket.x, rocket.y);
        light.glow(rocket.x, rocket.y, ember, ROCKET_GLOW);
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
        light.star(rocket.x, rocket.y, mix(ember, white, 0.7), 1.2);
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
    use crate::palette::{palette, tests::themes, COUNT};
    use crate::particles::{MAX_PARTICLES, STEP};
    use crate::patterns::Pattern;
    use crate::scene::Scene;
    use crate::show::{Show, PACES};
    use arcade::Random;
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
