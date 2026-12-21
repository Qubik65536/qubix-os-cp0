//! Tabs: several documents in one place. Ctrl+Tab moves to the next.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Hint, Key, Role, Space, TabsEvent, TabsOptions, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Tabs",
    category: Category::Navigation,
    kind: Kind::Component,
    api: &["ui.tabs", "TabsState", "TabsState.next"],
    terms: &["documents", "ctrl+tab", "pages"],
    use_case: "Several documents or views in one place, as in Editor.",
    keys: "Ctrl+Tab or Z/C switches.",
    result: "An asterisk marks a modified document.",
};

const DOCUMENTS: [&str; 3] = ["main", "notes", "log"];

states!(State: Normal, Modified, Disabled);

#[derive(Default)]
pub struct Tabs {
    control: Control<State>,
    documents: TabsState,
}

impl Demo for Tabs {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.documents.disabled = self.control.disabled();
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let next = key.is(key::TAB) && key.ctrl;
        let moved =
            if next { self.documents.next(DOCUMENTS.len()) } else { self.documents.handle_key(key, DOCUMENTS.len()) };
        if moved == Some(TabsEvent::Disabled) {
            self.control.refused();
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        // An asterisk marks the modified document.
        let labels = ["main", if self.control.state() == State::Modified { "notes*" } else { "notes" }, "log"];
        self.control.view(
            ui,
            &[Hint { key: "ctrl+tab", action: "next" }, Hint { key: "z/c", action: "move" }],
            ui.column().fill_width().children([
                ui.tabs(&self.documents, &labels, TabsOptions::default()),
                ui.column()
                    .border(Role::Main)
                    .padding(Space::Large)
                    .child(ui.text(DOCUMENTS[self.documents.selected as usize])),
            ]),
        );
    }
}
