//! Hold key: telling a tap from a hold, as Esc and Tab do on the device.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Hold key",
    category: Category::Input,
    file: "hold_key",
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
        HoldKey { down: false, held_ms: 0, verdict: "hold or tap Enter" }
    }
}

impl Demo for HoldKey {
    fn info(&self) -> &'static Info {
        &INFO
    }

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
            self.verdict = "down...";
        } else if !key.down && self.down {
            self.down = false;
            if self.held_ms < HOLD_MS {
                self.verdict = "tap";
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
            self.verdict = "hold";
        }
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let bar = Rect::new(ui::LEFT, 50, 300, 12);
        canvas.stroke(bar, 1, theme.main);
        let filled = (self.held_ms.min(HOLD_MS) * 298 / HOLD_MS) as i32;
        canvas.fill(Rect::new(bar.x + 1, bar.y + 1, filled, 10), theme.highlight);
        canvas.text(ui::LEFT, 30, self.verdict, theme.name);
        canvas.text(ui::LEFT, 74, &format!("{} ms of {}", self.held_ms.min(9999), HOLD_MS), theme.text);
        ui::paragraph(canvas, 98, "The hold happens at 600 ms, before you let go.", theme.text);
        canvas.title_bar("hold key");
        canvas.hint_bar(&[Hint { key: "ent", action: "tap or hold" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
