// SPDX-FileCopyrightText: 2026 Qian Qian "Qubik"
// SPDX-License-Identifier: MIT

//! The picture the scene draws into: one colour for each pixel, where particles add their
//! light instead of covering what is there. The kit draws it as an image.

use crate::qubix::Rect;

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

    /// Mixes the pixels of a rectangle towards `color` by `amount` (0..1), so that text on it
    /// reads well. The mix fades out over `feather` pixels at the edges, so it has no hard border.
    pub fn shade(&mut self, area: Rect, color: Rgb, amount: f32, feather: i32) {
        let Rect { x, y, w: width, h: height } = area;
        let edge = |position: i32, low: i32, size: i32| {
            let inside = (position - low).min(low + size - 1 - position) + 1;
            if feather <= 0 {
                1.0
            } else {
                (inside as f32 / feather as f32).min(1.0)
            }
        };
        for row in y.max(0)..(y + height).min(HEIGHT as i32) {
            for column in x.max(0)..(x + width).min(WIDTH as i32) {
                let mix = amount * edge(row, y, height).min(edge(column, x, width));
                let pixel = &mut self.pixels[row as usize * WIDTH + column as usize];
                *pixel = (
                    pixel.0 + (color.0 - pixel.0) * mix,
                    pixel.1 + (color.1 - pixel.1) * mix,
                    pixel.2 + (color.2 - pixel.2) * mix,
                );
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
    use crate::qubix::Rect;

    #[test]
    fn shade_mixes_towards_a_colour_and_softens_its_edges() {
        let mut light = Light::new();
        light.fill((200.0, 100.0, 0.0));
        light.shade(Rect::new(10, 10, 20, 10), (0.0, 0.0, 100.0), 0.5, 4);
        assert_eq!(light.at(20, 14), (100.0, 50.0, 50.0)); // inside: half way
        assert_eq!(light.at(10, 14), (175.0, 87.5, 12.5)); // the edge: a quarter of that
        assert_eq!(light.at(9, 14), (200.0, 100.0, 0.0)); // outside: as it was
    }

    #[test]
    fn light_adds_up_and_stops_at_white() {
        let mut light = Light::new();
        light.add_light(1, 1, 200.0, 10.0, 0.0);
        light.add_light(1, 1, 200.0, 10.0, 0.0);
        light.add_light(-1, 500, 255.0, 255.0, 255.0); // off screen: ignored
        assert_eq!(light.at(1, 1), (255.0, 20.0, 0.0));
    }
}
