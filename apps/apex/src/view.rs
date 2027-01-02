//! The view from behind the car. It walks along the nodes of the road, puts them in front of the camera, and draws them from the far end to
//! the near one. So the near ones cover the far ones, and a hill hides what is behind it.

use arcade::ui::BODY;
use arcade::{mix, Picture};
use qubix::{Color, Theme};

use crate::car::Car;
use crate::track::{Scenery, Surface, Track};

/// The camera is so many metres behind the car and above the road.
const BACK: f32 = 8.8;
const ABOVE: f32 = 2.9;
/// Nothing closer to the camera than this is drawn.
const NEAR: f32 = 1.2;
/// The nodes behind the car and before it that are drawn, and from which one on every second one is left out.
const BEHIND: i32 = 3;
const AHEAD: i32 = 84;
const FINE: i32 = 36;
const MOST: usize = (BEHIND + FINE + (AHEAD - FINE) / 2 + 2) as usize;
/// The ground goes on for so many metres beside the road.
const GROUND: f32 = 60.0;
const MIDDLE: f32 = 160.0;
/// The horizon of a flat road, in pixels from the top.
const HORIZON: f32 = (BODY.y + 44) as f32;
pub const BOTTOM: i32 = BODY.y + BODY.h;

/// A number that looks random but belongs to a place, so that what stands there stays there.
pub fn noise(place: i32) -> u32 {
    let mut bits = (place as u32).wrapping_mul(0x9e37_79b1);
    bits ^= bits >> 15;
    bits = bits.wrapping_mul(0x85eb_ca77);
    bits ^ bits >> 13
}

/// A place before the camera: to the right, up, and forwards, in metres.
#[derive(Clone, Copy, Debug, Default)]
pub struct Point {
    pub x: f32,
    pub y: f32,
    pub z: f32,
}

/// The camera: how large things are, and how far down the horizon is.
#[derive(Clone, Copy, Debug)]
pub struct Lens {
    /// The column in the middle of what it sees.
    pub middle: f32,
    pub focus: f32,
    pub horizon: f32,
}

impl Lens {
    /// The place on the screen.
    pub fn show(&self, point: Point) -> (f32, f32) {
        let scale = self.focus / point.z.max(0.1);
        (self.middle + point.x * scale, self.horizon - point.y * scale)
    }
}

/// Fills a shape of four corners without a dent, row by row, inside the area of the game. A pixel belongs to it if its middle does, so two shapes
/// with a common edge have neither a gap nor an overlap.
pub fn quad(picture: &mut Picture, corners: [(f32, f32); 4], color: Color) {
    let (mut top, mut bottom) = (f32::MAX, f32::MIN);
    for (_, y) in corners {
        (top, bottom) = (top.min(y), bottom.max(y));
    }
    let first = ((top - 0.5).ceil().max(BODY.y as f32)) as i32;
    let last = ((bottom - 0.5).ceil().min(BOTTOM as f32)) as i32;
    for y in first..last {
        let middle = y as f32 + 0.5;
        let (mut left, mut right) = (f32::MAX, f32::MIN);
        for index in 0..4 {
            let (from, to) = (corners[index], corners[(index + 1) % 4]);
            if (from.1 <= middle) != (to.1 <= middle) {
                let x = from.0 + (middle - from.1) * (to.0 - from.0) / (to.1 - from.1);
                (left, right) = (left.min(x), right.max(x));
            }
        }
        if left < right {
            let left = (left - 0.5).ceil().clamp(0.0, 320.0) as i32;
            let right = (right - 0.5).ceil().clamp(0.0, 320.0) as i32;
            picture.fill(left, y, right - left, 1, color);
        }
    }
}

/// A rectangle that stands upright before the camera, by its middle, its foot and its size in pixels.
pub fn upright(picture: &mut Picture, (x, y): (f32, f32), width: f32, height: f32, color: Color) {
    let (left, right) = ((x - width / 2.0).round(), (x + width / 2.0).round().max((x - width / 2.0).round() + 1.0));
    let (top, foot) = ((y - height).round().max(BODY.y as f32), y.round().min(BOTTOM as f32));
    if right <= 0.0 || left >= 320.0 || foot <= top {
        return;
    }
    let left = left.max(0.0) as i32;
    picture.fill(left, top as i32, right.min(320.0) as i32 - left, (foot - top) as i32, color);
}

/// A node before the camera.
#[derive(Clone, Copy, Debug, Default)]
pub struct Slice {
    /// Counted from the start of the lap of the car on, so it can be below 0 and above the last one.
    number: i32,
    middle: Point,
    /// The direction to the right of the road.
    right: (f32, f32),
    bend: f32,
    /// How many nodes this one stands for.
    stride: i32,
}

impl Slice {
    /// A place beside the middle of the road, and above it.
    fn at(&self, offset: f32, up: f32) -> Point {
        let Point { x, y, z } = self.middle;
        Point { x: x + self.right.0 * offset, y: y + up, z: z + self.right.1 * offset }
    }

    /// The angle of the road against the camera. To the right is more than 0.
    fn turn(&self) -> f32 {
        (-self.right.1).atan2(self.right.0)
    }
}

/// The colours of a scene, mixed from the roles of the theme once for each picture.
pub struct Paint {
    sky: Color,
    far: Color,
    hills: Color,
    ground: [Color; 2],
    road: [Color; 2],
    edge: Color,
    kerb: [Color; 2],
    wall: Color,
    wall_top: Color,
    leaves: [Color; 2],
    stem: Color,
    light: Color,
}

impl Paint {
    fn new(track: &Track, theme: &Theme) -> Paint {
        let layout = track.layout;
        // In the night all is closer to the background.
        let dim = |color: Color| if layout.is_night { mix(color, theme.background, 110) } else { color };
        let blend = |from: Color, to: Color, part: u8| dim(mix(from, to, part));
        let ground = match layout.scenery {
            _ if layout.surface == Surface::Snow => [(theme.name, 60), (theme.name, 82)],
            Scenery::Woods => [(theme.background, 20), (theme.background, 70)],
            Scenery::City => [(theme.tile, 60), (theme.tile, 110)],
            Scenery::Field => [(theme.main, 100), (theme.main, 60)],
            Scenery::Mountains => [(theme.text, 30), (theme.text, 8)],
            Scenery::Desert => [(theme.icon, 70), (theme.icon, 45)],
        };
        let road = match layout.surface {
            Surface::Tarmac => [mix(theme.tile, theme.background, 80), mix(theme.tile, theme.text, 14)],
            Surface::Gravel => [mix(theme.wallpaper, theme.text, 105), mix(theme.wallpaper, theme.text, 88)],
            Surface::Snow => [mix(theme.text, theme.name, 120), mix(theme.text, theme.name, 85)],
        };
        Paint {
            sky: if layout.is_night {
                mix(theme.background, theme.wallpaper, 50)
            } else {
                mix(theme.wallpaper, theme.main, 70)
            },
            far: if layout.is_night { theme.wallpaper } else { mix(theme.main, theme.icon, 60) },
            hills: blend(theme.wallpaper, theme.main, 50),
            ground: ground.map(|(color, part)| blend(theme.wallpaper, color, part)),
            road: road.map(dim),
            edge: dim(mix(theme.text, theme.name, 90)),
            kerb: [theme.name, theme.highlight].map(dim),
            wall: match layout.surface {
                Surface::Snow => blend(theme.text, theme.name, 190),
                _ => blend(theme.wallpaper, theme.text, 110),
            },
            wall_top: blend(theme.text, theme.name, 130),
            leaves: [blend(theme.background, theme.main, 120), blend(theme.background, theme.main, 70)],
            stem: blend(theme.background, theme.text, 70),
            light: if layout.is_night { theme.name } else { dim(mix(theme.icon, theme.name, 100)) },
        }
    }
}

pub struct View {
    pub lens: Lens,
    slices: [Slice; MOST],
    count: usize,
    /// The direction in which the camera looks.
    heading: f32,
}

/// What can stand on the road, for the drawing of the cars.
pub struct Spot {
    pub point: Point,
    /// The angle of the road there against the camera.
    pub turn: f32,
}

impl View {
    /// `shake` lifts the camera by so many metres.
    pub fn new(track: &Track, car: &Car, top: f32, shake: f32) -> View {
        let steps = car.place / track.gap;
        let (own, part) = (steps.floor() as i32, steps - steps.floor());
        // A stage has no nodes before its first one and after its last one. The road goes straight on there.
        let node = |number: i32| {
            let count = track.nodes.len() as i32;
            let index = if track.is_ring { number.rem_euclid(count) } else { number.clamp(0, count - 1) };
            let node = track.nodes[index as usize];
            (if index == number || track.is_ring { node.bend } else { 0.0 }, node.height)
        };
        // All angles are against the road at the car. The camera looks a little into the bend.
        let look = 10.0 + car.speed * 0.16;
        let nodes = (look / track.gap) as i32;
        let bend: f32 = (0..nodes).map(|by| node(own + by).0 * track.gap * (1.0 - by as f32 / nodes as f32)).sum();
        let turn = (bend * 0.8).clamp(-0.55, 0.55) + car.heading * 0.35;
        let (sin, cos) = turn.sin_cos();
        let base = track.height(car.place);
        let aside = car.offset * 0.82;
        // The road at the car, before the camera. The camera itself is at 0.
        let start = Point { x: -aside * cos, y: base, z: BACK + aside * sin };
        let camera = base + ABOVE + (car.height - base).max(0.0) * 0.7 + shake;
        let slope = track.slope(car.place + 6.0);
        let focus = 214.0 - 34.0 * (car.speed / top).powi(2);
        let horizon = HORIZON + (focus * slope * 0.6).clamp(-16.0, 7.0);
        let mut view = View {
            lens: Lens { middle: MIDDLE, focus, horizon },
            slices: [Slice::default(); MOST],
            count: 0,
            heading: 0.0,
        };
        view.heading = track.node(car.place).heading + turn;
        let direction = |angle: f32| (angle.sin(), angle.cos());
        // Back from the car to the first node, and from there on forwards.
        let mut angle = -turn - node(own).0 * part * track.gap;
        let mut place = {
            let (x, z) = direction(angle + node(own).0 * part * track.gap / 2.0);
            (start.x - x * part * track.gap, start.z - z * part * track.gap)
        };
        for back in 1..=BEHIND {
            let bend = node(own - back).0 * track.gap;
            let (x, z) = direction(angle - bend / 2.0);
            angle -= bend;
            place = (place.0 - x * track.gap, place.1 - z * track.gap);
        }
        for number in own - BEHIND..own + AHEAD {
            let (bend, height) = node(number);
            let is_far = number - own >= FINE;
            if !is_far || number % 2 == 0 {
                // A road that comes back is hidden behind the bend.
                if angle.abs() > 1.9 || view.count == MOST {
                    break;
                }
                view.slices[view.count] = Slice {
                    number,
                    middle: Point { x: place.0, y: height - camera, z: place.1 },
                    right: (angle.cos(), -angle.sin()),
                    bend,
                    stride: if is_far { 2 } else { 1 },
                };
                view.count += 1;
            }
            let (x, z) = direction(angle + bend * track.gap / 2.0);
            angle += bend * track.gap;
            place = (place.0 + x * track.gap, place.1 + z * track.gap);
        }
        view
    }

    /// The pairs of neighbours, and the far ones first.
    fn pieces(&self) -> impl Iterator<Item = (&Slice, &Slice)> {
        let slices = &self.slices[..self.count];
        slices.iter().zip(slices.iter().skip(1)).rev()
    }

    /// A strip of the road between two nodes, from one offset to another one, and as far above the road. What is behind the camera is cut off.
    fn strip(&self, picture: &mut Picture, ends: (&Slice, &Slice), from: (f32, f32), to: (f32, f32), color: Color) {
        let (near, far) = ends;
        let mut corners = [(0.0, 0.0); 4];
        for (index, (offset, up)) in [from, to].into_iter().enumerate() {
            let (mut a, b) = (near.at(offset, up), far.at(offset, up));
            if b.z <= NEAR {
                return;
            }
            if a.z < NEAR {
                let part = (NEAR - a.z) / (b.z - a.z);
                a = Point { x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part, z: NEAR };
            }
            (corners[if index == 0 { 0 } else { 3 }], corners[1 + index]) = (self.lens.show(a), self.lens.show(b));
        }
        quad(picture, corners, color);
    }

    /// Where something is that stands so many metres before the car on the road.
    pub fn spot(&self, track: &Track, car: &Car, ahead: f32, offset: f32, up: f32) -> Option<Spot> {
        let steps = (car.place + ahead) / track.gap;
        let slices = &self.slices[..self.count];
        let next = slices.iter().position(|slice| slice.number as f32 > steps).filter(|next| *next > 0)?;
        let (from, to) = (&slices[next - 1], &slices[next]);
        let part = (steps - from.number as f32) / (to.number - from.number) as f32;
        let (a, b) = (from.at(offset, up), to.at(offset, up));
        let between = |a: f32, b: f32| a + (b - a) * part;
        let point = Point { x: between(a.x, b.x), y: between(a.y, b.y), z: between(a.z, b.z) };
        (point.z > NEAR).then(|| Spot { point, turn: between(from.turn(), to.turn()) })
    }

    fn draw_sky(&self, picture: &mut Picture, track: &Track, paint: &Paint) {
        let horizon = self.lens.horizon.round() as i32;
        picture.fill(0, BODY.y, 320, horizon - BODY.y, paint.sky);
        // Three bands that get brighter towards the horizon.
        for (up, part) in [(26, 70), (15, 130), (6, 200)] {
            let top = (horizon - up).max(BODY.y);
            picture.fill(0, top, 320, horizon - top, mix(paint.sky, paint.far, part));
        }
        picture.fill(0, horizon, 320, BOTTOM - horizon, paint.ground[1]);
        let (step, most) = match track.layout.scenery {
            Scenery::City => (9, 30),
            Scenery::Mountains => (28, 34),
            Scenery::Woods => (7, 9),
            Scenery::Field => (40, 7),
            Scenery::Desert => (34, 18),
        };
        let wide = self.heading.to_degrees() * 4.0;
        for x in 0..320 {
            let angle = wide + ((x as f32 - MIDDLE) / self.lens.focus).atan().to_degrees() * 4.0;
            let place = angle.rem_euclid(1440.0) / step as f32;
            let peak = |index: i32| (noise(index.rem_euclid(1440 / step) + 77) % 100) as f32 / 100.0;
            let (index, part) = (place as i32, place.fract());
            let up = match track.layout.scenery {
                Scenery::City => peak(index),
                // A mesa is flat on its top, and has steep sides.
                Scenery::Desert => peak(index) + (peak(index + 1) - peak(index)) * ((part - 0.8) * 5.0).max(0.0),
                _ => peak(index) + (peak(index + 1) - peak(index)) * part,
            };
            let up = (up * most as f32) as i32 + 2;
            let top = (horizon - up).max(BODY.y);
            picture.fill(x, top, 1, horizon - top, paint.hills);
            // Some windows are lit.
            if track.layout.scenery == Scenery::City && part > 0.3 && part < 0.75 {
                for y in (top + 2..horizon - 1).step_by(4).filter(|y| noise(index * 31 + horizon - y).is_multiple_of(3))
                {
                    picture.fill(x, y, 1, 1, paint.light);
                }
            }
        }
        if track.layout.is_night {
            for star in 0..40 {
                let x = (noise(star) % 1440) as f32 - wide.rem_euclid(1440.0);
                let y = BODY.y + (noise(star + 99) % 22) as i32;
                if y < horizon - 34 {
                    picture.set(x as i32, y, paint.edge);
                }
            }
        }
    }

    fn draw_piece(&self, picture: &mut Picture, track: &Track, ends: (&Slice, &Slice), paint: &Paint) {
        let near = ends.0;
        let layout = track.layout;
        let half = layout.half;
        // So the stripes keep their places on the road.
        let index = near.number.rem_euclid(track.nodes.len() as i32);
        let is_odd = index / 2 % 2 == 1;
        // On the inside of a bend the ground ends before its middle, or it would be folded.
        let room = |side: f32| match near.bend * side {
            bend if bend > 1.0 / GROUND => (0.9 / bend).max(half),
            _ => GROUND,
        };
        let flat = |offset: f32| (offset, 0.0);
        let ground = paint.ground[(index / 3 % 2) as usize];
        self.strip(picture, ends, flat(-room(-1.0)), flat(room(1.0)), ground);
        self.strip(picture, ends, flat(-half), flat(half), paint.road[is_odd as usize]);
        let distance = near.middle.z;
        if distance < 150.0 && layout.surface == Surface::Tarmac {
            let has_kerb = track.is_ring && near.bend.abs() > 1.0 / 190.0;
            for side in [-1.0, 1.0] {
                if has_kerb {
                    let color = paint.kerb[(index % 2) as usize];
                    self.strip(picture, ends, flat(side * half), flat(side * (half + 0.8)), color);
                } else {
                    self.strip(picture, ends, flat(side * (half - 0.25)), flat(side * (half - 0.08)), paint.edge);
                }
            }
            if !track.is_ring && is_odd && distance < 90.0 {
                self.strip(picture, ends, flat(-0.07), flat(0.07), paint.edge);
            }
        } else if layout.surface != Surface::Tarmac && distance < 70.0 {
            // Two tracks of wheels.
            for middle in [-0.95, 0.95] {
                let color =
                    mix(paint.road[is_odd as usize], paint.stem, if layout.surface == Surface::Snow { 50 } else { 70 });
                self.strip(picture, ends, flat(middle - 0.25), flat(middle + 0.25), color);
            }
        }
        // A line of checks at the start and at the finish.
        let line = (track.finish() / track.gap) as i32 % track.nodes.len() as i32;
        if (index..index + near.stride).contains(&line) {
            for column in 0..8 {
                let width = half / 4.0;
                let left = column as f32 * width - half;
                let color = if column % 2 == 0 { paint.kerb[0] } else { paint.stem };
                self.strip(picture, ends, flat(left), flat(left + width), color);
            }
        }
    }

    /// The walls, in front of what stands behind them.
    fn draw_walls(&self, picture: &mut Picture, track: &Track, ends: (&Slice, &Slice), paint: &Paint) {
        let (layout, bend, distance) = (track.layout, ends.0.bend, ends.0.middle.z);
        let wall = layout.half + layout.verge;
        let high = match (layout.scenery, layout.surface) {
            (_, Surface::Snow) => 0.8,
            (Scenery::City, _) => 1.15,
            (Scenery::Mountains, _) => 0.6,
            (Scenery::Desert, _) => 0.55,
            _ => 0.7,
        };
        for side in [-1.0, 1.0] {
            // On the inside of a hairpin there is no room for one.
            if bend * side < 0.9 / wall && distance < 220.0 {
                let wall = side * wall;
                self.strip(picture, ends, (wall, 0.0), (wall, high), paint.wall);
                self.strip(picture, ends, (wall, high * 0.72), (wall, high), paint.wall_top);
            }
        }
    }

    /// A beam over the road on two posts.
    fn draw_gate(
        &self,
        picture: &mut Picture,
        slice: &Slice,
        reach: f32,
        (low, high): (f32, f32),
        paint: &Paint,
        has_checks: bool,
    ) {
        let corners = |from: f32, to: f32, low: f32, high: f32| {
            [(from, low), (to, low), (to, high), (from, high)].map(|(offset, up)| self.lens.show(slice.at(offset, up)))
        };
        if slice.middle.z < NEAR + 1.5 {
            return;
        }
        for side in [-1.0, 1.0] {
            quad(picture, corners(side * reach - 0.35, side * reach + 0.35, 0.0, high), paint.stem);
        }
        quad(picture, corners(-reach, reach, low, high), paint.wall);
        let parts = if has_checks { 12 } else { 0 };
        for part in 0..parts {
            let width = 2.0 * reach / parts as f32;
            let left = part as f32 * width - reach;
            let middle = (low + high) / 2.0;
            let (low, high) = if part % 2 == 0 { (low, middle) } else { (middle, high) };
            quad(picture, corners(left, left + width, low, high), paint.kerb[0]);
        }
    }

    /// An arrow on the outside of a tight corner.
    fn draw_arrow(&self, picture: &mut Picture, slice: &Slice, offset: f32, paint: &Paint, theme: &Theme) {
        let point = slice.at(offset, 0.6);
        if point.z < 4.0 || point.z > 110.0 {
            return;
        }
        let (foot, scale) = (self.lens.show(point), self.lens.focus / point.z);
        let (width, height) = (1.7 * scale, 1.2 * scale);
        upright(picture, (foot.0, foot.1 + 0.6 * scale), 0.15 * scale, 0.7 * scale, paint.stem);
        upright(picture, foot, width, height, theme.highlight);
        if width < 5.0 {
            return;
        }
        let side = slice.bend.signum();
        for row in 0..height as i32 {
            let part = 1.0 - (row as f32 / height * 2.0 - 1.0).abs();
            let x = foot.0 + side * (part - 0.6) * width * 0.5;
            let y = foot.1 - row as f32;
            upright(picture, (x, y), width * 0.28, 1.0, theme.background);
        }
    }

    /// What stands beside the road: trees, houses, rocks, and people at the start.
    fn draw_thing(&self, picture: &mut Picture, slice: &Slice, track: &Track, side: f32, paint: &Paint) {
        let layout = track.layout;
        let index = slice.number.rem_euclid(track.nodes.len() as i32);
        let bits = noise(index * 2 + (side > 0.0) as i32);
        let edge = layout.half + layout.verge;
        let aside = if layout.scenery == Scenery::City { 5.0 } else { 2.5 };
        let offset = side * (edge + aside + (bits >> 4 & 7) as f32 * 1.4);
        if slice.bend * side > 0.9 / offset.abs() {
            return;
        }
        let point = slice.at(offset, 0.0);
        if point.z < 2.5 || point.z > 260.0 {
            return;
        }
        let (foot, scale) = (self.lens.show(point), self.lens.focus / point.z);
        let size = 0.75 + (bits >> 8 & 7) as f32 * 0.09;
        let has_stand = track.is_ring && !(18..track.nodes.len() as i32 - 30).contains(&index);
        if has_stand && side < 0.0 {
            // The stand: rows of people.
            let (width, height) = (5.0 * scale, 4.4 * scale);
            upright(picture, foot, width, height, paint.stem);
            for row in 0..3 {
                for seat in 0..4.min(width as i32 / 3) {
                    if !noise(index * 64 + row * 8 + seat).is_multiple_of(4) {
                        let x = foot.0 + (seat as f32 / 4.0 - 0.4) * width;
                        let color = if (bits >> seat) & 1 == 0 { paint.edge } else { paint.kerb[1] };
                        upright(picture, (x, foot.1 - (1.0 + row as f32) * scale), scale * 0.5, scale * 0.5, color);
                    }
                }
            }
            return;
        }
        match layout.scenery {
            Scenery::City if !bits.is_multiple_of(3) => {
                let (width, height) = (7.0 * scale, (9.0 + (bits >> 12 & 15) as f32) * scale);
                upright(picture, foot, width, height, paint.leaves[(bits >> 3 & 1) as usize]);
                let pane = (0.9 * scale).max(1.0);
                if point.z < 130.0 {
                    for window in 0..12 {
                        if bits >> (window + 8) & 1 == 1 {
                            let x = foot.0 + ((window % 3) as f32 - 1.0) * 2.2 * scale;
                            let y = foot.1 - (2.5 + (window / 3) as f32 * 3.0) * scale;
                            upright(picture, (x, y), pane, pane, paint.light);
                        }
                    }
                }
            }
            Scenery::Woods if !bits.is_multiple_of(4) => {
                // A tree of three steps, as wide as it is high.
                upright(picture, foot, 0.5 * scale, 1.6 * scale, paint.stem);
                let color = paint.leaves[(bits >> 3 & 1) as usize];
                for step in 0..3 {
                    let width = (4.2 - step as f32 * 1.2) * size * scale;
                    let y = foot.1 - (1.2 + step as f32 * 1.9) * size * scale;
                    upright(picture, (foot.0, y), width, 2.0 * size * scale, color);
                }
            }
            Scenery::Field if bits.is_multiple_of(7) => {
                upright(picture, foot, 0.4 * scale, 2.0 * scale, paint.stem);
                upright(
                    picture,
                    (foot.0, foot.1 - 1.6 * scale),
                    3.4 * size * scale,
                    2.6 * size * scale,
                    paint.leaves[0],
                );
            }
            Scenery::Mountains | Scenery::Desert if bits.is_multiple_of(3) => {
                // A rock, and in the mountains it is a high one.
                let high = if layout.scenery == Scenery::Mountains { 5.5 } else { 2.2 };
                let color = mix(paint.wall, paint.stem, if bits >> 3 & 1 == 0 { 120 } else { 170 });
                let (width, height) = (4.6 * size * scale, high * size * scale);
                upright(picture, foot, width, height * 0.6, color);
                upright(picture, foot, width * 0.6, height, color);
            }
            _ => {}
        }
    }

    /// Draws all. `cars` is asked for the cars between two numbers of nodes, as they come between what is behind and before them.
    pub fn draw(
        &self,
        picture: &mut Picture,
        track: &Track,
        theme: &Theme,
        mut cars: impl FnMut(&mut Picture, &View, f32, f32),
        mut road: impl FnMut(&mut Picture, &View, f32, f32),
    ) {
        let paint = Paint::new(track, theme);
        self.draw_sky(picture, track, &paint);
        let nodes = track.nodes.len() as i32;
        let gate = (track.finish() / track.gap) as i32 % nodes;
        for (near, far) in self.pieces() {
            let range = (near.number as f32 * track.gap, far.number as f32 * track.gap);
            self.draw_piece(picture, track, (near, far), &paint);
            road(picture, self, range.0, range.1);
            let index = near.number.rem_euclid(nodes);
            let passes = |node: i32| (index..index + near.stride).contains(&node);
            for side in [-1.0, 1.0] {
                self.draw_thing(picture, near, track, side, &paint);
            }
            self.draw_walls(picture, track, (near, far), &paint);
            if near.bend.abs() > 1.0 / 45.0 && index % 3 == 0 {
                let offset = -near.bend.signum() * (track.layout.half + track.layout.verge + 0.4);
                self.draw_arrow(picture, near, offset, &paint, theme);
            }
            cars(picture, self, range.0, range.1);
            if passes(gate) {
                self.draw_gate(picture, near, track.layout.half + 1.0, (4.6, 5.8), &paint, true);
            }
            if track.bridge.is_some_and(|bridge| passes(bridge as i32)) {
                self.draw_gate(picture, near, track.layout.half + track.layout.verge, (5.5, 7.5), &paint, false);
            }
        }
    }

    /// A short piece of the racing line at a place on the road.
    pub fn mark(&self, picture: &mut Picture, spot: &Spot, color: Color) {
        let scale = self.lens.focus / spot.point.z;
        let (x, y) = self.lens.show(spot.point);
        upright(picture, (x, y), (0.34 * scale).max(1.0), (0.1 * scale).clamp(1.0, 3.0), color);
    }
}
