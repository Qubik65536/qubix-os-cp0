//! Draws a session: the road with the cars, and around it the map, the speed, the times and the next corner.

use arcade::ui::{frame, gauge, text_over, BODY};
use arcade::{mix, put, Picture};
use qubix::{text_width, Canvas, Color, Rect, Theme};

use crate::body::Look;
use crate::car::{Car, Class, BOOST};
use crate::race::{Kind, Race, NAMES, PLAYER};
use crate::track::{Corner, Surface, Track};
use crate::view::{noise, Lens, Point, View, BOTTOM};

const MIDDLE: i32 = 160;
const MAP: Rect = Rect::new(4, BODY.y + 86, 44, 44);
/// The racing line is shown so far ahead, with a mark each few metres.
const LINE_LENGTH: f32 = 110.0;
const LINE_STEP: f32 = 4.0;
const MARGIN: i32 = 6;
/// The board between the sessions of a weekend.
const BOARD: Rect = Rect::new(40, BODY.y + 3, 240, 128);
const BOARD_ROW: i32 = 13;

/// Minutes, seconds and thousandths, or only tenths for a clock that runs.
pub fn write_time(text: &mut String, milliseconds: u32, is_exact: bool) -> &str {
    let (minutes, seconds, rest) = (milliseconds / 60_000, milliseconds / 1000 % 60, milliseconds % 1000);
    match is_exact {
        true => put(text, format_args!("{minutes}:{seconds:02}.{rest:03}")),
        false => put(text, format_args!("{minutes}:{seconds:02}.{}", rest / 100)),
    }
}

/// The colour of a rival. Nobody has the one of the player.
fn paint(driver: usize, theme: &Theme) -> Color {
    match driver {
        PLAYER => theme.highlight,
        1 => theme.name,
        2 => theme.icon,
        3 => mix(theme.main, theme.name, 60),
        4 => theme.text,
        5 => mix(theme.icon, theme.background, 100),
        6 => mix(theme.text, theme.background, 110),
        _ => mix(theme.main, theme.background, 60),
    }
}

/// Smoke of the tires, or dust and snow behind a car on a loose road. It needs no memory: the time says where each cloud is.
fn draw_smoke(picture: &mut Picture, view: &View, race: &Race, car: &Car, point: Point, theme: &Theme) {
    let is_loose = race.track.layout.surface != Surface::Tarmac;
    let strength = if is_loose { (car.speed / 30.0).min(1.0) } else { (car.slide * 2.5).min(1.0) };
    let strength = if car.has_handbrake { 1.0 } else { strength };
    if strength < 0.15 || point.z > 70.0 {
        return;
    }
    let color = if race.track.layout.surface == Surface::Gravel { theme.text } else { theme.name };
    for cloud in 0..6 {
        let phase = (race.time as f32 * 2.6 + cloud as f32 / 6.0).rem_euclid(1.0);
        let side = if cloud % 2 == 0 { -0.8 } else { 0.8 };
        // It stays behind, so it comes towards the camera.
        let z = point.z - 2.0 - phase * 2.5;
        if z < 2.5 {
            continue;
        }
        let place = Point { x: point.x + side * (1.0 + phase * 0.6), y: point.y + 0.2 + phase * 0.5, z };
        let (x, y) = view.lens.show(place);
        let radius = ((0.25 + phase * 0.7) * view.lens.focus / z).min(16.0) as i32;
        let part = (95.0 * (1.0 - phase) * strength) as u8;
        for down in (-radius..=radius).filter(|down| (BODY.y..BOTTOM).contains(&(y as i32 + down))) {
            let reach = ((radius * radius - down * down) as f32).sqrt() as i32;
            for right in -reach..=reach {
                picture.blend(x as i32 + right, y as i32 + down, color, part);
            }
        }
    }
}

/// The corner that comes, if it is close enough to matter, and whether the car is too fast for it.
fn corner_ahead(race: &Race) -> Option<(Corner, f32, bool)> {
    let car = &race.player().car;
    let (corner, metres) = race.track.corner_ahead(car.place)?;
    let is_near = metres < 40.0 + car.speed * 3.0 && corner.grade <= 5;
    let pace = race.line.pace(&race.track, car.place + car.speed * 0.25);
    is_near.then_some((corner, metres, car.speed > pace * 1.02))
}

fn draw_sign(picture: &mut Picture, corner: &Corner, is_lit: bool, theme: &Theme) {
    // The tighter, the more arrows.
    let count = match corner.grade {
        1 | 2 => 3,
        3 => 2,
        _ => 1,
    };
    let area = Rect::new(MIDDLE - 20, BODY.y + 3, 40, 15);
    let (ground, color) = if is_lit { (theme.highlight, theme.background) } else { (theme.background, theme.name) };
    picture.fill(area.x, area.y, area.w, area.h, ground);
    frame(picture, area, if is_lit { theme.background } else { theme.main });
    for index in 0..count {
        let middle = MIDDLE + (2 * index - count + 1) * 5;
        for down in -4..=4i32 {
            picture.fill(middle + corner.side * (2 - down.abs()) - 1, area.y + 7 + down, 3, 1, color);
        }
    }
}

/// Where a place of the track is on its map in an area.
fn on_map(track: &Track, area: Rect, place: f32) -> (i32, i32) {
    let size = (area.w.min(area.h) - 1) as f32;
    let (x, y) = track.node(place).map;
    let left = area.x as f32 + ((area.w - 1) as f32 - size * track.map_size.0) / 2.0;
    let top = area.y as f32 + ((area.h - 1) as f32 - size * track.map_size.1) / 2.0;
    ((left + x * size).round() as i32, (top + y * size).round() as i32)
}

/// The way of a track inside an area, with a mark at its start.
fn draw_map(picture: &mut Picture, track: &Track, area: Rect, width: i32, color: Color, mark: Color) {
    for index in (0..track.nodes.len()).step_by(2) {
        let (x, y) = on_map(track, area, index as f32 * track.gap + 0.1);
        picture.fill(x, y, width, width, color);
    }
    let (x, y) = on_map(track, area, 0.1);
    picture.fill(x - 1, y - 1, 3, 3, mark);
}

/// What the scene shows besides the session itself.
pub struct Extras {
    /// The racing line lies on the road.
    pub has_line: bool,
    /// The car of the best lap drives along.
    pub has_ghost: bool,
}

fn draw_line(picture: &mut Picture, view: &View, race: &Race, (from, to): (f32, f32), theme: &Theme) {
    let car = &race.player().car;
    let first = (from / LINE_STEP).ceil() as i32;
    for step in (first..).take_while(|step| (*step as f32) * LINE_STEP < to) {
        let place = step as f32 * LINE_STEP;
        if !(6.0..LINE_LENGTH).contains(&(place - car.place)) {
            continue;
        }
        let offset = race.line.offset(&race.track, place);
        let is_slow = race.line.pace(&race.track, place) < car.speed * 0.98;
        if let Some(spot) = view.spot(&race.track, car, place - car.place, offset, 0.0) {
            view.mark(picture, &spot, if is_slow { theme.highlight } else { theme.name });
        }
    }
}

/// The cars on a piece of the road, the far ones first.
fn draw_cars(picture: &mut Picture, view: &View, race: &Race, (from, to): (f32, f32), theme: &Theme) {
    let own = &race.player().car;
    let mut before = f32::MAX;
    loop {
        // The farthest one that isn't drawn yet. There are never more than a few, so no list is needed.
        let gap = |index: usize| race.gap(own, &race.drivers[index].car);
        let next = (0..race.drivers.len())
            .filter(|index| gap(*index) < before && (from..to).contains(&(own.place + gap(*index))))
            .max_by(|one, two| gap(*one).total_cmp(&gap(*two)));
        let Some(index) = next else { break };
        before = gap(index);
        let car = &race.drivers[index].car;
        let up = car.height - race.track.height(car.place);
        let Some(spot) = view.spot(&race.track, own, before, car.offset, up) else { continue };
        let look = Look {
            class: race.setup.class,
            point: spot.point,
            // The nose goes ahead of the car into the bend, and far more with the handbrake.
            turn: spot.turn + car.heading + car.lean * if car.has_handbrake { 0.5 } else { 0.07 },
            color: paint(index, theme),
            is_braking: car.is_braking,
            is_ghost: index != PLAYER && race.is_rally(),
        };
        look.draw(picture, &view.lens, theme);
        draw_smoke(picture, view, race, car, spot.point, theme);
    }
}

fn draw_ghost(picture: &mut Picture, view: &View, race: &Race, (from, to): (f32, f32), theme: &Theme) {
    let own = &race.player().car;
    let Some((part, offset)) = race.ghost_at() else { return };
    let length = if race.track.is_ring { race.track.length } else { race.goal() };
    let ahead = (part - race.part()) * length;
    if !(from..to).contains(&(own.place + ahead)) || ahead.abs() < 1.0 {
        return;
    }
    if let Some(spot) = view.spot(&race.track, own, ahead, offset, 0.0) {
        let (class, point, turn) = (race.setup.class, spot.point, spot.turn);
        Look { class, point, turn, color: theme.name, is_braking: false, is_ghost: true }
            .draw(picture, &view.lens, theme);
    }
}

pub fn draw(picture: &mut Picture, race: &Race, extras: &Extras, theme: &Theme) {
    let car = &race.player().car;
    let (track, spec) = (&race.track, race.spec());
    // Beside the road the camera shakes.
    let is_rough = car.offset.abs() > track.layout.half + 0.6 && !car.is_in_air(track);
    let shake = if is_rough {
        (noise((race.time * 30.0) as i32) % 9) as f32 * 0.012 * (car.speed / 20.0).min(1.5)
    } else {
        0.0
    };
    let view = View::new(track, car, spec.top, shake);
    view.draw(
        picture,
        track,
        theme,
        |picture, view, from, to| {
            if extras.has_ghost {
                draw_ghost(picture, view, race, (from, to), theme);
            }
            draw_cars(picture, view, race, (from, to), theme);
        },
        |picture, view, from, to| {
            if extras.has_line {
                draw_line(picture, view, race, (from, to), theme);
            }
        },
    );
    for y in MAP.y - 2..MAP.y + MAP.h + 2 {
        for x in MAP.x - 2..MAP.x + MAP.w + 2 {
            picture.blend(x, y, theme.background, 130);
        }
    }
    draw_map(picture, track, MAP, 1, theme.text, theme.main);
    for index in (0..race.drivers.len()).rev() {
        let (x, y) = on_map(track, MAP, race.drivers[index].car.place);
        let size = if index == PLAYER { 4 } else { 2 };
        picture.fill(
            x - size / 2,
            y - size / 2,
            size,
            size,
            if index == PLAYER { theme.highlight } else { theme.name },
        );
    }
    if let Some((corner, _, is_lit)) = corner_ahead(race) {
        draw_sign(picture, &corner, is_lit, theme);
    }
    if spec.has_boost {
        let color = if car.is_boosting { theme.highlight } else { theme.icon };
        gauge(picture, Rect::new(320 - MARGIN - 56, BOTTOM - 9, 56, 7), car.boost / BOOST, color, theme);
    }
    draw_lamps(picture, race, theme);
}

/// Three lamps burn one after the other, and the race starts when they go out.
fn draw_lamps(picture: &mut Picture, race: &Race, theme: &Theme) {
    let lamps = race.lamps();
    if lamps == 0 {
        return;
    }
    let area = Rect::new(MIDDLE - 33, BODY.y + 22, 66, 24);
    picture.fill(area.x, area.y, area.w, area.h, theme.background);
    frame(picture, area, theme.main);
    for lamp in 0..3 {
        let color = if (lamp as usize) < lamps { theme.highlight } else { theme.tile };
        arcade::ui::disc(picture, area.x + 13 + lamp * 20, area.y + 12, 7, color);
    }
}

pub fn write(canvas: &mut Canvas, race: &Race, theme: &Theme, text: &mut String) {
    let edge = theme.background;
    let top = BODY.y + 4;
    let right = |canvas: &mut Canvas, y: i32, text: &str, color: Color| {
        text_over(canvas, 320 - MARGIN - text_width(text), y, text, color, edge);
    };
    if race.drivers.len() > 1 {
        let place = put(text, format_args!("Place {}/{}", race.place_of(PLAYER), race.drivers.len()));
        text_over(canvas, MARGIN, top, place, theme.name, edge);
    }
    let y = if race.drivers.len() > 1 { top + 14 } else { top };
    if race.track.is_ring {
        let laps = race.setup.kind.laps();
        let lap = put(text, format_args!("Lap {}/{laps}", (race.player().laps + 1).min(laps)));
        text_over(canvas, MARGIN, y, lap, theme.text, edge);
    } else {
        text_over(canvas, MARGIN, y, put(text, format_args!("{:.0}%", race.part() * 100.0)), theme.text, edge);
    }
    let is_bad = race.track.is_ring && !race.is_clean;
    let time = write_time(text, race.lap_time(), false);
    right(canvas, top, time, if is_bad { theme.disabled } else { theme.name });
    if let Some(behind) = race.behind() {
        let color = if behind > 0.0 { theme.text } else { theme.highlight };
        right(canvas, top + 14, put(text, format_args!("{:+.2}", behind.clamp(-99.0, 99.0))), color);
    }
    if let Some((_, metres, is_lit)) = corner_ahead(race).filter(|corner| corner.1 > 0.0) {
        let metres = put(text, format_args!("{:.0} m", (metres / 10.0).ceil() * 10.0));
        let x = MIDDLE - text_width(metres) / 2;
        text_over(canvas, x, BODY.y + 20, metres, if is_lit { theme.highlight } else { theme.text }, edge);
    }
    let low = BOTTOM - if race.spec().has_boost { 24 } else { 15 };
    right(canvas, low, put(text, format_args!("{:.0} km/h", race.player().car.speed * 3.6)), theme.name);
}

/// The shapes of the board between two sessions. The road behind it stands still.
pub fn draw_board(picture: &mut Picture, theme: &Theme) {
    arcade::ui::card(picture, BOARD, theme);
}

/// The order with the times: of everybody, or the laps of a practice alone.
pub fn write_board(canvas: &mut Canvas, race: &Race, theme: &Theme, text: &mut String) {
    let title = match race.setup.kind {
        Kind::Practice => "Practice",
        Kind::Qualifying => "Grid for the Race",
        Kind::Race => "Race",
    };
    canvas.text(BOARD.x + 10, BOARD.y + 5, title, theme.highlight);
    for (row, driver) in race.order[..race.drivers.len()].iter().enumerate() {
        let driver = *driver as usize;
        let y = BOARD.y + 20 + row as i32 * BOARD_ROW;
        let color = if driver == PLAYER { theme.highlight } else { theme.name };
        canvas.text(BOARD.x + 10, y, put(text, format_args!("{}", row + 1)), theme.text);
        let name = if driver == PLAYER { "You" } else { NAMES[race.drivers[driver].name as usize] };
        canvas.text(BOARD.x + 34, y, name, color);
        let time = match race.drivers[driver].best {
            0 => "No Time",
            best => write_time(text, best, true),
        };
        canvas.text_right(BOARD.x + BOARD.w - 10, y, time, color);
    }
}

/// The map of the chosen track with the chosen car, for the menu.
pub fn draw_sample(picture: &mut Picture, track: &Track, class: Class, area: Rect, theme: &Theme) {
    picture.fill(area.x, area.y, area.w, area.h, theme.tile);
    let map = Rect::new(area.x + 4, area.y + 4, area.w - 34, area.h - 8);
    draw_map(picture, track, map, 2, theme.name, theme.highlight);
    // The car stands in the corner at the right, turned to show its side.
    let lens = Lens { middle: (area.x + area.w - 19) as f32, focus: 92.0, horizon: (area.y + area.h - 30) as f32 };
    let (point, turn) = (Point { x: 0.0, y: -1.6, z: 7.0 }, 0.5);
    let color = theme.highlight;
    Look { class, point, turn, color, is_braking: false, is_ghost: false }.draw(picture, &lens, theme);
}
