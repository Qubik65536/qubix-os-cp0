//! Key hints: the keys of a screen and what they do, at the bottom.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Hint, Key, Role, Space, TabsState, Ui};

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
    /// The page dots: how many, and which is lit.
    pages: Option<(u32, u32)>,
}

/// The hint bars of three screens, to compare.
const SCREENS: [Screen; 3] = [
    Screen {
        name: "Home",
        hints: &[
            Hint { key: "ent", action: "open" },
            Hint { key: "fxzc", action: "move" },
            Hint { key: "spc", action: "find" },
        ],
        pages: Some((2, 0)),
    },
    Screen {
        name: "Search",
        hints: &[Hint { key: "ent", action: "open" }, Hint { key: "esc", action: "back" }],
        pages: None,
    },
    Screen {
        name: "An app",
        hints: &[
            Hint { key: "ent", action: "act" },
            Hint { key: "f/x", action: "state" },
            Hint { key: "fn+h", action: "help" },
        ],
        pages: None,
    },
];

#[derive(Default)]
pub struct KeyHints {
    shown: TabsState,
}

impl Demo for KeyHints {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        self.shown.handle_key(key, SCREENS.len());
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let screen = &SCREENS[self.shown.selected as usize];
        ui.hints(screen.hints);
        if let Some((count, current)) = screen.pages {
            ui.pages(count, current);
        }
        ui.add([
            ui.column().padding(Space::Small).gap(Space::Medium).children([
                ui.textf(format_args!("{}  {} of {}", screen.name, self.shown.selected + 1, SCREENS.len()))
                    .color(Role::Highlight),
                ui.text("Z/C compares screens. Each bar is a hint bar with its own keys. Esc goes back.")
                    .wrap()
                    .color(Role::Name),
            ]),
            ui.spacer(),
            ui.text("live demo: hint bar  v").color(Role::Highlight).padding(Space::Small),
        ]);
    }
}
