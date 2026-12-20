//! Modifiers: which of Ctrl and Alt came with the last key. Shift arrives as capitals.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, text_width, Canvas, Context, Hint, Key, Rect, Theme};
use crate::ui;

static INFO: Info = Info {
    name: "Modifiers",
    category: Category::Input,
    file: "modifiers",
    terms: &["ctrl", "alt", "shift", "KeyEvent"],
    use_case: "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
    keys: "Press Ctrl+C, then Alt+X, then Shift+A.",
    result: "Ctrl and Alt light up. Shift has no flag: the character is a capital.",
};

fn lamp(canvas: &mut Canvas, theme: &Theme, x: i32, label: &str, on: bool) {
    let rect = Rect::new(x, 40, 90, 40);
    if on {
        canvas.fill(rect, theme.main);
    } else {
        canvas.stroke(rect, 1, theme.main);
    }
    canvas.text(x + 45 - text_width(label) / 2, 55, label, if on { theme.text_on_main } else { theme.text });
}

#[derive(Default)]
pub struct Modifiers {
    last: Option<Key>,
}

impl Demo for Modifiers {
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
        self.last = Some(*key);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let last = self.last.as_ref();
        lamp(canvas, theme, 10, "ctrl", last.is_some_and(|key| key.ctrl));
        lamp(canvas, theme, 115, "alt", last.is_some_and(|key| key.alt));
        let capital = last.and_then(Key::character).is_some_and(|character| character.is_ascii_uppercase());
        lamp(canvas, theme, 220, "capital", capital);
        let text = match last {
            None => "press a key".to_string(),
            Some(key) => match key.character() {
                Some(character) => format!("key: {character}"),
                None => format!("key: {}", key::name(key.named)),
            },
        };
        canvas.text(ui::LEFT, 98, &text, theme.name);
        ui::paragraph(canvas, 118, "Try Ctrl+C, Alt+X and Shift+A.", theme.text);
        canvas.title_bar("modifiers");
        canvas.hint_bar(&[Hint { key: "esc", action: "back" }], 0, 0);
    }
}
