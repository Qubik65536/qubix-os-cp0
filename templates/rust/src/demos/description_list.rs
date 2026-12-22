//! Description list: labels and values aligned, with long values shortened.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{DescriptionListOptions, Hint, Key, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Description List",
    category: Category::Data,
    kind: Kind::Component,
    api: &["ui.descriptionList"],
    terms: &["properties", "details", "key value", "info"],
    use_case: "Show the named properties of one thing, such as a track.",
    keys: "F/X selects a property.",
    result: "Long values end in ... and the labels stay aligned.",
};

const LABELS: [&str; 3] = ["Title", "Album", "Length"];

states!(State: Normal, LongValue, Disabled);

pub struct DescriptionList {
    control: Control<State>,
    property: TabsState,
}

impl Default for DescriptionList {
    fn default() -> Self {
        DescriptionList { control: Control::default(), property: TabsState { vertical: true, ..TabsState::new() } }
    }
}

impl DescriptionList {
    fn values(&self) -> [&'static str; LABELS.len()] {
        let long = self.control.state() == State::LongValue;
        [if long { "A Very Long Title That Does Not Fit on This Line" } else { "Night Train" }, "Platforms", "3:18"]
    }
}

impl Demo for DescriptionList {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::row_step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.property.handle_key(key, LABELS.len());
        // The result line shows the start of a value that the list shortens.
        let value = self.values()[self.property.selected as usize];
        self.control.result = if value.len() > 24 { &value[..24] } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let shown = self.values();
        self.control.view(
            ui,
            &[Hint { key: "F/X", action: "Select" }],
            ui.description_list(
                &LABELS,
                &shown,
                DescriptionListOptions {
                    selected: if self.control.disabled() { None } else { Some(self.property.selected as usize) },
                },
            )
            .fill_width(),
        );
    }
}
