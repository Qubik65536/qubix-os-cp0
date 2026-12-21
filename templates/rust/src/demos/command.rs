//! Command: find an action by typing part of its name, and run the one selected.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use crate::ui::{self, Direction};
use qubix::{key, EmptyStateOptions, Field, FieldOutcome, Hint, Key, Space, TabsState, Ui, SCREEN_GAP};

pub static INFO: Info = Info {
    name: "Command",
    category: Category::Navigation,
    kind: Kind::Recipe,
    api: &["TextField", "ui.input", "ui.menu", "ui.emptyState"],
    terms: &["command palette", "quick action", "run"],
    use_case: "Reach any action by its name.",
    keys: "Type to filter. Fn+F/X moves, Enter runs.",
    result: "Type xyz for none; Backspace brings matches back.",
};

const COMMANDS: [&str; 3] = ["Open Editor", "Open Files", "Open Terminal"];

/// The commands whose name contains the query, whatever the case of its letters.
fn matching(query: &str) -> Vec<&'static str> {
    COMMANDS.into_iter().filter(|command| ui::find_ignore_case(command, query).is_some()).collect()
}

states!(State: Normal, Disabled);

pub struct Command {
    control: Control<State>,
    /// Letters type here, so only the arrows move through the matches.
    query: Field,
    focus: TabsState,
}

impl Default for Command {
    fn default() -> Self {
        Command {
            control: Control::default(),
            query: Field::new(24, false).expect("a free text field"),
            focus: TabsState { vertical: true, ..TabsState::new() },
        }
    }
}

impl Demo for Command {
    guide_picks_states!();

    /// The field gets every key first, releases too, as Pinyin needs. A changed query starts
    /// again at the first match.
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !self.control.disabled() {
            match self.query.key(*key) {
                FieldOutcome::Changed => {
                    self.focus.selected = 0;
                    self.control.result = "".into();
                    return Reply::Stay;
                }
                FieldOutcome::Used => return Reply::Stay,
                FieldOutcome::Ignored => {}
            }
        }
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let to = ui::arrow(key);
        if (!key.is(key::ENTER) && to.is_none()) || self.control.refused() {
            return Reply::Stay;
        }
        let found = matching(self.query.text());
        if found.is_empty() {
            self.control.result = "Nothing to run".into();
            return Reply::Stay;
        }
        match to {
            Some(Direction::Up) => self.focus.selected = self.focus.selected.saturating_sub(1),
            Some(Direction::Down) => self.focus.selected = (self.focus.selected + 1).min(found.len() as u32 - 1),
            _ => {}
        }
        let command = found[self.focus.selected as usize];
        self.control.result = if key.is(key::ENTER) { format!("Ran {command}").into() } else { "".into() };
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let found = matching(self.query.text());
        let hints: &[Hint] = if found.is_empty() {
            &[]
        } else {
            &[Hint { key: "fn+f/x", action: "move" }, Hint { key: "ent", action: "run" }]
        };
        self.control.view(
            ui,
            hints,
            ui.column().fill_width().gap(Space::Px(SCREEN_GAP)).disabled(self.control.disabled()).children([
                ui.input(&self.query, ">"),
                if found.is_empty() {
                    ui.empty_state("No command matches.", EmptyStateOptions { detail: "Backspace widens the search." })
                } else {
                    ui.menu(&self.focus, &found)
                },
            ]),
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A press and its release, as the keyboard sends them.
    fn tap(command: &mut Command, key: Key) {
        command.handle_key(&key);
        command.handle_key(&Key { down: false, ..key });
    }

    fn type_text(command: &mut Command, text: &str) {
        for letter in text.chars() {
            tap(command, Key::typed(letter));
        }
    }

    #[test]
    fn typing_filters_backspace_brings_the_matches_back_and_enter_runs_only_the_selected_one() {
        let mut command = Command::default();
        type_text(&mut command, "fx");
        assert_eq!(command.query.text(), "fx");
        tap(&mut command, Key::named(key::ENTER));
        assert_eq!(command.control.result, "Nothing to run");
        tap(&mut command, Key::named(key::BACKSPACE));
        tap(&mut command, Key::named(key::BACKSPACE));
        type_text(&mut command, "open");
        tap(&mut command, Key::named(key::DOWN));
        tap(&mut command, Key::named(key::DOWN));
        tap(&mut command, Key::named(key::ENTER));
        assert_eq!(command.control.result, "Ran Open Terminal");
        // A new letter starts again at the first match.
        type_text(&mut command, " f");
        tap(&mut command, Key::named(key::ENTER));
        assert_eq!(command.control.result, "Ran Open Files");
    }
}
