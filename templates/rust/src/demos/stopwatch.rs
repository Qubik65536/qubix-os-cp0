//! Stopwatch: start, stop, laps and reset, driven by ticks.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Font, Hint, Key};
use crate::ui;

static INFO: Info = Info {
    name: "Stopwatch",
    category: Category::Recipes,
    file: "stopwatch",
    terms: &["timer", "tick", "lap", "time"],
    use_case: "Time with ticks: ten a second while running, none while stopped.",
    keys: "Space starts and stops. Enter takes a lap. Backspace resets when stopped.",
    result: "Stopped, the time holds still. Reset only works when stopped.",
};

const LAPS: usize = 3;

/// A time as minutes, seconds and tenths, such as 01:05.3.
fn format(ms: u32) -> String {
    format!("{:02}:{:02}.{}", ms / 60000, ms / 1000 % 60, ms / 100 % 10)
}

#[derive(Default)]
pub struct Stopwatch {
    running: bool,
    elapsed_ms: u32,
    /// The last three laps, the newest first.
    laps: Vec<u32>,
}

impl Demo for Stopwatch {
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
        if key.is(key::SPACE) {
            self.running = !self.running;
        }
        if key.is(key::ENTER) && self.running {
            self.laps.insert(0, self.elapsed_ms);
            self.laps.truncate(LAPS);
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

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let color = if self.running { theme.highlight } else { theme.name };
        canvas.text_in(Font::Clock, ui::LEFT, 32, &format(self.elapsed_ms), color);
        for (index, lap) in self.laps.iter().enumerate() {
            let line = format!("lap {}  {}", self.laps.len() - index, format(*lap));
            canvas.text(ui::LEFT, 76 + index as i32 * 18, &line, theme.text);
        }
        canvas.title_bar("stopwatch");
        let hints = [
            Hint { key: "spc", action: if self.running { "stop" } else { "start" } },
            Hint { key: "ent", action: "lap" },
            Hint { key: "bksp", action: "reset" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
