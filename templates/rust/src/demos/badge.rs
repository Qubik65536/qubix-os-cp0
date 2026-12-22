//! Badge: a small count on something, such as unread messages.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{icon, BadgeOptions, Corner, Hint, Key, Space, Ui};

pub static INFO: Info = Info {
    name: "Badge",
    category: Category::Feedback,
    kind: Kind::Component,
    api: &["ui.badge", "ui.tile"],
    terms: &["count", "unread", "dot"],
    use_case: "Show a count that waits for you, such as unread messages.",
    keys: "Z/C changes the count.",
    result: "Above 99 it shows 99+. At zero it disappears.",
};

states!(State: Normal, Compact, Disabled);

pub struct Badge {
    control: Control<State>,
    count: u8,
}

impl Default for Badge {
    fn default() -> Self {
        Badge { control: Control::default(), count: 98 }
    }
}

impl Demo for Badge {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let step = control::step(key);
        if step == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.count = (i32::from(self.count) + step).clamp(0, 120) as u8;
        self.control.result = if self.count > 99 { "It shows 99+." } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        self.control.view(
            ui,
            &[Hint { key: "Z/C", action: "-/+" }],
            ui.tile(icon::MESSAGES, "Messages", false).child(
                ui.badge(
                    self.count.into(),
                    BadgeOptions { dot: self.control.state() == State::Compact, disabled: self.control.disabled() },
                )
                .at(Corner::TopRight, Space::Small, Space::Small),
            ),
        );
    }
}
