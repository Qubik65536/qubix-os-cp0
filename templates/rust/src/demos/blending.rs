//! Blending: a colour laid over another at a chosen opacity.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Color, Context, Hint, Key, Rect};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Blending",
    category: Category::Drawing,
    file: "blending",
    terms: &["blendPixel", "alpha", "opacity", "transparency"],
    use_case: "Mix a colour over what is already drawn, for shadows and highlights.",
    keys: "Z/C lowers or raises the opacity in steps of 32.",
    result: "At 0 the orange square vanishes; at 255 it covers the blue one.",
};

pub struct Blending {
    alpha: u8,
}

impl Default for Blending {
    fn default() -> Self {
        Blending { alpha: 128 }
    }
}

/// Blends a rectangle, in logical coordinates, pixel by pixel.
fn blend_rect(canvas: &mut Canvas, rect: Rect, color: Color, opacity: u8) {
    let scale = canvas.scale() as i32;
    for y in rect.y * scale..(rect.y + rect.h) * scale {
        for x in rect.x * scale..(rect.x + rect.w) * scale {
            canvas.blend_pixel(x, y, color, opacity);
        }
    }
}

impl Demo for Blending {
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
            Some(Direction::Left | Direction::Down) => self.alpha = self.alpha.saturating_sub(32),
            Some(Direction::Right | Direction::Up) => self.alpha = self.alpha.saturating_add(32),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.fill(Rect::new(40, 34, 120, 80), theme.main);
        blend_rect(canvas, Rect::new(110, 54, 120, 80), theme.highlight, self.alpha);
        canvas.text(244, 60, &format!("{}/255", self.alpha), theme.name);
        canvas.title_bar("blending");
        canvas.hint_bar(&[Hint { key: "z/c", action: "opacity" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
