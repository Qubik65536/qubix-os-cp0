//! Badge: a small count on something, such as unread messages.

use crate::control::{self, Control, States};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{icon, BadgeOptions, Corner, Hint, Key, Space, Ui};

static INFO: Info = Info {
    name: "Badge",
    category: Category::Feedback,
    file: "badge",
    terms: &["count", "unread", "dot"],
    use_case: "A count that waits for you, such as unread messages.",
    keys: "Z/C changes the count. F/X: Normal, Compact and Disabled.",
    result: "Above 99 it shows 99+. At zero it disappears.",
};

#[derive(Clone, Copy, PartialEq, Eq)]
enum State {
    Normal,
    Compact,
    Disabled,
}

impl States for State {
    const ALL: &'static [Self] = &[State::Normal, State::Compact, State::Disabled];
    const NAMES: &'static [&'static str] = &["Normal", "Compact", "Disabled"];
}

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
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let step = control::step(key);
        if step == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.count = (i32::from(self.count) + step).clamp(0, 120) as u8;
        self.control.result = if self.count > 99 { "Shown as 99+" } else { "" };
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "-/+" }],
            ui.tile(icon::MESSAGES, "messages", false).child(
                ui.badge(
                    self.count.into(),
                    BadgeOptions { dot: self.control.state() == State::Compact, disabled: self.control.disabled() },
                )
                .at(Corner::TopRight, Space::Small, Space::Small),
            ),
        );
    }
}
