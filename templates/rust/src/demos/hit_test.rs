//! Hit test: which rectangle a point is in, with Rect.contains.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect, WIDTH};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Hit test",
    category: Category::Drawing,
    file: "hit_test",
    terms: &["contains", "Rect", "pointer", "mouse"],
    use_case: "Find what lies under a point, for a pointer or a touch.",
    keys: "F/X/Z/C move the cross over the three areas.",
    result: "An edge pixel counts as inside on the left and top, outside on the right and bottom.",
};

const TARGETS: [(&str, Rect); 3] =
    [("save", Rect::new(20, 40, 80, 30)), ("cancel", Rect::new(120, 40, 80, 30)), ("list", Rect::new(20, 84, 180, 40))];

/// Whether a point is in a rectangle: its left and top edges are in, its right and bottom ones out.
fn contains(rect: Rect, x: i32, y: i32) -> bool {
    x >= rect.x && y >= rect.y && x < rect.x + rect.w && y < rect.y + rect.h
}

pub struct HitTest {
    x: i32,
    y: i32,
}

impl Default for HitTest {
    fn default() -> Self {
        HitTest { x: 60, y: 55 }
    }
}

impl Demo for HitTest {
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
            Some(Direction::Left) => self.x -= 6,
            Some(Direction::Right) => self.x += 6,
            Some(Direction::Up) => self.y -= 6,
            Some(Direction::Down) => self.y += 6,
            None => {}
        }
        self.x = self.x.clamp(0, WIDTH - 1);
        self.y = self.y.clamp(20, 150);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let mut hit = "nothing";
        for (name, rect) in TARGETS {
            let inside = contains(rect, self.x, self.y);
            if inside {
                hit = name;
            }
            canvas.fill(rect, if inside { theme.selected_tile } else { theme.tile });
            canvas.stroke(rect, 1, theme.main);
            canvas.text(rect.x + 6, rect.y + 6, name, theme.name);
        }
        canvas.fill(Rect::new(self.x - 5, self.y, 11, 1), theme.highlight);
        canvas.fill(Rect::new(self.x, self.y - 5, 1, 11), theme.highlight);
        canvas.text(216, 50, &format!("{},{}", self.x, self.y), theme.text);
        canvas.text(216, 70, hit, theme.highlight);
        canvas.title_bar("hit test");
        canvas.hint_bar(&[Hint { key: "fxzc", action: "move" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
