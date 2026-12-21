//! App lifecycle: what the runtime calls, and when.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, DescriptionListOptions, Hint, Key, Space, Ui};

pub static INFO: Info = Info {
    name: "App lifecycle",
    category: Category::Runtime,
    kind: Kind::Helper,
    api: &["run", "handleKey", "view", "tickInterval", "tick"],
    terms: &["render", "quit"],
    use_case: "An app handles keys and draws frames. Ticks add time.",
    keys: "Space runs or pauses the seconds. Any key counts.",
    result: "Paused, nothing ticks and the CPU rests. Esc on the catalogue quits.",
};

const LABELS: [&str; 2] = ["Keys", "Ticks"];

#[derive(Default)]
pub struct AppLifecycle {
    keys: u32,
    ticks: u32,
    running: bool,
}

impl Demo for AppLifecycle {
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

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "spc", action: if self.running { "pause" } else { "run" } },
            Hint { key: "esc", action: "back" },
        ]);
        let keys = ui.print(format_args!("{} keys", self.keys));
        let ticks = ui.print(format_args!("{} s{}", self.ticks, if self.running { "" } else { ", paused" }));
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            ui.description_list(&LABELS, &[&keys, &ticks], DescriptionListOptions::default()),
            ui.text("A frame follows every event. With no tick asked for, the app sleeps.").wrap(),
        ]));
    }
}
