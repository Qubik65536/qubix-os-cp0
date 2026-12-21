//! Hit test: which rectangle a point is in, with Rect.contains.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Canvas, Hint, Key, Nav, Rect, Role, Space, Theme, Ui, WIDTH};

pub static INFO: Info = Info {
    name: "Hit test",
    category: Category::Drawing,
    kind: Kind::Recipe,
    api: &["Rect.contains", "Canvas.fill", "ui.paint"],
    terms: &["Rect", "pointer", "mouse"],
    use_case: "Find what lies under a point, for a pointer or a touch.",
    keys: "F/X/Z/C move the cross over the three areas.",
    result: "An edge pixel counts as inside on the left and top, outside on the right and bottom.",
};

/// Areas on the screen, in screen pixels, as a pointer would see them.
const TARGETS: [(&str, Rect); 3] =
    [("save", Rect::new(20, 40, 80, 30)), ("cancel", Rect::new(120, 40, 80, 30)), ("list", Rect::new(20, 84, 180, 40))];
const STEP: i32 = 6;
/// The arms of the cross reach this far from the point.
const ARM: i32 = 5;

/// The areas, the one under the point filled, and the cross on the point.
fn draw_targets((x, y): (i32, i32), canvas: &mut Canvas, theme: &Theme) {
    for (name, rect) in TARGETS {
        canvas.fill(rect, if rect.contains(x, y) { theme.selected_tile } else { theme.tile });
        canvas.stroke(rect, 1, theme.main);
        canvas.text(rect.x + 6, rect.y + 6, name, theme.name);
    }
    canvas.fill(Rect::new(x - ARM, y, 2 * ARM + 1, 1), theme.highlight);
    canvas.fill(Rect::new(x, y - ARM, 1, 2 * ARM + 1), theme.highlight);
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
        self.x = self.x.clamp(0, WIDTH - 1);
        self.y = self.y.clamp(20, 150);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "fxzc", action: "move" }, Hint { key: "esc", action: "back" }]);
        let point = (self.x, self.y);
        let hit = TARGETS.iter().find(|(_, rect)| rect.contains(self.x, self.y)).map_or("nothing", |(name, _)| name);
        // The readout sits right of the areas, which keep their screen places.
        ui.add(
            ui.row().grow().children([
                ui.paint(move |canvas, _, theme| draw_targets(point, canvas, theme)).grow(),
                ui.column()
                    .padding(Space::Large)
                    .gap(Space::Medium)
                    .children([ui.textf(format_args!("{},{}", self.x, self.y)), ui.text(hit).color(Role::Highlight)]),
            ]),
        );
    }
}
