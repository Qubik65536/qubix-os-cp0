//! Split view: two panes side by side, with a divider you can move.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Hint, Key, Role, SplitOptions, Ui};

pub static INFO: Info = Info {
    name: "Split View",
    category: Category::Views,
    kind: Kind::Component,
    api: &["ui.splitView"],
    terms: &["panes", "divider", "preview", "columns"],
    use_case: "Show two things side by side, such as files and a preview.",
    keys: "Z/C moves the divider.",
    result: "Neither pane gets smaller than three tenths.",
};

/// The left pane's share, in tenths. Neither pane gets less than three.
const SMALLEST: i32 = 3;
const LARGEST: i32 = 10 - SMALLEST;

states!(State: Normal, Stacked, Disabled);

pub struct SplitView {
    control: Control<State>,
    share: i32,
}

impl Default for SplitView {
    fn default() -> Self {
        SplitView { control: Control::default(), share: 5 }
    }
}

impl Demo for SplitView {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.share = control::adjust(self.share, 1, SMALLEST, LARGEST, key);
        let reached = self.share == SMALLEST || self.share == LARGEST;
        self.control.result = if reached { "Smallest Pane Reached" } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let options = SplitOptions {
            share: (self.share * 10) as u8,
            stacked: self.control.state() == State::Stacked,
            disabled: self.control.disabled(),
        };
        let panes = ui.split_view(ui.text("Files").color(Role::Name), ui.text("Preview").color(Role::Name), options);
        self.control.view(ui, &[Hint { key: "Z/C", action: "Resize" }], panes);
    }
}
