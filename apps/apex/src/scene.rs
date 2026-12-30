//! Draws the rally from above. The road always leads up the screen, so the left key always turns to the left. What lies on the
//! road has a pattern: dashes are water, and dots are gravel.

use arcade::ui::{frame, gauge, hatch, text_in_middle, text_over, turned, BODY};
use arcade::{mix, put, put_score, Picture};
use qubix::{text_width, Canvas, Color, Rect, Theme};

use crate::car::KERB;
use crate::rules::{Rules, CHAIN_TIME, GOAL, MOST_BOOST};
use crate::track::{Surface, CHECKPOINT, STAGE};

pub const PANEL: i32 = 60;
const MIDDLE: i32 = 160;
/// Where the car is on the screen. Most of the picture is the road ahead.
const CAR_Y: i32 = BODY.y + 106;
const CAR: (f32, f32) = (14.0, 8.0);
/// The time gauge is full at this time.
const FULL_TIME: f32 = 30.0;
/// The most characters of a number of points in a panel.
const POINTS_ROOM: usize = 7;

/// The view: the place in the world that is at the car's height in the middle of the screen.
#[derive(Clone, Copy)]
struct View {
    x: f32,
    y: f32,
}

impl View {
    fn screen(self, (x, y): (f32, f32)) -> (f32, f32) {
        (MIDDLE as f32 + x - self.x, CAR_Y as f32 - (y - self.y))
    }
}

/// A number that looks random but belongs to a place, so that what lies there stays there.
fn noise(x: i32, y: i32) -> u32 {
    let mut bits = (x as u32).wrapping_mul(0x9e37_79b1) ^ (y as u32).wrapping_mul(0x85eb_ca77);
    bits ^= bits >> 15;
    bits = bits.wrapping_mul(0x2c1b_3c6d);
    bits ^ bits >> 13
}

fn is_on_field(x: i32, y: i32) -> bool {
    (PANEL..320 - PANEL).contains(&x) && (BODY.y..BODY.y + BODY.h).contains(&y)
}

fn draw_ground(picture: &mut Picture, rules: &Rules, view: View, theme: &Theme) {
    const CELL: i32 = 22;
    let (left, low) = (view.x as i32 - 110, view.y as i32 - 40);
    let quiet = mix(theme.wallpaper, theme.background, 110);
    for row in low.div_euclid(CELL)..=(low + BODY.h + 12).div_euclid(CELL) {
        for column in left.div_euclid(CELL)..=(left + 220).div_euclid(CELL) {
            let bits = noise(column, row);
            let place = (column * CELL + (bits >> 4 & 15) as i32, row * CELL + (bits >> 8 & 15) as i32);
            let road = rules.track.at(place.1 as f32);
            let away = (place.0 as f32 - road.middle).abs() * road.angle.cos() - road.half;
            let (x, y) = view.screen((place.0 as f32, place.1 as f32));
            let (x, y) = (x.round() as i32, y.round() as i32);
            if !is_on_field(x, y) {
                continue;
            }
            if away > 9.0 && bits.is_multiple_of(3) {
                // A tree: a ring of leaves around the light.
                let radius = 3 + (bits >> 12 & 1) as i32;
                arcade::ui::disc(picture, x, y, radius, quiet);
                arcade::ui::disc(picture, x - 1, y - 1, radius - 2, theme.wallpaper);
            } else if away > 2.0 {
                picture.set(x, y, quiet);
            }
        }
    }
}

fn draw_road(picture: &mut Picture, rules: &Rules, view: View, theme: &Theme) {
    let tarmac = mix(theme.tile, theme.wallpaper, 90);
    let gravel = mix(theme.tile, theme.wallpaper, 40);
    for y in BODY.y..BODY.y + BODY.h {
        let world = view.y + (CAR_Y - y) as f32;
        if world < 0.0 {
            continue;
        }
        let road = rules.track.at(world);
        let half = road.half / road.angle.cos();
        let kerb = KERB / 2.0 / road.angle.cos();
        let (middle, _) = view.screen((road.middle, world));
        let (left, right) = ((middle - half).round() as i32, (middle + half).round() as i32);
        let row = world.floor() as i32;
        let color = if road.surface == Surface::Gravel { gravel } else { tarmac };
        picture.fill(left, y, right - left, 1, color);
        // The kerbs are striped, so that they also show how fast the car is.
        let stripe = if row.div_euclid(6) % 2 == 0 { theme.text } else { theme.main };
        let width = kerb.ceil() as i32;
        picture.fill(left, y, width, 1, stripe);
        picture.fill(right - width, y, width, 1, stripe);
        let first = (left + width - MIDDLE) + view.x.floor() as i32;
        for (step, x) in (left + width..right - width).enumerate() {
            let place = first + step as i32;
            let is_marked = match road.surface {
                Surface::Tarmac => false,
                Surface::Wet => row % 5 == 0 && noise(place.div_euclid(7), row).is_multiple_of(3),
                Surface::Gravel => noise(place, row).is_multiple_of(11),
            };
            if is_marked {
                picture.set(x, y, theme.text);
            }
        }
        // A line of checks at each checkpoint, and a wider one at the end of a stage.
        let rows = if world % STAGE < 12.0 { 9.0 } else { 6.0 };
        let past = world % CHECKPOINT;
        if past < rows && world > 20.0 {
            for x in left + width..right - width {
                let is_light = ((x - left) / 3 + past as i32 / 3) % 2 == 0;
                picture.set(x, y, if is_light { theme.name } else { theme.background });
            }
        }
    }
}

fn draw_traces(picture: &mut Picture, rules: &Rules, view: View, theme: &Theme) {
    for skid in rules.skids.iter() {
        let (x, y) = view.screen((skid.x, skid.y));
        let (x, y) = (x.round() as i32, y.round() as i32);
        if is_on_field(x, y) && is_on_field(x + 1, y + 1) {
            picture.fill(x, y, 2, 2, theme.background);
        }
    }
    for puff in rules.puffs.iter() {
        let age = rules.age(&puff);
        let (x, y) = view.screen((puff.x, puff.y));
        let (x, y, radius) = (x.round() as i32, y.round() as i32, 2 + (age * 4.0) as i32);
        if age >= 1.0 {
            continue;
        }
        for (right, down) in (-radius..=radius).flat_map(|right| (-radius..=radius).map(move |down| (right, down))) {
            if right * right + down * down <= radius * radius && is_on_field(x + right, y + down) {
                picture.blend(x + right, y + down, theme.name, (110.0 * (1.0 - age)) as u8);
            }
        }
    }
}

fn draw_car(picture: &mut Picture, place: (f32, f32), heading: f32, theme: &Theme) {
    let dark = theme.background;
    // A dark edge keeps it apart from the road and the smoke.
    turned(picture, place, (CAR.0 + 2.0, CAR.1 + 2.0), heading, |_, _| Some(dark));
    turned(picture, place, CAR, heading, |along, across| {
        let aside = across.abs();
        Some(match along {
            along if aside > 3.1 && (3.0..6.0).contains(&along.abs()) => dark,
            along if (1.0..3.4).contains(&along) && aside < 2.8 => dark,
            along if (-4.6..-3.2).contains(&along) && aside < 2.8 => dark,
            along if along > 5.6 && aside > 1.6 => theme.name,
            _ if aside < 0.8 => theme.name,
            _ => theme.highlight,
        })
    });
}

/// Only the outline of a car, so that nobody takes the ghost for the car.
fn draw_ghost(picture: &mut Picture, rules: &Rules, view: View, theme: &Theme) {
    let Some((y, offset)) = rules.ghost_place() else { return };
    let road = rules.track.at(y);
    let (x, y) = view.screen((road.middle + offset / road.angle.cos(), y));
    if !is_on_field(x as i32, y as i32 - 8) || !is_on_field(x as i32, y as i32 + 8) {
        return;
    }
    turned(picture, (x, y), CAR, road.angle, |along, across| {
        let is_edge = along.abs() > CAR.0 / 2.0 - 1.2 || across.abs() > CAR.1 / 2.0 - 1.2;
        is_edge.then_some(theme.name)
    });
}

/// The sign for the next bend: one to three arrows to its side.
fn draw_sign(picture: &mut Picture, bend: i32, theme: &Theme) {
    if bend == 0 {
        return;
    }
    let (count, side) = (bend.abs(), bend.signum());
    let area = Rect::new(MIDDLE - 5 * count - 4, BODY.y + 4, 10 * count + 9, 15);
    picture.fill(area.x, area.y, area.w, area.h, theme.background);
    frame(picture, area, if count == 3 { theme.highlight } else { theme.main });
    let color = if count == 3 { theme.highlight } else { theme.name };
    for index in 0..count {
        let middle = MIDDLE + (2 * index - count + 1) * 5;
        for down in -4..=4i32 {
            picture.fill(middle + side * (2 - down.abs()) - 1, area.y + 7 + down, 3, 1, color);
        }
    }
}

/// Two rows in one frame, as there can be both at once. The boost that runs is solid, in the upper one. The one that the chain
/// only promises is striped, in the lower one, as a hard hit still takes it.
fn draw_boost(picture: &mut Picture, (x, y): (i32, i32), running: f32, pending: f32, theme: &Theme) {
    const ROW: i32 = 3;
    let frame = Rect::new(x, y, PANEL - 9, 2 * ROW + 5);
    gauge(picture, frame, 0.0, theme.icon, theme);
    let room = (frame.w - 4) as f32;
    let row = |index: i32, boost: f32| {
        let width = ((boost / MOST_BOOST).clamp(0.0, 1.0) * room).ceil() as i32;
        Rect::new(x + 2, y + 2 + index * (ROW + 1), width, ROW)
    };
    let (upper, lower) = (row(0, running), row(1, pending));
    picture.fill(upper.x, upper.y, upper.w, upper.h, theme.highlight);
    picture.fill(lower.x, lower.y, lower.w, lower.h, theme.icon);
    hatch(picture, lower, 3, theme.background);
}

fn draw_panels(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    for (x, line) in [(0, PANEL - 1), (320 - PANEL, 320 - PANEL)] {
        picture.fill(x, BODY.y, PANEL, BODY.h, theme.tile);
        picture.fill(line, BODY.y, 1, BODY.h, theme.main);
    }
    let is_short = rules.time < 5.0;
    let color = |is_lit: bool| if is_lit { theme.highlight } else { theme.icon };
    gauge(picture, Rect::new(4, BODY.y + 33, PANEL - 9, 8), rules.time / FULL_TIME, color(is_short), theme);
    let way = Rect::new(4, BODY.y + 79, PANEL - 9, 8);
    gauge(picture, way, rules.progress(), theme.icon, theme);
    for part in 1..3 {
        // The checkpoints of the stage.
        picture.fill(way.x + part * way.w / 3, way.y, 1, way.h, theme.name);
    }
    let chain = Rect::new(320 - PANEL + 5, BODY.y + 49, PANEL - 9, 8);
    gauge(picture, chain, rules.chain_left / CHAIN_TIME, theme.highlight, theme);
    draw_boost(picture, (chain.x, BODY.y + 79), rules.boost, rules.pending_boost(), theme);
}

pub fn draw(picture: &mut Picture, rules: &Rules, camera: f32, theme: &Theme) {
    let view = View { x: camera, y: rules.car.y };
    draw_ground(picture, rules, view, theme);
    draw_road(picture, rules, view, theme);
    draw_traces(picture, rules, view, theme);
    draw_ghost(picture, rules, view, theme);
    draw_car(picture, view.screen((rules.car.x, rules.car.y)), rules.car.heading, theme);
    draw_sign(picture, rules.track.next_bend(rules.car.y), theme);
    draw_panels(picture, rules, theme);
}

/// The stage, and up to the goal also how many there are to win.
fn stage<'a>(rules: &Rules, text: &'a mut String) -> &'a str {
    match rules.is_won() {
        true => put(text, format_args!("{}", rules.stage)),
        false => put(text, format_args!("{}/{GOAL}", rules.stage)),
    }
}

/// How far the car is behind the ghost or the target, with its sign. A minus is good.
fn difference<'a>(rules: &Rules, text: &'a mut String) -> &'a str {
    let tenths = (rules.behind() * 10.0).round().clamp(-999.0, 999.0) as i32;
    let sign = if tenths < 0 { '-' } else { '+' };
    put(text, format_args!("{sign}{}.{}s", tenths.abs() / 10, tenths.abs() % 10))
}

pub fn write(canvas: &mut Canvas, rules: &Rules, best: u32, message: Option<&str>, theme: &Theme, text: &mut String) {
    let lit = |is_lit: bool, usual: Color| if is_lit { theme.highlight } else { usual };
    let (west, east) = (PANEL / 2 - 1, 320 - PANEL / 2 + 1);
    let top = BODY.y;
    text_in_middle(canvas, west, top + 6, "Time", theme.text);
    let time = put(text, format_args!("{:.1}", rules.time));
    text_in_middle(canvas, west, top + 19, time, lit(rules.time < 5.0, theme.name));
    text_in_middle(canvas, west, top + 51, "Stage", theme.text);
    text_in_middle(canvas, west, top + 65, stage(rules, text), theme.name);
    let surface = rules.track.at(rules.car.y).surface;
    text_in_middle(canvas, west, top + 97, "Road", theme.text);
    text_in_middle(canvas, west, top + 111, surface.name(), lit(surface != Surface::Tarmac, theme.name));
    text_in_middle(canvas, east, top + 6, "Drift", theme.text);
    let is_drifting = rules.drift > 0.0;
    let drift = put_score(text, rules.drift.round() as u32, POINTS_ROOM);
    text_in_middle(canvas, east, top + 19, drift, lit(is_drifting, theme.disabled));
    let chain = put(text, format_args!("x{}", rules.multiplier()));
    text_in_middle(canvas, east, top + 33, chain, lit(is_drifting, theme.disabled));
    let has_boost = rules.boost > 0.0;
    text_in_middle(canvas, east, top + 65, "Boost", if has_boost { theme.highlight } else { theme.text });
    text_in_middle(canvas, east, top + 97, "Best", theme.text);
    let best = put_score(text, best.max(rules.score), POINTS_ROOM);
    text_in_middle(canvas, east, top + 111, best, theme.name);
    // On both sides of the sign for the bends.
    let than = if rules.ghost.is_some() { "Ghost" } else { "Target" };
    text_over(canvas, PANEL + 4, top + 6, than, theme.text, theme.background);
    let color = lit(rules.behind() > 0.0, theme.name);
    let difference = difference(rules, text);
    text_over(canvas, 320 - PANEL - 4 - text_width(difference), top + 6, difference, color, theme.background);
    for (index, line) in message.into_iter().flat_map(str::lines).enumerate() {
        let x = MIDDLE - text_width(line) / 2;
        text_over(canvas, x, top + 26 + 13 * index as i32, line, theme.name, theme.background);
    }
}

/// A bend with a car that slides through it, for the menu.
pub fn draw_sample(picture: &mut Picture, area: Rect, theme: &Theme) {
    let middle = |y: i32| {
        let part = y as f32 / area.h as f32;
        area.x as f32 + 78.0 - 52.0 * part * part * (3.0 - 2.0 * part)
    };
    for y in 0..area.h {
        let x = middle(y) as i32;
        let stripe = if y / 5 % 2 == 0 { theme.text } else { theme.main };
        picture.fill(x - 24, area.y + y, 48, 1, mix(theme.tile, theme.wallpaper, 90));
        picture.fill(x - 24, area.y + y, 3, 1, stripe);
        picture.fill(x + 21, area.y + y, 3, 1, stripe);
        if y > 26 {
            for side in [-6, 3] {
                picture.fill(x + side + 4, area.y + y, 2, 1, theme.background);
            }
        }
    }
    draw_car(picture, (middle(20) + 2.0, (area.y + 21) as f32), 1.1, theme);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::car::Input;
    use arcade::testing::themes;

    #[test]
    fn the_difference_has_a_sign_and_the_stage_its_goal() {
        let mut rules = Rules::new(1);
        let mut text = String::new();
        rules.car.y = STAGE / 2.0;
        rules.stage_time = -rules.behind();
        for (seconds, wanted) in [(0.0, "+0.0s"), (-0.04, "+0.0s"), (0.04, "+0.0s"), (-1.26, "-1.3s"), (12.3, "+12.3s")]
        {
            let start = rules.stage_time;
            rules.stage_time += seconds;
            assert_eq!(difference(&rules, &mut text), wanted);
            rules.stage_time = start;
        }
        rules.stage_time = 9999.0;
        assert_eq!(difference(&rules, &mut text), "+99.9s");
        assert_eq!(stage(&rules, &mut text), "1/5");
        rules.stage = GOAL + 1;
        assert_eq!(stage(&rules, &mut text), "6");
    }

    #[test]
    fn the_boost_that_runs_and_the_one_to_come_never_hide_each_other() {
        for theme in &themes() {
            for (running, pending) in [(1.784, 1.0), (1.0, 2.0), (3.0, 3.0), (0.0, 1.0), (2.0, 0.0)] {
                let mut picture = Picture::new();
                draw_boost(&mut picture, (0, 0), running, pending, theme);
                let count = |color: Color| {
                    (0..320 * 20).filter(|at| picture.get(at % 320, at / 320) == Some(color)).count() as f32
                };
                let (solid, striped) = (count(theme.highlight), count(theme.icon));
                // Each pixel of the width has three in its row, and the stripes leave two of them.
                let width = |boost: f32| (boost / MOST_BOOST * (PANEL - 13) as f32).ceil();
                assert_eq!((solid, striped), (3.0 * width(running), 2.0 * width(pending)), "{running} {pending}");
            }
        }
    }

    #[test]
    fn the_road_and_the_car_stay_between_the_panels() {
        for theme in &themes() {
            let mut rules = Rules::new(2);
            for step in 0..1200 {
                rules.step(Input { gas: true, ..Input::default() });
                if step % 60 == 0 {
                    let mut picture = Picture::new();
                    picture.clear(theme.background);
                    draw(&mut picture, &rules, rules.car.x, theme);
                    assert_eq!(picture.get(2, BODY.y + 2), Some(theme.tile));
                    assert_eq!(picture.get(MIDDLE, BODY.y - 1), Some(theme.background));
                    assert_eq!(picture.get(MIDDLE, BODY.y + BODY.h), Some(theme.background));
                }
            }
        }
    }
}
