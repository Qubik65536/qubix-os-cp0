//! Sheet: details that slide over a list, leaving a strip of it visible.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Hint, Key, ListOptions, ListState, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Sheet",
    category: Category::Views,
    kind: Kind::Component,
    api: &["ui.sheet", "ui.list"],
    terms: &["bottom sheet", "details", "drawer", "panel"],
    use_case: "Show details of one item, such as a track, without leaving the list.",
    keys: "Enter opens or closes; Esc closes.",
    result: "A strip of the list always stays visible above it.",
};

const TRACKS: [&str; 3] = ["Night Train", "Harbour Lights", "Slow River"];
/// The details are those of the first track, which stays selected.
const FIRST_TRACK: ListState = ListState::new();

states!(State: Normal, Expanded, Disabled);

#[derive(Default)]
pub struct Sheet {
    control: Control<State>,
    open: bool,
}

impl Demo for Sheet {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            if !self.open {
                return Reply::Leave;
            }
            self.open = false;
            self.control.result = "Closed".into();
            return Reply::Stay;
        }
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        self.open = !self.open;
        self.control.result = if self.open { "Details Open" } else { "Closed" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let options = ListOptions { disabled: self.control.disabled(), ..ListOptions::default() };
        let list = ui.list(&FIRST_TRACK, &TRACKS, options).fill_width();
        let action = if self.open { "Close" } else { "Details" };
        self.control.view(ui, &[Hint { key: "Ent", action }], list);
        // Expanded shows more, so it covers more of the list.
        if self.open {
            let expanded = self.control.state() == State::Expanded;
            ui.sheet(
                list,
                ui.column()
                    .gap(Space::Medium)
                    .child(ui.text("Night Train  3:18  FLAC"))
                    .child(expanded.then(|| ui.text("Album: Platforms, 2024").color(Role::Text))),
            );
        }
    }
}
