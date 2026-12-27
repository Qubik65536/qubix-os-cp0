//! Draws the field, the snake and what lies around, pixel by pixel. Every colour comes from the theme.

use arcade::{mix, scaled, Direction, Picture, HEIGHT, WIDTH};
use qubix::{Color, Rect, Theme};

use crate::field::{Cell, Edge, Field, COLUMNS, ROWS};
use crate::play::{middle, Bite, Matter, Play, TILE};
use crate::rules::{Bonus, End, Food, BONUS_STEPS};
use crate::sprites::{ARROW, FOODS, HEAD, HEAD_OPEN, STAR, TONGUE, TONGUE_SHORT};

/// The field between the bars. One pixel is left above and below it, and four at the sides, for its frame.
pub const LEFT: i32 = 4;
pub const TOP: i32 = 20;
/// The room between the bars.
pub const BODY: Rect = Rect::new(0, 19, WIDTH, 134);

/// Half as wide as the snake is.
const RADIUS: f32 = 5.0;
/// The tail gets thinner over so many pixels, down to this.
const TAPER: f32 = 26.0;
const TIP: f32 = 1.0;
/// A meal makes the snake thicker here, over so many pixels to both sides.
const SWELL: f32 = 1.4;
const SWELL_REACH: f32 = 9.0;
/// Fills the places for meals that aren't there.
const NO_MEAL: f32 = f32::MIN;
/// The length of the pattern on the back.
const PATTERN: f32 = 12.0;
/// The small field in the menu.
const SMALL_TILE: i32 = 4;

/// The colours of the game, made of the roles of the theme.
struct Colors {
    floor: Color,
    floor_light: Color,
    frame: Color,
    wall: Color,
    wall_light: Color,
    wall_dark: Color,
    skin: Color,
    band: Color,
    rim: Color,
    spine: Color,
    head: Color,
    head_light: Color,
    white: Color,
    pupil: Color,
    food: Color,
    food_light: Color,
    food_dark: Color,
    stem: Color,
    leaf: Color,
    pale: Color,
    pale_band: Color,
}

impl Colors {
    fn of(theme: &Theme) -> Colors {
        let floor = theme.background;
        Colors {
            floor,
            floor_light: mix(floor, theme.tile, 150),
            frame: theme.main,
            wall: theme.wallpaper,
            wall_light: theme.disabled,
            wall_dark: mix(theme.wallpaper, floor, 130),
            skin: theme.icon,
            band: mix(theme.icon, floor, 85),
            rim: mix(theme.icon, floor, 120),
            spine: mix(theme.icon, theme.name, 90),
            head: mix(theme.icon, theme.name, 60),
            head_light: mix(theme.icon, theme.name, 150),
            white: theme.name,
            pupil: floor,
            food: theme.highlight,
            food_light: mix(theme.highlight, theme.name, 170),
            food_dark: mix(theme.highlight, floor, 90),
            stem: theme.text,
            leaf: theme.disabled,
            pale: mix(theme.disabled, floor, 40),
            pale_band: mix(theme.disabled, floor, 130),
        }
    }
}

/// What the end does to the snake.
#[derive(Clone, Copy, PartialEq)]
enum Mood {
    Fine,
    /// The colour goes, from the head down to so many pixels behind it.
    Pale(f32),
    /// Light runs along the snake.
    Glad(f32),
}

/// A snake to draw. The rules have it as tiles, and here it is a line through their middles.
struct Snake<'a> {
    field: Field,
    count: usize,
    cell: &'a dyn Fn(usize) -> Cell,
    /// How far the head is into its tile, in pixels.
    moved: i32,
    /// The tile that the tail is just leaving.
    vacated: Option<Cell>,
    meals: [f32; 8],
    mood: Mood,
}

impl Snake<'_> {
    fn way(&self, from: Cell, to: Cell) -> Direction {
        self.field.direction(from, to).unwrap_or(Direction::Right)
    }

    /// The pixels from the middle of the head to the tip of the tail.
    fn length(&self) -> f32 {
        let count = self.count as i32;
        (if self.vacated.is_some() { (count - 1) * TILE } else { (count - 2) * TILE + self.moved }) as f32
    }

    /// Half the width at a place behind the head.
    fn radius(&self, along: f32) -> f32 {
        // How much of the full width is there. A meal fades with it, so that the tip never jumps.
        let whole = ((self.length() - along) / TAPER.min(self.length())).clamp(0.0, 1.0);
        let mut radius = if whole < 1.0 { TIP + (RADIUS - TIP) * whole.sqrt() } else { RADIUS };
        for meal in self.meals.iter().take_while(|meal| **meal > NO_MEAL) {
            let away = (along - meal) / SWELL_REACH;
            if away.abs() < 1.0 {
                radius += SWELL * whole * (1.0 - away * away);
            }
        }
        radius
    }

    /// The colour of a pixel, by its place behind the head and its distance from the middle line.
    fn color(&self, colors: &Colors, along: f32, across: f32, radius: f32) -> Color {
        let is_band = (along + across).rem_euclid(PATTERN) < PATTERN / 2.0;
        let is_rim = across > radius - 1.0;
        let color = match (is_rim, is_band) {
            (true, _) => colors.rim,
            (_, true) => colors.band,
            _ if across < 1.0 => colors.spine,
            _ => colors.skin,
        };
        match self.mood {
            Mood::Pale(until) if along < until && is_band => colors.pale_band,
            Mood::Pale(until) if along < until => colors.pale,
            Mood::Glad(at) => {
                let near = 1.0 - ((along - at).rem_euclid(96.0) - 24.0).abs() / 24.0;
                mix(color, colors.food_light, (near.max(0.0) * 230.0) as u8)
            }
            _ => color,
        }
    }

    /// Draws the part of the line in one tile: from its middle a leg to the tile ahead and one to the tile behind.
    fn draw_tile(
        &self,
        picture: &mut Picture,
        colors: &Colors,
        cell: Cell,
        along: f32,
        legs: [Option<(Direction, f32)>; 2],
    ) {
        for row in 0..TILE {
            for column in 0..TILE {
                let (x, y) = (column as f32 - 5.5, row as f32 - 5.5);
                let mut nearest = (f32::MAX, 0.0);
                for (leg, sign) in legs.iter().flatten() {
                    let (dx, dy) = leg.step();
                    let (dx, dy) = (dx as f32, dy as f32);
                    let out = (x * dx + y * dy).max(0.0);
                    let away = (x - out * dx).powi(2) + (y - out * dy).powi(2);
                    let place = along + sign * out;
                    // Only what lies between the head and the tip is there.
                    if away < nearest.0 && place >= -1.0 && place <= self.length() + 0.5 {
                        nearest = (away, place);
                    }
                }
                if nearest.0 > 36.0 {
                    continue;
                }
                let (across, place) = (nearest.0.sqrt(), nearest.1);
                let radius = self.radius(place);
                let cover = (radius + 0.5 - across).clamp(0.0, 1.0);
                if cover > 0.0 {
                    let color = self.color(colors, place, across, radius);
                    let (left, top) = (LEFT + cell.x * TILE, TOP + cell.y * TILE);
                    picture.blend(left + column, top + row, color, (cover * 255.0) as u8);
                }
            }
        }
    }

    fn draw_body(&self, picture: &mut Picture, colors: &Colors) {
        let along = |index: usize| (index as i32 * TILE + self.moved - TILE) as f32;
        if let Some(cell) = self.vacated {
            let ahead = self.way(cell, (self.cell)(self.count - 1));
            self.draw_tile(picture, colors, cell, along(self.count), [Some((ahead, -1.0)), None]);
        }
        // From the tail to the head, so that the front lies above.
        for index in (0..self.count).rev() {
            let cell = (self.cell)(index);
            let ahead = (index > 0).then(|| (self.way(cell, (self.cell)(index - 1)), -1.0));
            let behind = if index + 1 < self.count { Some((self.cell)(index + 1)) } else { self.vacated };
            let behind = behind.map(|other| (self.way(cell, other), 1.0));
            self.draw_tile(picture, colors, cell, along(index), [ahead, behind]);
        }
    }

    /// Where the middle of the head is. Halfway through the edge it is in two places.
    fn head_places(&self) -> [(i32, i32); 2] {
        let (head, neck) = ((self.cell)(0), (self.cell)(1));
        let (dx, dy) = self.way(neck, head).step();
        let ((x, y), (neck_x, neck_y)) = (middle(head), middle(neck));
        let back = TILE - self.moved;
        [(LEFT + neck_x + dx * self.moved, TOP + neck_y + dy * self.moved), (LEFT + x - dx * back, TOP + y - dy * back)]
    }
}

/// How the head looks.
struct Face {
    heading: Direction,
    /// Where the eyes look, such as to the next turn.
    look: Direction,
    is_open: bool,
    is_blinking: bool,
    is_dizzy: bool,
    tongue: u32,
}

fn draw_eye(picture: &mut Picture, colors: &Colors, face: &Face, x: i32, y: i32) {
    if face.is_blinking {
        picture.fill(x, y, 4, 4, colors.head);
        let (dx, dy) = face.heading.step();
        picture.fill(x + dx.abs(), y + dy.abs(), 4 - 2 * dx.abs(), 4 - 2 * dy.abs(), colors.rim);
        return;
    }
    // A ball without its corners.
    picture.fill(x + 1, y, 2, 4, colors.white);
    picture.fill(x, y + 1, 4, 2, colors.white);
    if face.is_dizzy {
        for step in 0..4 {
            picture.set(x + step, y + step, colors.pupil);
            picture.set(x + 3 - step, y + step, colors.pupil);
        }
        return;
    }
    let (dx, dy) = face.look.step();
    picture.fill(x + 1 + dx, y + 1 + dy, 2, 2, colors.pupil);
}

fn draw_head(picture: &mut Picture, colors: &Colors, face: &Face, (x, y): (i32, i32), is_pale: bool) {
    let turns = face.heading as u8;
    let (dx, dy) = face.heading.step();
    if face.tongue > 0 {
        let sprite = if face.tongue > 1 { &TONGUE } else { &TONGUE_SHORT };
        picture.sprite(sprite, x + dx * 8 - 2, y + dy * 8 - 2, turns, |_| Some(colors.food));
    }
    let sprite = if face.is_open { &HEAD_OPEN } else { &HEAD };
    let (skin, light) = if is_pale { (colors.pale, colors.pale) } else { (colors.head, colors.head_light) };
    picture.sprite(sprite, x - 7, y - 7, turns, |mark| match mark {
        b'h' => Some(skin),
        b'l' => Some(light),
        b'o' => Some(colors.rim),
        _ => Some(colors.pupil),
    });
    // The eyes stick out at both sides, a little before the middle.
    for side in [-1, 1] {
        let (eye_x, eye_y) = (x + dx - dy * side * 4, y + dy + dx * side * 4);
        draw_eye(picture, colors, face, eye_x - 2, eye_y - 2);
    }
}

fn draw_food(picture: &mut Picture, colors: &Colors, food: Food, clock_ms: u32, age_ms: u32) {
    let (x, y) = middle(food.cell);
    let (x, y) = (LEFT + x, TOP + y);
    // It grows out of the floor, and then it hops: up, and down again, and a rest.
    if age_ms < 120 {
        let size = 2 + age_ms as i32 / 20;
        return picture.fill(x - size / 2, y - size / 2, size, size, colors.food);
    }
    let hop = [0, 1, 2, 2, 1, 0, 0, 0, 0, 0, 0, 0][(clock_ms / 80 % 12) as usize];
    picture.fill(x - 4 + hop, y + 5, 8 - 2 * hop, 1, scaled(colors.floor, 0.4));
    picture.sprite(&FOODS[food.look as usize % FOODS.len()], x - 5, y - 5 - hop, 0, |mark| match mark {
        b'f' => Some(colors.food),
        b'l' => Some(colors.food_light),
        b'd' => Some(colors.food_dark),
        b's' => Some(colors.stem),
        _ => Some(colors.leaf),
    });
}

/// The star, and around it a line that gets shorter with each step.
fn draw_bonus(picture: &mut Picture, colors: &Colors, bonus: Bonus, clock_ms: u32) {
    let (x, y) = middle(bonus.cell);
    let (x, y) = (LEFT + x, TOP + y);
    let side = TILE + 1;
    let whole = 4 * side;
    let left = (bonus.left as i32 * whole + BONUS_STEPS as i32 - 1) / BONUS_STEPS as i32;
    let is_late = bonus.left * 4 < BONUS_STEPS;
    let ring = if is_late && (clock_ms / 120).is_multiple_of(2) { colors.white } else { colors.food };
    for index in 0..left {
        // From the middle of the top, against the clock, so that the end moves with it.
        let at = (index + side / 2) % whole;
        let (part, along) = (at / side, at % side);
        let (dx, dy) = match part {
            0 => (side - along, 0),
            1 => (0, along),
            2 => (along, side),
            _ => (side, side - along),
        };
        picture.set(x - 7 + dx, y - 7 + dy, ring);
    }
    let glint = clock_ms / 90 % 14;
    picture.sprite(&STAR, x - 5, y - 5, 0, |mark| {
        Some(match mark {
            b'l' => colors.food_light,
            b'd' => colors.stem,
            _ => colors.white,
        })
    });
    // Light runs over the star now and then.
    for row in 0..10 {
        let column = glint as i32 * 2 - row;
        if (0..10).contains(&column) && !matches!(STAR.rows[row as usize].as_bytes()[column as usize], b'.') {
            picture.set(x - 5 + column, y - 5 + row, colors.food);
        }
    }
}

fn draw_walls(picture: &mut Picture, colors: &Colors, field: Field) {
    let is_wall =
        |x: i32, y: i32| (0..COLUMNS).contains(&x) && (0..ROWS).contains(&y) && field.is_wall(Cell::new(x, y));
    for cell in Cell::all().filter(|cell| field.is_wall(*cell)) {
        let (left, top) = (LEFT + cell.x * TILE, TOP + cell.y * TILE);
        picture.fill(left, top, TILE, TILE, colors.wall);
        // Two bricks a tile, one row shifted against the other.
        picture.fill(left, top + 5, TILE, 1, colors.wall_dark);
        picture.fill(left + 5, top, 1, 5, colors.wall_dark);
        picture.fill(left + 11, top + 6, 1, 5, colors.wall_dark);
        picture.fill(left, top + 11, TILE, 1, colors.wall_dark);
        if !is_wall(cell.x, cell.y - 1) {
            picture.fill(left, top, TILE, 2, colors.wall_light);
        }
        if cell.y + 1 < ROWS && !is_wall(cell.x, cell.y + 1) {
            picture.fill(left, top + TILE, TILE, 2, scaled(colors.floor, 0.5));
        }
    }
}

/// The frame: closed where the edge is a wall, and in pieces where the snake can go through.
fn draw_frame(picture: &mut Picture, colors: &Colors, area: Rect, edge: Edge) {
    for row in -2..area.h + 2 {
        for column in -2..area.w + 2 {
            if (0..area.w).contains(&column) && (0..area.h).contains(&row) {
                continue;
            }
            let is_gap = edge == Edge::Wrap && (column + row).rem_euclid(12) < 6;
            picture.set(area.x + column, area.y + row, if is_gap { colors.floor } else { colors.frame });
        }
    }
}

pub struct Scene {
    pub picture: Picture,
}

impl Scene {
    pub fn new() -> Scene {
        Scene { picture: Picture::new() }
    }

    fn draw_floor(&mut self, colors: &Colors) {
        self.picture.clear(colors.floor);
        for cell in Cell::all().filter(|cell| (cell.x + cell.y) % 2 == 0) {
            self.picture.fill(LEFT + cell.x * TILE, TOP + cell.y * TILE, TILE, TILE, colors.floor_light);
        }
    }

    /// Clears the margins, into which a head at the edge reaches, and draws the frame there.
    fn draw_edge(&mut self, colors: &Colors, edge: Edge) {
        let area = Rect::new(LEFT, TOP, COLUMNS * TILE, ROWS * TILE);
        self.picture.fill(0, 0, WIDTH, TOP, colors.floor);
        self.picture.fill(0, area.y + area.h, WIDTH, HEIGHT, colors.floor);
        self.picture.fill(0, 0, LEFT, HEIGHT, colors.floor);
        self.picture.fill(area.x + area.w, 0, LEFT, HEIGHT, colors.floor);
        draw_frame(&mut self.picture, colors, area, edge);
    }

    /// The game as it is now.
    pub fn draw_play(&mut self, play: &Play, theme: &Theme) {
        let colors = Colors::of(theme);
        let game = &play.game;
        self.draw_floor(&colors);
        draw_walls(&mut self.picture, &colors, game.field);
        if let Some(food) = game.food() {
            draw_food(&mut self.picture, &colors, food, play.clock_ms, play.food_ms);
        }
        if let Some(bonus) = game.bonus() {
            draw_bonus(&mut self.picture, &colors, bonus, play.clock_ms);
        }
        match play.bite {
            Some(Bite::Food(food)) => draw_food(&mut self.picture, &colors, food, 0, u32::MAX),
            Some(Bite::Bonus(bonus)) => draw_bonus(&mut self.picture, &colors, Bonus { left: 0, ..bonus }, 0),
            None => {}
        }

        let mut meals = [NO_MEAL; 8];
        // The last ones, near the head, are those to see.
        for (slot, meal) in meals.iter_mut().zip(play.meals().rev()) {
            *slot = meal as f32;
        }
        let body = game.body();
        let whole = body.len() as f32 * TILE as f32;
        let mood = match game.end() {
            None => Mood::Fine,
            Some(End::Full) if play.is_still() => Mood::Fine,
            Some(End::Full) => Mood::Glad(play.end_part() * 288.0),
            Some(_) => Mood::Pale(play.end_part() * whole),
        };
        let snake = Snake {
            field: game.field,
            count: body.len(),
            cell: &|index| body[index],
            moved: play.moved(),
            vacated: game.vacated(),
            meals,
            mood,
        };
        snake.draw_body(&mut self.picture, &colors);

        let is_crashed = game.end().is_some_and(|end| end != End::Full);
        let is_near = game.food().is_some_and(|food| food.cell.distance(game.head()) <= 3);
        let is_open = play.is_mouth_open();
        let flick = play.clock_ms / 90 % if is_near { 8 } else { 30 };
        let face = Face {
            heading: game.heading(),
            look: game.next_heading(),
            is_open,
            is_blinking: play.clock_ms % 3100 > 2980 && !is_crashed,
            is_dizzy: is_crashed,
            tongue: if is_open || is_crashed { 0 } else { [1, 2, 2, 1].get(flick as usize).copied().unwrap_or(0) },
        };
        for place in snake.head_places() {
            draw_head(&mut self.picture, &colors, &face, place, is_crashed);
        }

        for crumb in &play.crumbs {
            let color = match crumb.matter {
                Matter::Food => colors.food,
                Matter::Bonus => colors.white,
                Matter::Wall => colors.stem,
            };
            let size = if crumb.left_ms > 200 { 2 } else { 1 };
            self.picture.fill(LEFT + crumb.x as i32, TOP + crumb.y as i32, size, size, color);
        }
        self.draw_edge(&colors, game.field.edge);
    }

    /// A plain background for the menu and the keys.
    pub fn draw_plain(&mut self, theme: &Theme) {
        self.picture.clear(theme.background);
    }

    /// A snake on its way to an apple, in two rows of tiles, for the menu.
    pub fn draw_sample(&mut self, theme: &Theme, row: i32) {
        const WAVE: [i32; 6] = [0, 0, 1, 1, 1, 0];
        let colors = Colors::of(theme);
        // The head first, then waves of a hill and a valley.
        let mut path = [Cell::new(0, 0); 26];
        let (mut x, mut count) = (20, 0);
        let mut last = 0;
        while x > 1 && count + 1 < path.len() {
            let down = WAVE[(20 - x) as usize % WAVE.len()];
            if down != last {
                path[count] = Cell::new(x + 1, row + down);
                count += 1;
                last = down;
                if count == path.len() {
                    break;
                }
            }
            path[count] = Cell::new(x, row + down);
            count += 1;
            x -= 1;
        }
        let field = Field { edge: Edge::Walls, layout: crate::field::Layout::Open };
        let snake = Snake {
            field,
            count,
            cell: &|index| path[index],
            moved: TILE,
            vacated: None,
            meals: [NO_MEAL; 8],
            mood: Mood::Fine,
        };
        snake.draw_body(&mut self.picture, &colors);
        let face = Face {
            heading: Direction::Right,
            look: Direction::Right,
            is_open: false,
            is_blinking: false,
            is_dizzy: false,
            tongue: 2,
        };
        draw_head(&mut self.picture, &colors, &face, snake.head_places()[0], false);
        let food = Food { cell: Cell::new(23, row), look: 0 };
        draw_food(&mut self.picture, &colors, food, 0, u32::MAX);
    }

    /// The field in small, with a snake that shows what its edge does.
    pub fn draw_small(&mut self, theme: &Theme, field: Field, left: i32, top: i32) {
        let colors = Colors::of(theme);
        for cell in Cell::all() {
            let color = match (field.is_wall(cell), (cell.x + cell.y) % 2) {
                (true, _) => colors.wall_light,
                (false, 0) => colors.floor_light,
                _ => colors.floor,
            };
            let (x, y) = (left + cell.x * SMALL_TILE, top + cell.y * SMALL_TILE);
            self.picture.fill(x, y, SMALL_TILE, SMALL_TILE, color);
        }
        let first = if field.edge == Edge::Wrap { 18 } else { 6 };
        for step in 0..12 {
            let x = left + (first + step) % COLUMNS * SMALL_TILE;
            let color = if step == 11 { colors.white } else { colors.skin };
            self.picture.fill(x, top + 5 * SMALL_TILE, SMALL_TILE, SMALL_TILE, color);
        }
        let food = if field.edge == Edge::Wrap { 7 } else { 21 };
        self.picture.fill(left + food * SMALL_TILE, top + 5 * SMALL_TILE, SMALL_TILE, SMALL_TILE, colors.food);
        let area = Rect::new(left, top, COLUMNS * SMALL_TILE, ROWS * SMALL_TILE);
        draw_frame(&mut self.picture, &colors, area, field.edge);
    }

    /// An arrow to the left or to the right.
    pub fn draw_arrow(&mut self, x: i32, y: i32, is_left: bool, color: Color) {
        self.picture.sprite(&ARROW, x, y, if is_left { 2 } else { 0 }, |_| Some(color));
    }

    /// Steps back behind a panel.
    pub fn dim(&mut self, theme: &Theme) {
        for y in BODY.y..BODY.y + BODY.h {
            for x in 0..WIDTH {
                self.picture.blend(x, y, theme.background, 95);
            }
        }
    }

    /// A panel for text.
    pub fn draw_panel(&mut self, theme: &Theme, area: Rect) {
        self.picture.fill(area.x - 2, area.y - 2, area.w + 4, area.h + 4, theme.background);
        self.picture.fill(area.x, area.y, area.w, area.h, theme.main);
        self.picture.fill(area.x + 1, area.y + 1, area.w - 2, area.h - 2, theme.tile);
    }
}

#[cfg(test)]
pub mod tests {
    use super::{Colors, Scene, LEFT, TOP};
    use crate::choices::{Choices, Speed};
    use crate::field::{Cell, Edge, Field, Layout};
    use crate::play::tests::nearly_full;
    use crate::play::{middle, Play, TILE};
    use crate::rules::tests::{put_bonus, put_food};
    use arcade::{Direction, Random};
    use qubix::{Color, Theme};

    /// The colours of the two themes that come with the system.
    pub fn themes() -> [Theme; 2] {
        let color = |value: u32| Color { r: (value >> 16) as u8, g: (value >> 8) as u8, b: value as u8 };
        let theme = |roles: [u32; 11], selected_fill| Theme {
            main: color(roles[0]),
            text_on_main: color(roles[1]),
            highlight: color(roles[2]),
            background: color(roles[3]),
            tile: color(roles[4]),
            selected_tile: color(roles[5]),
            icon: color(roles[6]),
            name: color(roles[7]),
            text: color(roles[8]),
            wallpaper: color(roles[9]),
            disabled: color(roles[10]),
            selected_fill,
        };
        [
            theme(
                [
                    0x56728B, 0xFFFFFF, 0xFF7E30, 0x081018, 0x182029, 0x56728B, 0x7490A9, 0xCFDAE2, 0x94A9BA, 0x2F4252,
                    0x647A8E,
                ],
                true,
            ),
            theme(
                [
                    0xFF7E30, 0x16181A, 0x8CB4D5, 0x101010, 0x181C21, 0x292C31, 0xFF7E30, 0xE6E8EA, 0xA6ABB0, 0x3A3F44,
                    0x70757A,
                ],
                false,
            ),
        ]
    }

    fn play(edge: Edge) -> Play {
        let choices = Choices { speed: Speed::Fast, field: Field { edge, layout: Layout::Open } };
        let mut play = Play::new(choices, Random::new(1));
        put_food(&mut play.game, Cell::new(0, 0));
        play
    }

    /// How many pixels of a tile have a colour.
    fn count(scene: &Scene, cell: Cell, color: Color) -> usize {
        let (left, top) = (LEFT + cell.x * TILE, TOP + cell.y * TILE);
        (0..TILE * TILE)
            .filter(|index| scene.picture.get(left + index % TILE, top + index / TILE) == Some(color))
            .count()
    }

    #[test]
    fn every_tile_of_the_snake_is_drawn_and_nothing_else() {
        for theme in &themes() {
            let colors = Colors::of(theme);
            let mut scene = Scene::new();
            let mut play = nearly_full();
            scene.draw_play(&play, theme);
            for cell in play.game.body().iter().skip(1) {
                let (x, y) = middle(*cell);
                let color = scene.picture.get(LEFT + x, TOP + y).unwrap();
                assert!(color != colors.floor && color != colors.floor_light, "{cell:?}");
            }
            play = self::play(Edge::Walls);
            for _ in 0..40 {
                play.advance(20, None);
                scene.draw_play(&play, theme);
                for cell in Cell::all().filter(|cell| (cell.y - 5).abs() > 1 && cell.y > 0) {
                    let floor = if (cell.x + cell.y) % 2 == 0 { colors.floor_light } else { colors.floor };
                    assert_eq!(count(&scene, cell, floor), (TILE * TILE) as usize, "{cell:?}");
                }
            }
        }
    }

    #[test]
    fn the_head_slides_without_a_jump_through_the_edge_too() {
        let theme = &themes()[0];
        let mut play = play(Edge::Wrap);
        play.game.turn(Direction::Up);
        let mut scene = Scene::new();
        let mut seen = [false; 11];
        for _ in 0..400 {
            play.advance(10, None);
            scene.draw_play(&play, theme);
            let head = play.game.head();
            seen[head.y as usize] = true;
            // The eyes are the only white here, and one of them is always in sight.
            let whites: usize = Cell::all().map(|cell| count(&scene, cell, theme.name)).sum();
            assert!(whites >= 4 || play.clock_ms % 3100 > 2980, "{whites} white pixels at {head:?}");
        }
        assert_eq!(seen, [true; 11]);
    }

    #[test]
    fn the_line_around_a_bonus_gets_shorter() {
        let theme = &themes()[0];
        let mut play = play(Edge::Wrap);
        put_bonus(&mut play.game, Cell::new(20, 1));
        let mut scene = Scene::new();
        let mut last = usize::MAX;
        for _ in 0..30 {
            play.game.step();
            scene.draw_play(&play, theme);
            let around: usize = (19..=21)
                .flat_map(|x| (0..=2).map(move |y| Cell::new(x, y)))
                .filter(|cell| *cell != Cell::new(20, 1))
                .map(|cell| count(&scene, cell, theme.highlight))
                .sum();
            assert!(around < last || last == usize::MAX || around + 1 >= last, "{around} after {last}");
            last = around;
        }
        assert!(last < 26, "{last}");
    }

    #[test]
    fn the_small_field_shows_every_wall() {
        let theme = &themes()[1];
        let mut scene = Scene::new();
        for layout in [Layout::Open, Layout::Pillars, Layout::Rooms] {
            let field = Field { edge: Edge::Wrap, layout };
            scene.draw_plain(theme);
            scene.draw_small(theme, field, 40, 40);
            for cell in Cell::all().filter(|cell| cell.y != 5) {
                let color = scene.picture.get(40 + cell.x * 4 + 1, 40 + cell.y * 4 + 1);
                assert_eq!(color == Some(theme.disabled), field.is_wall(cell));
            }
        }
    }
}
