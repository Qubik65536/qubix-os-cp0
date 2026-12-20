//! Scroll view: text longer than the screen, with a bar that shows where you are.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Scroll view",
    category: Category::Navigation,
    file: "scroll_view",
    terms: &["scroll", "scrollbar", "long text", "pager"],
    use_case: "Read text longer than the screen, such as help.",
    keys: "Z/C scrolls. F/X: Normal, Page and Disabled.",
    result: "It stops at the last full view. The bar shows the position.",
};

const STATES: [&str; 3] = ["Normal", "Page", "Disabled"];
const LINES: [&str; 12] = [
    "Qubix keeps every key in reach.",
    "Home shows six tiles a page.",
    "F X Z C move the selection.",
    "Enter opens, Space searches.",
    "Hold Tab to lock the device.",
    "Hold Esc to go Home.",
    "Fn+H shows help anywhere.",
    "Themes give colours to roles.",
    "Apps draw into a framebuffer.",
    "Events arrive on standard input.",
    "The kit does the rest for you.",
    "That is all for now.",
];
const VISIBLE: usize = 5;

#[derive(Default)]
pub struct ScrollView {
    state: usize,
    first: usize,
    result: &'static str,
}

impl Demo for ScrollView {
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
        let step = control::step(key);
        if step == 0 {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        let amount = if self.state == 1 { VISIBLE as i32 } else { 1 };
        // Stop at the last complete view.
        let last = LINES.len() - VISIBLE;
        self.first = (self.first as i32 + step * amount).clamp(0, last as i32) as usize;
        self.result = if self.first == last { "The end" } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let color = if self.state == 2 { theme.wallpaper } else { theme.name };
        for (index, line) in LINES[self.first..self.first + VISIBLE].iter().enumerate() {
            canvas.text(ui::LEFT, 48 + index as i32 * 16, line, color);
        }
        let track = Rect::new(310, 46, 4, 80);
        canvas.fill(track, theme.tile);
        let (total, visible) = (LINES.len() as i32, VISIBLE as i32);
        let thumb_height = track.h * visible / total;
        let thumb_top = track.y + (track.h - thumb_height) * self.first as i32 / (total - visible);
        canvas.fill(Rect::new(track.x, thumb_top, 4, thumb_height), theme.main);
        let hints = [Hint { key: "z/c", action: "scroll" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Scroll view", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
