//! Blending: a colour laid over another at a chosen opacity.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Canvas, Color, Hint, Key, Nav, Rect, Role, Space, Theme, Ui};

pub static INFO: Info = Info {
    name: "Blending",
    category: Category::Drawing,
    kind: Kind::Helper,
    api: &["Canvas.blendPixel", "ui.paint"],
    terms: &["alpha", "opacity", "transparency"],
    use_case: "Mix a colour over what is already drawn, for shadows and highlights.",
    keys: "Z/C lowers or raises the opacity in steps of 32.",
    result: "At 0 the orange square vanishes; at 255 it covers the blue one.",
};

/// Blends a rectangle, in logical coordinates, pixel by pixel.
fn blend_rect(canvas: &mut Canvas, rect: Rect, color: Color, opacity: u8) {
    let scale = canvas.scale() as i32;
    for y in rect.y * scale..(rect.y + rect.h) * scale {
        for x in rect.x * scale..(rect.x + rect.w) * scale {
            canvas.blend_pixel(x, y, color, opacity);
        }
    }
}

/// Two squares, the second blended over the first at the opacity.
fn draw_squares(alpha: u8, canvas: &mut Canvas, rect: Rect, theme: &Theme) {
    canvas.fill(Rect::new(rect.x + 36, rect.y + 12, 120, 80), theme.main);
    blend_rect(canvas, Rect::new(rect.x + 106, rect.y + 32, 120, 80), theme.highlight, alpha);
}

pub struct Blending {
    alpha: u8,
}

impl Default for Blending {
    fn default() -> Self {
        Blending { alpha: 128 }
    }
}

impl Demo for Blending {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match nav(key) {
            Some(Nav::Left | Nav::Down) => self.alpha = self.alpha.saturating_sub(32),
            Some(Nav::Right | Nav::Up) => self.alpha = self.alpha.saturating_add(32),
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "z/c", action: "opacity" }, Hint { key: "esc", action: "back" }]);
        let alpha = self.alpha;
        ui.add(ui.row().grow().children([
            ui.paint(move |canvas, rect, theme| draw_squares(alpha, canvas, rect, theme)).grow(),
            ui.textf(format_args!("{alpha}/255")).color(Role::Name).padding(Space::Large),
        ]));
    }
}
