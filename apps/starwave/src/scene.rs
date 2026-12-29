//! Draws the battle and the panel beside it. The ship of the player has the highlight of the theme, as in the other games,
//! and one that dives has a mark over it.

use arcade::ui::{gauge, text_in_middle, text_over, BODY};
use arcade::{mix, put, Picture, Random, Sprite};
use qubix::{text_width, Canvas, Color, Rect, Theme};

use crate::art::{ENEMIES, GIFTS, PLAYER, SAUCER};
use crate::rules::{Burst, Rules, BURST_MS, COLUMNS, POWER_MS, ROWS, SAUCER_Y, SHIP_Y, WIDTH};
use crate::shield;

const TOP: i32 = BODY.y;
const PANEL: Rect = Rect::new(WIDTH as i32 + 2, TOP + 2, 50, BODY.h - 4);
const PANEL_MIDDLE: i32 = PANEL.x + 1 + PANEL.w / 2;

/// The colours of a ship: its body, its light parts and its dark ones.
fn paint(body: Color, theme: &Theme) -> impl Fn(u8) -> Option<Color> {
    let (light, dark) = (theme.name, theme.background);
    move |mark| {
        Some(match mark {
            b'l' => light,
            b'd' => dark,
            _ => body,
        })
    }
}

/// Draws a sprite around its middle.
fn put_sprite(picture: &mut Picture, sprite: &Sprite, (x, y): (f32, f32), color: impl Fn(u8) -> Option<Color>) {
    let (left, top) = (x.round() as i32 - sprite.width() / 2, y.round() as i32 - sprite.height() / 2);
    picture.sprite(sprite, left, TOP + top, 0, color);
}

fn draw_stars(picture: &mut Picture, theme: &Theme) {
    let mut random = Random::new(77);
    for index in 0..46 {
        let (x, y) = (random.below(WIDTH as u32) as i32, random.below(BODY.h as u32) as i32);
        picture.set(x, TOP + y, if index % 5 == 0 { theme.disabled } else { theme.wallpaper });
    }
}

/// Splinters that fly apart.
fn draw_burst(picture: &mut Picture, burst: &Burst, theme: &Theme) {
    let part = burst.age_ms as f32 / BURST_MS as f32;
    let (count, reach) = if burst.is_large { (14, 15.0) } else { (8, 9.0) };
    for index in 0..count {
        let (sin, cos) = (index as f32 / count as f32 * std::f32::consts::TAU + 0.3).sin_cos();
        let away = reach * part.sqrt() * if index % 2 == 0 { 1.0 } else { 0.6 };
        let color =
            mix(if index % 2 == 0 { theme.name } else { theme.highlight }, theme.background, (part * 200.0) as u8);
        let size = if part < 0.5 { 2 } else { 1 };
        picture.fill((burst.x + cos * away) as i32, TOP + (burst.y + sin * away) as i32, size, size, color);
    }
}

fn draw_enemies(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    for row in 0..ROWS {
        for column in 0..COLUMNS {
            let enemy = rules.enemies[row][column];
            if enemy.hits == 0 {
                continue;
            }
            let (x, y) = rules.place(row, column);
            let kind = [0, 1, 2, 2][row];
            let body = match (enemy.dive.is_some(), kind) {
                (true, _) => theme.name,
                (_, 0) => mix(theme.icon, theme.name, 110),
                (_, 1) => theme.icon,
                _ => mix(theme.icon, theme.background, 60),
            };
            put_sprite(picture, &ENEMIES[kind][rules.beat as usize], (x, y), paint(body, theme));
            let (x, y) = (x.round() as i32, TOP + y.round() as i32);
            if enemy.hits > 1 {
                // Its armour is a line below it.
                picture.fill(x - 4, y + 4, 9, 1, theme.name);
            }
            if enemy.dive.is_some() {
                // An arrow says that it comes down.
                for down in 0..3 {
                    picture.fill(x - 2 + down, y - 8 + down, 5 - 2 * down, 1, theme.highlight);
                }
            }
        }
    }
}

fn draw_panel(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    picture.fill(PANEL.x, PANEL.y, PANEL.w, PANEL.h, theme.tile);
    picture.fill(PANEL.x, PANEL.y, 1, PANEL.h, theme.main);
    for index in 0..rules.lives as i32 {
        let (x, y) = (PANEL.x + 4 + index % 3 * 15, PANEL.y + 36 + index / 3 * 11);
        picture.sprite(&PLAYER, x, y, 0, paint(theme.highlight, theme));
    }
    if let Some((gift, left)) = rules.power {
        picture.sprite(&GIFTS[gift as usize], PANEL_MIDDLE - 2, PANEL.y + 65, 0, |_| Some(theme.name));
        let area = Rect::new(PANEL.x + 5, PANEL.y + 74, PANEL.w - 9, 7);
        gauge(picture, area, left as f32 / POWER_MS as f32, theme.highlight, theme);
    }
}

pub fn draw(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    draw_stars(picture, theme);
    for shield in &rules.shields {
        for y in shield.y..shield.y + shield::HEIGHT {
            for x in shield.x..shield.x + shield::WIDTH {
                if shield.is_there(x, y) {
                    let is_top = !shield.is_there(x, y - 1);
                    picture.set(x, TOP + y, if is_top { theme.text } else { theme.main });
                }
            }
        }
    }
    draw_enemies(picture, rules, theme);
    if let Some(saucer) = rules.saucer {
        put_sprite(picture, &SAUCER, (saucer.x, SAUCER_Y), paint(mix(theme.highlight, theme.name, 110), theme));
    }
    for gift in rules.gifts.iter() {
        let (x, y) = (gift.x.round() as i32, TOP + gift.y.round() as i32);
        picture.fill(x - 4, y - 4, 9, 9, theme.highlight);
        picture.fill(x - 3, y - 3, 7, 7, theme.background);
        picture.sprite(&GIFTS[gift.gift as usize], x - 2, y - 2, 0, |_| Some(theme.name));
    }
    for shot in rules.shots.iter() {
        picture.fill(shot.x.round() as i32, TOP + shot.y as i32 - 2, 1, 5, theme.highlight);
    }
    for pellet in rules.pellets.iter() {
        // A small diamond: its shape tells it from a shot of the ship.
        let (x, y) = (pellet.x.round() as i32, TOP + pellet.y as i32);
        picture.fill(x - 1, y - 1, 3, 3, theme.name);
        picture.fill(x, y - 2, 1, 5, theme.name);
        picture.set(x, y, theme.background);
    }
    // A new ship blinks as long as nothing can hit it.
    if rules.gone_ms == 0 && (rules.safe_ms / 110).is_multiple_of(2) && rules.lives > 0 {
        put_sprite(picture, &PLAYER, (rules.ship, SHIP_Y), paint(theme.highlight, theme));
    }
    rules.bursts.iter().for_each(|burst| draw_burst(picture, burst, theme));
    picture.fill(0, TOP + BODY.h - 2, WIDTH as i32, 1, theme.wallpaper);
    draw_panel(picture, rules, theme);
}

pub fn write(canvas: &mut Canvas, rules: &Rules, best: u32, message: Option<&str>, theme: &Theme, text: &mut String) {
    text_in_middle(canvas, PANEL_MIDDLE, PANEL.y + 5, "Wave", theme.text);
    text_in_middle(canvas, PANEL_MIDDLE, PANEL.y + 19, put(text, format_args!("{}", rules.wave)), theme.highlight);
    text_in_middle(canvas, PANEL_MIDDLE, PANEL.y + 99, "Best", theme.text);
    let best = best.max(rules.score).min(999_999);
    text_in_middle(canvas, PANEL_MIDDLE, PANEL.y + 113, put(text, format_args!("{best}")), theme.name);
    if let Some(message) = message {
        let x = (WIDTH as i32 - text_width(message)) / 2;
        text_over(canvas, x, TOP + 74, message, theme.highlight, theme.background);
    }
}

/// A few enemies over the ship, for the menu.
pub fn draw_sample(picture: &mut Picture, area: Rect, theme: &Theme) {
    for column in 0..5 {
        for (kind, enemy) in ENEMIES.iter().enumerate() {
            let body = [mix(theme.icon, theme.name, 110), theme.icon, mix(theme.icon, theme.background, 60)][kind];
            let (x, y) = (area.x + 6 + column * 20, area.y + 1 + kind as i32 * 11);
            picture.sprite(&enemy[(column % 2) as usize], x, y, 0, paint(body, theme));
        }
    }
    let middle = area.x + area.w / 2;
    picture.fill(middle, area.y + 37, 1, 5, theme.highlight);
    picture.sprite(&PLAYER, middle - 6, area.y + area.h - 9, 0, paint(theme.highlight, theme));
}

#[cfg(test)]
mod tests {
    use crate::art::{ENEMIES, GIFTS, PLAYER, SAUCER, SHIELD};
    use crate::shield;

    #[test]
    fn every_drawing_has_straight_edges_and_its_size() {
        for sprite in ENEMIES.iter().flatten().chain(&GIFTS).chain([&PLAYER, &SAUCER]) {
            assert!(sprite.rows.iter().all(|row| row.len() as i32 == sprite.width()));
        }
        assert!(ENEMIES.iter().flatten().all(|sprite| (sprite.width(), sprite.height()) == (11, 8)));
        assert!(SHIELD.iter().all(|row| row.len() as i32 == shield::WIDTH));
    }
}
