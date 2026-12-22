//! Accordion: a section that opens for details and closes to a summary.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, AccordionOptions, DescriptionListOptions, Hint, Key, Ui};

pub static INFO: Info = Info {
    name: "Accordion",
    category: Category::Navigation,
    kind: Kind::Component,
    api: &["ui.accordion", "ui.descriptionList"],
    terms: &["expand", "collapse", "section", "show more"],
    use_case: "Show details that most people skip, such as extra audio settings.",
    keys: "Enter opens or closes it.",
    result: "Closed, a summary line still shows the values.",
};

states!(State: Normal, Details, Disabled);

#[derive(Default)]
pub struct Accordion {
    control: Control<State>,
    open: bool,
}

impl Demo for Accordion {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.open = self.control.state() == State::Details;
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        self.open = !self.open;
        self.control.result = if self.open { "Expanded" } else { "Collapsed" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let disabled = self.control.disabled();
        // Closed, a summary line still shows the values.
        let body = if self.open {
            ui.description_list(&["Volume", "Key Sounds"], &["70%", "On"], DescriptionListOptions::default())
        } else {
            ui.text("Volume 70%, Key Sounds On")
        };
        let options = AccordionOptions { selected: !disabled, disabled };
        self.control.view(
            ui,
            &[Hint { key: "Ent", action: if self.open { "Collapse" } else { "Expand" } }],
            ui.accordion("Audio", self.open, body, options).fill_width(),
        );
    }
}
