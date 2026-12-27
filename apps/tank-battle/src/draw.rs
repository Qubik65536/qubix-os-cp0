//! Draws a battle into a picture. It knows nothing of keys and of the rest of the app.

pub mod palette;
pub mod sprites;

use arcade::{Picture, Sprite};
use qubix::{text_width, Canvas, Color, Theme};

use crate::battle::field::{Cell, Field, BASE, COLUMNS, PIXEL, ROWS};
use crate::battle::pickup::{Pickup, PickupKind, BLINKS};
use crate::battle::shell::Shell;
use crate::battle::tank::{Kind, Tank, MOST_ARMOUR};
use crate::battle::{Battle, Mode, BASE_ARMOUR, DUEL_POINTS, FIRST_ENEMY};
use palette::{Coat, Palette};

/// Where the field and the panel are on the screen, between the bars.
pub const FIELD: (i32, i32) = (0, 21);
pub const FIELD_WIDTH: i32 = COLUMNS as i32 * SIDE;
pub const FIELD_HEIGHT: i32 = ROWS as i32 * SIDE;
const PANEL: i32 = FIELD.0 + FIELD_WIDTH;
const PANEL_WIDTH: i32 = 48;
/// The side of a cell and of a tank in pixels.
const SIDE: i32 = 8;
const TANK_SIDE: i32 = 16;
/// The small tanks in the panel: so many in a row, and so far apart.
const SMALL_ACROSS: usize = 5;
const SMALL_STEP: i32 = 8;
const MOST_SMALL: usize = 20;
/// The rows of the panel, from the top of the field.
const COUNT_ROW: i32 = 17;
const SMALL_ROW: i32 = 33;
const PLAYER_ROWS: [i32; 2] = [70, 100];

fn draw_brick(picture: &mut Picture, x: i32, y: i32, quarters: u8, palette: &Palette) {
    for quarter in 0..4 {
        if quarters & (1 << quarter) == 0 {
            continue;
        }
        let (left, top) = (x + quarter % 2 * 4, y + quarter / 2 * 4);
        // Rows of long bricks, each moved by half a brick, with a light upper edge.
        picture.fill(left, top, 4, 3, palette.brick);
        picture.fill(left, top, 4, 1, palette.brick_light);
        picture.fill(left, top + 3, 4, 1, palette.mortar);
        if quarter == 1 || quarter == 2 {
            picture.fill(left + 3, top, 1, 4, palette.mortar);
        }
    }
}

fn draw_steel(picture: &mut Picture, x: i32, y: i32, palette: &Palette) {
    picture.fill(x, y, SIDE, SIDE, palette.steel);
    picture.fill(x, y, SIDE, 1, palette.steel_light);
    picture.fill(x, y, 1, SIDE, palette.steel_light);
    picture.fill(x, y + SIDE - 1, SIDE, 1, palette.steel_dark);
    picture.fill(x + SIDE - 1, y, 1, SIDE, palette.steel_dark);
    picture.fill(x + 3, y + 3, 2, 2, palette.steel_light);
}

fn draw_water(picture: &mut Picture, x: i32, y: i32, time: i32, palette: &Palette) {
    picture.fill(x, y, SIDE, SIDE, palette.water);
    for (row, start) in [(1, 0), (5, 9)] {
        // Short waves that drift, over the borders of the cells.
        for column in 0..SIDE {
            let along = (x + column + start + time / 6 + (y + row) * 3).rem_euclid(16);
            if along < 4 {
                picture.set(x + column, y + row + (along == 0 || along == 3) as i32, palette.wave);
            }
        }
    }
}

fn draw_ice(picture: &mut Picture, x: i32, y: i32, palette: &Palette) {
    picture.fill(x, y, SIDE, SIDE, palette.ice);
    for along in 0..3 {
        if (x / SIDE + y / SIDE) % 3 == 0 {
            picture.set(x + 2 + along, y + 5 - along, palette.gleam);
        }
    }
}

/// Whether a pixel is at an outer corner of the bushes, which is round.
fn is_outer_corner(field: &Field, (column, row): (usize, usize), (across, down): (i32, i32)) -> bool {
    let is_bush = |column: Option<usize>, row: Option<usize>| {
        column.zip(row).and_then(|(column, row)| field.rows().get(row)?.get(column)) == Some(&Cell::Bush)
    };
    // The nearer side in each direction, and how far the pixel is from it.
    let is_left = across < SIDE / 2;
    let is_upper = down < SIDE / 2;
    let beside = if is_left { column.checked_sub(1) } else { Some(column + 1) };
    let above = if is_upper { row.checked_sub(1) } else { Some(row + 1) };
    let distance = if is_left { across } else { SIDE - 1 - across } + if is_upper { down } else { SIDE - 1 - down };
    distance < 2 && !is_bush(beside, Some(row)) && !is_bush(Some(column), above)
}

/// Leaves with holes in between, so that a tank under them shows a little.
fn draw_bush(picture: &mut Picture, field: &Field, place: (usize, usize), corner: (i32, i32), palette: &Palette) {
    let (x, y) = (corner.0 + place.0 as i32 * SIDE, corner.1 + place.1 as i32 * SIDE);
    const LEAVES: [&[u8; 8]; 8] =
        [b".ll..ll.", b"lldklldk", b"ldddlddd", b"dddkdddk", b".dk.ldk.", b"dk.lldkl", b"ddkldddl", b"dk.dddkd"];
    for (row, leaves) in LEAVES.iter().enumerate() {
        for (column, leaf) in leaves.iter().enumerate() {
            let color = match leaf {
                b'l' => palette.leaf_light,
                b'd' => palette.leaf,
                b'k' => palette.leaf_dark,
                _ => continue,
            };
            if !is_outer_corner(field, place, (column as i32, row as i32)) {
                picture.set(x + column as i32, y + row as i32, color);
            }
        }
    }
}

fn draw_ground(picture: &mut Picture, field: &Field, (left, top): (i32, i32), time: i32, palette: &Palette) {
    picture.fill(left, top, FIELD_WIDTH, FIELD_HEIGHT, palette.ground);
    for (row, cells) in field.rows().iter().enumerate() {
        for (column, cell) in cells.iter().enumerate() {
            let (x, y) = (left + column as i32 * SIDE, top + row as i32 * SIDE);
            match cell {
                Cell::Brick(quarters) => draw_brick(picture, x, y, *quarters, palette),
                Cell::Steel => draw_steel(picture, x, y, palette),
                Cell::Water => draw_water(picture, x, y, time, palette),
                Cell::Ice => draw_ice(picture, x, y, palette),
                Cell::Floor | Cell::Bush | Cell::Base => {
                    if (row * 7 + column * 5) % 11 == 0 {
                        picture.fill(x + 3, y + 4, 2, 1, palette.pebble);
                    }
                }
            }
        }
    }
}

fn tank_sprite(kind: Kind, slot: usize) -> &'static Sprite {
    match kind {
        Kind::Player if slot == 0 => &sprites::PLAYER_ONE,
        Kind::Player => &sprites::PLAYER_TWO,
        Kind::Patrol => &sprites::PATROL,
        Kind::Scout => &sprites::SCOUT,
        Kind::Heavy => &sprites::HEAVY,
        Kind::Sharpshooter => &sprites::SHARPSHOOTER,
    }
}

fn pickup_sprite(kind: PickupKind) -> &'static Sprite {
    match kind {
        PickupKind::Shield => &sprites::SHIELD,
        PickupKind::Shells => &sprites::SHELLS,
        PickupKind::Repair => &sprites::REPAIR,
        PickupKind::Freeze => &sprites::FREEZE,
        PickupKind::Bomb => &sprites::BOMB,
    }
}

/// A tank sprite in the colours of a coat. `track` moves the tracks.
fn draw_coat(picture: &mut Picture, sprite: &Sprite, x: i32, y: i32, turns: u8, track: u8, coat: &Coat) {
    picture.sprite(sprite, x, y, turns, |mark| {
        Some(match mark {
            b'0'..=b'3' if (mark - b'0' + track).is_multiple_of(4) => coat.cleat,
            b'0'..=b'3' => coat.track,
            b'o' => coat.outline,
            b'd' => coat.dark,
            b'l' => coat.light,
            b'g' => coat.gun,
            _ => coat.body,
        })
    });
}

/// The tank of a kind for a menu or an explanation, pointing right.
pub fn draw_example(picture: &mut Picture, kind: Kind, slot: usize, x: i32, y: i32, palette: &Palette) {
    let coat = if kind == Kind::Player { &palette.players[slot] } else { &palette.enemy };
    draw_coat(picture, tank_sprite(kind, slot), x, y, 1, 0, coat);
}

/// A pickup in its box. `x` and `y` are the corner of a square as large as a tank.
pub fn draw_pickup(picture: &mut Picture, kind: PickupKind, x: i32, y: i32, palette: &Palette) {
    picture.fill(x + 2, y + 1, 12, 14, palette.flash);
    picture.fill(x + 1, y + 2, 14, 12, palette.flash);
    picture.fill(x + 2, y + 2, 12, 12, palette.ground);
    picture.sprite(pickup_sprite(kind), x + 3, y + 3, 0, |_| Some(palette.fire));
}

/// Dots that run around a tank with a shield.
fn draw_shield(picture: &mut Picture, x: i32, y: i32, time: i32, color: Color) {
    const DOTS: i32 = 64;
    for dot in 0..DOTS {
        if (dot + time / 2) % 8 < 5 {
            let angle = dot as f32 * std::f32::consts::TAU / DOTS as f32;
            let (across, down) = (angle.cos() * 10.4, angle.sin() * 10.4);
            picture.set(x + (across + 7.5).round() as i32, y + (down + 7.5).round() as i32, color);
        }
    }
}

fn draw_tank(picture: &mut Picture, battle: &Battle, slot: usize, tank: &Tank, corner: (i32, i32), palette: &Palette) {
    let time = battle.steps() as i32;
    let (x, y) = (corner.0 + tank.x / PIXEL, corner.1 + tank.y / PIXEL);
    if tank.arriving > 0 {
        let star = &sprites::STARS[(time / 3 % 4 - 1).unsigned_abs() as usize];
        picture.sprite(star, x, y, 0, |_| Some(palette.flash));
        return;
    }
    let coat = match tank.kind {
        Kind::Player => palette.players[slot.min(1)],
        _ if tank.carries && time / 5 % 2 == 0 => palette.carrier,
        // Each hit makes a heavy tank darker.
        _ => palette.enemy.toward(palette.ground, 55 * (tank.kind.armour() - tank.armour)),
    };
    let coat = if battle.is_frozen(slot) { coat.toward(palette.steel_dark, 130) } else { coat };
    draw_coat(picture, tank_sprite(tank.kind, slot), x, y, tank.facing as u8, 3 - tank.track / 2 % 4, &coat);
    if tank.shield > 0 && (tank.shield > 30 || time / 3 % 2 == 0) {
        draw_shield(picture, x, y, time, palette.flash);
    }
}

fn draw_shell(picture: &mut Picture, shell: &Shell, corner: (i32, i32), palette: &Palette) {
    let (x, y) = (corner.0 + shell.x.div_euclid(PIXEL), corner.1 + shell.y.div_euclid(PIXEL));
    let (across, down) = shell.direction.step();
    let body = match shell.owner as usize {
        owner if owner < FIRST_ENEMY => palette.players[owner].body,
        _ => palette.enemy.light,
    };
    // A tail that points back, then the shell without its corners.
    picture.fill(x - 1 - across * 4, y - 1 - down * 4, 2, 2, palette.quiet);
    picture.fill(x - 2, y - 1, 4, 2, body);
    picture.fill(x - 1, y - 2, 2, 4, body);
    picture.fill(x - 1, y - 1, 2, 2, palette.flash);
}

/// Corners around the own tank and an arrow over it, so that you find it.
fn draw_mark(picture: &mut Picture, tank: &Tank, corner: (i32, i32), time: i32, palette: &Palette) {
    let (x, y) = (corner.0 + tank.x / PIXEL, corner.1 + tank.y / PIXEL);
    let far = 4 + (time / 6 % 2);
    // At the top of the field the arrow has room only below.
    let is_below = y - 9 - far < FIELD.1;
    for row in 0..4 {
        let line = if is_below { y + TANK_SIDE + far + 3 - row } else { y - far - 4 + row };
        picture.fill(x + 4 + row, line, 8 - 2 * row, 1, palette.flash);
    }
}

fn draw_base(picture: &mut Picture, battle: &Battle, corner: (i32, i32), palette: &Palette) {
    if battle.setup().mode == Mode::Duel {
        return;
    }
    let sprite = if battle.base() > 0 { &sprites::BASE } else { &sprites::RUIN };
    let (x, y) = (corner.0 + BASE.0 as i32 * SIDE, corner.1 + BASE.1 as i32 * SIDE);
    picture.sprite(sprite, x, y, 0, |mark| {
        Some(match mark {
            b'f' => palette.fire,
            b'p' => palette.flash,
            b'k' => palette.steel_dark,
            _ => palette.steel,
        })
    });
}

/// Everything on the field below the effects. `own` is the player to mark, if any.
pub fn draw_field(picture: &mut Picture, battle: &Battle, own: Option<usize>, shift: (i32, i32), palette: &Palette) {
    let corner = (FIELD.0 + shift.0, FIELD.1 + shift.1);
    let time = battle.steps() as i32;
    draw_ground(picture, battle.field(), corner, time, palette);
    draw_base(picture, battle, corner, palette);
    for (slot, tank) in battle.tanks().iter().enumerate() {
        if let Some(tank) = tank {
            draw_tank(picture, battle, slot, tank, corner, palette);
        }
    }
    for shell in battle.shells() {
        draw_shell(picture, shell, corner, palette);
    }
    for (row, cells) in battle.field().rows().iter().enumerate() {
        for (column, _) in cells.iter().enumerate().filter(|(_, cell)| **cell == Cell::Bush) {
            draw_bush(picture, battle.field(), (column, row), corner, palette);
        }
    }
    // Over the bushes, or nobody would find them.
    for Pickup { kind, x, y, left } in battle.pickups() {
        if *left > BLINKS || left / 4 % 2 == 0 {
            draw_pickup(picture, *kind, corner.0 + x / PIXEL, corner.1 + y / PIXEL, palette);
        }
    }
    if let Some(tank) = own.and_then(|own| battle.tanks()[own]) {
        draw_mark(picture, &tank, corner, time, palette);
    }
}

/// Clears what an explosion at the edge drew where the bars are.
pub fn clear_bars(picture: &mut Picture, background: Color) {
    picture.fill(0, 0, arcade::WIDTH, FIELD.1, background);
    picture.fill(0, FIELD.1 + FIELD_HEIGHT, arcade::WIDTH, arcade::HEIGHT, background);
}

/// Small bars for armour: the full ones first.
fn draw_bars(picture: &mut Picture, x: i32, y: i32, count: u8, most: u8, full: Color, palette: &Palette) {
    for bar in 0..most {
        let color = if bar < count { full } else { palette.quiet };
        picture.fill(x + bar as i32 * 12, y, 11, 3, color);
    }
}

/// The panel beside the field: the tanks that are left, and the players. Its text comes with `write_panel`.
pub fn draw_panel(picture: &mut Picture, battle: &Battle, palette: &Palette) {
    let top = FIELD.1;
    picture.fill(PANEL, top, PANEL_WIDTH, FIELD_HEIGHT, palette.panel);
    picture.fill(PANEL, top, 1, FIELD_HEIGHT, palette.line);
    let is_duel = battle.setup().mode == Mode::Duel;
    if !is_duel {
        for number in 0..battle.enemies_left().min(MOST_SMALL) {
            let (column, row) = ((number % SMALL_ACROSS) as i32, (number / SMALL_ACROSS) as i32);
            picture.sprite(
                &sprites::SMALL_TANK,
                PANEL + 6 + column * SMALL_STEP,
                top + SMALL_ROW + row * SMALL_STEP,
                0,
                |_| Some(palette.enemy.body),
            );
        }
    }
    let players = if battle.setup().mode == Mode::Waves { 1 } else { 2 };
    for (player, row) in PLAYER_ROWS.into_iter().enumerate().take(players) {
        let row = if is_duel { row - 40 } else { row };
        draw_coat(picture, tank_sprite(Kind::Player, player), PANEL + 5, top + row, 0, 0, &palette.players[player]);
        let armour = battle.tanks()[player].map_or(0, |tank| tank.armour);
        draw_bars(picture, PANEL + 6, top + row + 19, armour, MOST_ARMOUR, palette.players[player].body, palette);
    }
    if battle.setup().mode == Mode::Waves {
        let row = PLAYER_ROWS[1];
        picture.sprite(&sprites::BASE, PANEL + 5, top + row, 0, |mark| {
            Some(match mark {
                b'f' => palette.fire,
                b'p' => palette.flash,
                b'k' => palette.steel_dark,
                _ => palette.steel,
            })
        });
        draw_bars(picture, PANEL + 6, top + row + 19, battle.base(), BASE_ARMOUR, palette.steel, palette);
    }
}

/// The numbers of the panel, in the letters of the kit.
pub fn write_panel(canvas: &mut Canvas, battle: &Battle, theme: &Theme) {
    let middle = |canvas: &mut Canvas, row: i32, text: &str, color: Color| {
        canvas.text(PANEL + (PANEL_WIDTH - text_width(text)) / 2, FIELD.1 + row, text, color);
    };
    let is_duel = battle.setup().mode == Mode::Duel;
    if is_duel {
        middle(canvas, 4, "Duel", theme.name);
        middle(canvas, 96, "First", theme.text);
        middle(canvas, 110, &format!("To {DUEL_POINTS}"), theme.text);
    } else {
        middle(canvas, 4, "Wave", theme.text);
        // Six digits fill the panel.
        middle(canvas, COUNT_ROW, &battle.wave().min(999_999).to_string(), theme.highlight);
    }
    let players = if battle.setup().mode == Mode::Waves { 1 } else { 2 };
    for (player, row) in PLAYER_ROWS.into_iter().enumerate().take(players) {
        let row = if is_duel { row - 40 } else { row };
        let number = if is_duel { battle.score(player) } else { battle.lives(player) as u32 };
        canvas.text_right(PANEL + PANEL_WIDTH - 8, FIELD.1 + row + 4, &number.to_string(), theme.name);
    }
}

/// A map in small, with `side` pixels for a cell.
pub fn draw_preview(picture: &mut Picture, map: u8, (left, top): (i32, i32), side: i32, palette: &Palette) {
    let field = Field::new(map, false);
    picture.fill(left, top, COLUMNS as i32 * side, ROWS as i32 * side, palette.ground);
    for (row, cells) in field.rows().iter().enumerate() {
        for (column, cell) in cells.iter().enumerate() {
            let (x, y) = (left + column as i32 * side, top + row as i32 * side);
            let (color, detail) = match cell {
                Cell::Brick(_) => (palette.brick, palette.mortar),
                Cell::Steel => (palette.steel_light, palette.steel),
                Cell::Water => (palette.water, palette.wave),
                Cell::Bush => (palette.leaf, palette.leaf_dark),
                Cell::Ice => (palette.ice, palette.ice),
                Cell::Floor | Cell::Base => continue,
            };
            picture.fill(x, y, side, side, color);
            match cell {
                Cell::Brick(_) => picture.fill(x, y + side - 1, side, 1, detail),
                Cell::Water if (column + row) % 2 == 0 => picture.fill(x, y + 1, side / 2, 1, detail),
                Cell::Bush => picture.fill(x + (row as i32 % 2) * 2, y + 1, 1, 1, detail),
                Cell::Steel => picture.fill(x + side - 1, y, 1, side, detail),
                _ => {}
            }
        }
    }
}
