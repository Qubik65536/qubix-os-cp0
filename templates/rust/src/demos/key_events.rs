//! Key events: every press and release as the app gets it, with its modifiers.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};
use crate::ui;

static INFO: Info = Info {
    name: "Key events",
    category: Category::Input,
    file: "key_events",
    terms: &["KeyEvent", "handleKey", "modifiers", "ctrl", "Fn"],
    use_case: "What an app receives for a key: the key, down or up, and Ctrl and Alt.",
    keys: "Type fxzc, then Fn with the same keys, then Ctrl+C.",
    result: "Plain letters arrive as characters, Fn+F/X/Z/C as up, down, left and right.",
};

const KEPT: usize = 6;

fn describe(key: &Key) -> String {
    let state = if key.down { "down" } else { "up  " };
    let ctrl = if key.ctrl { "ctrl+" } else { "" };
    let alt = if key.alt { "alt+" } else { "" };
    match key.character() {
        Some(character) => format!("{state}  {ctrl}{alt}{character}"),
        None => format!("{state}  {ctrl}{alt}{}", key::name(key.named)),
    }
}

#[derive(Default)]
pub struct KeyEvents {
    /// The newest event first.
    events: Vec<Key>,
}

impl Demo for KeyEvents {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        self.events.insert(0, *key);
        self.events.truncate(KEPT);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.title_bar("key events");
        if self.events.is_empty() {
            ui::paragraph(canvas, 30, "Press any key. Try f x z c, then Fn with them, then Ctrl+C.", theme.name);
        }
        for (index, key) in self.events.iter().enumerate() {
            let color = if index == 0 { theme.highlight } else { theme.text };
            canvas.text(ui::LEFT, 28 + index as i32 * 20, &describe(key), color);
        }
        canvas.hint_bar(&[Hint { key: "esc", action: "back" }], 0, 0);
    }
}
