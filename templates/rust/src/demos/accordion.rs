//! Accordion: a section that opens for details and closes to a summary.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Accordion",
    category: Category::Navigation,
    file: "accordion",
    terms: &["expand", "collapse", "section", "show more"],
    use_case: "Details that most people skip, such as extra audio settings.",
    keys: "Enter opens or closes. F/X: Normal, Details and Disabled.",
    result: "Closed, a summary line still shows the values.",
};

const STATES: [&str; 3] = ["Normal", "Details", "Disabled"];

#[derive(Default)]
pub struct Accordion {
    state: usize,
    open: bool,
    result: &'static str,
}

impl Demo for Accordion {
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
            self.open = self.state == 1;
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
        self.open = !self.open;
        self.result = if self.open { "Expanded" } else { "Collapsed" };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let title = if self.open { "v Audio" } else { "> Audio" };
        canvas.list_item(Rect::new(4, 46, 312, 24), None, title, self.state != 2);
        if self.open {
            // Below the header, which ends at row 1.
            ui::readout(canvas, theme, 2, "  Volume", "70%");
            ui::readout(canvas, theme, 3, "  Key sounds", "on");
        } else {
            canvas.text(20, 78, "Volume 70%, key sounds on", theme.text);
        }
        let hints = [Hint { key: "ent", action: "expand" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Accordion", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
