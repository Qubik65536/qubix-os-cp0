//! Rating: a few stars that Z and C add or remove. Zero clears it.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Color, Context, Hint, Key};

static INFO: Info = Info {
    name: "Rating",
    category: Category::Actions,
    file: "rating",
    terms: &["stars", "favourite", "score"],
    use_case: "A quick score, such as for a track.",
    keys: "Z/C removes or adds a star. F/X: Normal, Three stars and Disabled.",
    result: "It stops at zero and at the most stars. Zero clears the rating.",
};

const STATES: [&str; 3] = ["Normal", "Three stars", "Disabled"];

fn star(canvas: &mut Canvas, x: f32, color: Color) {
    canvas.polygon(&[x, 66.0, x + 9.0, 76.0, x, 86.0, x - 9.0, 76.0], color);
}

pub struct Rating {
    state: usize,
    stars: i32,
    result: &'static str,
}

impl Default for Rating {
    fn default() -> Self {
        Rating { state: 0, stars: 3, result: "" }
    }
}

impl Rating {
    fn maximum(&self) -> i32 {
        if self.state == 1 {
            3
        } else {
            5
        }
    }
}

impl Demo for Rating {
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
            self.stars = self.stars.min(self.maximum());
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
        self.stars = control::adjust(self.stars, 1, 0, self.maximum(), key);
        self.result = if self.stars == 0 { "Rating cleared" } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let count = self.maximum();
        for index in 0..count {
            let x = 160.0 + (index as f32 - (count - 1) as f32 / 2.0) * 26.0;
            let lit = index < self.stars && self.state != 2;
            star(canvas, x, if lit { theme.highlight } else { theme.tile });
        }
        canvas.text(128, 96, &format!("{} of {}", self.stars, count), theme.name);
        let hints = [Hint { key: "z/c", action: "-/+" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Rating", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
