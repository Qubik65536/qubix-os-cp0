//! App lifecycle: what the runtime calls, and when. Events and frames are counted apart, because
//! the runtime draws one frame for the keys that arrive together.

use std::cell::Cell;

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, DescriptionListOptions, Hint, Key, Space, Ui};

pub static INFO: Info = Info {
    name: "App Lifecycle",
    category: Category::Runtime,
    kind: Kind::Helper,
    api: &["run", "handleKey", "view", "tickInterval", "tick"],
    terms: &["render", "quit"],
    use_case: "An app handles keys and draws frames. Ticks add time.",
    keys: "Press keys fast, then Space runs or pauses the seconds.",
    result: "Events can outnumber frames. Paused, nothing ticks.",
};

const LABELS: [&str; 3] = ["Events", "Frames", "Ticks"];

#[derive(Default)]
pub struct AppLifecycle {
    /// Key presses, each one an event.
    events: u32,
    /// Frames drawn. A view takes its state as &self, so the count is a Cell: counting is the
    /// one thing this view changes, to show when frames happen.
    frames: Cell<u32>,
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
        self.events += 1;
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
        self.frames.set(self.frames.get().wrapping_add(1));
        ui.hints(&[
            Hint { key: "Spc", action: if self.running { "Pause" } else { "Run" } },
            Hint { key: "Esc", action: "Back" },
        ]);
        let events = ui.print(format_args!("{}", self.events));
        let frames = ui.print(format_args!("{}", self.frames.get()));
        let ticks = ui.print(format_args!("{} s{}", self.ticks, if self.running { "" } else { ", Paused" }));
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            ui.description_list(&LABELS, &[&events, &frames, &ticks], DescriptionListOptions::default()),
            ui.text("Keys that come together make one frame. Paused, no tick comes and the app sleeps.").wrap(),
        ]));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use qubix::stand_ins::{context, THEME};
    use qubix::Canvas;

    #[test]
    fn a_burst_of_keys_counts_as_events_and_one_frame_follows_it() {
        let mut lifecycle = AppLifecycle::default();
        for _ in 0..5 {
            lifecycle.handle_key(&Key::typed('a'));
        }
        Ui::frame(&mut Canvas::new(std::ptr::null_mut()), &context(&THEME), |ui| lifecycle.view(ui));
        assert_eq!(lifecycle.events, 5);
        assert_eq!(lifecycle.frames.get(), 1);
        assert_eq!(lifecycle.tick_interval(), None);
    }
}
