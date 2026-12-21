//! Clipboard: copies the selection. An empty selection copies nothing.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Align, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Clipboard",
    category: Category::Actions,
    kind: Kind::Simulation,
    api: &[],
    terms: &["copy", "paste", "selection"],
    use_case: "Copy what is selected, for pasting elsewhere.",
    keys: "Enter copies.",
    result: "With nothing selected, the clipboard keeps what it had.",
};

const SAMPLE: &str = "Hello Qubix";

states!(State: Normal, NoText, Disabled);

#[derive(Default)]
pub struct Clipboard {
    control: Control<State>,
    copied: bool,
}

impl Demo for Clipboard {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        if self.control.state() == State::NoText {
            self.control.result = "Nothing selected: nothing copied".into();
            return Reply::Stay;
        }
        self.copied = true;
        self.control.result = format!("Copied {} characters", SAMPLE.len()).into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        // The sample is the selection, unless the state has none. It keeps its height either way.
        let selection = ui.text(SAMPLE).padding_y(Space::Tiny);
        if self.control.state() != State::NoText {
            selection.background(Role::Main).color(Role::TextOnMain);
        }
        let clipboard = if self.copied { SAMPLE } else { "empty" };
        self.control.view(
            ui,
            &[Hint { key: "ent", action: "copy" }],
            ui.column().gap(Space::Medium).disabled(self.control.disabled()).children([
                ui.row().alignment(Align::Center).children([ui.text("Say "), selection, ui.text(" to your friends")]),
                ui.textf(format_args!("clipboard: {clipboard}")).color(Role::Name),
            ]),
        );
    }
}
