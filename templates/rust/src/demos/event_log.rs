//! Event log: a scrolling record of what happened, newest at the bottom.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Hint, Key, Nav, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Event Log",
    category: Category::Recipes,
    kind: Kind::Recipe,
    api: &["tickInterval", "tick"],
    terms: &["log", "history", "scroll", "timestamps"],
    use_case: "Keep the last twenty events and scroll through them.",
    keys: "Press 1, 2 and 3 a few times. F/X scrolls, Backspace clears.",
    result: "The newest line is highlighted. After twenty, the oldest goes.",
};

const KINDS: [&str; 3] = ["Door Opened", "Door Closed", "Motion"];
const MAX: usize = 20;
const ROWS: usize = 6;

#[derive(Default)]
pub struct EventLog {
    /// The second of each event and its kind, oldest first.
    log: Vec<(u32, usize)>,
    scroll: usize,
    clock_ms: u32,
}

impl EventLog {
    /// Logs an event, dropping the oldest when the log is full, and scrolls to it.
    fn add(&mut self, kind: usize) {
        if self.log.len() == MAX {
            self.log.remove(0);
        }
        self.log.push((self.clock_ms / 1000, kind));
        self.scroll = self.log.len().saturating_sub(ROWS);
    }
}

impl Demo for EventLog {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::BACKSPACE) {
            self.log.clear();
            self.scroll = 0;
        }
        if let Some(digit @ '1'..='3') = key.character() {
            self.add(digit as usize - '1' as usize);
        }
        match nav(key) {
            Some(Nav::Up) => self.scroll = self.scroll.saturating_sub(1),
            Some(Nav::Down) => self.scroll = (self.scroll + 1).min(self.log.len().saturating_sub(ROWS)),
            _ => {}
        }
        Reply::Stay
    }

    /// A clock for the timestamps, while the log is open.
    fn tick_interval(&self) -> Option<u32> {
        Some(1000)
    }

    fn tick(&mut self, elapsed_ms: u32) {
        self.clock_ms = self.clock_ms.saturating_add(elapsed_ms);
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "1-3", action: "Log" },
            Hint { key: "F/X", action: "Scroll" },
            Hint { key: "Bksp", action: "Clear" },
        ]);
        let lines = ui.column().padding(Space::Small).gap(Space::Medium);
        if self.log.is_empty() {
            lines.child(ui.text("Press 1, 2 or 3 to log an event.").wrap());
        }
        for (index, (second, kind)) in self.log.iter().enumerate().skip(self.scroll).take(ROWS) {
            let newest = index + 1 == self.log.len();
            lines.child(ui.textf(format_args!("{second:>4} s  {}", KINDS[*kind])).color(if newest {
                Role::Highlight
            } else {
                Role::Name
            }));
        }
        ui.add(lines);
    }
}
