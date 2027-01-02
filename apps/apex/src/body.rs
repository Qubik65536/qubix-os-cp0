//! What the cars look like. Each is made of a few boxes, in metres, so that it turns with the car and fits any distance.

use arcade::{mix, Picture};
use qubix::{Color, Theme};

use crate::car::Class;
use crate::view::{quad, upright, Lens, Point};

#[derive(Clone, Copy, PartialEq)]
enum Part {
    Body,
    Dark,
    Glass,
    Trim,
    Lamp,
}

/// From the middle of the car to the right, up, and forwards: each from one number to another.
struct Block(Part, (f32, f32), (f32, f32), (f32, f32));

use Part::{Body, Dark, Glass, Lamp, Trim};

// From the front to the back, and from below upwards, as they cover each other in this order.
const F1: [Block; 13] = [
    Block(Trim, (-0.95, 0.95), (0.08, 0.2), (2.2, 2.6)),
    Block(Dark, (-0.97, -0.62), (0.0, 0.66), (1.1, 1.75)),
    Block(Dark, (0.62, 0.97), (0.0, 0.66), (1.1, 1.75)),
    Block(Body, (-0.3, 0.3), (0.12, 0.55), (-0.4, 2.3)),
    Block(Body, (-0.78, 0.78), (0.1, 0.5), (-1.3, 0.5)),
    Block(Trim, (-0.15, 0.15), (0.5, 0.95), (-0.3, 0.1)),
    Block(Body, (-0.2, 0.2), (0.5, 1.0), (-1.3, -0.3)),
    Block(Dark, (-1.0, -0.6), (0.0, 0.7), (-2.0, -1.3)),
    Block(Dark, (0.6, 1.0), (0.0, 0.7), (-2.0, -1.3)),
    Block(Body, (-0.25, 0.25), (0.2, 0.5), (-2.1, -1.3)),
    Block(Dark, (-0.06, 0.06), (0.5, 0.8), (-2.4, -2.2)),
    Block(Trim, (-0.55, 0.55), (0.8, 1.0), (-2.6, -2.2)),
    Block(Lamp, (-0.1, 0.1), (0.3, 0.48), (-2.62, -2.55)),
];
const GT3: [Block; 9] = [
    Block(Dark, (-1.0, 1.0), (0.0, 0.5), (1.0, 1.7)),
    Block(Body, (-0.98, 0.98), (0.2, 0.72), (-1.2, 2.3)),
    Block(Glass, (-0.72, 0.72), (0.72, 1.16), (-1.1, 0.8)),
    Block(Body, (-0.64, 0.64), (1.16, 1.24), (-0.9, 0.4)),
    Block(Dark, (-1.0, 1.0), (0.0, 0.45), (-1.9, -1.2)),
    Block(Body, (-0.98, 0.98), (0.25, 0.8), (-2.2, -1.2)),
    Block(Lamp, (-0.9, -0.5), (0.55, 0.68), (-2.24, -2.2)),
    Block(Lamp, (0.5, 0.9), (0.55, 0.68), (-2.24, -2.2)),
    Block(Trim, (-0.92, 0.92), (1.12, 1.24), (-2.3, -1.95)),
];
const RALLY: [Block; 9] = [
    Block(Dark, (-0.92, 0.92), (0.0, 0.5), (0.9, 1.5)),
    Block(Body, (-0.9, 0.9), (0.25, 0.85), (0.4, 2.0)),
    Block(Dark, (-0.92, 0.92), (0.0, 0.5), (-1.6, -1.0)),
    Block(Body, (-0.9, 0.9), (0.25, 0.9), (-2.0, 0.4)),
    Block(Glass, (-0.74, 0.74), (0.9, 1.34), (-1.7, 0.4)),
    Block(Trim, (-0.7, 0.7), (1.34, 1.42), (-1.6, 0.1)),
    Block(Lamp, (-0.88, -0.62), (0.6, 0.86), (-2.04, -2.0)),
    Block(Lamp, (0.62, 0.88), (0.6, 0.86), (-2.04, -2.0)),
    Block(Body, (-0.74, 0.74), (1.36, 1.5), (-2.05, -1.6)),
];
const LMP: [Block; 10] = [
    Block(Body, (-0.95, 0.95), (0.1, 0.4), (-1.0, 2.4)),
    Block(Dark, (-0.97, 0.97), (0.0, 0.3), (1.0, 1.7)),
    Block(Body, (-0.95, -0.55), (0.3, 0.68), (0.9, 2.1)),
    Block(Body, (0.55, 0.95), (0.3, 0.68), (0.9, 2.1)),
    Block(Glass, (-0.42, 0.42), (0.4, 1.0), (-0.8, 0.9)),
    Block(Dark, (-0.97, 0.97), (0.0, 0.4), (-2.0, -1.2)),
    Block(Body, (-0.95, 0.95), (0.25, 0.66), (-2.2, -0.8)),
    Block(Trim, (-0.05, 0.05), (0.66, 1.12), (-2.2, -0.6)),
    Block(Lamp, (-0.9, 0.9), (0.42, 0.52), (-2.24, -2.2)),
    Block(Trim, (-0.92, 0.92), (0.96, 1.06), (-2.4, -2.05)),
];
const HYPERCAR: [Block; 8] = [
    Block(Dark, (-1.02, 1.02), (0.0, 0.5), (1.1, 1.8)),
    Block(Body, (-1.0, 1.0), (0.15, 0.62), (-1.0, 2.4)),
    Block(Glass, (-0.68, 0.68), (0.62, 1.04), (-0.9, 1.0)),
    Block(Dark, (-1.02, 1.02), (0.0, 0.5), (-2.0, -1.2)),
    Block(Body, (-1.0, 1.0), (0.2, 0.74), (-2.3, -0.9)),
    Block(Trim, (-0.14, 0.14), (0.74, 0.78), (-2.3, -0.9)),
    Block(Dark, (-0.6, 0.6), (0.2, 0.36), (-2.34, -2.3)),
    Block(Lamp, (-0.92, 0.92), (0.54, 0.62), (-2.34, -2.3)),
];

fn blocks(class: Class) -> &'static [Block] {
    match class {
        Class::F1 => &F1,
        Class::Gt3 => &GT3,
        Class::Rally => &RALLY,
        Class::Lmp => &LMP,
        Class::Hypercar => &HYPERCAR,
    }
}

/// A car on the road before the camera.
pub struct Look {
    pub class: Class,
    /// Its place on the ground, and its angle against the camera.
    pub point: Point,
    pub turn: f32,
    pub color: Color,
    pub is_braking: bool,
    /// Only its outline, for a car that nobody can touch.
    pub is_ghost: bool,
}

impl Look {
    fn color(&self, part: Part, theme: &Theme) -> Color {
        match part {
            Body => self.color,
            Dark => mix(theme.background, theme.tile, 70),
            Glass => mix(theme.tile, theme.icon, 60),
            Trim => mix(theme.name, self.color, 40),
            Lamp if self.is_braking => theme.name,
            Lamp => mix(theme.highlight, theme.background, 130),
        }
    }

    /// A place of the car as one before the camera.
    fn at(&self, right: f32, up: f32, ahead: f32) -> Point {
        let (sin, cos) = self.turn.sin_cos();
        let Point { x, y, z } = self.point;
        Point { x: x + right * cos + ahead * sin, y: y + up, z: z - right * sin + ahead * cos }
    }

    pub fn draw(&self, picture: &mut Picture, lens: &Lens, theme: &Theme) {
        if self.point.z < 3.6 {
            return;
        }
        let scale = lens.focus / self.point.z;
        if self.is_ghost {
            return self.draw_outline(picture, lens, theme);
        }
        // The shadow holds it on the ground.
        let foot = lens.show(self.point);
        if scale < 3.0 {
            // So far away only a body and a cabin are left.
            upright(picture, foot, 2.0 * scale, 0.8 * scale, self.color);
            upright(picture, (foot.0, foot.1 - 0.8 * scale), 1.3 * scale, 0.5 * scale, self.color(Glass, theme));
            return;
        }
        let shadow = [(-1.05, -2.3), (1.05, -2.3), (1.05, 2.4), (-1.05, 2.4)];
        quad(picture, shadow.map(|(right, ahead)| lens.show(self.at(right, 0.02, ahead))), theme.background);
        let (sin, cos) = self.turn.sin_cos();
        for Block(part, (left, right), (low, high), (back, front)) in blocks(self.class) {
            let color = self.color(*part, theme);
            let corner = |right: f32, up: f32, ahead: f32| lens.show(self.at(right, up, ahead));
            // The side that the camera sees: it is at 0, so it is the one that points there.
            let middle = self.at((left + right) / 2.0, 0.0, (back + front) / 2.0);
            let is_right = middle.x * cos - middle.z * sin < 0.0;
            let side = if is_right { *right } else { *left };
            let shade = mix(color, theme.background, 90);
            quad(
                picture,
                [
                    corner(side, *low, *back),
                    corner(side, *low, *front),
                    corner(side, *high, *front),
                    corner(side, *high, *back),
                ],
                shade,
            );
            if self.point.y + high < 0.0 {
                let light = mix(color, theme.name, 50);
                quad(
                    picture,
                    [
                        corner(*left, *high, *back),
                        corner(*right, *high, *back),
                        corner(*right, *high, *front),
                        corner(*left, *high, *front),
                    ],
                    light,
                );
            }
            let end = if middle.x * sin + middle.z * cos > 0.0 { *back } else { *front };
            quad(
                picture,
                [
                    corner(*left, *low, end),
                    corner(*right, *low, end),
                    corner(*right, *high, end),
                    corner(*left, *high, end),
                ],
                color,
            );
        }
    }

    fn draw_outline(&self, picture: &mut Picture, lens: &Lens, theme: &Theme) {
        let (left, foot) = lens.show(self.at(-0.95, 0.1, -2.0));
        let (right, _) = lens.show(self.at(0.95, 0.1, -2.0));
        let (_, top) = lens.show(self.at(0.0, 1.1, -2.0));
        let (width, height) = ((right - left).max(2.0), (foot - top).max(2.0));
        let middle = (left + right) / 2.0;
        let line = (height / 9.0).clamp(1.0, 2.0);
        for (x, y, width, height) in [
            (middle, foot, width, line),
            (middle, top + line, width, line),
            (left, foot, line, height),
            (right, foot, line, height),
        ] {
            upright(picture, (x, y), width, height, if self.is_braking { theme.highlight } else { theme.name });
        }
    }
}
