//! Draws the well, the pieces and what is beside them. A piece is known by the pattern on its cells, not only by its colour.

use arcade::ui::{badge, frame, text_in_middle, BODY};
use arcade::{mix, put, put_score, Picture, Sprite};
use qubix::{Canvas, Color, Rect, Theme};

use crate::piece::{Kind, Piece, COLUMNS, HIDDEN, ROWS};
use crate::rules::{Rules, CLEAR_MS};

/// A cell with the gap beside it.
const CELL: i32 = 7;
const SIDE: i32 = CELL - 1;
const LEFT: i32 = 125;
const TOP: i32 = BODY.y + 4;
const SHOWN: i32 = ROWS - HIDDEN;
const WELL: Rect = Rect::new(LEFT, TOP, COLUMNS * CELL, SHOWN * CELL);
/// The columns of text beside the well.
const WEST: i32 = 8;
const WEST_END: i32 = 114;
const EAST: i32 = 206;
const EAST_END: i32 = 312;
/// The most characters of the best score, beside its name.
const BEST_ROOM: usize = 8;
const KEPT: Rect = Rect::new(76, 23, 38, 24);
const NEXT: Rect = Rect::new(274, 23, 38, 24);

const TURN_LEFT: Sprite = Sprite::new(&[
    "..####...",
    ".#....#..",
    "#......#.",
    "#......#.",
    "#......#.",
    "###...#..",
    "##..##...",
    "#........",
]);
const TURN_RIGHT: Sprite = Sprite::new(&[
    "...####..",
    "..#....#.",
    ".#......#",
    ".#......#",
    ".#......#",
    "..#...###",
    "...##..##",
    "........#",
]);

/// The colour of the cells of a piece, and that of the pattern on them.
fn inks(kind: Kind, theme: &Theme) -> (Color, Color) {
    let dark = theme.background;
    match kind {
        Kind::I => (theme.name, theme.wallpaper),
        Kind::O => (theme.highlight, dark),
        Kind::T => (theme.icon, theme.name),
        Kind::S => (theme.text, dark),
        Kind::Z => (mix(theme.highlight, dark, 90), theme.name),
        Kind::J => (mix(theme.icon, dark, 110), theme.name),
        Kind::L => (mix(theme.highlight, theme.name, 130), dark),
    }
}

/// Whether the pattern covers a pixel of a cell.
fn is_marked(kind: Kind, x: i32, y: i32) -> bool {
    match kind {
        // A line, a hole, a dot, and hatching in both directions.
        Kind::I => (2..4).contains(&y),
        Kind::O => (2..4).contains(&x) && (2..4).contains(&y),
        Kind::T => x == 0 || y == 0,
        Kind::S => (x + y) % 3 == 0,
        Kind::Z => (x - y).rem_euclid(3) == 0,
        // A bar on the side to which its hook points.
        Kind::J => x < 2,
        Kind::L => x > 3,
    }
}

fn draw_cell(picture: &mut Picture, kind: Kind, x: i32, y: i32, theme: &Theme) {
    let (color, mark) = inks(kind, theme);
    for down in 0..SIDE {
        for right in 0..SIDE {
            picture.set(x + right, y + down, if is_marked(kind, right, down) { mark } else { color });
        }
    }
}

/// Where a cell of the well is on the screen. None above what can be seen.
fn place((x, y): (i32, i32)) -> Option<(i32, i32)> {
    (y >= HIDDEN).then_some((LEFT + x * CELL, TOP + (y - HIDDEN) * CELL))
}

/// A piece in the middle of a box, or outlined when it can't be used now.
fn draw_in_box(picture: &mut Picture, area: Rect, kind: Option<Kind>, is_free: bool, theme: &Theme) {
    let Some(kind) = kind else { return };
    let cells = Piece { kind, turns: 0, x: 0, y: 0 }.cells();
    let across = kind.side() * CELL - 1;
    let top = cells.iter().map(|(_, y)| *y).min().unwrap_or(0);
    let down = if kind == Kind::I { CELL } else { 2 * CELL } - 1;
    let (left, up) = (area.x + (area.w - across) / 2, area.y + (area.h - down) / 2 - top * CELL);
    for (x, y) in cells {
        let (x, y) = (left + x * CELL, up + y * CELL);
        if is_free {
            draw_cell(picture, kind, x, y, theme);
        } else {
            frame(picture, Rect::new(x, y, SIDE, SIDE), theme.disabled);
        }
    }
}

fn draw_well(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    let Rect { x, y, w, h } = WELL;
    frame(picture, Rect::new(x - 2, y - 2, w + 3, h + 3), theme.main);
    // Quiet dots show the columns down to the ground.
    for row in 0..SHOWN {
        for column in 0..COLUMNS {
            picture.set(x + column * CELL + 2, y + row * CELL + 3, theme.wallpaper);
        }
    }
    let shown = 1.0 - rules.clear_ms as f32 / CLEAR_MS as f32;
    for row in HIDDEN..ROWS {
        let is_clearing = rules.clear_ms > 0 && rules.is_full(row);
        for column in 0..COLUMNS {
            let Some(kind) = rules.cells[row as usize][column as usize] else { continue };
            let Some((x, y)) = place((column, row)) else { continue };
            if !is_clearing {
                draw_cell(picture, kind, x, y, theme);
                continue;
            }
            // A full line goes from its middle to both ends.
            let away = (2 * column - COLUMNS + 1).abs() as f32 / COLUMNS as f32;
            if away >= shown {
                picture.fill(x, y, SIDE, SIDE, theme.name);
            }
        }
    }
}

pub fn draw(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    draw_well(picture, rules, theme);
    if let (Some(piece), Some(landing)) = (rules.piece, rules.landing()) {
        for (x, y) in landing.cells().into_iter().filter_map(place) {
            frame(picture, Rect::new(x, y, SIDE, SIDE), theme.disabled);
        }
        for (x, y) in piece.cells().into_iter().filter_map(place) {
            draw_cell(picture, piece.kind, x, y, theme);
        }
    }
    for area in [KEPT, NEXT] {
        picture.fill(area.x, area.y, area.w, area.h, theme.tile);
        frame(picture, area, theme.wallpaper);
    }
    draw_in_box(picture, KEPT, rules.kept, rules.can_keep, theme);
    for (index, kind) in rules.next.into_iter().enumerate() {
        let area = Rect::new(NEXT.x, NEXT.y + index as i32 * 24, NEXT.w, NEXT.h);
        draw_in_box(picture, area, Some(kind), true, theme);
    }
    picture.sprite(&TURN_LEFT, WEST + 18, 137, 0, |_| Some(theme.icon));
    picture.sprite(&TURN_RIGHT, WEST + 62, 137, 0, |_| Some(theme.icon));
}

pub fn write(canvas: &mut Canvas, rules: &Rules, best: u32, message: Option<&str>, theme: &Theme, text: &mut String) {
    let after = badge(canvas, WEST, 27, "E", theme);
    canvas.text(after + 2, 29, "Hold", theme.text);
    for (y, name, value) in [(56, "Level", rules.level), (71, "Lines", rules.lines)] {
        canvas.text(WEST, y, name, theme.text);
        canvas.text_right(WEST_END, y, put(text, format_args!("{value}")), theme.name);
    }
    if let Some(message) = message {
        text_in_middle(canvas, (WEST + WEST_END) / 2, 98, message, theme.highlight);
    }
    badge(canvas, WEST, 135, "K", theme);
    badge(canvas, WEST + 44, 135, "L", theme);
    canvas.text(EAST, 29, "Next", theme.text);
    canvas.text(EAST, 134, "Best", theme.text);
    canvas.text_right(EAST_END, 134, put_score(text, best.max(rules.score), BEST_ROOM), theme.name);
}

/// A few pieces that fit together, for the menu.
pub fn draw_sample(picture: &mut Picture, area: Rect, theme: &Theme) {
    const PIECES: [Piece; 7] = [
        Piece { kind: Kind::J, turns: 0, x: 0, y: 5 },
        Piece { kind: Kind::I, turns: 0, x: 3, y: 5 },
        Piece { kind: Kind::L, turns: 0, x: 11, y: 5 },
        Piece { kind: Kind::O, turns: 0, x: 7, y: 5 },
        Piece { kind: Kind::Z, turns: 0, x: 1, y: 4 },
        Piece { kind: Kind::S, turns: 0, x: 9, y: 4 },
        Piece { kind: Kind::T, turns: 2, x: 4, y: 0 },
    ];
    for piece in PIECES {
        for (x, y) in piece.cells() {
            draw_cell(picture, piece.kind, area.x + 4 + x * CELL, area.y + 6 + y * CELL, theme);
        }
    }
    picture.fill(area.x, area.y + area.h - 1, area.w, 1, theme.main);
}

#[cfg(test)]
mod tests {
    use super::{draw_cell, CELL, NEXT, SIDE, WELL};
    use crate::piece::Kind;
    use arcade::testing::themes;
    use arcade::ui::BODY;
    use arcade::Picture;

    #[test]
    fn no_two_pieces_have_the_same_pattern_even_without_colours() {
        for theme in &themes() {
            let patterns = Kind::ALL.map(|kind| {
                let mut picture = Picture::new();
                draw_cell(&mut picture, kind, 0, 0, theme);
                let pixels = (0..SIDE * SIDE).map(|at| picture.get(at % SIDE, at / SIDE).unwrap());
                let first = picture.get(5, 5);
                pixels.map(|color| Some(color) == first).collect::<Vec<bool>>()
            });
            for (index, pattern) in patterns.iter().enumerate() {
                assert!(patterns[index + 1..].iter().all(|other| other != pattern), "{:?}", Kind::ALL[index]);
            }
        }
    }

    #[test]
    fn everything_lies_between_the_bars() {
        const { assert!(WELL.y - 2 >= BODY.y && WELL.y + WELL.h < BODY.y + BODY.h) };
        const { assert!(NEXT.y + 3 * 24 < 118 && NEXT.w > 4 * CELL) };
    }
}
