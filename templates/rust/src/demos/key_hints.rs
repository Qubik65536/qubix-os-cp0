//! Key hints: the keys of a screen and what they do, at the bottom.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Key hints",
    category: Category::Widgets,
    file: "key_hints",
    terms: &["drawHintBar", "hint bar", "Hint"],
    use_case: "The keys a screen answers to, so nobody has to remember them.",
    keys: "Z/C switches between Home, Search and an app.",
    result: "Short key names in badges, actions beside them, page dots at the right end.",
};

struct Screen {
    name: &'static str,
    hints: &'static [Hint<'static>],
    pages: u32,
}

const SCREENS: [Screen; 3] = [
    Screen {
        name: "Home",
        hints: &[
            Hint { key: "ent", action: "open" },
            Hint { key: "fxzc", action: "move" },
            Hint { key: "spc", action: "find" },
        ],
        pages: 2,
    },
    Screen {
        name: "Search",
        hints: &[Hint { key: "ent", action: "open" }, Hint { key: "esc", action: "back" }],
        pages: 0,
    },
    Screen {
        name: "An app",
        hints: &[
            Hint { key: "ent", action: "act" },
            Hint { key: "f/x", action: "state" },
            Hint { key: "fn+h", action: "help" },
        ],
        pages: 0,
    },
];

#[derive(Default)]
pub struct KeyHints {
    shown: usize,
}

impl Demo for KeyHints {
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
        match ui::direction(key) {
            Some(Direction::Left) => self.shown = (self.shown + SCREENS.len() - 1) % SCREENS.len(),
            Some(Direction::Right) => self.shown = (self.shown + 1) % SCREENS.len(),
            _ => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let screen = &SCREENS[self.shown];
        canvas.title_bar("key hints");
        canvas.text(
            ui::LEFT,
            30,
            &format!("{}  {} of {}", screen.name, self.shown + 1, SCREENS.len()),
            theme.highlight,
        );
        ui::paragraph(
            canvas,
            52,
            "Z/C compares screens. Each bar is a hint bar with its own keys. Esc goes back.",
            theme.name,
        );
        canvas.text(ui::LEFT, 138, "live demo: hint bar  v", theme.highlight);
        canvas.hint_bar(screen.hints, screen.pages, 0);
    }
}
