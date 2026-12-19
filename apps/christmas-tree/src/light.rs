// SPDX-FileCopyrightText: 2026 M5Stack Technology CO LTD
// SPDX-License-Identifier: MIT

//! The picture the scene draws into: one colour for each pixel, where particles add their
//! light instead of covering what is there. The kit draws it as an image.

pub const WIDTH: usize = 320;
pub const HEIGHT: usize = 170;

pub type Rgb = (f32, f32, f32);

pub struct Light {
    pixels: Vec<Rgb>,
    bytes: Vec<u8>,
}

impl Light {
    pub fn new() -> Light {
        Light { pixels: vec![(0.0, 0.0, 0.0); WIDTH * HEIGHT], bytes: vec![0; WIDTH * HEIGHT * 3] }
    }

    pub fn fill(&mut self, color: Rgb) {
        self.pixels.fill(color);
    }

    /// Adds light to the pixel at (x, y), saturating at white. Overlapping particles glow brighter.
    pub fn add_light(&mut self, x: i32, y: i32, red: f32, green: f32, blue: f32) {
        if x < 0 || y < 0 || x as usize >= WIDTH || y as usize >= HEIGHT {
            return;
        }
        let pixel = &mut self.pixels[y as usize * WIDTH + x as usize];
        *pixel = ((pixel.0 + red).min(255.0), (pixel.1 + green).min(255.0), (pixel.2 + blue).min(255.0));
    }

    /// Paints the pixel at (x, y), replacing what is there: for lights that keep their own colour.
    pub fn put(&mut self, x: f32, y: f32, color: Rgb) {
        let (x, y) = (x as i32, y as i32);
        if x >= 0 && y >= 0 && (x as usize) < WIDTH && (y as usize) < HEIGHT {
            self.pixels[y as usize * WIDTH + x as usize] =
                (color.0.clamp(0.0, 255.0), color.1.clamp(0.0, 255.0), color.2.clamp(0.0, 255.0));
        }
    }

    /// Adds one particle's light at (x, y): `color` times `strength`. Bright particles spill a
    /// little light into their four neighbours.
    pub fn glow(&mut self, x: f32, y: f32, color: Rgb, strength: f32) {
        let (x, y) = (x as i32, y as i32);
        self.add_light(x, y, color.0 * strength, color.1 * strength, color.2 * strength);
        if strength > 0.55 {
            let spill = strength * 0.25;
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                self.add_light(x + dx, y + dy, color.0 * spill, color.1 * spill, color.2 * spill);
            }
        }
    }

    /// The picture as RGB triples, row by row, for the kit's image.
    pub fn bytes(&mut self) -> &[u8] {
        for (pixel, out) in self.pixels.iter().zip(self.bytes.as_chunks_mut::<3>().0) {
            *out = [pixel.0 as u8, pixel.1 as u8, pixel.2 as u8];
        }
        &self.bytes
    }

    #[cfg(test)]
    pub fn at(&self, x: usize, y: usize) -> Rgb {
        self.pixels[y * WIDTH + x]
    }
}

#[cfg(test)]
mod tests {
    use super::Light;

    #[test]
    fn light_adds_up_and_stops_at_white() {
        let mut light = Light::new();
        light.add_light(1, 1, 200.0, 10.0, 0.0);
        light.add_light(1, 1, 200.0, 10.0, 0.0);
        light.add_light(-1, 500, 255.0, 255.0, 255.0); // off screen: ignored
        assert_eq!(light.at(1, 1), (255.0, 20.0, 0.0));
    }
}
