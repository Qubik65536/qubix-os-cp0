//! Message: a conversation of bubbles, one selected at a time.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Align, Element, Hint, Justify, Key, Role, Space, TabsState, Ui, COMPACT_HEIGHT};

pub static INFO: Info = Info {
    name: "Message",
    category: Category::Feedback,
    kind: Kind::Recipe,
    api: &["TabsState"],
    terms: &["chat", "bubble", "conversation", "lora"],
    use_case: "Show a conversation, as in LoRa Messages.",
    keys: "F/X selects a message.",
    result: "Yours sit on the right. The selection shows in context.",
};

/// The conversation: whether each line is yours, and its text.
const LINES: [(bool, &str); 3] = [(false, "Are you at the park?"), (true, "Yes, by the lake"), (false, "Coming now")];

/// A message: yours on the right in the main colour, the others on the left.
fn bubble<'frame>(ui: &Ui<'frame>, text: &str, mine: bool, selected: bool) -> Element<'frame> {
    let bubble = ui
        .row()
        .height(COMPACT_HEIGHT)
        .alignment(Align::Center)
        .padding_x(Space::Medium)
        .background(if mine { Role::Main } else { Role::Tile })
        .color(if mine { Role::TextOnMain } else { Role::Name })
        .child(ui.text(text));
    if selected {
        bubble.border(Role::Highlight);
    }
    ui.row().justify(if mine { Justify::End } else { Justify::Start }).child(bubble)
}

states!(State: Normal, Attachment, Disabled);

pub struct Message {
    control: Control<State>,
    selected: TabsState,
}

impl Default for Message {
    fn default() -> Self {
        Message { control: Control::default(), selected: TabsState { selected: 1, vertical: true, ..TabsState::new() } }
    }
}

impl Demo for Message {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::row_step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.selected.handle_key(key, LINES.len());
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let conversation = ui.column().fill_width().gap(Space::Small).disabled(self.control.disabled());
        for (index, (mine, text)) in LINES.into_iter().enumerate() {
            let attachment = self.control.state() == State::Attachment && index == 1;
            let text = if attachment { "[photo.jpg 12 KB]" } else { text };
            conversation.child(bubble(ui, text, mine, index == self.selected.selected as usize));
        }
        self.control.view(ui, &[Hint { key: "F/X", action: "Select" }], conversation);
    }
}
