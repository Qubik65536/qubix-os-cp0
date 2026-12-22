//! Notification: a brief banner over what you are doing, without taking the focus.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Hint, Key, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Notification",
    category: Category::Feedback,
    kind: Kind::Component,
    api: &["ui.notification", "ui.menu"],
    terms: &["banner", "toast", "incoming", "notice"],
    use_case: "Something arrived, such as a message, while you do something else.",
    keys: "F/X still moves the list. Enter dismisses.",
    result: "The focus stays. Long text is cut.",
};

const CHATS: [&str; 3] = ["Chat with Ana", "Chat with Ben", "Chat with Cai"];

states!(State: Normal, LongText, Disabled);

pub struct Notification {
    control: Control<State>,
    focus: TabsState,
    shown: bool,
}

impl Default for Notification {
    fn default() -> Self {
        Notification {
            control: Control::default(),
            focus: TabsState { selected: 1, vertical: true, ..TabsState::new() },
            shown: true,
        }
    }
}

impl Demo for Notification {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.shown = true;
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !control::acts_on_rows(key) || self.control.refused() {
            return Reply::Stay;
        }
        // The list keeps its focus while the banner shows.
        self.focus.handle_key(key, CHATS.len());
        if key.is(key::ENTER) {
            self.shown = !self.shown;
            self.control.result = if self.shown { "" } else { "Dismissed" }.into();
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        // The kit shortens a message that is too long for the banner.
        if self.shown {
            let long = self.control.state() == State::LongText;
            ui.notification(if long { "Ben: are you coming to the party tonight?" } else { "Ben: on my way" });
        }
        // The banner takes the top of the content, so the states go to the bottom.
        self.control.view_states_below(
            ui,
            &[Hint { key: "F/X", action: "Move" }, Hint { key: "Ent", action: "Dismiss" }],
            ui.menu(&self.focus, &CHATS).fill_width().disabled(self.control.disabled()),
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_list_still_moves_with_f_and_x_while_the_notice_shows() {
        let mut notification = Notification::default();
        assert!(notification.shown);
        notification.handle_key(&Key::typed('x'));
        assert_eq!(notification.focus.selected, 2);
        assert!(notification.shown);
    }
}
