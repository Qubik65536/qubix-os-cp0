//! Overclock: the player is the scheduler of a machine with two cores. This file has the keys, the choices and the sounds.
//!
//! The rules are in rules.rs, the tasks and the policies in task.rs, and the drawing in scene.rs. The pages around the game are
//! those that the games share, in ../arcade.

mod rules;
mod scene;
mod task;

use std::fmt::Write;

use arcade::{Button, Choice, Game, Note, Pad, Picture, Repeat, Shell, Sound, Store, Wave, STEP_MS};
use qubix::{Canvas, Hint, Rect, Theme};

use rules::{Clock, Event, Rules};

/// How long a message such as Cold Cache stays.
const MESSAGE_MS: u32 = 1400;
/// A held key goes through the queue after a moment.
const CHOOSE_WAIT: u32 = 260;
const CHOOSE_EVERY: u32 = 110;

const DISPATCH: [Note; 1] = [Note::new(Wave::Triangle, 620.0, 820.0, 45, 0.35)];
const COLD: [Note; 2] =
    [Note::new(Wave::Triangle, 520.0, 520.0, 45, 0.35), Note::new(Wave::Triangle, 390.0, 390.0, 70, 0.35)];
const NOTHING: [Note; 1] = [Note::new(Wave::Square, 180.0, 180.0, 50, 0.12)];
const DONE: [Note; 2] =
    [Note::new(Wave::Triangle, 784.0, 784.0, 45, 0.4), Note::new(Wave::Triangle, 1047.0, 1047.0, 80, 0.4)];
const LOST: [Note; 2] =
    [Note::new(Wave::Square, 330.0, 330.0, 90, 0.25), Note::new(Wave::Square, 220.0, 220.0, 160, 0.25)];
const REAP: [Note; 1] = [Note::new(Wave::Noise, 2400.0, 900.0, 70, 0.4)];
const CLOCK: [Note; 1] = [Note::new(Wave::Triangle, 440.0, 660.0, 80, 0.35)];
const HOT: [Note; 3] = [
    Note::new(Wave::Square, 880.0, 880.0, 80, 0.2),
    Note::new(Wave::Square, 660.0, 660.0, 80, 0.2),
    Note::new(Wave::Square, 440.0, 440.0, 200, 0.2),
];
const WAVE: [Note; 2] =
    [Note::new(Wave::Triangle, 523.0, 523.0, 90, 0.5), Note::new(Wave::Triangle, 784.0, 784.0, 180, 0.5)];
const OVER: [Note; 3] = [
    Note::new(Wave::Triangle, 440.0, 415.0, 150, 0.5),
    Note::new(Wave::Triangle, 349.0, 330.0, 150, 0.5),
    Note::new(Wave::Triangle, 262.0, 247.0, 340, 0.5),
];

/// The waves to start at: the name, the wave, and where the best score stands.
const STARTS: [(&str, u32, &str); 3] = [("Wave 1", 1, "best-1"), ("Wave 4", 4, "best-4"), ("Wave 8", 8, "best-8")];

fn notes(event: Event) -> &'static [Note] {
    match event {
        Event::Dispatched => &DISPATCH,
        Event::Cold => &COLD,
        Event::Nothing => &NOTHING,
        Event::Done => &DONE,
        Event::Missed | Event::Starved | Event::Refused | Event::Hung => &LOST,
        Event::Reaped => &REAP,
        Event::Clock(_) | Event::Policy(_) => &CLOCK,
        Event::TooHot => &HOT,
        Event::Wave(_) => &WAVE,
        Event::Over => &OVER,
    }
}

struct Overclock {
    start: usize,
    rules: Rules,
    choosing: Repeat,
    message: String,
    message_ms: u32,
}

impl Overclock {
    fn say(&mut self, event: Event) {
        let words = match event {
            Event::Cold => "Cold Cache",
            Event::Missed => "Deadline Missed",
            Event::Starved => "A Task Starved",
            Event::Refused => "No Free PID",
            Event::Hung => "A Task Hangs",
            Event::TooHot => "Too Hot",
            Event::Policy(policy) => policy.about(),
            Event::Wave(_) => "",
            _ => return,
        };
        self.message_ms = MESSAGE_MS;
        self.message.clear();
        self.message.push_str(words);
        if let Event::Wave(wave) = event {
            // Writing to a string never fails.
            let _ = write!(self.message, "Load Wave {wave}");
        }
    }

    fn obey(&mut self, button: Button) {
        match button {
            Button::Up | Button::Down => {
                self.choosing.restart();
                self.rules.choose(if button == Button::Up { -1 } else { 1 });
            }
            // The left key fills the core on the left, and the right key the one on the right.
            Button::Left => self.rules.dispatch(0),
            Button::Right => self.rules.dispatch(1),
            Button::Space => self.rules.change_clock(Clock::Fast),
            Button::Letter('k') => self.rules.change_clock(Clock::Cool),
            Button::Letter('l') => self.rules.change_policy(),
            Button::Enter => self.rules.reap(),
            _ => {}
        }
    }
}

impl Game for Overclock {
    const TITLE: &'static str = "Overclock";
    const FILE: &'static str = "overclock.conf";
    const ABOUT: &'static str = "What Overclock keeps: the first wave, the sound and the best scores.";
    const AIM: [&'static str; 2] = ["Give every task a core in time.", "The SLA must not fall to zero."];
    const CHOICES: usize = 1;
    const ENDS: &'static [&'static str] = &["The SLA is broken."];

    fn load(store: &Store) -> Overclock {
        let start = STARTS.iter().position(|(_, wave, _)| *wave == store.number("wave")).unwrap_or(0);
        Overclock {
            start,
            rules: Rules::new(1, 1),
            choosing: Repeat::new(CHOOSE_WAIT, CHOOSE_EVERY),
            message: String::with_capacity(24),
            message_ms: 0,
        }
    }

    fn choice(&self, _row: usize) -> Choice {
        let about =
            ["The tasks come slowly at first.", "More tasks, and some of them hang.", "A machine under heavy load."];
        Choice { name: "Start", value: STARTS[self.start].0, about: about[self.start] }
    }

    fn change(&mut self, _row: usize, by: i32, store: &mut Store) {
        self.start = (self.start as i32 + by).rem_euclid(STARTS.len() as i32) as usize;
        store.set("wave", STARTS[self.start].1);
    }

    fn best_key(&self) -> &'static str {
        STARTS[self.start].2
    }

    fn hints(&self) -> &'static [Hint<'static>] {
        &[
            Hint { key: "Z/C", action: "Core" },
            Hint { key: "Spc", action: "Fast" },
            Hint { key: "Ent", action: "Reap" },
            Hint { key: "P", action: "Pause" },
        ]
    }

    fn keys(&self) -> &'static [(&'static str, &'static str)] {
        &[
            ("F/X", "Choose a task. W and S too."),
            ("Z/C", "Send it to core C0 or C1."),
            ("Spc", "Fast clock. K: slow and cool."),
            ("L", "Change the order of the queue."),
            ("Ent", "Reap a zombie or a hung task."),
        ]
    }

    fn start(&mut self, seed: u64, _store: &Store) {
        self.rules = Rules::new(seed, STARTS[self.start].1);
        self.choosing.restart();
        self.message_ms = 0;
    }

    fn step(&mut self, pad: &mut Pad, sound: &Sound) {
        self.message_ms = self.message_ms.saturating_sub(STEP_MS);
        while let Some(button) = pad.take() {
            self.obey(button);
        }
        let direction = pad.axis(Button::Up, Button::Down);
        for _ in 0..self.choosing.step(direction != 0, STEP_MS) {
            self.rules.choose(direction);
        }
        self.rules.step();
        while let Some(event) = self.rules.events.take_first() {
            sound.play(notes(event));
            self.say(event);
        }
    }

    fn end(&self) -> Option<&'static str> {
        self.rules.is_over.then_some(Self::ENDS[0])
    }

    fn score(&self) -> u32 {
        self.rules.score
    }

    fn write_title(&self, text: &mut String) {
        let _ = write!(text, "Overclock {}", self.rules.score);
    }

    fn write_result(&self, text: &mut String) {
        let _ = write!(text, "Wave {}, Tasks {}", self.rules.wave, self.rules.done);
    }

    fn draw(&self, picture: &mut Picture, theme: &Theme) {
        scene::draw(picture, &self.rules, theme);
    }

    fn write(&self, canvas: &mut Canvas, theme: &Theme, _best: u32, text: &mut String) {
        let message = (self.message_ms > 0).then_some(self.message.as_str());
        scene::write(canvas, &self.rules, message, theme, text);
    }

    fn draw_sample(&self, picture: &mut Picture, area: Rect, theme: &Theme) {
        scene::draw_sample(picture, area, theme);
    }
}

type App = Shell<Overclock>;

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::*;
    use arcade::testing;

    #[test]
    fn it_stands_what_every_game_has_to_stand() {
        testing::exercise::<Overclock>();
    }

    #[test]
    fn the_left_key_fills_the_left_core_and_the_right_key_the_right_one() {
        for (button, core) in [(Button::Left, 0), (Button::Right, 1)] {
            let mut game = Overclock::load(&Store::at(None, ""));
            game.obey(button);
            assert!(game.rules.cores[core].task.is_some() && game.rules.cores[1 - core].task.is_none());
        }
    }

    #[test]
    fn a_new_game_forgets_the_message_and_the_clock_of_the_last_one() {
        let store = Store::at(None, "");
        let mut game = Overclock::load(&store);
        game.obey(Button::Space);
        game.say(Event::TooHot);
        assert!(game.message_ms > 0 && game.rules.clock == Clock::Fast);
        game.start(5, &store);
        assert!(game.message_ms == 0 && game.rules.clock == Clock::Normal && game.rules.score == 0);
    }
}
