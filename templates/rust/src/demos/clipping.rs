//! Clipping: drawing past the edge of the screen is safe. The canvas cuts it off.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Hint, Key, Nav, Rect, Space, Ui, HEIGHT, WIDTH};

pub static INFO: Info = Info {
    name: "Clipping",
    category: Category::Drawing,
    kind: Kind::Helper,
    api: &["Canvas.fill", "Canvas.stroke", "ui.paint"],
    terms: &["clip", "bounds", "edge", "offscreen"],
    use_case: "Shapes can start or end outside the screen, as when scrolling.",
    keys: "F/X/Z/C move the rectangle past each edge.",
    result: "Only the part on screen shows. Negative coordinates are fine.",
};

const STEP: i32 = 10;
const SHAPE_W: i32 = 60;
const SHAPE_H: i32 = 40;

pub struct Clipping {
    x: i32,
    y: i32,
}

impl Default for Clipping {
    fn default() -> Self {
        Clipping { x: 130, y: 60 }
    }
}

impl Demo for Clipping {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match nav(key) {
            Some(Nav::Left) => self.x -= STEP,
            Some(Nav::Right) => self.x += STEP,
            Some(Nav::Up) => self.y -= STEP,
            Some(Nav::Down) => self.y += STEP,
            _ => {}
        }
        self.x = self.x.clamp(-80, WIDTH);
        self.y = self.y.clamp(-60, HEIGHT);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "FXZC", action: "Move" }, Hint { key: "Esc", action: "Back" }]);
        // The rectangle at its place on the screen, wherever that is: the canvas cuts it at the edge.
        let shape = Rect::new(self.x, self.y, SHAPE_W, SHAPE_H);
        ui.add([
            ui.paint(move |canvas, _, theme| {
                canvas.fill(shape, theme.highlight);
                canvas.stroke(shape, 2, theme.main);
            })
            .grow(),
            ui.textf(format_args!("x {}  y {}  {} by {}", self.x, self.y, SHAPE_W, SHAPE_H)).padding_x(Space::Small),
        ]);
    }
}
