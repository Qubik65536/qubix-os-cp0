//! Command: find an action by typing part of its name.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Command",
    category: Category::Navigation,
    file: "command",
    terms: &["command palette", "quick action", "run"],
    use_case: "Reach any action by name, without menus.",
    keys: "Z/C moves, Enter runs. F/X: Normal, No matches and Disabled.",
    result: "With no match, a hint says how to widen the search.",
};

const STATES: [&str; 3] = ["Normal", "No matches", "Disabled"];
const COMMANDS: [&str; 3] = ["Open Editor", "Open Files", "Open Terminal"];

#[derive(Default)]
pub struct Command {
    state: usize,
    focus: usize,
    result: String,
}

impl Demo for Command {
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
            self.result.clear();
            return Reply::Stay;
        }
        if !control::acts(key) {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT.to_string();
            return Reply::Stay;
        }
        if self.state == 1 {
            self.result = "Nothing to run".to_string();
            return Reply::Stay;
        }
        self.focus = control::cycle(self.focus, COMMANDS.len(), key);
        self.result = if key.is(key::ENTER) { format!("Ran {}", COMMANDS[self.focus]) } else { String::new() };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text_field(Rect::new(4, 44, 312, 20), ">", if self.state == 1 { "xyz" } else { "open" });
        if self.state == 1 {
            ui::paragraph(canvas, 74, "No command matches xyz. Backspace widens the search.", theme.text);
        } else {
            for (index, command) in COMMANDS.iter().enumerate() {
                let rect = Rect::new(4, 66 + index as i32 * 20, 312, 20);
                canvas.list_item(rect, None, command, index == self.focus && self.state != 2);
            }
        }
        let hints = [Hint { key: "z/c", action: "move" }, Hint { key: "ent", action: "run" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Command", states: &STATES, state: self.state, result: &self.result, hints: &hints },
        );
    }
}
