//! Search: an inventory you narrow by typing, with counts and an empty state.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use crate::ui::find_ignore_case;
use qubix::{EmptyStateOptions, Field, FieldOutcome, Hint, Key, ListEvent, ListItem, ListOptions, ListState, Ui};

pub static INFO: Info = Info {
    name: "Search",
    category: Category::Recipes,
    kind: Kind::Recipe,
    api: &["TextField", "ui.input", "ui.list", "ListState", "ui.emptyState"],
    terms: &["filter", "inventory", "stock", "find"],
    use_case: "Find a part in stock with text entry, a list and an empty state.",
    keys: "Type m3, then lora, then zz. Fn+F/X moves through matches.",
    result: "Counts stay aligned on the right. No match says so in plain words.",
};

const ITEMS: [(&str, u32); 6] =
    [("M3 Screw", 120), ("M3 Nut", 80), ("M3 Washer", 64), ("LoRa Antenna", 2), ("USB-C Cable", 3), ("SD Card", 5)];

fn matches(query: &str) -> Vec<(&'static str, u32)> {
    ITEMS.into_iter().filter(|(name, _)| find_ignore_case(name, query).is_some()).collect()
}

pub struct Search {
    query: Field,
    /// Four rows show. Letters type, so only the arrows move.
    list: ListState,
}

impl Default for Search {
    fn default() -> Self {
        Search {
            query: Field::new(20, false).expect("a free text field"),
            list: ListState { rows: 4, typing: true, ..ListState::new() },
        }
    }
}

impl Demo for Search {
    /// The field gets every key first, releases too, as in the catalogue's search. A new query
    /// starts at the first match, and the keys the field leaves move through the matches.
    fn handle_key(&mut self, key: &Key) -> Reply {
        match self.query.key(*key) {
            FieldOutcome::Changed => {
                self.list.selected = 0;
                return Reply::Stay;
            }
            FieldOutcome::Used => return Reply::Stay,
            FieldOutcome::Ignored => {}
        }
        let found = matches(self.query.text());
        if self.list.handle_key(key, found.len()) == Some(ListEvent::Cancel) {
            return Reply::Leave;
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.title("Stock");
        ui.hints(&[
            Hint { key: "Fn+F/X", action: "Move" },
            Hint { key: "Bksp", action: "Delete" },
            Hint { key: "Esc", action: "Back" },
        ]);
        let found = matches(self.query.text());
        // Counts sit at the right end of each row.
        let counts: Vec<_> = found.iter().map(|(_, count)| ui.print(format_args!("{count}"))).collect();
        let rows: Vec<_> = found
            .iter()
            .zip(&counts)
            .map(|((name, _), count)| ListItem { label: name, value: Some(count.as_str()), ..ListItem::default() })
            .collect();
        ui.add([
            ui.input(&self.query, "~$"),
            if !rows.is_empty() {
                ui.list(&self.list, &rows, ListOptions::default())
            } else {
                ui.empty_state("Nothing in stock has that name.", EmptyStateOptions::default())
            },
        ]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use qubix::key;

    /// A press and its release, as the keyboard sends them.
    fn tap(search: &mut Search, key: Key) -> Reply {
        let reply = search.handle_key(&key);
        search.handle_key(&Key { down: false, ..key });
        reply
    }

    fn type_text(search: &mut Search, text: &str) {
        for letter in text.chars() {
            tap(search, Key::typed(letter));
        }
    }

    fn match_count(search: &Search) -> usize {
        matches(search.query.text()).len()
    }

    // The stand-ins have no Pinyin, so the language switches of the Zig test are left out.
    #[test]
    fn the_field_takes_spaces_and_backspace_the_arrows_move_and_no_match_comes_back() {
        let mut search = Search::default();
        let everything = match_count(&search);
        type_text(&mut search, "s");
        tap(&mut search, Key::named(key::SPACE));
        assert_eq!(search.query.text(), "s ");
        tap(&mut search, Key::named(key::BACKSPACE));
        tap(&mut search, Key::named(key::BACKSPACE));
        assert_eq!(match_count(&search), everything);
        // Letters type, and the arrows move.
        tap(&mut search, Key::named(key::DOWN));
        assert_eq!(search.list.selected, 1);
        type_text(&mut search, "qqq");
        assert_eq!(match_count(&search), 0);
        assert_eq!(search.list.selected, 0);
        for _ in 0..3 {
            tap(&mut search, Key::named(key::BACKSPACE));
        }
        assert_eq!(match_count(&search), everything);
        assert_eq!(tap(&mut search, Key::named(key::ESC)), Reply::Leave);
    }
}
