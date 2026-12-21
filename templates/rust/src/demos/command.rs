//! Command: find an action by typing part of its name.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, EmptyStateOptions, Field, Hint, Key, Space, TabsState, Ui, SCREEN_GAP};

pub static INFO: Info = Info {
    name: "Command",
    category: Category::Navigation,
    kind: Kind::Recipe,
    api: &["TextField", "ui.input", "ui.menu", "ui.emptyState"],
    terms: &["command palette", "quick action", "run"],
    use_case: "Reach any action by name, without menus.",
    keys: "Z/C moves, Enter runs.",
    result: "With no match, a hint says how to widen the search.",
};

const COMMANDS: [&str; 3] = ["Open Editor", "Open Files", "Open Terminal"];

fn search(text: &str) -> Field {
    let mut field = Field::new(24, false).expect("a free text field");
    field.set_text(text);
    field
}

states!(State: Normal, NoMatches, Disabled);

pub struct Command {
    control: Control<State>,
    /// What was typed, in each state. The demo shows a search; the letters stay free.
    query: Field,
    nothing: Field,
    focus: TabsState,
}

impl Default for Command {
    fn default() -> Self {
        Command { control: Control::default(), query: search("open"), nothing: search("xyz"), focus: TabsState::new() }
    }
}

impl Demo for Command {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !control::acts(key) || self.control.refused() {
            return Reply::Stay;
        }
        if self.control.state() == State::NoMatches {
            self.control.result = "Nothing to run".into();
            return Reply::Stay;
        }
        self.focus.handle_key(key, COMMANDS.len());
        let command = COMMANDS[self.focus.selected as usize];
        self.control.result = if key.is(key::ENTER) { format!("Ran {command}").into() } else { "".into() };
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let empty = self.control.state() == State::NoMatches;
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "move" }, Hint { key: "ent", action: "run" }],
            ui.column().fill_width().gap(Space::Px(SCREEN_GAP)).disabled(self.control.disabled()).children([
                ui.input(if empty { &self.nothing } else { &self.query }, ">"),
                if empty {
                    ui.empty_state(
                        "No command matches xyz.",
                        EmptyStateOptions { detail: "Backspace widens the search." },
                    )
                } else {
                    ui.menu(&self.focus, &COMMANDS)
                },
            ]),
        );
    }
}
