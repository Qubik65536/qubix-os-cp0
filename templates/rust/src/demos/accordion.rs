//! Accordion: a section that opens for details and closes to a summary.

use crate::control::{states, Control};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, AccordionOptions, DescriptionListOptions, Hint, Key, Ui};

pub static INFO: Info = Info {
    name: "Accordion",
    category: Category::Navigation,
    terms: &["expand", "collapse", "section", "show more"],
    use_case: "Details that most people skip, such as extra audio settings.",
    keys: "Enter opens or closes. F/X: Normal, Details and Disabled.",
    result: "Closed, a summary line still shows the values.",
};

states!(State: Normal, Details, Disabled);

#[derive(Default)]
pub struct Accordion {
    control: Control<State>,
    open: bool,
}

impl Demo for Accordion {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            if self.control.changed {
                self.open = self.control.state() == State::Details;
            }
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
            ui.description_list(&["Volume", "Key sounds"], &["70%", "on"], DescriptionListOptions::default())
        } else {
            ui.text("Volume 70%, key sounds on")
        };
        let options = AccordionOptions { selected: !disabled, disabled };
        self.control.view(
            ui,
            &[Hint { key: "ent", action: "expand" }],
            ui.accordion("Audio", self.open, body, options).fill_width(),
        );
    }
}
