//! Caps: which add-on board is on the device, LoRa, CC1101 or none.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Font, Hint, Key};
use crate::ui;

static INFO: Info = Info {
    name: "Caps",
    category: Category::Runtime,
    file: "caps",
    terms: &["cap", "lora", "cc1101", "hardware"],
    use_case: "Some apps need a cap. Show what works with the one attached.",
    keys: "Switch caps in the emulator panel.",
    result: "The highlighted line follows the cap event on the next frame.",
};

/// Each cap, in the order of the status: a name and the apps it unlocks.
const CAPS: [(&str, &str); 3] = [
    ("no cap", "Network, SSH and the other tools"),
    ("LoRa cap", "Messages, Radio and GPS"),
    ("CC1101 cap", "Sub-GHz listener and NFC"),
];

pub struct Caps;

impl Demo for Caps {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for (index, (name, unlocks)) in CAPS.iter().enumerate() {
            let on = index == context.status.cap as usize;
            let y = 28 + index as i32 * 34;
            canvas.text(ui::LEFT, y, name, if on { theme.highlight } else { theme.name });
            canvas.text_in(Font::Small, ui::LEFT, y + 14, unlocks, theme.text);
        }
        ui::paragraph(canvas, 132, "Switch the cap in the emulator panel.", theme.text);
        canvas.title_bar("caps");
        canvas.hint_bar(&[Hint { key: "esc", action: "back" }], 0, 0);
    }
}
