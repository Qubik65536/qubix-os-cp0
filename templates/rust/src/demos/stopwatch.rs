//! Stopwatch: start, stop, laps and reset, driven by ticks.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Align, Font, Hint, Key, Printed, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Stopwatch",
    category: Category::Recipes,
    kind: Kind::Recipe,
    api: &["tickInterval", "tick"],
    terms: &["timer", "lap", "time"],
    use_case: "Measure time with ticks: ten a second while running, none while stopped.",
    keys: "Space starts and stops. Enter takes a lap. Backspace resets when stopped.",
    result: "Stopped, the time holds still. Reset only works when stopped.",
};

/// A time as minutes, seconds and tenths.
fn time(ui: &Ui, ms: u32) -> Printed {
    ui.print(format_args!("{:02}:{:02}.{}", ms / 60000, ms / 1000 % 60, ms / 100 % 10))
}

#[derive(Default)]
pub struct Stopwatch {
    running: bool,
    elapsed_ms: u32,
    /// The newest lap first, three at most.
    laps: Vec<u32>,
}

impl Demo for Stopwatch {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::SPACE) {
            self.running = !self.running;
        }
        if key.is(key::ENTER) && self.running {
            self.laps.insert(0, self.elapsed_ms);
            self.laps.truncate(3);
        }
        if key.is(key::BACKSPACE) && !self.running {
            self.elapsed_ms = 0;
            self.laps.clear();
        }
        Reply::Stay
    }

    fn tick_interval(&self) -> Option<u32> {
        self.running.then_some(100)
    }

    fn tick(&mut self, elapsed_ms: u32) {
        self.elapsed_ms = self.elapsed_ms.saturating_add(elapsed_ms);
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "Spc", action: if self.running { "Stop" } else { "Start" } },
            Hint { key: "Ent", action: "Lap" },
            Hint { key: "Bksp", action: "Reset" },
        ]);
        let laps = ui.column().gap(Space::Small);
        for (index, lap) in self.laps.iter().enumerate() {
            laps.child(ui.textf(format_args!("Lap {}  {}", self.laps.len() - index, time(ui, *lap))));
        }
        let ms = self.elapsed_ms;
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            // The clock font has digits and the colon only, so the tenths are in the system font.
            ui.row().alignment(Align::End).color(if self.running { Role::Highlight } else { Role::Name }).children([
                ui.textf(format_args!("{:02}:{:02}", ms / 60000, ms / 1000 % 60)).font(Font::Clock),
                ui.textf(format_args!(".{}", ms / 100 % 10)),
            ]),
            laps,
        ]));
    }
}
