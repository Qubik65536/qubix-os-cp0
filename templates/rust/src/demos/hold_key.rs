//! Hold key: telling a tap from a hold, as Esc and Tab do on the device.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Hint, Key, ProgressOptions, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Hold Key",
    category: Category::Input,
    kind: Kind::Recipe,
    api: &["KeyEvent.phase", "tickInterval", "ui.progress"],
    terms: &["hold", "tap", "long press", "key up"],
    use_case: "One key, two actions: tap for one, hold for the other.",
    keys: "Tap Enter, then hold it for a second.",
    result: "A tap shows on release. A hold shows at 600 ms while the key is still down.",
};

const HOLD_MS: u32 = 600;

pub struct HoldKey {
    down: bool,
    held_ms: u32,
    verdict: &'static str,
}

impl Default for HoldKey {
    fn default() -> Self {
        HoldKey { down: false, held_ms: 0, verdict: "Hold or tap Enter." }
    }
}

impl Demo for HoldKey {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        if !key.is(key::ENTER) {
            return Reply::Stay;
        }
        if key.down && !self.down {
            self.down = true;
            self.held_ms = 0;
            self.verdict = "Down...";
        } else if !key.down && self.down {
            self.down = false;
            if self.held_ms < HOLD_MS {
                self.verdict = "Tap";
            }
        }
        Reply::Stay
    }

    /// While the key is down, count time until it becomes a hold.
    fn tick_interval(&self) -> Option<u32> {
        (self.down && self.held_ms < HOLD_MS).then_some(20)
    }

    fn tick(&mut self, elapsed_ms: u32) {
        self.held_ms += elapsed_ms;
        // A hold acts while the key is still down, as Tab locks before it is released.
        if self.held_ms >= HOLD_MS {
            self.verdict = "Hold";
        }
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "Ent", action: "Tap or Hold" }, Hint { key: "Esc", action: "Back" }]);
        let held = self.held_ms.min(HOLD_MS);
        let caption = ui.print(format_args!("{} ms of {}", self.held_ms.min(9999), HOLD_MS));
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            ui.text(self.verdict).color(Role::Name),
            ui.progress((held * 100 / HOLD_MS) as u8, ProgressOptions { caption: &caption, muted: false }),
            ui.text("The hold happens at 600 ms, before you let go.").wrap(),
        ]));
    }
}
