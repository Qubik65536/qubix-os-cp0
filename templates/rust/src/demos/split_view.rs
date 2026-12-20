//! Split view: two panes side by side, with a divider you can move.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};

static INFO: Info = Info {
    name: "Split view",
    category: Category::Views,
    file: "split_view",
    terms: &["panes", "divider", "preview", "columns"],
    use_case: "Two things side by side, such as files and a preview.",
    keys: "Z/C moves the divider. F/X: Normal, Stacked and Disabled.",
    result: "Neither pane gets smaller than three tenths.",
};

const STATES: [&str; 3] = ["Normal", "Stacked", "Disabled"];

pub struct SplitView {
    state: usize,
    /// The left pane's share, in tenths.
    share: i32,
    result: &'static str,
}

impl Default for SplitView {
    fn default() -> Self {
        SplitView { state: 0, share: 5, result: "" }
    }
}

impl Demo for SplitView {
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
        // Keep room for the smaller pane.
        self.share = control::adjust(self.share, 1, 3, 7, key);
        self.result = if self.share == 3 || self.share == 7 { "Smallest pane reached" } else { "" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let area = Rect::new(4, 46, 312, 80);
        if self.state == 1 {
            let top_height = area.h * self.share / 10;
            canvas.stroke(Rect::new(area.x, area.y, area.w, top_height), 1, theme.main);
            canvas.stroke(Rect::new(area.x, area.y + top_height, area.w, area.h - top_height), 1, theme.main);
            canvas.text(12, area.y + 6, "Files", theme.name);
            canvas.text(12, area.y + top_height + 6, "Preview", theme.name);
        } else {
            let muted = self.state == 2;
            let left_width = area.w * self.share / 10;
            canvas.stroke(Rect::new(area.x, area.y, left_width, area.h), 1, theme.main);
            let right = Rect::new(area.x + left_width, area.y, area.w - left_width, area.h);
            canvas.stroke(right, 1, if muted { theme.wallpaper } else { theme.main });
            let divider = Rect::new(area.x + left_width - 1, area.y + 30, 3, 20);
            canvas.fill(divider, if muted { theme.wallpaper } else { theme.highlight });
            canvas.text(12, area.y + 6, "Files", theme.name);
            canvas.text(area.x + left_width + 8, area.y + 6, "Preview", theme.name);
        }
        let hints = [Hint { key: "z/c", action: "resize" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Split view", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
