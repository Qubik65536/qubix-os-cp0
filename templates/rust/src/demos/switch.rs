//! Switch: turns a setting on or off at once, with the value in words too.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Switch",
    category: Category::Actions,
    file: "switch",
    terms: &["toggle switch", "on off", "setting"],
    use_case: "A setting that applies at once, such as Mute in Quick Controls.",
    keys: "Enter switches. F/X: Normal, Compact and Disabled.",
    result: "The word on or off repeats the position, even in Compact.",
};

const STATES: [&str; 3] = ["Normal", "Compact", "Disabled"];

#[derive(Default)]
pub struct Switch {
    state: usize,
    on: bool,
    result: &'static str,
}

impl Demo for Switch {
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
        if !key.is(key::ENTER) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.on = !self.on;
        self.result = if self.on { "Sound muted" } else { "Sound on" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let muted = self.state == 2;
        let track = Rect::new(200, 72, 36, 16);
        canvas.fill(track, if self.on && !muted { theme.main } else { theme.tile });
        canvas.stroke(track, 1, if muted { theme.wallpaper } else { theme.main });
        let knob = Rect::new(if self.on { 222 } else { 202 }, 74, 12, 12);
        canvas.fill(knob, if muted { theme.wallpaper } else { theme.highlight });
        if self.state != 1 {
            canvas.text(70, 76, "Mute sound", if muted { theme.wallpaper } else { theme.name });
        }
        canvas.text(246, 76, if self.on { "on" } else { "off" }, theme.text);
        let hints = [Hint { key: "ent", action: "switch" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Switch", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
