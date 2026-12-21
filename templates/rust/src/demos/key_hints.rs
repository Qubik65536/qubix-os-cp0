//! Key hints: the keys of a screen and what they do, at the bottom, and the help that lists them all.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, open_help, Hint, Key, Role, Space, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Key hints",
    category: Category::Widgets,
    kind: Kind::Component,
    api: &["ui.hints", "ui.help", "help.open", "drawHintBar", "Hint"],
    terms: &["hint bar"],
    use_case: "The keys a screen answers to, so nobody has to remember them.",
    keys: "Z/C compares Home, Search and an app. Enter opens their help.",
    result: "Short key names in badges, actions beside them, page dots at the right. The help lists all.",
};

struct Screen {
    name: &'static str,
    hints: &'static [Hint<'static>],
    /// The keys without a hint, which only the help lists.
    others: &'static [Hint<'static>],
    /// The page dots: how many, and which is lit.
    pages: Option<(u32, u32)>,
}

/// The keys of three screens, to compare.
const SCREENS: [Screen; 3] = [
    Screen {
        name: "Home",
        hints: &[
            Hint { key: "ent", action: "open" },
            Hint { key: "fxzc", action: "move" },
            Hint { key: "spc", action: "find" },
        ],
        others: &[Hint { key: "1-6", action: "open a tile" }, Hint { key: "d", action: "quick controls" }],
        pages: Some((2, 0)),
    },
    Screen {
        name: "Search",
        hints: &[Hint { key: "ent", action: "open" }, Hint { key: "esc", action: "back" }],
        others: &[Hint { key: "ctrl+spc", action: "input language" }],
        pages: None,
    },
    Screen {
        name: "An app",
        hints: &[
            Hint { key: "ent", action: "act" },
            Hint { key: "f/x", action: "state" },
            Hint { key: "fn+h", action: "help" },
        ],
        others: &[Hint { key: "ctrl+s", action: "save" }, Hint { key: "ctrl+z", action: "undo" }],
        pages: None,
    },
];

#[derive(Default)]
pub struct KeyHints {
    shown: TabsState,
}

impl Demo for KeyHints {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.down && !key.repeat && key.is(key::ENTER) {
            open_help();
        }
        self.shown.handle_key(key, SCREENS.len());
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let screen = &SCREENS[self.shown.selected as usize];
        ui.hints(screen.hints);
        ui.help(screen.others);
        if let Some((count, current)) = screen.pages {
            ui.pages(count, current);
        }
        ui.add([
            ui.column().padding(Space::Small).gap(Space::Medium).children([
                ui.textf(format_args!("{}  {} of {}", screen.name, self.shown.selected + 1, SCREENS.len()))
                    .color(Role::Highlight),
                ui.text("Z/C compares screens. Each bar is a hint bar with its own keys. Enter opens the screen's help, as Fn+H does in an app.")
                    .wrap()
                    .color(Role::Name),
            ]),
            ui.spacer(),
            ui.text("live demo: hint bar  v").color(Role::Highlight).padding(Space::Small),
        ]);
    }
}
