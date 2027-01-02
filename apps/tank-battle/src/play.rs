//! One player against the waves: the game, the pause and the end.

use arcade::{pause, PauseMenu, Wish};
use qubix::{key, Canvas, Context, Hint, Key};

use crate::battle::{Mode, Order, Setup, STEPS_PER_SECOND};
use crate::menu::Menu;
use crate::screen::{Next, Screen};
use crate::shared::Shared;
use crate::ui;
use crate::view::{Pace, View, FRAME};

/// After the end the field is seen for so many steps before the card comes.
const LAST_LOOK: u32 = 36;
/// From this step after the end Enter starts the next game.
const TAKES_ENTER: u32 = LAST_LOOK + ui::CARD_PAUSE_MS * STEPS_PER_SECOND / 1000;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum State {
    Running,
    Paused,
    /// The steps since the end, and whether the score is the best one.
    Over {
        steps: u32,
        is_best: bool,
    },
}

pub struct Play {
    view: View,
    pace: Pace,
    state: State,
    menu: PauseMenu,
}

impl Play {
    pub fn new(map: u8, seed: u32) -> Play {
        let view = View::new(Setup { mode: Mode::Waves, map, seed }, 0);
        Play { view, pace: Pace::default(), state: State::Running, menu: PauseMenu::default() }
    }

    fn map(&self) -> u8 {
        self.view.battle().setup().map
    }

    fn pause(&mut self) {
        self.view.release();
        self.menu = PauseMenu::default();
        self.state = State::Paused;
    }

    fn press_in_pause(&mut self, key: &Key, shared: &mut Shared) -> Next {
        match self.menu.press(key) {
            None => {}
            Some(Wish::GoOn) => self.state = State::Running,
            Some(Wish::Restart) => {
                shared.keep_score(self.map(), self.view.score());
                self.restart();
            }
            Some(Wish::Guide) => return Next::Guide,
            Some(Wish::Quit) => return self.leave(shared),
        }
        Next::Stay
    }

    fn restart(&mut self) {
        // The next game follows from the last one, so it needs no clock.
        *self = Play::new(self.map(), self.view.battle().checksum());
    }

    /// Back to the menu. The points count also when the game wasn't over.
    fn leave(&mut self, shared: &mut Shared) -> Next {
        shared.keep_score(self.map(), self.view.score());
        Next::Open(Screen::Menu(Menu::new(0)))
    }

    fn is_card_open(&self) -> bool {
        match self.state {
            State::Running => false,
            State::Paused => true,
            State::Over { steps, .. } => steps >= LAST_LOOK,
        }
    }

    pub fn handle_key(&mut self, key: &Key, shared: &mut Shared) -> Next {
        // A paused tank forgets its keys, so it needs their releases only while it drives.
        if self.state == State::Running && self.view.handle_key(key) {
            return Next::Stay;
        }
        if !key.down || key.repeat || key.ctrl || key.alt {
            return Next::Stay;
        }
        match key.character().map(|character| character.to_ascii_lowercase()) {
            Some('m') => {
                shared.toggle_sound();
                if self.state == State::Running {
                    self.view.say(shared.sound_label());
                }
                return Next::Stay;
            }
            _ if self.state == State::Paused => return self.press_in_pause(key, shared),
            Some('p') if self.state == State::Running => self.pause(),
            _ => {}
        }
        match (self.state, key.named) {
            (State::Running, key::ESC) => self.pause(),
            (State::Over { .. }, key::ESC) => return self.leave(shared),
            (State::Over { steps, .. }, key::ENTER) if steps >= TAKES_ENTER => self.restart(),
            _ => {}
        }
        Next::Stay
    }

    pub fn tick_interval(&self) -> Option<u32> {
        let is_still = match self.state {
            State::Running => false,
            State::Paused => true,
            State::Over { steps, .. } => steps >= TAKES_ENTER && self.view.is_quiet(),
        };
        (!is_still).then_some(FRAME)
    }

    pub fn tick(&mut self, elapsed_ms: u32, shared: &mut Shared) -> Next {
        if self.state == State::Paused {
            return Next::Stay;
        }
        for _ in 0..self.pace.steps(elapsed_ms) {
            match &mut self.state {
                State::Over { steps, .. } => {
                    *steps = steps.saturating_add(1);
                    self.view.settle();
                }
                _ => {
                    let order = self.view.take_order();
                    self.view.step([order, Order::default()], &shared.sound);
                    if self.view.battle().outcome().is_some() {
                        let is_best = shared.keep_score(self.map(), self.view.score());
                        self.view.release();
                        self.state = State::Over { steps: 0, is_best };
                    }
                }
            }
        }
        Next::Stay
    }

    /// The game leaves the front, or a card covers it.
    pub fn rest(&mut self) {
        if self.state == State::Running {
            self.pause();
        }
    }

    pub fn render(&mut self, canvas: &mut Canvas, context: &Context, shared: &Shared) {
        let theme = context.theme();
        let is_card_open = self.is_card_open();
        self.view.render(canvas, context, !is_card_open);
        let battle = self.view.battle();
        match self.state {
            State::Over { is_best, .. } if is_card_open => {
                let reason = if battle.base() == 0 { "The Base Fell" } else { "No Tanks Left" };
                let mut lines = vec![
                    (reason.to_string(), theme.highlight),
                    (format!("Wave {}", battle.wave()), theme.text),
                    (format!("Score {}", self.view.score()), theme.name),
                ];
                match shared.best(self.map()) {
                    _ if is_best => lines.push(("New Best".to_string(), theme.highlight)),
                    0 => {}
                    best => lines.push((format!("Best {best}"), theme.text)),
                }
                if shared.is_unsaved {
                    lines.push(("Not Saved".to_string(), theme.highlight));
                }
                ui::card(canvas, theme, &lines);
                let hints = [Hint { key: "Ent", action: "Play Again" }, Hint { key: "Esc", action: "Menu" }];
                canvas.hint_bar(&hints, 0, 0);
            }
            State::Paused => {
                let chosen = format!("Wave {}, {}", battle.wave(), shared.sound_label());
                let score = self.view.score().to_string();
                let lines = [(chosen.as_str(), "", theme.text), ("Score", score.as_str(), theme.name)];
                self.menu.draw(canvas, theme, shared.is_unsaved, &lines);
                canvas.hint_bar(&pause::HINTS, 0, 0);
            }
            _ => {
                let hints = [
                    Hint { key: "FXZC", action: "Drive" },
                    Hint { key: "Spc/Ent", action: "Fire" },
                    Hint { key: "P", action: "Pause" },
                ];
                canvas.hint_bar(&hints, 0, 0);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Play, State, LAST_LOOK};
    use crate::battle::Outcome;
    use crate::draw::palette::tests::themes;
    use crate::screen::{Next, Screen};
    use crate::shared::tests::quiet;
    use crate::view::FRAME;
    use qubix::{key, Canvas, Key};

    /// Nobody drives, so the base falls or the tanks run out.
    fn lose(play: &mut Play, shared: &mut crate::shared::Shared) {
        for _ in 0..100_000 {
            if play.state != State::Running {
                break;
            }
            play.tick(FRAME, shared);
        }
        assert_eq!(play.view.battle().outcome(), Some(Outcome::Lost));
    }

    #[test]
    fn the_end_shows_the_field_first_and_then_sleeps() {
        let mut shared = quiet();
        let mut play = Play::new(0, 5);
        lose(&mut play, &mut shared);
        assert!(!play.is_card_open() && play.tick_interval().is_some());
        play.handle_key(&Key::named(key::ENTER), &mut shared);
        assert_ne!(play.state, State::Running);
        // Someone who still fires with Enter sees the result.
        while !play.is_card_open() {
            play.tick(FRAME, &mut shared);
        }
        play.handle_key(&Key::named(key::ENTER), &mut shared);
        assert_ne!(play.state, State::Running);
        for _ in 0..3 * LAST_LOOK {
            play.tick(FRAME, &mut shared);
        }
        assert!(play.is_card_open() && play.tick_interval().is_none());
        for theme in &themes() {
            play.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme), &shared);
        }
        play.handle_key(&Key::named(key::ENTER), &mut shared);
        assert_eq!((play.state, play.view.battle().steps()), (State::Running, 0));
    }

    #[test]
    fn a_pause_stops_the_battle_and_the_ticks() {
        let mut shared = quiet();
        for stop in [Key::typed('p'), Key::typed('P'), Key::named(key::ESC)] {
            let mut play = Play::new(0, 5);
            play.handle_key(&Key::typed('c'), &mut shared);
            (0..10).for_each(|_| drop(play.tick(FRAME, &mut shared)));
            play.handle_key(&stop, &mut shared);
            let sum = play.view.battle().checksum();
            assert!(play.tick_interval().is_none());
            play.tick(500, &mut shared);
            play.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(&themes()[0]), &shared);
            assert_eq!(play.view.battle().checksum(), sum);
            // The key that was held before the pause doesn't drive after it.
            play.handle_key(&stop, &mut shared);
            assert_eq!(play.view.take_order().direction, None);
            assert!(play.tick_interval().is_some());
        }
    }

    #[test]
    fn leaving_a_game_keeps_its_score() {
        let mut shared = quiet();
        let mut play = Play::new(3, 5);
        while play.view.score() == 0 && play.view.battle().outcome().is_none() {
            let order = crate::battle::tests::simple_player(play.view.battle(), 0);
            play.view.step([order, Default::default()], &shared.sound);
        }
        let score = play.view.score();
        for key in [Key::named(key::ESC), Key::typed('f')] {
            play.handle_key(&key, &mut shared);
        }
        let next = play.handle_key(&Key::named(key::ENTER), &mut shared);
        assert!(matches!(next, Next::Open(Screen::Menu(_))));
        assert!(score > 0);
        assert_eq!((shared.best(3), shared.best(0)), (score, 0));
    }
}
