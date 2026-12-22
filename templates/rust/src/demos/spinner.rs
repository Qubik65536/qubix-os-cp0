//! Spinner: work of unknown length. It turns only while the job runs.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Hint, Key, Ui};

pub static INFO: Info = Info {
    name: "Spinner",
    category: Category::Feedback,
    kind: Kind::Component,
    api: &["ui.spinner"],
    terms: &["loading", "busy", "activity", "refresh"],
    use_case: "Show work of unknown length, such as refreshing the Store.",
    keys: "Enter starts or stops.",
    result: "Stopped, it asks for no ticks, so the app sleeps.",
};

/// Milliseconds between frames while it turns: 20 a second.
const FRAME_MS: u32 = 50;
/// Milliseconds for the ring to turn one radian.
const MS_PER_RADIAN: f32 = 150.0;

states!(State: Normal, Retry, Disabled);

#[derive(Default)]
pub struct Spinner {
    control: Control<State>,
    running: bool,
    angle: f32,
}

impl Demo for Spinner {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.running = false;
        if self.control.state() == State::Retry {
            self.control.result = "The refresh failed. Enter retries.".into();
        }
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        self.running = !self.running;
        self.control.result = if self.running { "Refreshing" } else { "Stopped" }.into();
        Reply::Stay
    }

    /// Idle, it asks for no ticks, so the app sleeps.
    fn tick_interval(&self) -> Option<u32> {
        self.running.then_some(FRAME_MS)
    }

    fn tick(&mut self, elapsed_ms: u32) {
        self.angle += elapsed_ms as f32 / MS_PER_RADIAN;
    }

    fn view(&self, ui: &mut Ui) {
        let hints = [Hint { key: "Ent", action: if self.running { "Stop" } else { "Start" } }];
        self.control.view(ui, &hints, ui.spinner(self.angle, self.running));
    }
}
