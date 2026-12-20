//! Clipping: drawing past the edge of the screen is safe. The canvas cuts it off.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect, HEIGHT, WIDTH};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Clipping",
    category: Category::Drawing,
    file: "clipping",
    terms: &["clip", "bounds", "edge", "offscreen"],
    use_case: "Shapes can start or end outside the screen, as when scrolling.",
    keys: "F/X/Z/C move the rectangle past each edge.",
    result: "Only the part on screen shows. Negative coordinates are fine.",
};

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
            Some(Direction::Left) => self.x -= 10,
            Some(Direction::Right) => self.x += 10,
            Some(Direction::Up) => self.y -= 10,
            Some(Direction::Down) => self.y += 10,
            None => {}
        }
        self.x = self.x.clamp(-80, WIDTH);
        self.y = self.y.clamp(-60, HEIGHT);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let rect = Rect::new(self.x, self.y, 60, 40);
        canvas.fill(rect, theme.highlight);
        canvas.stroke(rect, 2, theme.main);
        canvas.text(ui::LEFT, 136, &format!("x {}  y {}  60 by 40", self.x, self.y), theme.text);
        canvas.title_bar("clipping");
        canvas.hint_bar(&[Hint { key: "fxzc", action: "move" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
