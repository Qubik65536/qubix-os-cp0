//! Draws the crossing from above, and what the player has to know in the four corners. North is up. The lights are a bar for
//! red, a broken bar for amber, and an arrow for green, so that nobody needs a colour to read them.

use arcade::ui::{badge, frame, gauge, hatch, turned, BODY};
use arcade::{mix, put, Picture, Random, Sprite};
use qubix::{Canvas, Color, Rect, Theme};

use crate::road::{Side, Way, BOX, LANE};
use crate::rules::{Kind, Rules, Vehicle, SHIFT, SIREN_COOLDOWN, STRIKES, TOW_COOLDOWN};
use crate::signal::{Light, Phase};

/// The middle of the crossing on the screen.
const MIDDLE: (f32, f32) = (159.5, BODY.y as f32 + 66.5);
/// The sides of the corners.
const WEST: i32 = 4;
const WEST_END: i32 = 134;
const EAST: i32 = 186;
const EAST_END: i32 = 316;
const NORTH: i32 = 22;
const SOUTH: i32 = 109;

const ON: Sprite = Sprite::new(&[
    "......#......",
    ".....###.....",
    "....#####....",
    "......#......",
    "......#......",
    "......#......",
    "......#......",
    "....#####....",
    ".....###.....",
    "......#......",
]);
const LEFT: Sprite = Sprite::new(&[
    "...#.........",
    "..##.........",
    ".######...#..",
    "..##..#...#..",
    "...#..#...#..",
    "...#...#..#..",
    "...#...#..##.",
    "...#...######",
    "..........##.",
    "..........#..",
]);
/// The box of the arrows of a phase, and how far it begins above its key. It has a pixel around the longer side of the arrows.
const PHASE_BOX: (i32, i32) = (17, 15);
const PHASE_RISE: i32 = 2;
/// The box around the name of Rush, Tow or Siren.
const HELP_BOX: (i32, i32) = (44, 13);

/// The signs beside the bar of a lane: the cross of an ambulance, and the mark of a vehicle that broke down. They look like
/// those on the road.
const CROSS: Sprite = Sprite::new(&["#######", "###+###", "###+###", "#+++++#", "###+###", "###+###", "#######"]);
const MARK: Sprite = Sprite::new(&["+++++++", "+..#..+", "+..#..+", "+..#..+", "+.....+", "+..#..+", "+++++++"]);

/// A drop of rain.
const DROP: Sprite = Sprite::new(&["..#..", "..#..", ".###.", "#####", "#####", ".###."]);

/// Whether Rush, Tow or Siren does something: a box shows it by its shape, as at the phases.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Help {
    /// The key would do nothing now.
    Idle,
    /// The key can be used.
    Ready,
    /// It goes on.
    Active,
}

impl Help {
    fn of(is_active: bool, is_ready: bool) -> Help {
        match (is_active, is_ready) {
            (true, _) => Help::Active,
            (false, true) => Help::Ready,
            (false, false) => Help::Idle,
        }
    }

    /// Of Rush, Tow and Siren.
    fn all(rules: &Rules) -> [Help; 3] {
        [
            Help::of(rules.is_rush, rules.can_rush()),
            Help::of(false, rules.can_tow()),
            Help::of(rules.siren.is_some(), rules.can_call_siren()),
        ]
    }
}

/// The keys of the four phases, with their places in the corner, which are those on the keyboard: F above X, and Z, X and C in
/// a row. Up and down are for the road that goes up and down.
const PHASES: [(&str, Phase, i32, i32); 4] = [
    ("F", Phase::NsThrough, WEST + 38, NORTH),
    ("Z", Phase::EwLeft, WEST, NORTH + 15),
    ("X", Phase::NsLeft, WEST + 38, NORTH + 15),
    ("C", Phase::EwThrough, WEST + 76, NORTH + 15),
];

fn screen((x, y): (f32, f32)) -> (i32, i32) {
    ((MIDDLE.0 + x).round() as i32, (MIDDLE.1 + y).round() as i32)
}

/// Fills a rectangle that is given on the road from the south, on the road from any side.
fn fill_on(picture: &mut Picture, side: Side, (x, y): (f32, f32), (w, h): (f32, f32), color: Color) {
    let (from, to) = (side.turn((x, y)), side.turn((x + w, y + h)));
    let (left, top) = screen((from.0.min(to.0), from.1.min(to.1)));
    let (right, bottom) = screen((from.0.max(to.0), from.1.max(to.1)));
    picture.fill(left, top, right - left, bottom - top, color);
}

/// How far the road of a side can be seen from the middle.
fn reach(side: Side) -> f32 {
    if side.is_ns() {
        66.0
    } else {
        159.0
    }
}

fn draw_roads(picture: &mut Picture, theme: &Theme) {
    let road = mix(theme.tile, theme.background, 70);
    let (left, top) = screen((-BOX, -BOX));
    let side = 2 * BOX as i32 + 1;
    picture.fill(left, BODY.y, side, BODY.h, road);
    picture.fill(0, top, BODY.w, side, road);
    for side in Side::ALL {
        let mut away = BOX;
        while away < reach(side) {
            // The kerbs and the line between both directions go through. The one between two lanes is broken.
            for x in [-BOX - 1.0, BOX] {
                fill_on(picture, side, (x, away), (1.0, 2.0), theme.main);
            }
            fill_on(picture, side, (-LANE / 2.0, away), (1.0, 2.0), theme.disabled);
            if (away as i32 / 2) % 4 < 2 {
                fill_on(picture, side, (LANE / 2.0, away), (1.0, 2.0), theme.wallpaper);
            }
            away += 2.0;
        }
    }
    let area = Rect::new(left, top, side, side);
    hatch(picture, area, 6, theme.wallpaper);
}

fn draw_light(picture: &mut Picture, way: Way, light: Light, theme: &Theme) {
    let left = if way.is_left { -5.0 } else { 8.0 };
    match light {
        Light::Red => fill_on(picture, way.from, (left, BOX), (10.0, 3.0), theme.text),
        Light::Amber => {
            for part in 0..3 {
                fill_on(picture, way.from, (left + 4.0 * part as f32, BOX), (2.0, 3.0), theme.highlight);
            }
        }
        Light::Green => {
            let middle = left + 5.0;
            for step in 0..4 {
                // The head of the arrow, and then what it stands on.
                let (step, wide) = (step as f32, 1.0 + 2.0 * step as f32);
                if way.is_left {
                    let place = (middle - 4.0 + step, BOX - 6.0 - step);
                    fill_on(picture, way.from, place, (1.0, wide), theme.highlight);
                } else {
                    let place = (middle - step - 0.5, BOX - 9.0 + step);
                    fill_on(picture, way.from, place, (wide, 1.0), theme.highlight);
                }
            }
            if way.is_left {
                fill_on(picture, way.from, (middle, BOX - 6.0), (4.0, 1.0), theme.highlight);
                fill_on(picture, way.from, (middle + 3.0, BOX - 6.0), (1.0, 6.0), theme.highlight);
            } else {
                fill_on(picture, way.from, (middle - 0.5, BOX - 6.0), (1.0, 6.0), theme.highlight);
            }
        }
    }
}

/// The look of a vehicle from above. `ahead` is the way from its middle to its front.
fn draw_vehicle(picture: &mut Picture, vehicle: &Vehicle, is_blinking: bool, theme: &Theme) {
    let long = vehicle.kind.length();
    let (front, rear) = (vehicle.way.at(vehicle.along), vehicle.way.at(vehicle.along - long));
    let angle = (front.0 - rear.0).atan2(rear.1 - front.1);
    // On whole pixels both sides of a vehicle look the same.
    let (x, y) = screen(((front.0 + rear.0) / 2.0, (front.1 + rear.1) / 2.0));
    let middle = (x as f32, y as f32);
    let paints = [theme.icon, theme.text, theme.main, mix(theme.icon, theme.name, 130)];
    let body = paints[vehicle.look as usize % paints.len()];
    let dark = theme.background;
    turned(picture, middle, (long, 7.0), angle, |ahead, across| {
        let (from_front, aside) = (long / 2.0 - ahead, across.abs());
        Some(match vehicle.kind {
            Kind::Car if (3.0..5.0).contains(&from_front) && aside < 2.6 => dark,
            Kind::Car if (8.0..9.2).contains(&from_front) && aside < 2.6 => dark,
            Kind::Car => body,
            // The cab, a gap, and the load.
            Kind::Truck if (4.0..5.0).contains(&from_front) => dark,
            Kind::Truck if from_front < 4.0 => body,
            Kind::Truck => mix(theme.name, theme.background, 60),
            // A row of windows on both sides.
            Kind::Bus if aside > 2.4 && (from_front as i32) % 3 == 1 => dark,
            Kind::Bus if (5.0..15.0).contains(&from_front) && aside < 1.0 => theme.wallpaper,
            Kind::Bus => theme.icon,
            // A cross on the roof, and lights that blink on both sides in turn.
            Kind::Ambulance if (3.0..5.0).contains(&from_front) && aside > 0.8 && (across > 0.0) == is_blinking => dark,
            Kind::Ambulance if (7.0..12.0).contains(&from_front) && aside < 0.9 => theme.highlight,
            Kind::Ambulance if (8.6..10.4).contains(&from_front) && aside < 2.6 => theme.highlight,
            Kind::Ambulance => theme.name,
        })
    });
    if vehicle.stalled > 0.0 {
        // A sign with an exclamation mark.
        picture.fill(x - 4, y - 5, 9, 11, theme.background);
        frame(picture, Rect::new(x - 4, y - 5, 9, 11), theme.highlight);
        picture.fill(x, y - 3, 1, 4, theme.name);
        picture.fill(x, y + 2, 1, 1, theme.name);
    }
}

/// How full each lane is, at its outer end. It blinks when no vehicle finds room any more.
fn draw_queues(picture: &mut Picture, rules: &Rules, is_blinking: bool, theme: &Theme) {
    for way in Way::ALL {
        let left = if way.is_left { -5.5 } else { 7.5 };
        let end = reach(way.from) - 5.0;
        let fill = rules.fill(way);
        let is_full = rules.spill[way.index()] > 0.0;
        fill_on(picture, way.from, (left - 1.0, end - 1.0), (13.0, 7.0), theme.background);
        fill_on(picture, way.from, (left, end), (11.0, 4.0), theme.wallpaper);
        let color = if fill > 0.7 { theme.highlight } else { theme.icon };
        if !is_full || is_blinking {
            fill_on(picture, way.from, (left, end), ((11.0 * fill).round(), 4.0), color);
        }
        // On the inner side of the bar, for as long as somebody there needs help, as much of the lane can be out of sight.
        let (has_ambulance, has_stalled) = rules.needs_help(way);
        let signs = [has_ambulance.then_some(&CROSS), has_stalled.then_some(&MARK)];
        for (index, sprite) in signs.into_iter().flatten().enumerate() {
            let (x, y) = screen(way.from.turn((left + 5.5, end - 5.0 - 8.0 * index as f32)));
            picture.fill(x - 4, y - 4, 9, 9, theme.background);
            picture.sprite(sprite, x - 3, y - 3, 0, |mark| match mark {
                b'+' => Some(theme.highlight),
                _ => Some(theme.name),
            });
        }
    }
}

/// The arrows of a phase in their box: filled while it is green, and framed when it comes next, after amber and red.
fn draw_phase(picture: &mut Picture, phase: Phase, (x, y): (i32, i32), is_green: bool, is_next: bool, theme: &Theme) {
    let area = Rect::new(x, y, PHASE_BOX.0, PHASE_BOX.1);
    if is_green {
        picture.fill(area.x, area.y, area.w, area.h, theme.highlight);
    } else if is_next {
        frame(picture, area, theme.highlight);
    }
    let color = if is_green { theme.background } else { theme.icon };
    let sprite = if phase.is_left() { &LEFT } else { &ON };
    let is_turned = !phase.is_ns();
    let (w, h) = if is_turned { (sprite.height(), sprite.width()) } else { (sprite.width(), sprite.height()) };
    picture.sprite(sprite, area.x + (area.w - w) / 2, area.y + (area.h - h) / 2, is_turned as u8, |_| Some(color));
}

/// A frame around the name of what can be used now, and a filled box behind what goes on.
fn draw_help(picture: &mut Picture, help: Help, (x, y): (i32, i32), theme: &Theme) {
    let area = Rect::new(x, y, HELP_BOX.0, HELP_BOX.1);
    match help {
        Help::Idle => {}
        Help::Ready => frame(picture, area, theme.highlight),
        Help::Active => picture.fill(area.x, area.y, area.w, area.h, theme.highlight),
    }
}

fn draw_corners(picture: &mut Picture, rules: &Rules, theme: &Theme) {
    let signal = &rules.signal;
    for (_, phase, x, y) in PHASES {
        let is_green = signal.green() == Some(phase);
        draw_phase(picture, phase, (x + 17, y - PHASE_RISE), is_green, signal.wanted() == phase, theme);
    }
    for index in 0..STRIKES as i32 {
        let area = Rect::new(EAST_END - 42 + index * 15, NORTH, 11, 11);
        let is_lost = index < rules.strikes as i32;
        frame(picture, area, if is_lost { theme.highlight } else { theme.main });
        for step in (2..9).filter(|_| is_lost) {
            picture.fill(area.x + step, area.y + step, 1, 1, theme.highlight);
            picture.fill(area.x + 10 - step, area.y + step, 1, 1, theme.highlight);
        }
    }
    gauge(picture, Rect::new(WEST + 66, SOUTH + 2, 64, 8), rules.time / SHIFT, theme.icon, theme);
    if rules.is_wet() {
        for drop in 0..3 {
            picture.sprite(&DROP, WEST + 86 + drop * 9, NORTH + 2, 0, |_| Some(theme.icon));
        }
    }
    // How much charge there is, and how long Tow and Siren still need.
    let parts = [rules.charge / 100.0, 1.0 - rules.tow_wait / TOW_COOLDOWN, 1.0 - rules.siren_wait / SIREN_COOLDOWN];
    for (index, (part, help)) in parts.into_iter().zip(Help::all(rules)).enumerate() {
        let y = SOUTH + 15 * index as i32;
        draw_help(picture, help, (EAST + 33, y - 1), theme);
        let color = match help {
            Help::Ready | Help::Active => theme.highlight,
            Help::Idle if index == 0 || part >= 1.0 => theme.icon,
            Help::Idle => theme.disabled,
        };
        gauge(picture, Rect::new(EAST + 80, y + 2, 50, 8), part, color, theme);
    }
}

pub fn draw(picture: &mut Picture, rules: &Rules, ticks: u32, theme: &Theme) {
    let is_blinking = (ticks / 14).is_multiple_of(2);
    draw_roads(picture, theme);
    for way in Way::ALL {
        let light = rules.signal.light(Phase::of(way.from.is_ns(), way.is_left));
        draw_light(picture, way, light, theme);
    }
    rules.vehicles.iter().for_each(|vehicle| draw_vehicle(picture, vehicle, is_blinking, theme));
    if rules.is_wet() {
        // Rain on the road only, so that the corners stay easy to read.
        let mut random = Random::new(u64::from(ticks / 5));
        for _ in 0..16 {
            let (x, y) = (random.below(320) as i32, 67 + random.below(36) as i32);
            (0..3).for_each(|step| picture.blend(x - step / 2, y + step, theme.name, 90));
        }
    }
    draw_queues(picture, rules, is_blinking, theme);
    draw_corners(picture, rules, theme);
}

pub fn write(canvas: &mut Canvas, rules: &Rules, best: u32, message: Option<&str>, theme: &Theme, text: &mut String) {
    for (key, _, x, y) in PHASES {
        badge(canvas, x, y - 1, key, theme);
    }
    let after = badge(canvas, WEST, NORTH + 29, "Spc", theme);
    canvas.text(after, NORTH + 31, "Flip", theme.text);
    canvas.text(EAST, NORTH, "Safety", theme.text);
    canvas.text(EAST, NORTH + 15, "Flow", theme.text);
    canvas.text_right(EAST_END, NORTH + 15, put(text, format_args!("{}/min", rules.flow())), theme.name);
    canvas.text(EAST, NORTH + 30, "Chain", theme.text);
    let color = if rules.multiplier() > 1 { theme.highlight } else { theme.name };
    canvas.text_right(EAST_END, NORTH + 30, put(text, format_args!("x{}", rules.multiplier())), color);
    canvas.text(WEST, SOUTH, put(text, format_args!("Shift {}", rules.shift.min(99))), theme.text);
    canvas.text(WEST, SOUTH + 15, "Best", theme.text);
    canvas.text_right(WEST_END, SOUTH + 15, put(text, format_args!("{}", best.max(rules.score))), theme.name);
    if let Some(message) = message {
        canvas.text(WEST, SOUTH + 30, message, theme.highlight);
    }
    let helps = [("K", "Rush"), ("L", "Tow"), ("Ent", "Siren")].into_iter().zip(Help::all(rules));
    for (index, ((key, name), help)) in helps.enumerate() {
        let y = SOUTH + 15 * index as i32;
        badge(canvas, EAST, y - 1, key, theme);
        canvas.text(EAST + 35, y + 1, name, if help == Help::Active { theme.background } else { theme.text });
    }
}

/// A small crossing, for the menu.
pub fn draw_sample(picture: &mut Picture, area: Rect, theme: &Theme) {
    let (x, y) = (area.x + area.w / 2, area.y + area.h / 2);
    let road = mix(theme.tile, theme.background, 70);
    picture.fill(x - 12, area.y, 24, area.h, road);
    picture.fill(area.x, y - 12, area.w, 24, road);
    hatch(picture, Rect::new(x - 12, y - 12, 24, 24), 5, theme.main);
    for side in [-1, 1] {
        for away in 0..8 {
            let dash = 16 + away * 5;
            if dash < area.w / 2 - 3 {
                picture.fill(x + side * dash - 1, y, 3, 1, theme.disabled);
            }
            if dash < area.h / 2 - 2 {
                picture.fill(x, y + side * dash - 1, 1, 3, theme.disabled);
            }
        }
        picture.fill(x + side * 14 - 1, y + if side < 0 { 1 } else { -11 }, 2, 10, theme.text);
    }
    let vehicles = [(-24, 6, Kind::Bus), (-44, 6, Kind::Car), (32, -6, Kind::Ambulance)];
    for (away, down, kind) in vehicles {
        let color = if kind == Kind::Ambulance { theme.name } else { theme.icon };
        let long = kind.length() as i32;
        picture.fill(x + away - long / 2, y + down - 3, long, 7, color);
        if kind == Kind::Ambulance {
            picture.fill(x + away - 1, y + down - 2, 2, 5, theme.highlight);
            picture.fill(x + away - 3, y + down - 1, 6, 2, theme.highlight);
        }
    }
    for step in 0..5 {
        picture.fill(x + 6 - step, y - 2 + step, 2 * step + 1, 1, theme.highlight);
    }
    picture.fill(x + 5, y + 3, 3, 8, theme.highlight);
}

#[cfg(test)]
mod tests {
    use super::{draw_help, draw_light, draw_phase, draw_queues, screen, Help, PHASES, PHASE_BOX};
    use crate::road::{Way, BOX};
    use crate::rules::{Kind, Rules, Vehicle, RUSH_LEAST};
    use crate::signal::Light;
    use arcade::testing::themes;
    use arcade::ui::BODY;
    use arcade::Picture;
    use qubix::Theme;

    #[test]
    fn the_three_lights_have_shapes_of_their_own() {
        for theme in &themes() {
            for way in Way::ALL {
                let shapes = [Light::Red, Light::Amber, Light::Green].map(|light| {
                    let mut picture = Picture::new();
                    let empty = picture.get(0, 0);
                    draw_light(&mut picture, way, light, theme);
                    let places = (0..320 * 170).map(|at| picture.get(at % 320, at / 320) != empty);
                    places.collect::<Vec<bool>>()
                });
                assert!(shapes.iter().all(|shape| shape.iter().filter(|is_set| **is_set).count() > 10), "{way:?}");
                assert!(shapes[0] != shapes[1] && shapes[1] != shapes[2]);
            }
        }
    }

    #[test]
    fn what_can_be_used_and_what_goes_on_have_shapes_of_their_own() {
        for theme in &themes() {
            let count = |help| {
                let mut picture = Picture::new();
                draw_help(&mut picture, help, (10, 10), theme);
                (0..320 * 170).filter(|at| picture.get(at % 320, at / 320) == Some(theme.highlight)).count()
            };
            let [idle, ready, active] = [Help::Idle, Help::Ready, Help::Active].map(count);
            assert!(idle == 0 && ready > 0 && active > 3 * ready, "{ready} {active}");
        }
        let mut rules = Rules::new(1, 1);
        rules.vehicles.clear();
        assert!(Help::all(&rules) == [Help::Idle; 3]);
        rules.charge = RUSH_LEAST;
        assert!(Help::all(&rules)[0] == Help::Ready);
        rules.rush();
        rules.siren = Some(Way::ALL[0]);
        assert!(Help::all(&rules) == [Help::Active, Help::Idle, Help::Active]);
    }

    #[test]
    fn the_arrows_of_a_phase_stay_inside_their_box() {
        for theme in &themes() {
            for (key, phase, ..) in PHASES {
                let mut picture = Picture::new();
                draw_phase(&mut picture, phase, (40, 40), true, false, theme);
                let is_edge = |x: i32, y: i32| x == 0 || y == 0 || x == PHASE_BOX.0 - 1 || y == PHASE_BOX.1 - 1;
                for (x, y) in (0..PHASE_BOX.0).flat_map(|x| (0..PHASE_BOX.1).map(move |y| (x, y))) {
                    assert!(!is_edge(x, y) || picture.get(40 + x, 40 + y) == Some(theme.highlight), "{key} {x} {y}");
                }
                let dark = (0..320 * 170).filter(|at| picture.get(at % 320, at / 320) == Some(theme.background));
                let sprite = if phase.is_left() { &super::LEFT } else { &super::ON };
                let wanted = sprite.rows.iter().flat_map(|row| row.bytes()).filter(|mark| *mark == b'#').count();
                assert_eq!(dark.count(), wanted, "{key}");
            }
        }
    }

    #[test]
    fn a_lane_shows_who_needs_help_also_out_of_sight() {
        // The bars with one vehicle, whose front has only just come onto the way. From north and south that isn't in the picture.
        let shown = |theme: &Theme, way: Way, kind: Kind, stalled: f32| {
            let mut rules = Rules::new(1, 1);
            rules.vehicles.clear();
            let mut vehicle = Vehicle::default();
            (vehicle.way, vehicle.kind, vehicle.along, vehicle.stalled) = (way, kind, 20.0, stalled);
            rules.vehicles.push(vehicle);
            let mut picture = Picture::new();
            draw_queues(&mut picture, &rules, true, theme);
            let places = (0..320 * 170).filter(|at| {
                let color = picture.get(at % 320, at / 320);
                color == Some(theme.name) || color == Some(theme.highlight)
            });
            (rules.needs_help(way), places.map(|at| (at % 320, at / 320)).collect::<Vec<(i32, i32)>>())
        };
        for theme in &themes() {
            for way in Way::ALL {
                assert_eq!(shown(theme, way, Kind::Car, 0.0), ((false, false), vec![]));
                let (help, cross) = shown(theme, way, Kind::Ambulance, 0.0);
                assert_eq!((help, cross.len()), ((true, false), 49), "{way:?}");
                let (help, mark) = shown(theme, way, Kind::Car, 9.0);
                assert_eq!((help, mark.len()), ((false, true), 28), "{way:?}");
                // Both are in the picture, between the bars of the system, and both at once don't cover each other.
                assert!(cross.iter().chain(&mark).all(|(_, y)| (BODY.y..BODY.y + BODY.h).contains(y)));
                let (help, both) = shown(theme, way, Kind::Ambulance, 9.0);
                assert_eq!((help, both.len()), ((true, true), 49 + 28), "{way:?}");
            }
        }
        // Nobody needs help any more after the line.
        let mut rules = Rules::new(1, 1);
        rules.vehicles.iter_mut().for_each(|vehicle| (vehicle.kind, vehicle.along) = (Kind::Ambulance, 160.0));
        assert!(Way::ALL.iter().all(|way| rules.needs_help(*way) == (false, false)));
    }

    #[test]
    fn the_crossing_is_in_the_middle_of_the_picture() {
        let (left, top) = screen((-BOX, -BOX));
        let (right, bottom) = screen((BOX, BOX));
        assert!((left + right) / 2 == 159 && right - left == 39);
        assert!((top + bottom - 2 * BODY.y - BODY.h).abs() <= 2);
    }
}
