//! The picture of the scene, made of light. Stars leave trails that fade, each one glows into the sky around it, and
//! all of it adds up. Light that is too bright for the screen keeps its colour, or every full sky would be white. The
//! water below shows the sky once more. Then the kit draws the picture as an image.

use arcade::{HEIGHT, WIDTH};
use qubix::Rect;

use crate::palette::Rgb;

const W: usize = WIDTH as usize;
const H: usize = HEIGHT as usize;
/// The bytes of a row: red, green and blue for each pixel.
const ROW: usize = W * 3;
/// Where the water begins. The picture above it is seen in it, from the shore up.
pub const HORIZON: usize = 132;
/// A row of the water shows every third row of the sky, as water seen from a low place does.
const FLATTER: usize = 3;
/// What a trail keeps of its light in a step, of 65,536. Half is left after half a second.
const TRAIL_KEEPS: u32 = 64_100;
/// Trails count in sixteenths, or a dim one would stop fading.
const FINE: f32 = 16.0;
/// The glow is worked out for every eighth pixel, and the pixels between are blended.
const CELL: usize = 8;
const COLUMNS: usize = W / CELL + 1;
const ROWS: usize = H / CELL + 2;
/// The brightest that a glow gets, so that a finale doesn't wash out the sky.
const BRIGHTEST_GLOW: f32 = 150.0;
/// The order in which the pixels of a 4 by 4 square take the next shade. The screen has 32 or 64 shades of a colour,
/// and without this a glow would have rings.
const DITHER: [[u8; 4]; 4] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]];
/// How bright the water is from pixel to pixel, of 16, which breaks a reflection into glints.
const GLINTS: [u8; 32] =
    [9, 11, 14, 16, 15, 12, 9, 7, 6, 8, 12, 15, 16, 16, 13, 10, 8, 7, 9, 12, 14, 13, 10, 8, 7, 9, 13, 16, 15, 11, 8, 7];

/// Rounds a colour to one that the screen can show, up or down by where the pixel is, so that slow changes of a
/// background stay smooth.
pub fn shown(color: Rgb, x: usize, y: usize) -> [u8; 3] {
    let up = DITHER[y % 4][x % 4] as f32 / 16.0;
    let round =
        |value: f32, shade: f32| ((value.clamp(0.0, 255.0) / shade + up).floor() * shade).min(256.0 - shade) as u8;
    [round(color[0], 8.0), round(color[1], 4.0), round(color[2], 8.0)]
}

/// The nearest colour that the screen can show, with the same hue. Cut off at 255, orange would turn yellow and slate blue
/// white.
fn within(light: [u32; 3]) -> [u8; 3] {
    let most = light[0].max(light[1]).max(light[2]);
    if most <= 255 {
        return light.map(|value| value as u8);
    }
    light.map(|value| (value * 255 / most) as u8)
}

pub struct Light {
    trails: Vec<u16>,
    glow: Vec<Rgb>,
    /// Room for the glow while it spreads.
    spread: Vec<Rgb>,
    frame: Vec<u8>,
}

impl Light {
    pub fn new() -> Light {
        Light {
            trails: vec![0; ROW * H],
            glow: vec![[0.0; 3]; COLUMNS * ROWS],
            spread: vec![[0.0; 3]; COLUMNS * ROWS],
            frame: vec![0; ROW * H],
        }
    }

    /// Lets the trails fade for some steps, and begins the glow of a new frame.
    pub fn fade(&mut self, steps: u32) {
        self.glow.fill([0.0; 3]);
        if steps == 0 {
            return;
        }
        let keep = (1..steps).fold(TRAIL_KEEPS, |keep, _| (keep * TRAIL_KEEPS) >> 16);
        for value in &mut self.trails {
            *value = ((*value as u32 * keep) >> 16) as u16;
        }
    }

    /// Leaves light on the way from one place to another.
    pub fn trail(&mut self, from: (f32, f32), to: (f32, f32), color: Rgb, strength: f32) {
        let (dx, dy) = (to.0 - from.0, to.1 - from.1);
        let points = dx.abs().max(dy.abs()).ceil().clamp(1.0, 40.0);
        let light = color.map(|value| (value * strength * FINE) as u16);
        for point in 1..=points as u32 {
            let part = point as f32 / points;
            let (x, y) = ((from.0 + dx * part) as i32, (from.1 + dy * part) as i32);
            if x < 0 || y < 0 || x >= WIDTH || y >= HEIGHT {
                continue;
            }
            let at = y as usize * ROW + x as usize * 3;
            // The brighter one stays. Added up, a slow star would burn a spot into its trail.
            for (value, light) in self.trails[at..at + 3].iter_mut().zip(light) {
                *value = (*value).max(light);
            }
        }
    }

    /// Adds to the glow around a place.
    pub fn glow(&mut self, x: f32, y: f32, color: Rgb, strength: f32) {
        let (column, row) = ((x / CELL as f32 + 0.5) as i32, (y / CELL as f32 + 0.5) as i32);
        if column >= 0 && row >= 0 && (column as usize) < COLUMNS && (row as usize) < ROWS {
            for (sum, value) in self.glow[row as usize * COLUMNS + column as usize].iter_mut().zip(color) {
                *sum += value * strength;
            }
        }
    }

    /// Lights up the sky far around a place, as a burst does for a moment.
    pub fn flash(&mut self, x: f32, y: f32, color: Rgb, strength: f32) {
        const REACH: f32 = 80.0;
        for row in 0..ROWS {
            for column in 0..COLUMNS {
                let (dx, dy) = ((column * CELL) as f32 - x, (row * CELL) as f32 - y);
                let near = 1.0 - (dx * dx + dy * dy) / (REACH * REACH);
                if near > 0.0 {
                    for (sum, value) in self.glow[row * COLUMNS + column].iter_mut().zip(color) {
                        *sum += value * strength * near * near * near;
                    }
                }
            }
        }
    }

    /// Spreads the glow to the cells around, twice, and keeps it from getting too bright.
    fn soften(&mut self) {
        let mix = |a: Rgb, b: Rgb, c: Rgb| std::array::from_fn(|at| (a[at] + 2.0 * b[at] + c[at]) * 0.25);
        for _ in 0..2 {
            for row in 0..ROWS {
                for column in 0..COLUMNS {
                    let at = row * COLUMNS + column;
                    let (left, right) = (at - (column > 0) as usize, at + (column + 1 < COLUMNS) as usize);
                    self.spread[at] = mix(self.glow[left], self.glow[at], self.glow[right]);
                }
            }
            for row in 0..ROWS {
                // Beyond the edge it goes on as in the last row, in the same column.
                let (above, below) = (row.saturating_sub(1) * COLUMNS, (row + 1).min(ROWS - 1) * COLUMNS);
                for column in 0..COLUMNS {
                    let at = row * COLUMNS + column;
                    self.glow[at] = mix(self.spread[above + column], self.spread[at], self.spread[below + column]);
                }
            }
        }
        for node in &mut self.glow {
            *node = node.map(|value| value * BRIGHTEST_GLOW / (BRIGHTEST_GLOW + value));
        }
    }

    /// The glow of one row of pixels, in sixteenths.
    fn glow_row(&self, y: usize, row: &mut [u16; ROW]) {
        let above = &self.glow[y / CELL * COLUMNS..][..COLUMNS];
        let below = &self.glow[(y / CELL + 1) * COLUMNS..][..COLUMNS];
        let part = (y % CELL) as f32 / CELL as f32;
        // Eighths of sixteenths, so that the blend across is exact.
        let node = |column: usize| -> [i32; 3] {
            std::array::from_fn(|at| {
                ((above[column][at] + (below[column][at] - above[column][at]) * part) * FINE * CELL as f32) as i32
            })
        };
        let mut left = node(0);
        for (column, cell) in row.as_chunks_mut::<{ CELL * 3 }>().0.iter_mut().enumerate() {
            let right = node(column + 1);
            for (x, pixel) in cell.as_chunks_mut::<3>().0.iter_mut().enumerate() {
                for channel in 0..3 {
                    let along = (right[channel] - left[channel]) * x as i32 / CELL as i32;
                    pixel[channel] = ((left[channel] + along) >> 3) as u16;
                }
            }
            left = right;
        }
    }

    /// Puts the trails and the glow over a background. `takes` says for each byte below the row `first` how much of the
    /// glow it takes, of 255: houses are darker than the sky.
    pub fn compose(&mut self, background: &[u8], takes: &[u8], first: usize) {
        self.soften();
        let mut glow = [0u16; ROW];
        let mut sums = [0u16; ROW];
        for y in 0..H {
            self.glow_row(y, &mut glow);
            let range = y * ROW..(y + 1) * ROW;
            if y >= first {
                for (value, takes) in glow.iter_mut().zip(&takes[(y - first) * ROW..][..ROW]) {
                    *value = ((*value as u32 * *takes as u32) >> 8) as u16;
                }
            }
            let light = self.trails[range.clone()].iter().zip(&glow).zip(&background[range.clone()]);
            for (sum, ((trail, glow), below)) in sums.iter_mut().zip(light) {
                *sum = *below as u16 + ((trail + glow) >> 4);
            }
            // Few pixels are too bright. The others are faster when sixteen are asked for at once.
            for (out, sums) in self.frame[range].as_chunks_mut::<48>().0.iter_mut().zip(sums.as_chunks::<48>().0) {
                if sums.iter().fold(0, |most, sum| most.max(*sum)) <= 255 {
                    *out = sums.map(|sum| sum as u8);
                    continue;
                }
                for (out, sum) in out.as_chunks_mut::<3>().0.iter_mut().zip(sums.as_chunks::<3>().0) {
                    *out = within(sum.map(u32::from));
                }
            }
        }
    }

    /// Adds light to one pixel.
    pub fn add(&mut self, x: i32, y: i32, color: Rgb, strength: f32) {
        if x < 0 || y < 0 || x >= WIDTH || y >= HEIGHT {
            return;
        }
        let at = y as usize * ROW + x as usize * 3;
        let out = &mut self.frame[at..at + 3];
        let sum = within(std::array::from_fn(|at| out[at] as u32 + (color[at] * strength) as u32));
        out.copy_from_slice(&sum);
    }

    /// A star. A bright one spills light into the pixels beside it.
    pub fn star(&mut self, x: f32, y: f32, color: Rgb, strength: f32) {
        let (x, y) = (x.floor() as i32, y.floor() as i32);
        self.add(x, y, color, strength);
        if strength > 0.35 {
            let spill = (strength - 0.15) * 0.42;
            // A flash has longer rays.
            let ray = (strength - 1.3) * 0.7;
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                self.add(x + dx, y + dy, color, spill);
                if ray > 0.0 {
                    self.add(x + 2 * dx, y + 2 * dy, color, ray);
                }
            }
        }
    }

    /// Covers one pixel.
    pub fn put(&mut self, x: i32, y: i32, color: Rgb) {
        if x >= 0 && y >= 0 && x < WIDTH && y < HEIGHT {
            let at = y as usize * ROW + x as usize * 3;
            self.frame[at..at + 3].copy_from_slice(&shown(color, x as usize, y as usize));
        }
    }

    /// Shows what is above the water once more in it, flatter, broken by small waves. `time` is in seconds.
    pub fn reflect(&mut self, time: f32) {
        let (above, water) = self.frame.split_at_mut(HORIZON * ROW);
        for (row, out) in water.as_chunks_mut::<ROW>().0.iter_mut().enumerate() {
            let source = &above[(HORIZON - 1).saturating_sub(row * FLATTER) * ROW..][..ROW];
            let depth = row as f32;
            // Waves are longer near the eye.
            let wave = (depth * 1.15 + time * 2.6).sin() * (0.5 + depth * 0.07)
                + (depth * 0.41 - time * 1.4).sin() * depth * 0.06;
            let shift = wave.round() as i32;
            let light = 13.5 - depth * 0.1 + 2.0 * (depth * 1.9 - time * 2.2).sin();
            // No two rows begin alike, or the glints would line up.
            let drift = (time * (5.0 + depth * 0.2)) as usize + row * row * 7 + row * 13;
            for (x, pixel) in out.as_chunks_mut::<3>().0.iter_mut().enumerate() {
                let from = (x as i32 + shift).clamp(0, WIDTH - 1) as usize * 3;
                let part = light as u16 * GLINTS[(x + drift) / 2 % GLINTS.len()] as u16;
                for (out, value) in pixel.iter_mut().zip(&source[from..from + 3]) {
                    *out = out.saturating_add(((*value as u16 * part) >> 8) as u8);
                }
            }
        }
    }

    /// Mixes a rectangle towards a colour by a part from 0 to 1, so that text on it is easy to read. Over `feather`
    /// pixels at the edges it fades out.
    pub fn shade(&mut self, area: Rect, color: Rgb, part: f32, feather: i32) {
        let edge = |position: i32, low: i32, size: i32| {
            let inside = (position - low).min(low + size - 1 - position) + 1;
            (inside as f32 / feather.max(1) as f32).min(1.0)
        };
        for y in area.y.max(0)..(area.y + area.h).min(HEIGHT) {
            for x in area.x.max(0)..(area.x + area.w).min(WIDTH) {
                let mix = part * edge(y, area.y, area.h).min(edge(x, area.x, area.w));
                let at = y as usize * ROW + x as usize * 3;
                for (out, value) in self.frame[at..at + 3].iter_mut().zip(color) {
                    *out = (*out as f32 + (value - *out as f32) * mix) as u8;
                }
            }
        }
    }

    /// The finished picture, for the image of the kit.
    pub fn finish(&mut self) -> &[u8] {
        for (y, row) in self.frame.as_chunks_mut::<ROW>().0.iter_mut().enumerate() {
            let up: [u8; 12] = std::array::from_fn(|at| {
                let step = DITHER[y % 4][at / 3];
                if at % 3 == 1 {
                    step / 4
                } else {
                    step / 2
                }
            });
            for pixels in row.as_chunks_mut::<12>().0 {
                for (value, up) in pixels.iter_mut().zip(up) {
                    *value = value.saturating_add(up);
                }
            }
        }
        &self.frame
    }

    #[cfg(test)]
    pub fn at(&self, x: usize, y: usize) -> [u8; 3] {
        let at = y * ROW + x * 3;
        [self.frame[at], self.frame[at + 1], self.frame[at + 2]]
    }

    /// Whether any trail is left to see.
    #[cfg(test)]
    pub fn has_trails(&self) -> bool {
        self.trails.iter().any(|value| *value >= FINE as u16)
    }
}

#[cfg(test)]
mod tests {
    use super::{shown, Light, FLATTER, H, HORIZON, ROW, W};
    use qubix::Rect;

    const RED: [f32; 3] = [200.0, 40.0, 0.0];

    fn compose(light: &mut Light) {
        light.compose(&vec![0; ROW * H], &[255; ROW], H - 1);
    }

    #[test]
    fn light_adds_up_in_its_own_colour_and_stays_inside() {
        let mut light = Light::new();
        compose(&mut light);
        for (x, y) in [(5, 5), (-1, 5), (5, -1), (W as i32, 0), (0, H as i32)] {
            light.add(x, y, RED, 1.0);
        }
        assert_eq!(light.at(5, 5), [200, 40, 0]);
        // Ten times too bright, it is as red as before.
        for _ in 0..20 {
            light.add(5, 5, RED, 1.0);
        }
        let [red, green, blue] = light.at(5, 5);
        assert!(red == 255 && (44..=52).contains(&green) && blue == 0, "{red} {green} {blue}");
        light.star(-3.0, 900.0, RED, 2.0);
        light.put(-1, 0, RED);
        assert_eq!(light.at(0, 0), [0, 0, 0]);
    }

    #[test]
    fn a_trail_has_no_gaps_and_fades_to_nothing() {
        let mut light = Light::new();
        light.fade(1);
        light.trail((10.0, 10.0), (30.0, 20.0), RED, 1.0);
        compose(&mut light);
        assert!((11..=30).all(|x| (10..=20).any(|y| light.at(x, y)[0] >= 199)));
        light.fade(3);
        compose(&mut light);
        assert!(light.at(30, 20)[0] < 199);
        for _ in 0..200 {
            light.fade(3);
        }
        assert!(!light.has_trails());
        // A picture that is drawn again without a step keeps its trails.
        light.trail((10.0, 10.0), (30.0, 20.0), RED, 1.0);
        light.fade(0);
        compose(&mut light);
        assert!(light.at(30, 20)[0] >= 199);
    }

    #[test]
    fn a_glow_is_soft_and_a_dark_place_takes_less() {
        let mut light = Light::new();
        light.fade(1);
        light.glow(160.0, 80.0, RED, 3.0);
        compose(&mut light);
        let across: Vec<u8> = (160..220).map(|x| light.at(x, 80)[0]).collect();
        assert!(across[0] > 40, "{across:?}");
        assert!(across.windows(2).all(|pair| pair[1] <= pair[0] && pair[0] - pair[1] < 12), "{across:?}");
        assert_eq!(across[59], 0);
        let bright = light.at(160, 80)[0];
        light.fade(1);
        light.glow(160.0, 80.0, RED, 3.0);
        light.compose(&vec![0; ROW * H], &vec![64; ROW * H], 0);
        assert!(light.at(160, 80)[0] < bright / 2);
    }

    #[test]
    fn a_glow_in_a_corner_stays_there() {
        for (x, y) in [(0, 0), (W - 1, 0), (0, H - 1), (W - 1, H - 1)] {
            let mut light = Light::new();
            light.fade(1);
            light.glow(x as f32, y as f32, RED, 3.0);
            compose(&mut light);
            assert!(light.at(x, y)[0] > 40, "{x} {y}");
            let is_far = |at: usize, from: usize| at.abs_diff(from) > 40;
            for (column, row) in (0..W).flat_map(|column| (0..H).map(move |row| (column, row))) {
                let is_dark = light.at(column, row) == [0, 0, 0];
                assert!(is_dark || !(is_far(column, x) || is_far(row, y)), "{x} {y} lights up {column} {row}");
            }
        }
    }

    #[test]
    fn the_water_shows_the_sky_below_itself() {
        let mut light = Light::new();
        compose(&mut light);
        light.shade(Rect::new(0, HORIZON as i32 - 45, W as i32, 6), [240.0, 0.0, 0.0], 1.0, 0);
        light.reflect(1.0);
        let row = HORIZON + 42 / FLATTER;
        assert!((100..200).filter(|x| light.at(*x, row)[0] > 30).count() > 90);
        assert_eq!(light.at(150, H - 1), [0, 0, 0]);
    }

    #[test]
    fn a_shown_colour_is_one_of_the_screen() {
        for value in 0..=255 {
            for at in 0..16 {
                let [red, green, blue] = shown([value as f32; 3], at % 4, at / 4);
                assert!(red % 8 == 0 && green % 4 == 0 && blue % 8 == 0);
                assert!((red as i32 - value).abs() < 9 && (green as i32 - value).abs() < 5);
            }
        }
    }
}
