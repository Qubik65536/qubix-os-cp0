//! Event log: a scrolling record of what happened, newest at the bottom.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Event log",
    category: Category::Recipes,
    file: "event_log",
    terms: &["log", "history", "scroll", "timestamps"],
    use_case: "Keep the last twenty events and scroll through them.",
    keys: "Press 1, 2 and 3 a few times. F/X scrolls, Backspace clears.",
    result: "The newest line is highlighted. After twenty, the oldest goes.",
};

const KINDS: [&str; 3] = ["door opened", "door closed", "motion"];
const MAX: usize = 20;
const ROWS: usize = 6;

/// One line of the log: the second it happened, and which kind it was.
struct Entry {
    second: u32,
    kind: usize,
}

#[derive(Default)]
pub struct EventLog {
    log: Vec<Entry>,
    scroll: usize,
    seconds_ms: u32,
}

impl EventLog {
    fn add(&mut self, kind: usize) {
        if self.log.len() == MAX {
            self.log.remove(0);
        }
        self.log.push(Entry { second: self.seconds_ms / 1000, kind });
        self.scroll = self.log.len().saturating_sub(ROWS);
    }
}

impl Demo for EventLog {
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
        if key.is(key::BACKSPACE) {
            self.log.clear();
            self.scroll = 0;
        }
        if let Some(character @ '1'..='3') = key.character() {
            self.add(character as usize - '1' as usize);
        }
        match ui::direction(key) {
            Some(Direction::Up) => self.scroll = self.scroll.saturating_sub(1),
            Some(Direction::Down) => self.scroll = (self.scroll + 1).min(self.log.len().saturating_sub(ROWS)),
            _ => {}
        }
        Reply::Stay
    }

    /// A clock for the timestamps, while the log is open.
    fn tick_interval(&self) -> Option<u32> {
        Some(1000)
    }

    fn tick(&mut self, elapsed_ms: u32) {
        self.seconds_ms = self.seconds_ms.saturating_add(elapsed_ms);
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        if self.log.is_empty() {
            ui::paragraph(canvas, 30, "Press 1, 2 or 3 to log an event.", theme.text);
        }
        for (row, entry) in self.log.iter().skip(self.scroll).take(ROWS).enumerate() {
            let newest = self.scroll + row + 1 == self.log.len();
            let line = format!("{:>4} s  {}", entry.second, KINDS[entry.kind]);
            canvas.text(ui::LEFT, 26 + row as i32 * 20, &line, if newest { theme.highlight } else { theme.name });
        }
        canvas.title_bar("event log");
        let hints = [
            Hint { key: "1-3", action: "log" },
            Hint { key: "f/x", action: "scroll" },
            Hint { key: "bksp", action: "clear" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
