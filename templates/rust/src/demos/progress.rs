//! Progress: how much of a known amount of work is done.

use crate::control::{self, Control, States};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{Hint, Key, ProgressOptions, Role, Space, Ui};

static INFO: Info = Info {
    name: "Progress",
    category: Category::Feedback,
    file: "progress",
    terms: &["progress bar", "percent", "copy"],
    use_case: "Work of known size, such as copying a file.",
    keys: "C advances, Z goes back. F/X: Normal, Paused and Disabled.",
    result: "Paused keeps the known value instead of resetting it.",
};

#[derive(Clone, Copy, PartialEq, Eq)]
enum State {
    Normal,
    Paused,
    Disabled,
}

impl States for State {
    const ALL: &'static [Self] = &[State::Normal, State::Paused, State::Disabled];
    const NAMES: &'static [&'static str] = &["Normal", "Paused", "Disabled"];
}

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
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let step = control::step(key);
        if step == 0 || self.control.refused() {
            return Reply::Stay;
        }
        if self.control.state() == State::Paused {
            self.control.result = "Paused: the value stays";
            return Reply::Stay;
        }
        self.done = (i32::from(self.done) + step * 10).clamp(0, 100) as u8;
        self.control.result = if self.done == 100 { "Copied" } else { "" };
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let paused = self.control.state() == State::Paused;
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "-/+" }],
            ui.column().fill_width().gap(Space::Medium).children([
                ui.text("Copying holiday.mp4").color(Role::Name),
                ui.progress(
                    self.done,
                    ProgressOptions {
                        caption: &ui.print(format_args!("{}%{}", self.done, if paused { "  paused" } else { "" })),
                        muted: self.control.state() != State::Normal,
                    },
                ),
            ]),
        );
    }
}
