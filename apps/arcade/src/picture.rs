//! A picture of the size of the screen, drawn pixel by pixel, and sprites written as text. The kit shows
//! it as an image, and draws the bars and the text over it.

use qubix::{Canvas, Color, Rect};

/// The size of the screen in pixels.
pub const WIDTH: i32 = 320;
pub const HEIGHT: i32 = 170;

/// `part` of 255 on the way from one colour to another.
pub fn mix(from: Color, to: Color, part: u8) -> Color {
    let channel = |a: u8, b: u8| ((a as u32 * (255 - part as u32) + b as u32 * part as u32 + 127) / 255) as u8;
    Color { r: channel(from.r, to.r), g: channel(from.g, to.g), b: channel(from.b, to.b) }
}

/// A colour made darker, or lighter up to white, by a factor.
pub fn scaled(color: Color, factor: f32) -> Color {
    let channel = |value: u8| (value as f32 * factor).round().clamp(0.0, 255.0) as u8;
    Color { r: channel(color.r), g: channel(color.g), b: channel(color.b) }
}

/// A small drawing, one character for each pixel. The game says which colour a character has; a dot and a
/// space are see-through.
#[derive(Clone, Copy, Debug)]
pub struct Sprite {
    pub rows: &'static [&'static str],
}

impl Sprite {
    pub const fn new(rows: &'static [&'static str]) -> Sprite {
        Sprite { rows }
    }

    pub fn width(&self) -> i32 {
        self.rows.first().map_or(0, |row| row.len() as i32)
    }

    pub fn height(&self) -> i32 {
        self.rows.len() as i32
    }

    /// The character at a place, after `turns` quarter turns clockwise. See-through outside.
    fn at(&self, x: i32, y: i32, turns: u8) -> u8 {
        let (width, height) = (self.width(), self.height());
        let (column, row) = match turns % 4 {
            0 => (x, y),
            1 => (y, height - 1 - x),
            2 => (width - 1 - x, height - 1 - y),
            _ => (width - 1 - y, x),
        };
        if column < 0 || row < 0 || column >= width || row >= height {
            return b'.';
        }
        self.rows[row as usize].as_bytes()[column as usize]
    }
}

pub struct Picture {
    /// Red, green and blue for each pixel, row by row.
    pixels: Vec<u8>,
}

impl Default for Picture {
    fn default() -> Picture {
        Picture::new()
    }
}

impl Picture {
    pub fn new() -> Picture {
        Picture { pixels: vec![0; (WIDTH * HEIGHT * 3) as usize] }
    }

    pub fn pixels(&self) -> &[u8] {
        &self.pixels
    }

    fn index(x: i32, y: i32) -> Option<usize> {
        ((0..WIDTH).contains(&x) && (0..HEIGHT).contains(&y)).then(|| ((y * WIDTH + x) * 3) as usize)
    }

    pub fn get(&self, x: i32, y: i32) -> Option<Color> {
        let at = Picture::index(x, y)?;
        Some(Color { r: self.pixels[at], g: self.pixels[at + 1], b: self.pixels[at + 2] })
    }

    /// Sets a pixel. Outside of the picture nothing happens, as with everything here.
    pub fn set(&mut self, x: i32, y: i32, color: Color) {
        if let Some(at) = Picture::index(x, y) {
            self.pixels[at..at + 3].copy_from_slice(&[color.r, color.g, color.b]);
        }
    }

    /// Covers a pixel by `part` of 255.
    pub fn blend(&mut self, x: i32, y: i32, color: Color, part: u8) {
        if let Some(below) = self.get(x, y) {
            self.set(x, y, mix(below, color, part));
        }
    }

    /// Adds light to a pixel, up to white.
    pub fn add(&mut self, x: i32, y: i32, color: Color) {
        if let Some(at) = Picture::index(x, y) {
            for (pixel, light) in self.pixels[at..at + 3].iter_mut().zip([color.r, color.g, color.b]) {
                *pixel = pixel.saturating_add(light);
            }
        }
    }

    pub fn clear(&mut self, color: Color) {
        for pixel in self.pixels.as_chunks_mut::<3>().0 {
            pixel.copy_from_slice(&[color.r, color.g, color.b]);
        }
    }

    pub fn fill(&mut self, x: i32, y: i32, width: i32, height: i32, color: Color) {
        let (left, right) = (x.clamp(0, WIDTH), (x + width).clamp(0, WIDTH));
        if left >= right {
            return;
        }
        for row in y.max(0)..(y + height).min(HEIGHT) {
            // A row at once, and not each pixel with its own check: most of a scene is made of these.
            let row = (row * WIDTH) as usize;
            let pixels = &mut self.pixels[(row + left as usize) * 3..(row + right as usize) * 3];
            for pixel in pixels.as_chunks_mut::<3>().0 {
                *pixel = [color.r, color.g, color.b];
            }
        }
    }

    /// Draws a sprite with its top left corner at a place, after `turns` quarter turns clockwise. `color` gives the colour
    /// of a character, or none to leave the pixel.
    pub fn sprite(&mut self, sprite: &Sprite, x: i32, y: i32, turns: u8, color: impl Fn(u8) -> Option<Color>) {
        let is_upright = turns.is_multiple_of(2);
        let (width, height) =
            if is_upright { (sprite.width(), sprite.height()) } else { (sprite.height(), sprite.width()) };
        for row in 0..height {
            for column in 0..width {
                let mark = sprite.at(column, row, turns);
                if mark == b'.' || mark == b' ' {
                    continue;
                }
                if let Some(color) = color(mark) {
                    self.set(x + column, y + row, color);
                }
            }
        }
    }

    /// Shows the whole picture on the screen.
    pub fn show(&self, canvas: &mut Canvas) {
        canvas.image(Rect::new(0, 0, WIDTH, HEIGHT), &self.pixels);
    }
}

#[cfg(test)]
mod tests {
    use super::{mix, scaled, Picture, Sprite, HEIGHT, WIDTH};
    use qubix::Color;

    const RED: Color = Color { r: 200, g: 0, b: 0 };
    const BLACK: Color = Color { r: 0, g: 0, b: 0 };

    #[test]
    fn nothing_is_drawn_outside() {
        let mut picture = Picture::new();
        for (x, y) in [(-1, 0), (0, -1), (WIDTH, 0), (0, HEIGHT)] {
            picture.set(x, y, RED);
            picture.add(x, y, RED);
            picture.blend(x, y, RED, 9);
        }
        picture.fill(-5, -5, 3, 3, RED);
        assert!(picture.pixels().iter().all(|value| *value == 0));
        picture.fill(-5, -5, 1000, 1000, RED);
        assert_eq!(picture.get(WIDTH - 1, HEIGHT - 1), Some(RED));
    }

    #[test]
    fn a_sprite_turns_clockwise() {
        // The mark is at the top left, then goes to the right, down and to the left.
        let sprite = Sprite::new(&["#..", "..."]);
        for (turns, x, y) in [(0, 0, 0), (1, 1, 0), (2, 2, 1), (3, 0, 2), (4, 0, 0)] {
            let mut picture = Picture::new();
            picture.sprite(&sprite, 10, 20, turns, |_| Some(RED));
            assert_eq!(picture.get(10 + x, 20 + y), Some(RED), "{turns} turns");
            assert_eq!(picture.pixels().iter().filter(|value| **value > 0).count(), 1);
        }
    }

    #[test]
    fn colours_mix_and_scale() {
        assert_eq!((mix(BLACK, RED, 0), mix(BLACK, RED, 255)), (BLACK, RED));
        assert_eq!(scaled(RED, 0.5).r, 100);
        assert_eq!(scaled(RED, 9.0).r, 255);
    }
}
