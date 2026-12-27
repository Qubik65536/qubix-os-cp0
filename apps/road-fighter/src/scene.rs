//! Draws the road, the land beside it and everything on it, into a picture. All colours are mixes of those of the theme.

use arcade::{mix, scaled, Picture, Random, Sprite};
use qubix::{Color, Theme};

use crate::art;
use crate::effects::{Effects, Look};
use crate::race::{Motion, Phase, Race, CAR_LENGTH, CAR_WIDTH, LAP, READY};
use crate::road::{RAIL, RUMBLE, SHOULDER, WORLD_LEFT, WORLD_RIGHT};
use crate::stage::{Hazard, Land};
use crate::traffic::{Kind, Thing, Turn, PIXELS};

/// The rows between the bars of the kit.
pub const TOP: i32 = 19;
pub const BOTTOM: i32 = 153;
/// The row in which the middle of the car is.
pub const CAR_ROW: i32 = 124;
/// The grain of the ground repeats after so many pixels.
const GRAIN: i32 = 64;
/// Between two things beside the road.
const PLOT: i32 = 24;
/// The waves and the bends of the shore, for each pixel along the road. Both repeat after a lap too.
const WAVES: f32 = 2002.0 * std::f32::consts::TAU / LAP as f32;
const SHORE: f32 = 467.0 * std::f32::consts::TAU / LAP as f32;

/// The colours that everything is mixed from.
#[derive(Clone, Copy)]
pub struct Inks {
    pub dark: Color,
    pub tile: Color,
    pub quiet: Color,
    /// The warmer one of the two strong colours of the theme, and the other one, so that sand is warm in each theme.
    pub warm: Color,
    pub cool: Color,
    pub light: Color,
    pub grey: Color,
    pub player: Color,
}

impl Inks {
    pub fn new(theme: &Theme) -> Inks {
        let warmth = |color: Color| color.r as i32 - color.b as i32;
        let (warm, cool) = if warmth(theme.main) > warmth(theme.highlight) {
            (theme.main, theme.highlight)
        } else {
            (theme.highlight, theme.main)
        };
        Inks {
            dark: theme.background,
            tile: theme.tile,
            quiet: theme.wallpaper,
            warm,
            cool,
            light: theme.name,
            grey: theme.text,
            player: theme.highlight,
        }
    }
}

/// How a land looks.
#[derive(Clone, Copy)]
struct Ground {
    land: Land,
    base: Color,
    /// Large spots, and the small light and dark grains.
    spot: Color,
    fleck: Color,
    pit: Color,
    verge: Color,
    road: Color,
    tar: Color,
    line: Color,
    kerb: [Color; 2],
    rail: Color,
    post: Color,
    water: Color,
    foam: Color,
    /// Four shades of what grows or stands there, from dark to light.
    shades: [Color; 4],
    /// The front of a house, and a warm roof among the others.
    wall: Color,
    tiles: Color,
    lamp: Color,
    night: u8,
}

impl Ground {
    fn new(inks: &Inks, land: Land) -> Ground {
        let Inks { dark, tile, quiet, warm, cool, light, grey, .. } = *inks;
        let leaves = |from: Color, to: Color| [mix(dark, from, 110), mix(dark, from, 190), from, mix(from, to, 110)];
        let (base, verge, shades) = match land {
            Land::City => (mix(tile, quiet, 190), mix(quiet, grey, 50), leaves(cool, light)),
            Land::Coast => {
                let sand = mix(mix(dark, warm, 120), light, 80);
                (sand, mix(sand, warm, 40), leaves(cool, light))
            }
            Land::Forest => (mix(dark, cool, 90), mix(dark, cool, 130), leaves(cool, light)),
            Land::Desert => (mix(dark, warm, 125), mix(dark, warm, 165), leaves(mix(warm, light, 60), light)),
            Land::Snow => (mix(quiet, light, 165), mix(quiet, light, 125), leaves(mix(cool, light, 100), light)),
            Land::Night => (mix(dark, quiet, 170), mix(dark, quiet, 220), leaves(cool, light)),
        };
        let road = match land {
            Land::Snow => mix(tile, quiet, 90),
            Land::Desert => mix(tile, warm, 14),
            _ => mix(dark, tile, 190),
        };
        Ground {
            land,
            base,
            spot: mix(base, dark, 26),
            fleck: mix(base, light, 60),
            pit: mix(base, dark, 90),
            verge,
            road,
            tar: mix(road, light, 14),
            line: mix(road, light, 170),
            kerb: [warm, light],
            rail: mix(quiet, light, 150),
            post: mix(dark, quiet, 160),
            water: mix(dark, cool, 170),
            foam: mix(cool, light, 170),
            shades,
            wall: mix(dark, cool, 40),
            tiles: mix(mix(dark, cool, 120), warm, 90),
            lamp: mix(warm, light, 90),
            night: if land == Land::Night { 165 } else { 0 },
        }
    }
}

/// The colours of a car.
#[derive(Clone, Copy)]
pub struct Paint {
    body: Color,
    shadow: Color,
    shine: Color,
    stripe: Color,
    load: Color,
}

impl Paint {
    fn new(inks: &Inks, body: Color, stripe: Color) -> Paint {
        Paint {
            body,
            shadow: mix(body, inks.dark, 120),
            shine: mix(body, inks.light, 130),
            stripe,
            load: mix(inks.quiet, inks.grey, 110),
        }
    }

    pub fn player(inks: &Inks) -> Paint {
        Paint { shine: mix(inks.player, inks.light, 170), ..Paint::new(inks, inks.player, inks.light) }
    }

    pub fn traffic(inks: &Inks, number: u32) -> Paint {
        let body = match number % 5 {
            0 => inks.light,
            1 => mix(inks.cool, inks.light, 40),
            2 => inks.grey,
            3 => mix(inks.cool, inks.dark, 50),
            _ => mix(inks.quiet, inks.light, 70),
        };
        Paint::new(inks, body, inks.warm)
    }

    /// The colour of a character of a drawing.
    pub fn color(&self, inks: &Inks, mark: u8) -> Option<Color> {
        Some(match mark {
            b'b' => self.body,
            b'd' => self.shadow,
            b'l' => self.shine,
            b's' => self.stripe,
            b'c' => self.load,
            b'C' => mix(self.load, inks.light, 120),
            b'D' | b'K' => mix(self.load, inks.dark, 110),
            b'k' => mix(self.load, inks.light, 80),
            b'w' => mix(inks.dark, inks.quiet, 90),
            b'g' => mix(inks.quiet, inks.light, 130),
            b't' | b'T' => scaled(inks.dark, 0.6),
            b'h' => inks.light,
            b'r' => inks.warm,
            _ => return None,
        })
    }
}

/// Draws a sprite around its middle, turned clockwise by an angle.
pub fn turned(picture: &mut Picture, sprite: &Sprite, x: i32, y: i32, angle: f32, color: impl Fn(u8) -> Option<Color>) {
    // Steps of a 32nd of a turn look like drawn by hand, and don't shimmer.
    let step = std::f32::consts::TAU / 32.0;
    let (sin, cos) = ((angle / step).round() * step).sin_cos();
    let (middle_x, middle_y) = ((sprite.width() - 1) as f32 / 2.0, (sprite.height() - 1) as f32 / 2.0);
    let reach = (sprite.width().max(sprite.height()) * 3 / 4).max(1);
    for down in -reach..=reach {
        for right in -reach..=reach {
            let column = (cos * right as f32 + sin * down as f32 + middle_x).round() as i32;
            let row = (-sin * right as f32 + cos * down as f32 + middle_y).round() as i32;
            if column < 0 || row < 0 || column >= sprite.width() || row >= sprite.height() {
                continue;
            }
            if let Some(color) = color(sprite.rows[row as usize].as_bytes()[column as usize]) {
                picture.set(x + right, y + down, color);
            }
        }
    }
}

/// What stands on a plot beside the road.
#[derive(Clone, Copy)]
enum Object {
    Drawing(Sprite),
    /// Width and height.
    House(i32, i32),
    /// Its radius.
    Tree(i32),
}

impl Object {
    fn size(&self) -> (i32, i32) {
        match self {
            Object::Drawing(sprite) => (sprite.width(), sprite.height()),
            Object::House(width, height) => (*width, *height),
            Object::Tree(radius) => (radius * 2 + 1, radius * 2 + 1),
        }
    }

    /// What the dice give for a plot. Some stay empty.
    fn choose(random: &mut Random, land: Land, is_left: bool, is_even: bool) -> Option<Object> {
        let dice = random.below(100);
        let house = Object::House(random.between(22, 38), random.between(30, 42));
        let tree = Object::Tree(random.between(6, 10));
        Some(match land {
            Land::City if is_even => house,
            Land::City if dice < 30 => tree,
            Land::City if dice < 50 => Object::Drawing(art::BUSH),
            Land::Coast if is_left && dice < 22 => Object::Drawing(art::BOAT),
            Land::Coast if is_left && dice < 60 => Object::Drawing(art::PALM),
            Land::Coast if is_left => return None,
            Land::Coast if dice < 35 => Object::Drawing(art::PALM),
            Land::Coast if dice < 60 => Object::Drawing(art::SHADE),
            Land::Coast if dice < 70 => Object::Drawing(art::HUT),
            Land::Forest if dice < 55 => Object::Drawing(art::PINE),
            Land::Forest if dice < 88 => tree,
            Land::Forest => Object::Drawing(art::BUSH),
            Land::Desert if dice < 30 => Object::Drawing(art::CACTUS),
            Land::Desert if dice < 50 => Object::Drawing(art::ROCK),
            Land::Desert if dice < 60 => Object::Drawing(art::BUSH),
            Land::Snow if dice < 48 => Object::Drawing(art::PINE),
            Land::Snow if dice < 56 => Object::Drawing(art::SNOWMAN),
            Land::Snow if dice < 66 => Object::Drawing(art::HUT),
            Land::Night if is_even && dice < 70 => house,
            Land::Night if dice < 30 => tree,
            _ => return None,
        })
    }
}

fn draw_house(picture: &mut Picture, ground: &Ground, x: i32, y: i32, width: i32, height: i32, dice: u32) {
    let [deep, dark, middle, bright] = ground.shades;
    let wall = 13;
    let roof = height - wall;
    let tone = [dark, mix(dark, middle, 110), ground.tiles][(dice % 3) as usize];
    picture.fill(x, y, width, roof, tone);
    picture.fill(x, y, width, 1, bright);
    picture.fill(x, y, 1, roof, middle);
    picture.fill(x + width - 1, y, 1, roof, deep);
    picture.fill(x + 2, y + 2, width - 4, 1, mix(tone, deep, 90));
    // What is on the roof: a tank, vents, or a place to land.
    match dice / 3 % 3 {
        0 => {
            picture.fill(x + 5, y + 6, 8, 7, middle);
            picture.fill(x + 5, y + 6, 8, 1, bright);
            picture.fill(x + 5, y + 13, 8, 2, deep);
            picture.fill(x + width - 9, y + 7, 4, 4, middle);
        }
        1 => {
            for vent in 0..(width - 8) / 7 {
                picture.fill(x + 5 + vent * 7, y + 7, 4, 3, bright);
                picture.fill(x + 5 + vent * 7, y + 10, 4, 1, deep);
            }
        }
        _ => {
            let (middle_x, middle_y) = (x + width / 2, y + roof / 2 + 1);
            for (row, half) in [(-5, 3), (-4, 5), (-3, 6), (3, 6), (4, 5), (5, 3)] {
                picture.set(middle_x - half, middle_y + row, bright);
                picture.set(middle_x + half, middle_y + row, bright);
            }
            picture.fill(middle_x - 2, middle_y - 2, 1, 5, bright);
            picture.fill(middle_x + 2, middle_y - 2, 1, 5, bright);
            picture.fill(middle_x - 2, middle_y, 5, 1, bright);
        }
    }
    picture.fill(x, y + roof, width, wall, ground.wall);
    picture.fill(x, y + roof, width, 1, middle);
    for floor in 0..2 {
        for window in 0..(width - 4) / 5 {
            let is_lit = (dice >> (floor * 8 + window)) & 1 == 1;
            let color = if is_lit { ground.lamp } else { deep };
            picture.fill(x + 3 + window * 5, y + roof + 3 + floor * 5, 3, 3, color);
        }
    }
}

fn draw_tree(picture: &mut Picture, ground: &Ground, x: i32, y: i32, radius: i32) {
    let [deep, dark, middle, bright] = ground.shades;
    let round = |x: i32, y: i32, radius: i32| x * x + y * y <= radius * radius + radius / 2;
    for down in -radius..=radius {
        for right in -radius..=radius {
            // The light comes from the top left. A pattern of single pixels makes leaves of the edges.
            let leaf = (right * 3 + down * 5).rem_euclid(4) == 0;
            let color = if !round(right, down, radius) || (leaf && !round(right, down, radius - 1)) {
                continue;
            } else if round(right + 3, down + 3, radius / 3) {
                bright
            } else if round(right + 2, down + 2, radius * 2 / 3) != leaf {
                middle
            } else if round(right + 1, down + 1, radius - 1) {
                dark
            } else {
                deep
            };
            picture.set(x + radius + right, y + radius + down, color);
        }
    }
}

/// The painter of the race. It keeps the grain of the ground.
pub struct Scene {
    grain: Vec<u8>,
}

impl Scene {
    pub fn new() -> Scene {
        let mut random = Random::new(7);
        Scene { grain: (0..GRAIN * GRAIN).map(|_| random.below(100) as u8).collect() }
    }

    fn grain(&self, x: i32, y: i32) -> u8 {
        self.grain[(y.rem_euclid(GRAIN) * GRAIN + x.rem_euclid(GRAIN)) as usize]
    }

    /// The land at a pixel. `y` is a place along the road.
    fn land(&self, ground: &Ground, x: i32, y: i32) -> Color {
        match self.grain(x, y) {
            0..=2 => ground.fleck,
            3..=5 => ground.pit,
            _ if self.grain(x >> 3, y >> 3) < 26 && (x + y) & 1 == 0 => ground.spot,
            _ => ground.base,
        }
    }

    /// The sea left of the road, with waves that roll in.
    fn sea(&self, ground: &Ground, x: i32, y: i32, shore: i32, time: f32) -> Color {
        let from_shore = shore - x;
        let wave = (y as f32 * WAVES + time * 1.4).sin() * 2.0;
        let phase = (from_shore as f32 + wave + time * 5.0).rem_euclid(15.0);
        if from_shore as f32 <= 2.0 + wave {
            ground.foam
        } else if phase < 1.0 && self.grain(x >> 2, y >> 1) < 60 {
            mix(ground.water, ground.foam, 110)
        } else if self.grain(x, y) < 3 {
            mix(ground.water, ground.foam, 60)
        } else {
            ground.water
        }
    }

    /// One row of the picture: land, rail, verge, rumble strip and road.
    fn row(&self, picture: &mut Picture, race: &Race, ground: &Ground, row: i32, y: i32) {
        let shape = race.road.at(y as f32);
        let (left, right) = (shape.left_edge().round() as i32, shape.right_edge().round() as i32);
        let shoulder = SHOULDER as i32;
        let rail = RAIL as i32;
        let (land_left, land_right) = (left - shoulder - rail, right + shoulder + rail);
        let shore = land_left - 15 - ((y as f32 * SHORE).sin() * 4.0) as i32;
        for x in WORLD_LEFT..land_left {
            let color = if ground.land == Land::Coast && x <= shore {
                self.sea(ground, x, y, shore, race.time)
            } else {
                self.land(ground, x, y)
            };
            picture.set(x, row, color);
        }
        for x in land_right..WORLD_RIGHT {
            picture.set(x, row, self.land(ground, x, y));
        }
        let post = y.rem_euclid(14) < 2;
        for x in [land_left, land_right - rail] {
            picture.fill(x, row, rail, 1, if post { ground.post } else { ground.rail });
            picture.set(x + rail - 1, row, ground.post);
        }
        let rumble = RUMBLE as i32;
        for x in (land_left + rail..left - rumble).chain(right + rumble..land_right - rail) {
            let is_fleck = self.grain(x, y) < 9;
            picture.set(x, row, if is_fleck { ground.fleck } else { ground.verge });
        }
        let kerb = ground.kerb[(y.rem_euclid(12) / 6) as usize];
        picture.fill(left - rumble, row, rumble, 1, kerb);
        picture.fill(right, row, rumble, 1, kerb);
        for x in left..right {
            picture.set(x, row, if self.grain(x, y) < 7 { ground.tar } else { ground.road });
        }
        picture.set(left + 1, row, ground.line);
        picture.set(right - 2, row, ground.line);
        if y.rem_euclid(26) < 12 {
            for lane in -2..3 {
                if lane as f32 > -shape.left + 0.3 && (lane as f32) < shape.right - 0.3 {
                    let x = shape.lane_x(lane as f32 - 0.5).round() as i32;
                    picture.fill(x - 1, row, 2, 1, ground.line);
                }
            }
        }
    }

    /// The things beside the road, from the top down, so that a near one covers a far one.
    fn plots(&self, picture: &mut Picture, race: &Race, grounds: &[Ground; 3], base: i32) {
        let first = (base + CAR_ROW - TOP).div_euclid(PLOT) + 2;
        let last = (base + CAR_ROW - BOTTOM).div_euclid(PLOT) - 1;
        for plot in (last..=first).rev() {
            for is_left in [true, false] {
                let mut random = Random::new((plot.rem_euclid(LAP / PLOT) + 1000) as u64 * 2 + is_left as u64);
                let y = plot * PLOT;
                let ground = ground_at(race, grounds, y);
                let Some(object) = Object::choose(&mut random, ground.land, is_left, plot & 1 == 0) else { continue };
                let (width, height) = object.size();
                let reach = SHOULDER + RAIL + 3.0;
                // Its middle row is on the plot. It must not touch the rail anywhere along its height.
                let along = [-height / 2, 0, height / 2].map(|more| race.road.at((y + more) as f32));
                let x = if is_left {
                    let edge = along.iter().map(|shape| shape.left_edge()).fold(f32::MAX, f32::min) - reach;
                    let room = edge as i32 - WORLD_LEFT - width;
                    let inland = match ground.land {
                        // Boats are on the water, and all else is on the narrow beach.
                        Land::Coast if matches!(object, Object::Drawing(boat) if boat.rows == art::BOAT.rows) => {
                            24 + random.between(0, 8)
                        }
                        Land::Coast => 0,
                        _ => random.between(0, room.clamp(0, 30)),
                    };
                    edge as i32 - width - inland
                } else {
                    let edge = along.iter().map(|shape| shape.right_edge()).fold(0.0, f32::max) + reach;
                    edge as i32 + random.between(0, (WORLD_RIGHT - edge as i32 - width).clamp(0, 30))
                };
                let row = CAR_ROW - (y - base) - height / 2;
                match object {
                    Object::House(..) => draw_house(picture, ground, x, row, width, height, random.bits()),
                    Object::Tree(radius) => draw_tree(picture, ground, x, row, radius),
                    Object::Drawing(sprite) => picture.sprite(&sprite, x, row, 0, |mark| match mark {
                        b'1'..=b'4' => Some(ground.shades[(mark - b'1') as usize]),
                        b'h' => Some(ground.lamp),
                        _ => Some(ground.post),
                    }),
                }
            }
        }
    }

    /// A line across the road in squares, with a flag at each end: the start and the checkpoints.
    fn line(&self, picture: &mut Picture, race: &Race, inks: &Inks, y: f32, base: i32) {
        let row = CAR_ROW - (y as i32 - base);
        if !(TOP - 20..BOTTOM + 20).contains(&row) {
            return;
        }
        let shape = race.road.at(y);
        let (left, right) = (shape.left_edge().round() as i32, shape.right_edge().round() as i32);
        for down in 0..12 {
            for x in left..right {
                let is_light = ((x - left) / 4 + down / 4) & 1 == 0;
                picture.set(x, row + down, if is_light { inks.light } else { inks.dark });
            }
        }
        for (pole, side) in [(left - 8, -1), (right + 7, 1)] {
            picture.fill(pole, row - 14, 2, 26, inks.light);
            for down in 0..9 {
                let reach = 10 - (down - 4_i32).abs() / 2;
                for out in 1..=reach {
                    let wave = ((out as f32 * 0.7 + race.time * 9.0).sin() * 1.2) as i32;
                    let color = if (out / 3 + down / 3) & 1 == 0 { inks.warm } else { inks.light };
                    picture.set(pole + side * (out + 1), row - 14 + down + wave, color);
                }
            }
        }
    }

    fn shadow(&self, picture: &mut Picture, inks: &Inks, x: i32, y: i32, width: i32, length: i32) {
        for down in 1..length - 1 {
            for right in 0..width - 1 {
                picture.blend(x - width / 2 + right + 3, y - length / 2 + down + 3, inks.dark, 120);
            }
        }
    }

    fn thing(&self, picture: &mut Picture, race: &Race, inks: &Inks, thing: &Thing, base: i32) {
        let row = CAR_ROW - (thing.y.floor() as i32 - base);
        if !(TOP - 25..BOTTOM + 25).contains(&row) {
            return;
        }
        let x = thing.x(&race.road).round() as i32;
        let is_on = (race.time * 7.0) as i32 & 1 == 0;
        let (sprite, paint) = match thing.kind {
            Kind::Lying(hazard) => {
                let sprite = match hazard {
                    Hazard::Oil => art::OIL,
                    Hazard::Rock => art::ROCK,
                    Hazard::Works => art::WORKS,
                };
                let shades = [mix(inks.dark, inks.quiet, 100), inks.quiet, mix(inks.quiet, inks.grey, 150), inks.light];
                let lamp = if is_on { inks.warm } else { mix(inks.warm, inks.dark, 140) };
                let color = |mark: u8| match (hazard, mark) {
                    (Hazard::Oil, b'o') => Some(scaled(inks.dark, 0.5)),
                    (Hazard::Oil, _) => Some(mix(inks.cool, inks.light, 60)),
                    (_, b'1'..=b'4') => Some(shades[(mark - b'1') as usize]),
                    (_, b'y') => Some(lamp),
                    (_, b's') => Some(inks.warm),
                    _ => Some(inks.light),
                };
                let (left, top) = (x - sprite.width() / 2, row - sprite.height() / 2);
                if hazard == Hazard::Oil {
                    // Oil is as dark as the road, so it gets an edge that shines.
                    let edge = mix(inks.dark, mix(inks.cool, inks.light, 60), 170);
                    for (right, down) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        picture.sprite(&sprite, left + right, top + down, 0, |_| Some(edge));
                    }
                }
                return picture.sprite(&sprite, left, top, 0, color);
            }
            Kind::Fuel => {
                let body = if is_on { inks.warm } else { inks.light };
                let load = if is_on { inks.light } else { mix(inks.warm, inks.light, 110) };
                (art::FUEL, Paint { load, stripe: inks.dark, ..Paint::new(inks, body, inks.dark) })
            }
            Kind::Car => (art::CAR, Paint::traffic(inks, thing.paint)),
            Kind::Small => (art::SMALL, Paint::traffic(inks, thing.paint)),
            Kind::Weaver => (art::WEAVER, Paint::traffic(inks, thing.paint * 2)),
            Kind::Truck => (art::TRUCK, Paint::traffic(inks, thing.paint + 1)),
        };
        let (width, height) = (sprite.width(), sprite.height());
        self.shadow(picture, inks, x, row, width, height);
        let angle = match thing.turn {
            Turn::Moving(_) => (thing.to - thing.lane) as f32 * 0.2,
            _ => 0.0,
        };
        turned(picture, &sprite, x, row, angle, |mark| paint.color(inks, mark));
        // The indicator: the lamps of that side, and an arrow beside the car.
        if thing.turn != Turn::None && thing.to != thing.lane && is_on {
            let side = thing.to - thing.lane;
            let edge = x + side * (width / 2);
            for lamp in [row - height / 2 + 1, row + height / 2 - 4] {
                picture.fill(edge - 1, lamp, 3, 3, inks.warm);
            }
            for down in -4..=4_i32 {
                let tip = edge + side * (8 - down.abs());
                picture.fill(tip.min(tip - side), row + down, 2, 1, inks.warm);
            }
        }
    }

    fn player(&self, picture: &mut Picture, race: &Race, inks: &Inks, x: i32) {
        let (width, length) = (CAR_WIDTH as i32, CAR_LENGTH as i32);
        let is_blinking = race.safe > 0.0 && (race.safe * 12.0) as i32 & 1 == 0;
        if is_blinking {
            return;
        }
        let mut paint = Paint::player(inks);
        if let Motion::Crash(time) = race.motion {
            // It burns out, and is gone before it comes back.
            if time > 0.8 {
                return;
            }
            let burnt = (time * 420.0).min(215.0) as u8;
            paint = Paint {
                body: mix(paint.body, inks.dark, burnt),
                shadow: mix(paint.shadow, inks.dark, burnt),
                shine: mix(paint.shine, inks.dark, burnt),
                ..paint
            };
        }
        // The grass shakes it.
        let shake = if race.is_on_grass() && race.speed > 40.0 { (race.time * 40.0) as i32 & 1 } else { 0 };
        self.shadow(picture, inks, x, CAR_ROW, width, length);
        turned(picture, &art::PLAYER, x, CAR_ROW + shake, race.angle, |mark| paint.color(inks, mark));
    }

    /// Fire in the first moment of a crash: rings that grow.
    fn fire(&self, picture: &mut Picture, inks: &Inks, x: i32, time: f32) {
        let (outer, inner) = (time * 46.0 + 4.0, (time - 0.16) * 62.0);
        for down in -26..=26_i32 {
            for right in -26..=26_i32 {
                let away = ((right * right + down * down) as f32).sqrt() + self.grain(right, down) as f32 * 0.05;
                if away < outer.min(24.0) && away > inner {
                    let color = if away < outer * 0.45 {
                        inks.light
                    } else if away < outer * 0.8 {
                        inks.warm
                    } else {
                        mix(inks.warm, inks.dark, 130)
                    };
                    picture.set(x + right, CAR_ROW + down, color);
                }
            }
        }
    }

    fn puffs(&self, picture: &mut Picture, race: &Race, inks: &Inks, effects: &Effects) {
        for puff in &effects.puffs {
            let (x, row) = (puff.x.round() as i32, CAR_ROW - (puff.y - race.place.y).round() as i32);
            let left = 1.0 - puff.age / puff.life;
            match puff.look {
                Look::Spark => {
                    let color = if left > 0.5 { inks.light } else { inks.warm };
                    picture.fill(x, row, 2, 2, color);
                }
                Look::Smoke | Look::Dust => {
                    let radius = 2 + (4.0 * (1.0 - left)) as i32;
                    let color = if puff.look == Look::Smoke { inks.grey } else { mix(inks.warm, inks.grey, 150) };
                    for down in -radius..=radius {
                        for right in -radius..=radius {
                            if right * right + down * down <= radius * radius {
                                picture.blend(x + right, row + down, color, (left * 130.0) as u8);
                            }
                        }
                    }
                }
            }
        }
    }

    /// Darkens the night, but not where a lamp or the headlights shine. The light has four steps with a pattern of
    /// pixels between them.
    fn night(&self, picture: &mut Picture, race: &Race, inks: &Inks, grounds: &[Ground; 3], base: i32, car: i32) {
        const LAMPS: i32 = PLOT * 4;
        let dark = scaled(inks.dark, 0.6);
        let has_beam = !matches!(race.motion, Motion::Crash(_));
        for row in TOP..BOTTOM {
            let y = base + CAR_ROW - row;
            let ground = ground_at(race, grounds, y);
            if ground.night == 0 {
                continue;
            }
            // The lamps stand in turn on the left and on the right.
            let lamp = (y + LAMPS / 2).div_euclid(LAMPS);
            let shape = race.road.at((lamp * LAMPS) as f32);
            let lamp_x = if lamp & 1 == 0 { shape.left_edge() + 6.0 } else { shape.right_edge() - 6.0 };
            let from_lamp = (y - lamp * LAMPS) as f32;
            let ahead = (CAR_ROW - 8 - row) as f32;
            for x in WORLD_LEFT..WORLD_RIGHT {
                let across = x as f32 - lamp_x;
                let pool = 1.0 - (across * across + from_lamp * from_lamp * 1.3) / 1500.0;
                let beam = if ahead > 0.0 && has_beam {
                    let wide = 7.0 + ahead * 0.3;
                    let off = (x as f32 - car as f32 - race.angle * ahead).abs() / wide;
                    (1.25 - off * off).min(1.0) * (1.15 - ahead / 125.0)
                } else {
                    0.0
                };
                let light = pool.max(beam).clamp(0.0, 1.0) * 4.0;
                let pattern = [0.1, 0.6, 0.85, 0.35][((x & 1) + (row & 1) * 2) as usize];
                let step = (light + pattern).floor().min(4.0) / 4.0;
                // A window with light in it stays bright.
                if picture.get(x, row) != Some(ground.lamp) {
                    let part = ground.night as f32 * (1.0 - step * 0.92);
                    picture.blend(x, row, dark, part as u8);
                }
                if step > 0.0 {
                    picture.blend(x, row, inks.light, (step * 26.0) as u8);
                }
            }
        }
        // The lamps themselves, and the lights of the cars.
        let first = (base + CAR_ROW - TOP).div_euclid(LAMPS) + 1;
        for lamp in first - 3..=first {
            let y = lamp * LAMPS;
            let ground = ground_at(race, grounds, y);
            if ground.night == 0 {
                continue;
            }
            let shape = race.road.at(y as f32);
            let row = CAR_ROW - (y - base);
            let is_left = lamp & 1 == 0;
            let post = if is_left { shape.left_edge() - 12.0 } else { shape.right_edge() + 11.0 } as i32;
            let side = if is_left { 1 } else { -1 };
            picture.fill(post, row, 2, 14, ground.rail);
            for out in 0..10 {
                picture.set(post + side * out, row, ground.rail);
            }
            let bulb = post + side * 10;
            picture.fill(bulb - 2, row, 5, 3, inks.light);
            picture.fill(bulb - 1, row + 1, 3, 3, ground.lamp);
        }
        for thing in &race.traffic.things {
            let row = CAR_ROW - (thing.y.floor() as i32 - base);
            let is_dark = ground_at(race, grounds, thing.y as i32).night > 0;
            if thing.kind.is_lying() || !is_dark || !(TOP - 20..BOTTOM + 20).contains(&row) {
                continue;
            }
            let x = thing.x(&race.road).round() as i32;
            let back = row + thing.kind.length() as i32 / 2 - 2;
            let half = thing.kind.width() as i32 / 2 - 2;
            for lamp in [x - half, x + half] {
                picture.fill(lamp - 1, back, 3, 2, inks.warm);
                for (right, down) in [(-2, 0), (2, 0), (0, -1), (0, 2), (-1, 2), (1, 2), (0, 3)] {
                    picture.blend(lamp + right, back + down, inks.warm, 130);
                }
            }
        }
    }

    /// Signs at the top of the picture for what will come into it soon.
    fn signs(&self, picture: &mut Picture, race: &Race, inks: &Inks, base: i32) {
        let is_on = (race.time * 8.0) as i32 & 1 == 0;
        // A hazard and fuel matter more than a car, so they come first, and a sign next to another one stays out.
        let matters = |thing: &&Thing| thing.kind.is_lying() || thing.kind == Kind::Fuel;
        let things = &race.traffic.things;
        let (first, last) = (things.iter().filter(matters), things.iter().filter(|thing| !matters(thing)));
        let mut taken = [-99; 8];
        let mut count = 0;
        for thing in first.chain(last) {
            let above = TOP - (CAR_ROW - (thing.bottom() as i32 - base));
            if above <= 0 {
                continue;
            }
            // How soon it comes, at the speed of the car now.
            let soon = above as f32 / ((race.speed - thing.speed) * PIXELS).max(1.0);
            let x = thing.x(&race.road).round() as i32;
            let (sprite, limit, color) = match thing.kind {
                Kind::Lying(_) => (art::WARNING, 1.3, if is_on { inks.warm } else { inks.light }),
                Kind::Fuel => (art::DROP, 1.2, if is_on { inks.warm } else { inks.light }),
                _ => (art::COMING, 0.8, mix(inks.grey, inks.light, 128)),
            };
            if soon < limit && count < taken.len() && taken.iter().all(|other| (x - other).abs() > 13) {
                taken[count] = x;
                count += 1;
                let edge = scaled(inks.dark, 0.5);
                let (left, top) = (x - sprite.width() / 2, TOP + 2);
                for (right, down) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    picture.sprite(&sprite, left + right, top + down, 0, |_| Some(edge));
                }
                picture.sprite(&sprite, left, top, 0, |mark| match mark {
                    b'k' => Some(edge),
                    b'l' => Some(inks.light),
                    _ => Some(color),
                });
            }
        }
    }

    /// The three lights before the start.
    fn lights(&self, picture: &mut Picture, inks: &Inks, time: f32) {
        let (x, y) = ((WORLD_LEFT + WORLD_RIGHT) / 2 - 33, 48);
        picture.fill(x - 1, y - 1, 68, 24, inks.quiet);
        picture.fill(x, y, 66, 22, scaled(inks.dark, 0.6));
        let on = (time / READY * 3.0) as i32;
        for light in 0..3 {
            let (middle_x, middle_y) = (x + 12 + light * 21, y + 11);
            for down in -8..=8_i32 {
                for right in -8..=8_i32 {
                    let away = right * right + down * down;
                    let color = if away > 68 {
                        continue;
                    } else if light > on {
                        mix(inks.dark, inks.quiet, if away > 46 { 190 } else { 110 })
                    } else if (right + 3) * (right + 3) + (down + 3) * (down + 3) < 7 {
                        inks.light
                    } else {
                        mix(inks.warm, inks.dark, if away > 46 { 90 } else { 0 })
                    };
                    picture.set(middle_x + right, middle_y + down, color);
                }
            }
        }
    }

    /// Draws the whole world between the instruments.
    pub fn draw(&self, picture: &mut Picture, race: &Race, effects: &Effects, inks: &Inks) {
        let base = race.place.y.floor() as i32;
        let grounds = [race.stage.saturating_sub(1), race.stage, race.stage.saturating_add(1)]
            .map(|stage| Ground::new(inks, race.stages.number(stage).land));
        for row in TOP..BOTTOM {
            let y = base + CAR_ROW - row;
            self.row(picture, race, ground_at(race, &grounds, y), row, y);
        }
        for (x, y) in &effects.marks {
            let row = CAR_ROW - (*y as i32 - base);
            if (TOP..BOTTOM).contains(&row) {
                for (right, down) in [(0, 0), (1, 0), (0, 1), (1, 1), (0, 2), (1, 2)] {
                    picture.blend(*x as i32 + right, row + down, scaled(inks.dark, 0.4), 150);
                }
            }
        }
        self.plots(picture, race, &grounds, base);
        // The start is just before the car, and each stage begins with a line too.
        let start = if race.stage == 0 { 26.0 } else { race.stage_start };
        self.line(picture, race, inks, start, base);
        self.line(picture, race, inks, race.stage_end, base);
        let car = race.place.x.round() as i32;
        for thing in race.traffic.things.iter().filter(|thing| thing.kind.is_lying()) {
            self.thing(picture, race, inks, thing, base);
        }
        for thing in race.traffic.things.iter().filter(|thing| !thing.kind.is_lying()) {
            self.thing(picture, race, inks, thing, base);
        }
        // The night doesn't cover the player's own car.
        if grounds.iter().any(|ground| ground.night > 0) {
            self.night(picture, race, inks, &grounds, base, car);
        }
        self.player(picture, race, inks, car);
        if let Motion::Crash(time) = race.motion {
            if time < 0.5 {
                self.fire(picture, inks, car, time);
            }
        }
        self.puffs(picture, race, inks, effects);
        self.signs(picture, race, inks, base);
        if let Phase::Ready(time) = race.phase {
            self.lights(picture, inks, time);
        }
    }
}

/// The look of the land at a place along the road.
fn ground_at<'a>(race: &Race, grounds: &'a [Ground; 3], y: i32) -> &'a Ground {
    &grounds[(race.stage_at(y as f32).saturating_add(1) - race.stage).min(2)]
}
