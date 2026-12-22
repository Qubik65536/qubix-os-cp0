//! Skeleton: grey bars in the shape of the content, while it loads.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Element, EmptyStateOptions, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Skeleton",
    category: Category::Feedback,
    kind: Kind::Component,
    api: &["ui.skeleton", "ui.emptyState"],
    terms: &["loading", "placeholder", "shimmer", "empty"],
    use_case: "Show rows that are on their way, such as a folder being read.",
    keys: "Enter loads or unloads.",
    result: "Rows keep their places when content arrives. Empty says so.",
};

/// The files, and how long the bars guess their names are, in characters, so that they look
/// like names.
const FILES: [(&str, usize); 3] = [("notes.txt", 15), ("photo.jpg", 12), ("track.mp3", 10)];
const SIZE: &str = "2 KB";

states!(State: Normal, NoResults, Disabled);

#[derive(Default)]
pub struct Skeleton {
    control: Control<State>,
    loaded: bool,
}

impl Skeleton {
    /// The same rows loading and loaded, so nothing jumps when the content arrives.
    fn rows<'frame>(&self, ui: &Ui<'frame>) -> Element<'frame> {
        let column = ui.column().fill_width().gap(Space::Medium);
        for (name, guess) in FILES {
            column.child(ui.row().children([
                if self.loaded { ui.text(name).color(Role::Name) } else { ui.skeleton(guess) },
                ui.spacer(),
                if self.loaded { ui.text(SIZE) } else { ui.skeleton(SIZE.len()) },
            ]));
        }
        column
    }
}

impl Demo for Skeleton {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.loaded = false;
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        self.loaded = !self.loaded;
        self.control.result = if self.loaded { "Loaded" } else { "Loading" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let empty = self.loaded && self.control.state() == State::NoResults;
        let content =
            if empty { ui.empty_state("This folder is empty.", EmptyStateOptions::default()) } else { self.rows(ui) };
        self.control.view(ui, &[Hint { key: "Ent", action: "Load" }], content.disabled(self.control.disabled()));
    }
}
