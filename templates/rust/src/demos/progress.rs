//! Progress: how much of a known amount of work is done.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Hint, Key, ProgressOptions, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Progress",
    category: Category::Feedback,
    kind: Kind::Component,
    api: &["ui.progress"],
    terms: &["progress bar", "percent", "copy"],
    use_case: "Show work of known size, such as copying a file.",
    keys: "C advances, Z goes back.",
    result: "Paused keeps the known value instead of resetting it.",
};

states!(State: Normal, Paused, Disabled);

pub struct Progress {
    control: Control<State>,
    done: u8,
}

impl Default for Progress {
    fn default() -> Self {
        Progress { control: Control::default(), done: 60 }
    }
}

impl Demo for Progress {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let step = control::step(key);
        if step == 0 || self.control.refused() {
            return Reply::Stay;
        }
        if self.control.state() == State::Paused {
            self.control.result = "It's paused: the value stays.".into();
            return Reply::Stay;
        }
        self.done = (i32::from(self.done) + step * 10).clamp(0, 100) as u8;
        self.control.result = if self.done == 100 { "Copied" } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let paused = self.control.state() == State::Paused;
        self.control.view(
            ui,
            &[Hint { key: "Z/C", action: "-/+" }],
            ui.column().fill_width().gap(Space::Medium).children([
                ui.text("Copying holiday.mp4").color(Role::Name),
                ui.progress(
                    self.done,
                    ProgressOptions {
                        caption: &ui.print(format_args!("{}%{}", self.done, if paused { "  Paused" } else { "" })),
                        muted: self.control.state() != State::Normal,
                    },
                ),
            ]),
        );
    }
}
