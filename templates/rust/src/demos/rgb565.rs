//! RGB565: the display has 32 steps of red and blue and 64 of green.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Color, Context, Font, Hint, Key, Rect};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "RGB565",
    category: Category::Drawing,
    file: "rgb565",
    terms: &["encodeRgb565", "framebuffer", "colour depth", "pixel format"],
    use_case: "The framebuffer stores each pixel in 16 bits. Pick colours it can show.",
    keys: "F/X picks red, green or blue. Z/C changes it by 4.",
    result: "Small changes often show no difference: they fall within one step.",
};

const NAMES: [&str; 3] = ["red", "green", "blue"];

/// What the display shows: each channel cut to 5, 6 and 5 bits, then widened again.
fn shown(color: Color) -> Color {
    Color {
        r: (color.r >> 3) << 3 | color.r >> 5,
        g: (color.g >> 2) << 2 | color.g >> 6,
        b: (color.b >> 3) << 3 | color.b >> 5,
    }
}

pub struct Rgb565 {
    channels: [u8; 3],
    channel: usize,
}

impl Default for Rgb565 {
    fn default() -> Self {
        Rgb565 { channels: [0x56, 0x72, 0x8B], channel: 0 }
    }
}

impl Demo for Rgb565 {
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
        let value = &mut self.channels[self.channel];
        match ui::direction(key) {
            Some(Direction::Up) => self.channel = (self.channel + 2) % 3,
            Some(Direction::Down) => self.channel = (self.channel + 1) % 3,
            Some(Direction::Left) => *value = value.saturating_sub(4),
            Some(Direction::Right) => *value = value.saturating_add(4),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let [r, g, b] = self.channels;
        // This colour is what the demo is about, so it is not a role of the theme.
        let color = Color { r, g, b };
        canvas.fill(Rect::new(200, 30, 50, 50), color);
        canvas.fill(Rect::new(255, 30, 50, 50), shown(color));
        canvas.text_in(Font::Small, 200, 86, "24-bit   display", theme.text);
        for (index, name) in NAMES.iter().enumerate() {
            let line = format!("{:<6} {:>3}", name, self.channels[index]);
            let chosen = index == self.channel;
            canvas.text(ui::LEFT, 34 + index as i32 * 18, &line, if chosen { theme.highlight } else { theme.name });
        }
        let value = (u16::from(r >> 3) << 11) | (u16::from(g >> 2) << 5) | u16::from(b >> 3);
        canvas.text(ui::LEFT, 100, &format!("#{r:02X}{g:02X}{b:02X} -> 0x{value:04X}"), theme.name);
        ui::paragraph(canvas, 120, "Dark shades between steps turn green.", theme.text);
        canvas.title_bar("rgb565");
        let hints = [
            Hint { key: "f/x", action: "channel" },
            Hint { key: "z/c", action: "value" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
