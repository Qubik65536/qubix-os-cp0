//! Description list: labels and values aligned, with long values shortened.

use crate::control::{self, Control, States};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{DescriptionListOptions, Hint, Key, TabsState, Ui};

static INFO: Info = Info {
    name: "Description list",
    category: Category::Data,
    file: "description_list",
    terms: &["properties", "details", "key value", "info"],
    use_case: "Named properties of one thing, such as a track.",
    keys: "Z/C selects a property. F/X: Normal, Long value and Disabled.",
    result: "Long values end in ... and the labels stay aligned.",
};

const LABELS: [&str; 3] = ["Title", "Album", "Length"];

#[derive(Clone, Copy, PartialEq, Eq)]
enum State {
    Normal,
    LongValue,
    Disabled,
}

impl States for State {
    const ALL: &'static [Self] = &[State::Normal, State::LongValue, State::Disabled];
    const NAMES: &'static [&'static str] = &["Normal", "Long value", "Disabled"];
}

#[derive(Default)]
pub struct DescriptionList {
    control: Control<State>,
    property: TabsState,
}

impl DescriptionList {
    fn values(&self) -> [&'static str; LABELS.len()] {
        let long = self.control.state() == State::LongValue;
        [if long { "A very long title that does not fit on this line" } else { "Night train" }, "Platforms", "3:18"]
    }
}

impl Demo for DescriptionList {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.property.handle_key(key, LABELS.len());
        // The result line shows the start of a value that the list shortens.
        let value = self.values()[self.property.selected as usize];
        self.control.result = if value.len() > 24 { &value[..24] } else { "" };
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let shown = self.values();
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "select" }],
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
