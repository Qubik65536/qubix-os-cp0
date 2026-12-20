//! App lifecycle: what the runtime calls, and when.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};
use crate::ui;

static INFO: Info = Info {
    name: "App lifecycle",
    category: Category::Runtime,
    file: "app_lifecycle",
    terms: &["handleKey", "render", "tick", "tickInterval", "run", "quit"],
    use_case: "An app handles keys and draws frames. Ticks add time.",
    keys: "Space runs or pauses the seconds. Any key counts.",
    result: "Paused, nothing ticks and the CPU rests. Esc on the catalogue quits.",
};

#[derive(Default)]
pub struct AppLifecycle {
    keys: u32,
    ticks: u32,
    running: bool,
}

impl Demo for AppLifecycle {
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
        self.keys += 1;
        if key.is(key::SPACE) {
            self.running = !self.running;
        }
        Reply::Stay
    }

    /// Asks for a tick each second, only while running.
    fn tick_interval(&self) -> Option<u32> {
        self.running.then_some(1000)
    }

    fn tick(&mut self, _elapsed_ms: u32) {
        self.ticks += 1;
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        ui::readout(canvas, theme, 0, "Keys", &format!("{} keys", self.keys));
        let paused = if self.running { "" } else { ", paused" };
        ui::readout(canvas, theme, 1, "Ticks", &format!("{} s{}", self.ticks, paused));
        ui::paragraph(canvas, 92, "A frame follows every event. With no tick asked for, the app sleeps.", theme.text);
        canvas.title_bar("app lifecycle");
        let run = if self.running { "pause" } else { "run" };
        canvas.hint_bar(&[Hint { key: "spc", action: run }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
