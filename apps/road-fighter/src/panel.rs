//! The instruments beside the road, the picture of the start, and the cards over the race. The shapes go into the picture,
//! and the texts onto the canvas after it.

use arcade::{mix, scaled, Picture, HEIGHT, WIDTH};
use qubix::{cap_height, text_width, Canvas, Color, Font, Rect, Theme};

use crate::art;
use crate::controls::Driving;
use crate::effects::shown_stage;
use crate::race::{top_speed, Phase, Race, CAR_LENGTH, FULL, LOW};
use crate::road::{WORLD_LEFT, WORLD_RIGHT};
use crate::scene::{turned, Inks, Paint, BOTTOM, CAR_ROW, TOP};
use crate::stage::LEVELS;

/// The text of an instrument begins here, 8 characters wide.
const LEFT: i32 = 2;
const RIGHT: i32 = WORLD_RIGHT + 3;
const WIDE: i32 = 63;
const SPEED_STEPS: i32 = 13;
const FUEL_STEPS: i32 = 12;
/// The road at the start.
const BAND_TOP: i32 = 58;
const BAND_HEIGHT: i32 = 36;
/// The two ways to drive, in the columns of the levels below them.
const DRIVING_TOP: i32 = 99;
const DRIVING_HEIGHT: i32 = 17;
const BOXES_TOP: i32 = 118;
const BOX_WIDTH: i32 = 100;
const BOX_HEIGHT: i32 = 33;

/// The middle of the card over the race.
pub struct Card {
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
}

pub fn text_in_middle(canvas: &mut Canvas, middle: i32, y: i32, text: &str, color: Color) {
    canvas.text(middle - text_width(text) / 2, y, text, color);
}

/// Text with a dark edge, for over the race.
fn text_over(canvas: &mut Canvas, x: i32, y: i32, text: &str, color: Color, edge: Color) {
    for (right, down) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
        canvas.text(x + right, y + down, text, edge);
    }
    canvas.text(x, y, text, color);
}

fn is_low(race: &Race) -> bool {
    race.fuel < LOW && race.phase != Phase::Over
}

/// A low gauge blinks, faster when it is almost empty.
fn is_blinking(race: &Race) -> bool {
    let rate = if race.fuel < LOW / 2.0 { 6.0 } else { 3.0 };
    is_low(race) && (race.time * rate) as i32 & 1 == 0
}

/// The shapes of the instruments.
pub fn draw_instruments(picture: &mut Picture, race: &Race, theme: &Theme, inks: &Inks) {
    let height = BOTTOM - TOP;
    picture.fill(0, TOP, WORLD_LEFT, height, theme.background);
    picture.fill(WORLD_RIGHT, TOP, WIDTH - WORLD_RIGHT, height, theme.background);
    for x in [WORLD_LEFT - 1, WORLD_RIGHT] {
        picture.fill(x, TOP, 1, height, theme.wallpaper);
    }
    // The speed: bars that grow, and the last ones are bright.
    let lit = (race.speed / top_speed(race.stage) * SPEED_STEPS as f32).round() as i32;
    for step in 0..SPEED_STEPS {
        let tall = 4 + step * 9 / (SPEED_STEPS - 1);
        let color = match (step < lit, step >= SPEED_STEPS - 4) {
            (true, true) => theme.highlight,
            (true, false) => theme.icon,
            (false, _) => theme.tile,
        };
        picture.fill(LEFT + step * 5, TOP + 66 - tall, 4, tall, color);
    }
    // The fuel, with a mark where the warning begins.
    let y = TOP + 88;
    let edge = if is_blinking(race) { theme.highlight } else { theme.wallpaper };
    picture.fill(LEFT, y, WIDE, 14, edge);
    picture.fill(LEFT + 1, y + 1, WIDE - 2, 12, theme.background);
    let filled = (race.fuel / FULL * FUEL_STEPS as f32).ceil() as i32;
    for step in 0..FUEL_STEPS {
        let color = if step >= filled {
            theme.tile
        } else if is_low(race) {
            theme.highlight
        } else {
            theme.icon
        };
        picture.fill(LEFT + 2 + step * 5, y + 2, 4, 10, color);
    }
    // The fuel cars in a row, up to five.
    for place in 0..5 {
        let is_caught = place < race.in_a_row as i32;
        picture.sprite(&art::DROP, LEFT + 2 + place * 13, TOP + 118, 0, |mark| {
            Some(match (is_caught, mark) {
                (true, b'l') => theme.name,
                (true, _) => theme.highlight,
                (false, _) => theme.wallpaper,
            })
        });
    }
    // How far the stage has come.
    let y = TOP + 37;
    let done = (race.progress() * (WIDE - 8) as f32) as i32;
    picture.fill(RIGHT, y + 2, WIDE, 3, theme.tile);
    picture.fill(RIGHT, y + 2, done, 3, theme.icon);
    picture.fill(RIGHT + done, y - 1, 7, 9, theme.background);
    picture.fill(RIGHT + done + 1, y, 5, 7, theme.highlight);
    picture.fill(RIGHT + done + 2, y + 2, 3, 2, scaled(inks.dark, 0.6));
    for down in 0..9 {
        for right in 0..2 {
            let color = if (down / 2 + right) & 1 == 0 { theme.name } else { theme.disabled };
            picture.set(RIGHT + WIDE - 2 + right, y - 1 + down, color);
        }
    }
}

/// Beside the road there is room for 8 characters, so a high number gets a shorter word.
pub fn stage_label(stage: usize) -> String {
    match shown_stage(stage) {
        shown @ ..=99 => format!("Stage {shown}"),
        shown => format!("St. {shown}"),
    }
}

/// It fits into 8 characters too, and gives up the hundreds of metres for that when it is long.
pub fn distance(metres: u32) -> String {
    match metres / 1000 {
        kilometres @ ..=999 => format!("{kilometres}.{} km", metres % 1000 / 100),
        kilometres => format!("{} km", kilometres.min(99_999)),
    }
}

/// The texts of the instruments. `best` is the best score of this level before the race.
pub fn write_instruments(canvas: &mut Canvas, race: &Race, theme: &Theme, best: u32) {
    let small = |canvas: &mut Canvas, x: i32, y: i32, text: &str, color: Color| canvas.text(x, TOP + y, text, color);
    small(canvas, LEFT, 5, "Speed", theme.text);
    let speed = format!("{}", race.speed.round() as u32);
    let right = LEFT + WIDE - 6;
    canvas.text_in(Font::Clock, right - 16 * speed.len() as i32, TOP + 19, &speed, theme.name);
    canvas.text_right(right, TOP + 41, "km/h", theme.disabled);
    let label = if is_low(race) { "Low Fuel" } else { "Fuel" };
    let color = if is_blinking(race) { theme.highlight } else { theme.text };
    small(canvas, LEFT, 74, label, color);
    small(canvas, LEFT, 105, "In a Row", theme.disabled);
    small(canvas, RIGHT, 5, &stage_label(race.stage), theme.text);
    small(canvas, RIGHT, 20, race.here().name, theme.name);
    small(canvas, RIGHT, 51, &distance(race.metres()), theme.text);
    small(canvas, RIGHT, 74, "Score", theme.text);
    small(canvas, RIGHT, 87, &race.score.to_string(), theme.highlight);
    small(canvas, RIGHT, 105, "Best", theme.text);
    small(canvas, RIGHT, 118, &best.max(race.score).to_string(), theme.name);
}

/// The points that rise beside the car, and the message below it.
pub fn write_over_race(
    canvas: &mut Canvas,
    race: &Race,
    points: &[crate::effects::Points],
    message: Option<&str>,
    theme: &Theme,
) {
    let edge = scaled(theme.background, 0.6);
    for shown in points {
        let text = format!("+{}", shown.value);
        let width = text_width(&text);
        let x = (race.place.x as i32 - width / 2).clamp(WORLD_LEFT + 3, WORLD_RIGHT - 3 - width);
        let y = CAR_ROW - CAR_LENGTH as i32 / 2 - 15 - (shown.age * 26.0) as i32;
        text_over(canvas, x, y, &text, theme.highlight, edge);
    }
    if let Some(text) = message {
        let middle = (WORLD_LEFT + WORLD_RIGHT) / 2;
        let width = text_width(text) + 10;
        let height = cap_height(Font::Mono) + 4;
        canvas.fill(Rect::new(middle - width / 2, BOTTOM - height, width, height), theme.tile);
        canvas.fill(Rect::new(middle - width / 2, BOTTOM - height, 2, height), theme.highlight);
        canvas.fill(Rect::new(middle + width - width / 2 - 2, BOTTOM - height, 2, height), theme.highlight);
        text_in_middle(canvas, middle, BOTTOM - height + 2, text, theme.name);
    }
}

/// Darkens the whole race behind a card, and draws the card.
pub fn draw_card(picture: &mut Picture, theme: &Theme, card: &Card) {
    for y in TOP..BOTTOM {
        for x in WORLD_LEFT..WORLD_RIGHT {
            picture.blend(x, y, theme.background, 110);
        }
    }
    let Card { x, y, width, height } = *card;
    picture.fill(x - 1, y - 1, width + 2, height + 2, theme.background);
    picture.fill(x, y, width, height, theme.main);
    picture.fill(x + 1, y + 1, width - 2, height - 2, theme.tile);
}

fn draw_name(picture: &mut Picture, inks: &Inks) {
    const TEXT: &str = "Road Fighter";
    const DOT: i32 = 4;
    let letter = |wanted: char| art::LETTERS.iter().find(|(name, _)| *name == wanted).map(|(_, sprite)| sprite);
    let width = |wanted: char| letter(wanted).map_or(3, |sprite| sprite.width());
    let total: i32 = TEXT.chars().map(|c| (width(c) + 1) * DOT).sum::<i32>() - DOT;
    let deep = mix(inks.player, inks.dark, 170);
    // The shadow first, for all letters, so that it covers none.
    for (is_shadow, away) in [(true, 3), (false, 0)] {
        let mut left = (WIDTH - total) / 2 - 4;
        for c in TEXT.chars() {
            let Some(sprite) = letter(c) else {
                left += (width(c) + 1) * DOT;
                continue;
            };
            for (row, dots) in sprite.rows.iter().enumerate() {
                for (column, _) in dots.bytes().enumerate().filter(|(_, dot)| *dot == b'#') {
                    for down in 0..DOT {
                        let y = row as i32 * DOT + down;
                        // It leans forward, and the light runs through it in stripes.
                        let x = left + column as i32 * DOT + (28 - y) / 4;
                        let color = match (is_shadow, y) {
                            (true, _) => deep,
                            (_, 0..=9) => mix(inks.player, inks.light, 215 - y as u8 * 12),
                            (_, 14) | (_, 19) | (_, 24) => mix(inks.player, inks.dark, 70),
                            _ => inks.player,
                        };
                        picture.fill(x + away, TOP + 4 + y + away, DOT, 1, color);
                    }
                }
            }
            left += (width(c) + 1) * DOT;
        }
    }
}

fn box_left(index: usize) -> i32 {
    let gap = 5;
    let all = LEVELS.len() as i32 * (BOX_WIDTH + gap) - gap;
    (WIDTH - all) / 2 + index as i32 * (BOX_WIDTH + gap)
}

/// A box for a choice, in one of the three columns.
fn draw_box(picture: &mut Picture, theme: &Theme, column: usize, (y, height): (i32, i32), is_chosen: bool) {
    let x = box_left(column);
    picture.fill(x, y, BOX_WIDTH, height, if is_chosen { theme.highlight } else { theme.tile });
    let inner = if is_chosen { 2 } else { 1 };
    let fill = if is_chosen { mix(theme.tile, theme.highlight, 40) } else { theme.background };
    picture.fill(x + inner, y + inner, BOX_WIDTH - 2 * inner, height - 2 * inner, fill);
}

/// The picture of the start: the name, a road with cars that race to the right, and a box for each way to drive and for
/// each level.
pub fn draw_start(picture: &mut Picture, theme: &Theme, inks: &Inks, level: usize, driving: Driving) {
    picture.fill(0, 0, WIDTH, HEIGHT, theme.background);
    draw_name(picture, inks);
    let road = mix(inks.dark, inks.tile, 190);
    picture.fill(0, BAND_TOP, WIDTH, BAND_HEIGHT, road);
    for x in 0..WIDTH {
        let kerb = if x.rem_euclid(16) < 8 { inks.warm } else { inks.light };
        picture.fill(x, BAND_TOP - 3, 1, 3, kerb);
        picture.fill(x, BAND_TOP + BAND_HEIGHT, 1, 3, kerb);
        if x.rem_euclid(30) < 14 {
            picture.fill(x, BAND_TOP + BAND_HEIGHT / 2 - 1, 1, 2, mix(road, inks.light, 170));
        }
    }
    let turn = std::f32::consts::FRAC_PI_2;
    let cars = [
        (&art::TRUCK, 34, 9, Paint::traffic(inks, 1)),
        (&art::CAR, 106, 27, Paint::traffic(inks, 0)),
        (&art::PLAYER, 196, 11, Paint::player(inks)),
        (&art::WEAVER, 262, 27, Paint::traffic(inks, 2)),
        (&art::SMALL, 302, 9, Paint::traffic(inks, 3)),
    ];
    for (sprite, x, down, paint) in cars {
        let (length, width) = (sprite.height(), sprite.width());
        let y = BAND_TOP + down;
        for row in 0..width - 1 {
            for column in 1..length - 1 {
                picture.blend(x - length / 2 + column + 2, y - width / 2 + row + 3, inks.dark, 120);
            }
        }
        turned(picture, sprite, x, y, turn, |mark| paint.color(inks, mark));
    }
    // The wind behind the player's car.
    for (row, start, length) in [(-5, 60, 44), (-2, 40, 26), (1, 76, 60), (4, 52, 36)] {
        let end = 196 - CAR_LENGTH as i32 / 2 - 4;
        for step in 0..length {
            let part = 170 - step * 170 / length;
            picture.blend(end - step - (start - 40) / 8, BAND_TOP + 11 + row, inks.player, part as u8);
        }
    }
    for (index, choice) in Driving::ALL.into_iter().enumerate() {
        draw_box(picture, theme, index + 1, (DRIVING_TOP, DRIVING_HEIGHT), choice == driving);
    }
    for index in 0..LEVELS.len() {
        draw_box(picture, theme, index, (BOXES_TOP, BOX_HEIGHT), index == level);
    }
}

/// The two ways to drive with the keys that choose one, the names of the levels and their best scores.
pub fn write_start(canvas: &mut Canvas, theme: &Theme, level: usize, driving: Driving, bests: [u32; LEVELS.len()]) {
    const CHANGE: &str = "W/S";
    let left = box_left(0);
    let width = text_width(CHANGE) + 6;
    canvas.fill(Rect::new(left, DRIVING_TOP, width, DRIVING_HEIGHT), theme.main);
    canvas.text(left + 3, DRIVING_TOP + 4, CHANGE, theme.text_on_main);
    canvas.text(left + width + 6, DRIVING_TOP + 4, "Driving", theme.text);
    for (index, choice) in Driving::ALL.into_iter().enumerate() {
        let color = if choice == driving { theme.name } else { theme.text };
        text_in_middle(canvas, box_left(index + 1) + BOX_WIDTH / 2, DRIVING_TOP + 4, choice.name(), color);
    }
    for (index, best) in bests.into_iter().enumerate() {
        let middle = box_left(index) + BOX_WIDTH / 2;
        let (name, score) = if index == level { (theme.name, theme.highlight) } else { (theme.text, theme.disabled) };
        text_in_middle(canvas, middle, BOXES_TOP + 5, LEVELS[index].name, name);
        let text = if best == 0 { "No Score".to_string() } else { best.to_string() };
        text_in_middle(canvas, middle, BOXES_TOP + 19, &text, score);
    }
}
