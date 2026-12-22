//! List: the full Search screen. Type to filter, move with Fn and the arrows, open with Enter.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use crate::ui;
use qubix::{
    key, EmptyStateOptions, Field, FieldOutcome, Hint, Key, ListEvent, ListOptions, ListState, Role, Space, Ui,
};

pub static INFO: Info = Info {
    name: "List",
    category: Category::Widgets,
    kind: Kind::Component,
    api: &["ui.list", "ListState", "ui.input", "TextField"],
    terms: &["drawListItem", "drawTextField", "search", "filter"],
    use_case: "Narrow down a long list by typing, as in Search.",
    keys: "Type to filter; letters type, so Fn+F/X move. Enter opens.",
    result: "Names that start with the text come first. The fifth match scrolls into view.",
};

const NAMES: [&str; 10] =
    ["Settings", "Files", "Terminal", "Network", "SSH", "Keyboard", "GPS", "Messages", "Listener", "NFC"];

/// The names that contain the query. Names that start with it come first.
fn matches<'a>(query: &str, buffer: &'a mut [&'static str; NAMES.len()]) -> &'a [&'static str] {
    let mut count = 0;
    for at_start in [true, false] {
        for name in NAMES {
            let Some(at) = ui::find_ignore_case(name, query) else { continue };
            if (at == 0) != at_start {
                continue;
            }
            buffer[count] = name;
            count += 1;
        }
    }
    &buffer[..count]
}

pub struct List {
    query: Field,
    /// Four rows show. Letters type, so only the arrows move.
    list: ListState,
    opened: Option<&'static str>,
}

impl Default for List {
    fn default() -> Self {
        List {
            query: Field::new(24, false).expect("a free text field"),
            list: ListState { rows: 4, typing: true, ..ListState::new() },
            opened: None,
        }
    }
}

impl Demo for List {
    /// The field gets every key first, releases too, as in the catalogue's search. The keys it
    /// leaves move through what it found.
    fn handle_key(&mut self, key: &Key) -> Reply {
        if self.opened.is_some() {
            if key.down && !key.repeat && key.is(key::ESC) {
                self.opened = None;
            }
            return Reply::Stay;
        }
        match self.query.key(*key) {
            FieldOutcome::Changed => {
                self.list.selected = 0;
                return Reply::Stay;
            }
            FieldOutcome::Used => return Reply::Stay,
            FieldOutcome::Ignored => {}
        }
        let mut buffer = [""; NAMES.len()];
        let found = matches(self.query.text(), &mut buffer);
        match self.list.handle_key(key, found.len()) {
            Some(ListEvent::Confirm(index)) => self.opened = Some(found[index]),
            Some(ListEvent::Cancel) => return Reply::Leave,
            Some(ListEvent::Select(_)) | None => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        if let Some(name) = self.opened {
            ui.title(name);
            ui.hint("Esc", "Back");
            ui.add(
                ui.text("This is a placeholder. Esc returns with the query and the selection kept.")
                    .wrap()
                    .color(Role::Name)
                    .padding(Space::Medium),
            );
            return;
        }
        let mut buffer = [""; NAMES.len()];
        let found = matches(self.query.text(), &mut buffer);
        ui.title("Find");
        ui.hints(&[
            Hint { key: "Ent", action: "Open" },
            Hint { key: "Fn+F/X", action: "Move" },
            Hint { key: "Esc", action: "Back" },
        ]);
        ui.add([
            ui.input(&self.query, "~$"),
            if !found.is_empty() {
                ui.list(&self.list, found, ListOptions::default())
            } else {
                ui.empty_state("No app has this in its name.", EmptyStateOptions::default())
            },
        ]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A press and its release, as the keyboard sends them.
    fn tap(list: &mut List, key: Key) -> Reply {
        let reply = list.handle_key(&key);
        list.handle_key(&Key { down: false, ..key });
        reply
    }

    fn type_text(list: &mut List, text: &str) {
        for letter in text.chars() {
            tap(list, Key::typed(letter));
        }
    }

    fn match_count(list: &List) -> usize {
        matches(list.query.text(), &mut [""; NAMES.len()]).len()
    }

    // The stand-ins have no Pinyin, so the language switches of the Zig test are left out.
    #[test]
    fn the_field_takes_spaces_and_backspace_the_arrows_move_and_no_match_comes_back() {
        let mut list = List::default();
        let everything = match_count(&list);
        type_text(&mut list, "s");
        tap(&mut list, Key::named(key::SPACE));
        assert_eq!(list.query.text(), "s ");
        tap(&mut list, Key::named(key::BACKSPACE));
        tap(&mut list, Key::named(key::BACKSPACE));
        assert_eq!(match_count(&list), everything);
        // Letters type, and the arrows move.
        tap(&mut list, Key::named(key::DOWN));
        assert_eq!(list.list.selected, 1);
        type_text(&mut list, "qqq");
        assert_eq!(match_count(&list), 0);
        assert_eq!(list.list.selected, 0);
        for _ in 0..3 {
            tap(&mut list, Key::named(key::BACKSPACE));
        }
        assert_eq!(match_count(&list), everything);
        assert_eq!(tap(&mut list, Key::named(key::ESC)), Reply::Leave);
    }
}
