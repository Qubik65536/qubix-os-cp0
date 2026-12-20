//! Empty state: what a list says when nothing is in it, and how to get out of it.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, EmptyStateOptions, Field, Hint, Key, ListOptions, ListState, Ui};
use crate::ui;

static INFO: Info = Info {
    name: "Empty state",
    category: Category::Widgets,
    file: "empty_state",
    terms: &["empty", "no results", "nothing found"],
    use_case: "A list with nothing to show still explains itself and offers the way back.",
    keys: "Backspace clears the filter and the list returns. Type to empty it again.",
    result: "The message replaces the rows. The text field keeps what you typed.",
};

const NAMES: [&str; 4] = ["settings", "files", "terminal", "network"];
/// The first match is always the selected one here.
const FIRST_MATCH: ListState = ListState::new();

fn filter<'a>(query: &str, buffer: &'a mut [&'static str; NAMES.len()]) -> &'a [&'static str] {
    let mut count = 0;
    for name in NAMES {
        if ui::find_ignore_case(name, query).is_none() {
            continue;
        }
        buffer[count] = name;
        count += 1;
    }
    &buffer[..count]
}

fn starting_query() -> Field {
    let mut field = Field::new(24, false).expect("a free text field");
    field.set_text("zz");
    field
}

pub struct EmptyState {
    query: Field,
}

impl Default for EmptyState {
    fn default() -> Self {
        EmptyState { query: starting_query() }
    }
}

impl Demo for EmptyState {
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
        // As in the other templates, the field takes letters, even with Alt, and Backspace.
        let plain = Key { alt: false, ..*key };
        if (key.is(key::CHARACTER) && !key.ctrl) || key.is(key::BACKSPACE) {
            self.query.key(plain);
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let mut buffer = [""; NAMES.len()];
        let found = filter(self.query.text(), &mut buffer);
        ui.title("find");
        ui.hints(&[Hint { key: "bksp", action: "clear" }, Hint { key: "esc", action: "back" }]);
        ui.add([
            ui.input(&self.query, "~$"),
            if !found.is_empty() {
                ui.list(&FIRST_MATCH, found, ListOptions::default())
            } else {
                ui.empty_state(
                    "no app has this in its name",
                    EmptyStateOptions { detail: "Say what is missing and how to fix it: Backspace clears the filter." },
                )
            },
        ]);
    }
}
