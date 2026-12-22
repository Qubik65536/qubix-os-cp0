//! RGB565: the display has 32 steps of red and blue and 64 of green.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Color, Font, Hint, Key, Nav, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "RGB565",
    category: Category::Drawing,
    kind: Kind::Helper,
    api: &["Color", "Canvas.fill", "ui.paint"],
    terms: &["encodeRgb565", "framebuffer", "colour depth", "pixel format"],
    use_case: "The framebuffer stores each pixel in 16 bits. Pick colours it can show.",
    keys: "F/X picks red, green or blue. Z/C changes it by 4.",
    result: "Small changes often show no difference: they fall within one step.",
};

const NAMES: [&str; 3] = ["Red", "Green", "Blue"];
const STEP: u8 = 4;
/// A swatch, large enough to compare two close colours.
const SWATCH_SIDE: i32 = 50;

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
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        let amount = &mut self.channels[self.channel];
        match nav(key) {
            Some(Nav::Up) => self.channel = (self.channel + 2) % 3,
            Some(Nav::Down) => self.channel = (self.channel + 1) % 3,
            Some(Nav::Left) => *amount = amount.saturating_sub(STEP),
            Some(Nav::Right) => *amount = amount.saturating_add(STEP),
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "F/X", action: "Channel" },
            Hint { key: "Z/C", action: "Value" },
            Hint { key: "Esc", action: "Back" },
        ]);
        let [red, green, blue] = self.channels;
        // A colour picked by the user, which need not be one of the theme's.
        let color = Color { r: red, g: green, b: blue };
        let value = (u16::from(red >> 3) << 11) | (u16::from(green >> 2) << 5) | u16::from(blue >> 3);
        let channels = ui.column().gap(Space::Small);
        for (index, (name, amount)) in NAMES.iter().zip(self.channels).enumerate() {
            let role = if index == self.channel { Role::Highlight } else { Role::Name };
            channels.child(ui.textf(format_args!("{name:<6} {amount:>3}")).color(role));
        }
        let swatch = |color| ui.paint(move |canvas, rect, _| canvas.fill(rect, color)).size(SWATCH_SIDE, SWATCH_SIDE);
        ui.add(ui.column().grow().padding(Space::Small).gap(Space::Large).children([
            ui.row().children([
                ui.column().grow().gap(Space::Large).children([
                    channels,
                    ui.textf(format_args!("#{red:02X}{green:02X}{blue:02X} -> 0x{value:04X}")).color(Role::Name),
                ]),
                ui.column().gap(Space::Small).children([
                    ui.row().gap(Space::Small).children([swatch(color), swatch(shown(color))]),
                    ui.text("24-Bit   Display").font(Font::Small),
                ]),
            ]),
            ui.text("Dark shades between steps turn green.").wrap(),
        ]));
    }
}
