//! Counter: a number that Z and C change, and a question before Enter resets it.

use qubix::{
    Action, Binding, Bindings, Builder, Choice, Confirmation, Font, Key, Outcome, Page, Role, Screen, Space, Trigger,
};

#[derive(Clone, Copy, PartialEq)]
enum Command {
    Less,
    More,
    Reset,
    Back,
}

const KEYS: Bindings<Command, 4> = Bindings::new([
    Binding::repeatable(Command::Less, Trigger::Left, "-"),
    Binding::repeatable(Command::More, Trigger::Right, "+"),
    Binding::press(Command::Reset, Trigger::ENTER, "reset"),
    Binding::press(Command::Back, Trigger::ESC, "back"),
]);

pub struct Counter {
    pub value: u16,
    /// The reset question while it is open. It takes every key until it is answered.
    pub question: Option<Confirmation>,
}

impl Default for Counter {
    fn default() -> Self {
        Counter { value: 7, question: None }
    }
}

impl Page for Counter {
    fn handle_key(&mut self, key: &Key) -> Action {
        if let Some(question) = &mut self.question {
            match question.handle_key(key) {
                Outcome::Pending => return Action::Stay,
                Outcome::Confirmed => self.value = 0,
                Outcome::Cancelled => {}
            }
            // The Esc that closes the question can't also leave the counter.
            self.question = None;
            return Action::Stay;
        }
        match KEYS.match_key(key) {
            Some(Command::Less) => self.value = self.value.saturating_sub(1),
            Some(Command::More) => self.value = self.value.saturating_add(1),
            // Keep starts selected, so a second Enter keeps the count.
            Some(Command::Reset) => {
                self.question = Some(Confirmation::new("Reset the count to 0?", "Keep", "Reset", Choice::Cancel))
            }
            Some(Command::Back) => return Action::Back,
            None => {}
        }
        Action::Stay
    }

    fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
        let body = b
            .column()
            .children([
                b.text(b.format(format_args!("{}", self.value))).font(Font::Clock),
                b.text("count").color(Role::MUTED),
            ])
            .gap(Space::Medium)
            .center()
            .grow();
        Screen::new("counter", body)
            .hints(KEYS.group(Command::Less, Command::More, "count").hints())
            .modal(self.question.as_ref().map(|question| b.question(question)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use qubix::key;

    #[test]
    fn c_adds_one_and_z_takes_one_away() {
        let mut counter = Counter::default();
        counter.handle_key(&Key::typed('c'));
        assert_eq!(counter.value, 8);
        counter.handle_key(&Key::typed('z'));
        assert_eq!(counter.value, 7);
    }

    #[test]
    fn the_count_stays_between_0_and_65535() {
        let mut counter = Counter { value: 0, question: None };
        counter.handle_key(&Key::named(key::LEFT));
        assert_eq!(counter.value, 0);
        counter.handle_key(&Key::named(key::RIGHT));
        assert_eq!(counter.value, 1);
        counter.value = 65535;
        counter.handle_key(&Key::named(key::RIGHT));
        assert_eq!(counter.value, 65535);
    }

    #[test]
    fn enter_asks_first_and_keep_is_the_starting_answer() {
        let mut counter = Counter::default();
        counter.handle_key(&Key::named(key::ENTER));
        counter.handle_key(&Key::named(key::ENTER));
        assert!(counter.question.is_none());
        assert_eq!(counter.value, 7);
        counter.handle_key(&Key::named(key::ENTER));
        counter.handle_key(&Key::typed('c'));
        counter.handle_key(&Key::named(key::ENTER));
        assert_eq!(counter.value, 0);
    }

    #[test]
    fn esc_closes_the_question_then_goes_back() {
        let mut counter = Counter::default();
        counter.handle_key(&Key::named(key::ENTER));
        assert_eq!(counter.handle_key(&Key::named(key::ESC)), Action::Stay);
        assert_eq!(counter.handle_key(&Key::named(key::ESC)), Action::Back);
    }
}
