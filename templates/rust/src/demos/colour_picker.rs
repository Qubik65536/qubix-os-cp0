//! Colour picker: chooses a colour role, never a literal colour.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Color, Context, Hint, Key, Rect, Theme};

static INFO: Info = Info {
    name: "Colour picker",
    category: Category::Fields,
    file: "colour_picker",
    terms: &["color picker", "colour role", "accent", "swatch"],
    use_case: "Let someone pick a theme colour by its role name.",
    keys: "Z/C chooses a role. F/X: Normal, Contrast and Disabled.",
    result: "The role name names the choice, so it survives a theme change.",
};

const STATES: [&str; 3] = ["Normal", "Contrast", "Disabled"];
const ROLES: [&str; 4] = ["main", "highlight", "icon", "name"];

fn color_of(theme: &Theme, index: usize) -> Color {
    match index {
        0 => theme.main,
        1 => theme.highlight,
        2 => theme.icon,
        _ => theme.name,
    }
}

#[derive(Default)]
pub struct ColourPicker {
    state: usize,
    chosen: usize,
    result: &'static str,
}

impl Demo for ColourPicker {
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
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.chosen = control::cycle(self.chosen, ROLES.len(), key);
        self.result = ROLES[self.chosen];
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for index in 0..ROLES.len() {
            let rect = Rect::new(60 + index as i32 * 52, 56, 44, 30);
            canvas.fill(rect, color_of(theme, index));
            if index == self.chosen && self.state != 2 {
                canvas.stroke(Rect::new(rect.x - 3, rect.y - 3, rect.w + 6, rect.h + 6), 1, theme.name);
            }
            if self.state == 1 {
                canvas.text(rect.x + 10, rect.y + 11, "Aa", theme.background);
            }
        }
        canvas.text(60, 100, ROLES[self.chosen], theme.name);
        let hints = [Hint { key: "z/c", action: "choose" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Colour picker", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
