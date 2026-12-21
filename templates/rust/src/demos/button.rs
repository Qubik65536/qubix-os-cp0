//! Button: an action on Enter that takes a while, and a toggle that stays pressed.

use crate::control::{guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Align, ButtonOptions, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Button",
    category: Category::Actions,
    kind: Kind::Component,
    api: &["ui.button", "ui.spinner", "tickInterval"],
    terms: &["Toggle", "pressed", "busy", "action"],
    use_case: "An action, such as Save, or a toggle.",
    keys: "Enter saves; press it again while it saves.",
    result: "One save runs at a time, and the count says how many started.",
};

/// How long a save takes, in milliseconds, and how often the spinner moves meanwhile.
const SAVE_MS: u32 = 1500;
const TICK_MS: u32 = 100;

states!(State: Normal, Toggle, Disabled);

#[derive(Default)]
pub struct Button {
    control: Control<State>,
    /// Saves started since the demo opened: a second Enter during a save starts none.
    started: u32,
    /// Milliseconds into the save that runs, or None when none does.
    saving: Option<u32>,
    pinned: bool,
}

impl Demo for Button {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !key.is(key::ENTER) || self.control.refused() {
            return Reply::Stay;
        }
        if self.control.state() == State::Toggle {
            self.pinned = !self.pinned;
            self.control.result = if self.pinned { "Pinned" } else { "Unpinned" }.into();
        } else if self.saving.is_some() {
            self.control.result = "Busy: Enter ignored".into();
        } else {
            self.saving = Some(0);
            self.started += 1;
            self.control.result = format!("Save {} started", self.started).into();
        }
        Reply::Stay
    }

    /// Only a save that runs asks for time.
    fn tick_interval(&self) -> Option<u32> {
        self.saving.map(|_| TICK_MS)
    }

    fn tick(&mut self, elapsed_ms: u32) {
        let Some(so_far) = self.saving.map(|saving| saving.saturating_add(elapsed_ms)) else {
            return;
        };
        if so_far < SAVE_MS {
            self.saving = Some(so_far);
            return;
        }
        self.saving = None;
        self.control.result = format!("Saved: {} started", self.started).into();
    }

    fn view(&self, ui: &mut Ui) {
        if self.control.state() == State::Toggle {
            // Pressed shows in the label and the line under it, apart from the button's emphasis.
            let hints = [Hint { key: "ent", action: if self.pinned { "unpin" } else { "pin" } }];
            let label = if self.pinned { "Pinned" } else { "Pin track" };
            return self.control.view(
                ui,
                &hints,
                ui.column().gap(Space::Medium).alignment(Align::Center).children([
                    ui.button(label, ButtonOptions::default()),
                    ui.text(if self.pinned { "pressed" } else { "not pressed" }).color(Role::Name),
                ]),
            );
        }
        let saving = self.saving.is_some();
        let angle = self.saving.unwrap_or(0) as f32 / 1000.0 * 6.0;
        let hints: &[Hint] = if saving { &[] } else { &[Hint { key: "ent", action: "save" }] };
        let options = ButtonOptions { primary: true, disabled: saving || self.control.disabled() };
        self.control.view(
            ui,
            hints,
            ui.row()
                .gap(Space::Medium)
                .alignment(Align::Center)
                .child(ui.button(if saving { "Saving..." } else { "Save draft" }, options))
                .child(saving.then(|| ui.spinner(angle, true))),
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_save_takes_its_time_a_second_enter_starts_none_and_the_count_says_so() {
        let mut button = Button::default();
        let enter = Key::named(key::ENTER);
        button.handle_key(&enter);
        assert_eq!(button.tick_interval(), Some(TICK_MS));
        button.handle_key(&enter);
        assert_eq!(button.control.result, "Busy: Enter ignored");
        assert_eq!(button.started, 1);
        for _ in 0..SAVE_MS / TICK_MS {
            button.tick(TICK_MS);
        }
        assert_eq!(button.tick_interval(), None);
        assert_eq!(button.control.result, "Saved: 1 started");
        button.handle_key(&enter);
        assert_eq!(button.started, 2);
    }
}
