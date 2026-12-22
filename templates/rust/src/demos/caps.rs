//! Caps: which add-on board is on the device, LoRa, CC1101 or none.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Font, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Caps",
    category: Category::Runtime,
    kind: Kind::Helper,
    api: &["Context.status"],
    terms: &["cap", "lora", "cc1101", "hardware"],
    use_case: "Some apps need a cap. Show what works with the one attached.",
    keys: "Switch caps in the emulator panel.",
    result: "The highlighted line follows the cap event on the next frame.",
};

/// The caps in the order of the status: none, LoRa and CC1101. Each has a name and what it
/// unlocks.
const CAPS: [(&str, &str); 3] = [
    ("No Cap", "Network, SSH and the Other Tools"),
    ("LoRa Cap", "Messages, Radio and GPS"),
    ("CC1101 Cap", "Sub-GHz Listener and NFC"),
];

pub struct Caps;

impl Demo for Caps {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hint("Esc", "Back");
        let list = ui.column().gap(Space::Medium);
        for (index, (name, unlocks)) in CAPS.iter().enumerate() {
            let on = index == usize::from(ui.status.cap);
            list.child(ui.column().children([
                ui.text(name).color(if on { Role::Highlight } else { Role::Name }),
                ui.text(unlocks).font(Font::Small),
            ]));
        }
        ui.add(ui.column().grow().padding(Space::Small).children([
            list,
            ui.spacer(),
            ui.text("Switch the cap in the emulator panel.").wrap(),
        ]));
    }
}
