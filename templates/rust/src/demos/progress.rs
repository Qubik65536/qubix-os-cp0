//! Progress: how much of a known amount of work is done.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Progress",
    category: Category::Feedback,
    file: "progress",
    terms: &["progress bar", "percent", "copy"],
    use_case: "Work of known size, such as copying a file.",
    keys: "C advances, Z goes back. F/X: Normal, Paused and Disabled.",
    result: "Paused keeps the known value instead of resetting it.",
};

const STATES: [&str; 3] = ["Normal", "Paused", "Disabled"];

pub struct Progress {
    state: usize,
    done: i32,
    result: &'static str,
}

impl Default for Progress {
    fn default() -> Self {
        Progress { state: 0, done: 60, result: "" }
    }
}

impl Demo for Progress {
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
            self.result = "";
            return Reply::Stay;
        }
        if control::step(key) == 0 {
            return Reply::Stay;
        }
        if self.state != 0 {
            self.result = if self.state == 1 { "Paused: the value stays" } else { control::DISABLED_RESULT };
            return Reply::Stay;
        }
        self.done = control::adjust(self.done, 10, 0, 100, key);
        self.result = if self.done == 100 { "Copied" } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text(20, 56, "Copying holiday.mp4", theme.name);
        canvas.stroke(Rect::new(20, 74, 280, 12), 1, theme.main);
        let color = if self.state == 0 { theme.highlight } else { theme.wallpaper };
        canvas.fill(Rect::new(22, 76, 276 * self.done / 100, 8), color);
        let paused = if self.state == 1 { "  paused" } else { "" };
        canvas.text(20, 96, &format!("{}%{}", self.done, paused), theme.text);
        let hints = [Hint { key: "z/c", action: "-/+" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Progress", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
