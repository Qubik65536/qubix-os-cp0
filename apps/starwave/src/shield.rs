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

    /// Stops a shot on its way from one height to another. It takes a few pixels with it. Every pixel of the way counts, so
    /// a quick shot doesn't jump over a thin wall.
    pub fn stop(&mut self, x: i32, from: i32, to: i32) -> bool {
        let step = if to < from { -1 } else { 1 };
        let mut y = from;
        loop {
            if self.is_there(x, y) {
                for (right, down) in HOLE {
                    self.remove(x + right, y + down * step);
                }
                return true;
            }
            if y == to {
                return false;
            }
            y += step;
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
        while shield.stop(14, 80, 40) {
            assert!((1..=14).contains(&(last - shield.left())), "{hits}");
            last = shield.left();
            hits += 1;
        }
        assert!((3..=6).contains(&hits), "{hits}");
        assert!(last > 150 && shield.stop(25, 40, 80), "the other side still stands");
    }

    #[test]
    fn a_shot_beside_it_goes_on_and_a_ship_takes_all_it_touches() {
        let mut shield = Shield::new(10, 50);
        let whole = shield;
        assert!(!shield.stop(9, 80, 40) && !shield.stop(10 + WIDTH, 80, 40) && !shield.stop(12, 80, 63));
        shield.crush(40, 50, 11, 8);
        assert_eq!(shield, whole);
        shield.crush(8, 48, WIDTH + 4, HEIGHT + 4);
        assert_eq!(shield.left(), 0);
    }
}
