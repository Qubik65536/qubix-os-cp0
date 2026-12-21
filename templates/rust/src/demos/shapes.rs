//! Shapes: filled and outlined rectangles, corners, and an anti-aliased polygon.

use std::f32::consts::TAU;

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Canvas, Hint, Key, Nav, Rect, Space, Theme, Ui};

pub static INFO: Info = Info {
    name: "Shapes",
    category: Category::Drawing,
    kind: Kind::Helper,
    api: &["Canvas.fill", "Canvas.stroke", "Canvas.strokeCorners", "Canvas.fillPolygon", "ui.paint"],
    terms: &["Rect"],
    use_case: "The canvas draws rectangles, outlines, corners and convex polygons.",
    keys: "Z/C turns the triangle. F/X makes it bigger or smaller.",
    result: "Polygon edges are anti-aliased at every turn. Rectangles stay sharp.",
};

#[derive(Clone, Copy)]
struct Triangle {
    angle: f32,
    size: f32,
}

/// A filled and an outlined rectangle, corners, and a triangle turned by the angle around
/// the centre of the right half.
fn draw_shapes(triangle: Triangle, canvas: &mut Canvas, rect: Rect, theme: &Theme) {
    canvas.fill(Rect::new(rect.x + 8, rect.y + 8, 60, 40), theme.main);
    canvas.stroke(Rect::new(rect.x + 8, rect.y + 58, 60, 40), 2, theme.main);
    canvas.corners(Rect::new(rect.x + 80, rect.y + 8, 60, 90), 6, theme.highlight);
    let centre_x = (rect.x + 226) as f32;
    let centre_y = (rect.y + 54) as f32;
    let mut corners = [0.0; 6];
    for index in 0..3 {
        let turn = triangle.angle + index as f32 * TAU / 3.0;
        corners[index * 2] = centre_x + triangle.size * turn.cos();
        corners[index * 2 + 1] = centre_y + triangle.size * turn.sin();
    }
    canvas.polygon(&corners, theme.highlight);
}

pub struct Shapes {
    triangle: Triangle,
}

impl Default for Shapes {
    fn default() -> Self {
        Shapes { triangle: Triangle { angle: 0.0, size: 30.0 } }
    }
}

impl Demo for Shapes {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        let triangle = &mut self.triangle;
        match nav(key) {
            Some(Nav::Left) => triangle.angle -= 0.2,
            Some(Nav::Right) => triangle.angle += 0.2,
            Some(Nav::Up) => triangle.size = (triangle.size + 4.0).min(50.0),
            Some(Nav::Down) => triangle.size = (triangle.size - 4.0).max(10.0),
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "z/c", action: "turn" },
            Hint { key: "f/x", action: "size" },
            Hint { key: "esc", action: "back" },
        ]);
        let triangle = self.triangle;
        ui.add([
            ui.paint(move |canvas, rect, theme| draw_shapes(triangle, canvas, rect, theme)).grow(),
            ui.text("fill  stroke  corners  polygon").padding(Space::Small),
        ]);
    }
}
