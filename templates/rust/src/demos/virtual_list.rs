//! Virtual list: a thousand rows, of which only those in view are made, with listWindow.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Font, Hint, Key, ListOptions, ListState, Ui};

pub static INFO: Info = Info {
    name: "Virtual list",
    category: Category::Data,
    kind: Kind::Component,
    api: &["ui.listWindow", "ListState", "ListState.moveBy"],
    terms: &["long list", "lazy", "thousand rows", "performance"],
    use_case: "A long list, made only where shown.",
    keys: "F/X move a row, Z/C a page. Enter jumps to the end.",
    result: "Four rows are made at any place. The bar shows where.",
};

const TOTAL: usize = 1000;
/// The rows in view, as compact rows under the states and above the result.
const ROWS: usize = 4;

states!(State: Normal, Jump100, Disabled);

pub struct VirtualList {
    control: Control<State>,
    list: ListState,
}

impl Default for VirtualList {
    fn default() -> Self {
        VirtualList { control: Control::default(), list: ListState { rows: ROWS as u32, ..ListState::new() } }
    }
}

impl Demo for VirtualList {
    guide_picks_states!();

    /// F/X move a row and Z/C a page, or 100 rows in Jump 100; Enter jumps to the other end.
    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let page = if self.control.state() == State::Jump100 { 100 } else { ROWS as i32 };
        let steps = control::row_step(key) + control::step(key) * page;
        if (steps == 0 && !key.is(key::ENTER)) || self.control.refused() {
            return Reply::Stay;
        }
        self.list.selected = if key.is(key::ENTER) {
            if self.list.selected as usize == TOTAL - 1 {
                0
            } else {
                TOTAL as u32 - 1
            }
        } else {
            // As ListState.moveBy moves it: by the steps, and no further than the ends.
            (self.list.selected as i32 + steps).clamp(0, TOTAL as i32 - 1) as u32
        };
        self.list.clamp(TOTAL);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        // Only the rows in view are made; the others never exist.
        let first = self.list.first(TOTAL);
        let printed: Vec<_> =
            (first..first + ROWS).map(|index| ui.print(format_args!("event {:04}", index + 1))).collect();
        let labels: Vec<&str> = printed.iter().map(|label| label.as_str()).collect();
        let options = ListOptions {
            compact: true,
            scroll_bar: true,
            disabled: self.control.disabled(),
            ..ListOptions::default()
        };
        self.control.view(
            ui,
            &[
                Hint { key: "f/x", action: "row" },
                Hint { key: "z/c", action: "page" },
                Hint { key: "ent", action: "end" },
            ],
            ui.column().fill_width().children([
                ui.list_window(&self.list, &labels, TOTAL, options),
                ui.textf(format_args!("rows {} to {} of {}", first + 1, first + ROWS, TOTAL)).font(Font::Small),
            ]),
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn enter_jumps_to_row_1000_a_page_back_shows_the_four_before_it() {
        let mut list = VirtualList::default();
        list.handle_key(&Key::named(key::ENTER));
        assert_eq!(list.list.selected as usize, TOTAL - 1);
        assert_eq!(list.list.first(TOTAL), TOTAL - ROWS);
        list.handle_key(&Key::typed('z'));
        assert_eq!(list.list.selected as usize, TOTAL - 1 - ROWS);
        assert_eq!(list.list.first(TOTAL), TOTAL - 1 - ROWS - (ROWS - 1));
        list.handle_key(&Key::typed('f'));
        assert_eq!(list.list.selected as usize, TOTAL - 2 - ROWS);
    }
}
