//! Menu: the actions for one item. F/X moves, Enter picks.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Align, Hint, Key, Role, Space, TabsState, Ui, COMPACT_HEIGHT};

pub static INFO: Info = Info {
    name: "Menu",
    category: Category::Navigation,
    kind: Kind::Component,
    api: &["ui.menu", "TabsState"],
    terms: &["actions", "context menu", "app menu"],
    use_case: "Show the actions for one item, such as a file.",
    keys: "F/X moves, Enter picks.",
    result: "The action applies to the item named beside the menu.",
};

const LONG: [&str; 3] = ["Open File", "Edit Label", "Move File"];
const SHORT: [&str; 3] = ["View", "Edit", "Move"];

states!(State: Normal, Compact, Disabled);

pub struct Menu {
    control: Control<State>,
    focus: TabsState,
}

impl Default for Menu {
    fn default() -> Self {
        Menu { control: Control::default(), focus: TabsState { vertical: true, ..TabsState::new() } }
    }
}

impl Menu {
    fn actions(&self) -> [&'static str; 3] {
        if self.control.state() == State::Compact {
            SHORT
        } else {
            LONG
        }
    }
}

impl Demo for Menu {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !control::acts_on_rows(key) || self.control.refused() {
            return Reply::Stay;
        }
        self.focus.handle_key(key, LONG.len());
        let picked = self.actions()[self.focus.selected as usize];
        self.control.result = if key.is(key::ENTER) { format!("Picked {picked}").into() } else { "".into() };
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        self.control.view(
            ui,
            &[Hint { key: "F/X", action: "Move" }, Hint { key: "Ent", action: "Pick" }],
            ui.row().fill_width().gap(Space::Large).alignment(Align::Start).children([
                // The item the actions apply to, level with the first of them.
                ui.row().height(COMPACT_HEIGHT).alignment(Align::Center).child(ui.text("notes.txt").color(Role::Name)),
                ui.menu(&self.focus, &self.actions()).grow().disabled(self.control.disabled()),
            ]),
        );
    }
}
