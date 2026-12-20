//! Spinner: work of unknown length. It turns only while the job runs.

use std::f32::consts::TAU;

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};

static INFO: Info = Info {
    name: "Spinner",
    category: Category::Feedback,
    file: "spinner",
    terms: &["loading", "busy", "activity", "refresh"],
    use_case: "Work of unknown length, such as refreshing the Store.",
    keys: "Enter starts or stops. F/X: Normal, Retry and Disabled.",
    result: "Stopped, it asks for no ticks, so the app sleeps.",
};

const STATES: [&str; 3] = ["Normal", "Retry", "Disabled"];

#[derive(Default)]
pub struct Spinner {
    state: usize,
    running: bool,
    angle: f32,
    result: &'static str,
}

impl Demo for Spinner {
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
        if control::change_state(&mut self.state, STATES.len(), key) {
            self.running = false;
            self.result = if self.state == 1 { "Refresh failed. Enter retries." } else { "" };
            return Reply::Stay;
        }
        if !key.is(key::ENTER) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.running = !self.running;
        self.result = if self.running { "Refreshing" } else { "Stopped" };
        Reply::Stay
    }

    /// Turns 20 times a second while running. Idle, it asks for nothing.
    fn tick_interval(&self) -> Option<u32> {
        self.running.then_some(50)
    }

    fn tick(&mut self, elapsed_ms: u32) {
        self.angle += elapsed_ms as f32 / 150.0;
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for index in 0..8 {
            let turn = self.angle + index as f32 * TAU / 8.0;
            let x = 160.0 + 18.0 * turn.cos();
            let y = 80.0 + 18.0 * turn.sin();
            let color = if self.running && index == 0 {
                theme.highlight
            } else if self.running {
                theme.main
            } else {
                theme.wallpaper
            };
            canvas.polygon(&[x - 3.0, y, x, y - 3.0, x + 3.0, y, x, y + 3.0], color);
        }
        let hints = [Hint { key: "ent", action: if self.running { "stop" } else { "start" } }];
        control::frame(
            canvas,
            context,
            Screen { title: "Spinner", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
