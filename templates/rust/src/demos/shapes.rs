//! Shapes: filled and outlined rectangles, corners, and an anti-aliased polygon.

use std::f32::consts::TAU;

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Shapes",
    category: Category::Drawing,
    file: "shapes",
    terms: &["fill", "stroke", "strokeCorners", "fillPolygon", "Rect"],
    use_case: "The canvas draws rectangles, outlines, corners and convex polygons.",
    keys: "Z/C turns the triangle. F/X makes it bigger or smaller.",
    result: "Polygon edges are anti-aliased at every turn. Rectangles stay sharp.",
};

pub struct Shapes {
    angle: f32,
    size: f32,
}

impl Default for Shapes {
    fn default() -> Self {
        Shapes { angle: 0.0, size: 30.0 }
    }
}

impl Demo for Shapes {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match ui::direction(key) {
            Some(Direction::Left) => self.angle -= 0.2,
            Some(Direction::Right) => self.angle += 0.2,
            Some(Direction::Up) => self.size = (self.size + 4.0).min(50.0),
            Some(Direction::Down) => self.size = (self.size - 4.0).max(10.0),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.fill(Rect::new(12, 30, 60, 40), theme.main);
        canvas.stroke(Rect::new(12, 80, 60, 40), 2, theme.main);
        canvas.corners(Rect::new(84, 30, 60, 90), 6, theme.highlight);
        // A triangle turned by the angle, around the centre of the right half.
        let mut corners = [0.0; 6];
        for index in 0..3 {
            let turn = self.angle + index as f32 * TAU / 3.0;
            corners[index * 2] = 230.0 + self.size * turn.cos();
            corners[index * 2 + 1] = 76.0 + self.size * turn.sin();
        }
        canvas.polygon(&corners, theme.highlight);
        canvas.text(12, 132, "fill  stroke  corners  polygon", theme.text);
        canvas.title_bar("shapes");
        let hints = [
            Hint { key: "z/c", action: "turn" },
            Hint { key: "f/x", action: "size" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
