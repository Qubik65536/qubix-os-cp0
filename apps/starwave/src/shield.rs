//! The three shields, which every hit takes some pixels from.

use crate::art::SHIELD;

pub const COUNT: usize = 3;
pub const WIDTH: i32 = 22;
pub const HEIGHT: i32 = 12;
/// The pixels that a hit takes, around the place where it stops.
const HOLE: [(i32, i32); 14] = [
    (0, 0),
    (-1, 0),
    (1, 0),
    (0, 1),
    (0, -1),
    (-1, 1),
    (1, 1),
    (1, -1),
    (-1, -1),
    (-2, 0),
    (2, 1),
    (0, 2),
    (0, -2),
    (-2, -2),
];

/// A shield, one bit for each pixel.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Shield {
    pub x: i32,
    pub y: i32,
    rows: [u32; HEIGHT as usize],
}

impl Shield {
    pub fn new(x: i32, y: i32) -> Shield {
        let rows = SHIELD.map(|row| {
            row.bytes().enumerate().filter(|(_, pixel)| *pixel == b'#').fold(0, |bits, (column, _)| bits | 1 << column)
        });
        Shield { x, y, rows }
    }

    /// Whether a pixel of the field is still a part of it.
    pub fn is_there(&self, x: i32, y: i32) -> bool {
        let (x, y) = (x - self.x, y - self.y);
        (0..WIDTH).contains(&x) && (0..HEIGHT).contains(&y) && self.rows[y as usize] >> x & 1 == 1
    }

    fn remove(&mut self, x: i32, y: i32) {
        let (x, y) = (x - self.x, y - self.y);
        if (0..WIDTH).contains(&x) && (0..HEIGHT).contains(&y) {
            self.rows[y as usize] &= !(1 << x);
        }
    }

    /// Stops a shot on its straight way from one place to another. It takes a few pixels with it. Every pixel of the way
    /// counts, so neither a quick shot nor a slanted one gets through a thin wall.
    pub fn stop(&mut self, from: (f32, f32), to: (f32, f32)) -> bool {
        let (first, last) = (from.1.round() as i32, to.1.round() as i32);
        let down_step = if last < first { -1 } else { 1 };
        let slope = if first == last { 0.0 } else { (to.0 - from.0) / (to.1 - from.1) };
        let (mut y, mut enters) = (first, from.0);
        loop {
            // Where it leaves this row of pixels for the next one. A slanted shot can pass several pixels of a row.
            let edge = y as f32 + 0.5 * down_step as f32;
            let leaves = if y == last { to.0 } else { from.0 + (edge - from.1) * slope };
            let (mut x, end) = (enters.round() as i32, leaves.round() as i32);
            loop {
                if self.is_there(x, y) {
                    for (right, down) in HOLE {
                        self.remove(x + right, y + down * down_step);
                    }
                    return true;
                }
                if x == end {
                    break;
                }
                x += (end - x).signum();
            }
            if y == last {
                return false;
            }
            (y, enters) = (y + down_step, leaves);
        }
    }

    /// A ship that flies through takes all that it touches.
    pub fn crush(&mut self, left: i32, top: i32, width: i32, height: i32) {
        if left > self.x + WIDTH || left + width < self.x || top > self.y + HEIGHT || top + height < self.y {
            return;
        }
        for y in top..top + height {
            for x in left..left + width {
                self.remove(x, y);
            }
        }
    }

    #[cfg(test)]
    pub fn left(&self) -> u32 {
        self.rows.iter().map(|row| row.count_ones()).sum()
    }
}

#[cfg(test)]
mod tests {
    use super::{Shield, HEIGHT, WIDTH};

    #[test]
    fn each_hit_takes_a_few_pixels_until_a_shot_comes_through() {
        let mut shield = Shield::new(10, 50);
        let mut last = shield.left();
        assert!(last > 200);
        let mut hits = 0;
        while shield.stop((14.0, 80.0), (14.0, 40.0)) {
            assert!((1..=14).contains(&(last - shield.left())), "{hits}");
            last = shield.left();
            hits += 1;
        }
        assert!((3..=6).contains(&hits), "{hits}");
        assert!(last > 150 && shield.stop((25.0, 40.0), (25.0, 80.0)), "the other side still stands");
    }

    #[test]
    fn a_slanted_shot_is_stopped_by_every_pixel_on_its_way() {
        // A single pixel is left, at 20, 55.
        let single = || {
            let mut shield = Shield { rows: [0; HEIGHT as usize], ..Shield::new(10, 50) };
            shield.rows[5] = 1 << 10;
            shield
        };
        for (from, to, is_hit) in [
            // It begins and ends in the columns beside the pixel, and crosses its corner.
            ((19.4, 54.4), (20.6, 55.6), true),
            ((20.6, 54.4), (19.4, 55.6), true),
            // In the last row it is there already, but it came through the pixel.
            ((20.2, 54.0), (20.7, 55.4), true),
            // It goes along a row, and upwards.
            ((15.0, 55.0), (25.0, 55.0), true),
            ((23.0, 58.0), (17.0, 52.0), true),
            // It passes the pixel on its left, and on its right.
            ((19.0, 54.0), (19.4, 56.0), false),
            ((20.6, 54.0), (22.0, 56.0), false),
        ] {
            let mut shield = single();
            assert_eq!(shield.stop(from, to), is_hit, "{from:?} {to:?}");
            assert_eq!(shield.left() == 0, is_hit);
        }
    }

    #[test]
    fn a_shot_beside_it_goes_on_and_a_ship_takes_all_it_touches() {
        let mut shield = Shield::new(10, 50);
        let whole = shield;
        for (x, to) in [(9, 40), (10 + WIDTH, 40), (12, 63)] {
            assert!(!shield.stop((x as f32, 80.0), (x as f32, to as f32)));
        }
        shield.crush(40, 50, 11, 8);
        assert_eq!(shield, whole);
        shield.crush(8, 48, WIDTH + 4, HEIGHT + 4);
        assert_eq!(shield.left(), 0);
    }
}
