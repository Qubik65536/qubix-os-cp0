//! Brickfall: pieces fall into a well, and full lines go. This file has the keys, the choices and the sounds.
//!
//! The rules are in rules.rs, the pieces in piece.rs and the drawing in scene.rs. The pages around the game are those that the
//! games share, in ../arcade.

mod piece;
mod rules;
mod scene;

use std::fmt::Write;

use arcade::{Button, Choice, Game, Note, Pad, Picture, Shell, Sound, Store, Wave, STEP_MS};
use qubix::{Canvas, Hint, Rect, Theme};

use rules::{Event, Held, Order, Rules};

/// How long a message such as Combo 3 stays.
const MESSAGE_MS: u32 = 1100;

const TURN: [Note; 1] = [Note::new(Wave::Triangle, 620.0, 700.0, 25, 0.25)];
const KEEP: [Note; 1] = [Note::new(Wave::Triangle, 420.0, 560.0, 60, 0.35)];
const LOCK: [Note; 1] = [Note::new(Wave::Noise, 900.0, 400.0, 45, 0.35)];
const CLEAR: [Note; 2] =
    [Note::new(Wave::Triangle, 660.0, 660.0, 60, 0.5), Note::new(Wave::Triangle, 880.0, 880.0, 110, 0.5)];
const FOUR: [Note; 4] = [
    Note::new(Wave::Triangle, 659.0, 659.0, 60, 0.6),
    Note::new(Wave::Triangle, 784.0, 784.0, 60, 0.6),
    Note::new(Wave::Triangle, 988.0, 988.0, 60, 0.6),
    Note::new(Wave::Triangle, 1319.0, 1319.0, 180, 0.6),
];
const LEVEL: [Note; 2] =
    [Note::new(Wave::Triangle, 523.0, 523.0, 90, 0.5), Note::new(Wave::Triangle, 784.0, 784.0, 180, 0.5)];
const OVER: [Note; 3] = [
    Note::new(Wave::Triangle, 440.0, 415.0, 150, 0.5),
    Note::new(Wave::Triangle, 349.0, 330.0, 150, 0.5),
    Note::new(Wave::Triangle, 262.0, 247.0, 340, 0.5),
];

/// The levels to start at: the name, the level, and where the best score stands, as a higher level gives more points.
const STARTS: [(&str, u32, &str); 3] =
    [("Level 1", 1, "best-1"), ("Level 5", 5, "best-5"), ("Level 10", 10, "best-10")];

fn notes(event: Event) -> &'static [Note] {
    match event {
        Event::Turned => &TURN,
        Event::Kept => &KEEP,
        Event::Locked => &LOCK,
        Event::Cleared(4, _) => &FOUR,
        Event::Cleared(..) => &CLEAR,
        Event::Level => &LEVEL,
        Event::Over => &OVER,
    }
}

/// What a key asks for when it goes down.
fn order(button: Button, letter: Option<char>) -> Option<Order> {
    Some(match button {
        // F is a direction in the other games. W and the upper arrow still turn.
        Button::Up if letter == Some('f') => Order::Drop,
        Button::Left => Order::Left,
        Button::Right => Order::Right,
        // The keys lie side by side, as the ways to turn do.
        Button::Letter('k') => Order::TurnLeft,
        Button::Letter('l') | Button::Up => Order::TurnRight,
        Button::Letter('e') => Order::Hold,
        Button::Space => Order::Drop,
        _ => return None,
    })
}

struct Brickfall {
    start: usize,
    rules: Rules,
    message: String,
    message_ms: u32,
}

impl Brickfall {
    fn say(&mut self, event: Event) {
        self.message_ms = MESSAGE_MS;
        self.message.clear();
        // Writing to a string never fails.
        let _ = match event {
            Event::Cleared(_, combo) if combo > 0 => write!(self.message, "Combo {combo}"),
            Event::Cleared(4, _) => write!(self.message, "Four Lines"),
            Event::Level => write!(self.message, "Level {}", self.rules.level),
            _ => return,
        };
    }
}

impl Game for Brickfall {
    const TITLE: &'static str = "Brickfall";
    const FILE: &'static str = "brickfall.conf";
    const ABOUT: &'static str = "What Brickfall keeps: the first level, the sound and the best scores.";
    const AIM: [&'static str; 2] = ["Fill whole lines, and they go.", "Four at once are worth the most."];
    const CHOICES: usize = 1;
    const ENDS: &'static [&'static str] = &["The well is full."];

    fn load(store: &Store) -> Brickfall {
        let start = STARTS.iter().position(|(_, level, _)| *level == store.number("level")).unwrap_or(0);
        Brickfall { start, rules: Rules::new(1, 1), message: String::with_capacity(16), message_ms: 0 }
    }

    fn choice(&self, _row: usize) -> Choice {
        let about = ["The pieces fall slowly at first.", "They fall twice as fast.", "They fall five times as fast."];
        Choice { name: "Start", value: STARTS[self.start].0, about: about[self.start] }
    }

    fn change(&mut self, _row: usize, by: i32, store: &mut Store) {
        self.start = (self.start as i32 + by).rem_euclid(STARTS.len() as i32) as usize;
        store.set("level", STARTS[self.start].1);
    }

    fn best_key(&self) -> &'static str {
        STARTS[self.start].2
    }

    fn hints(&self) -> &'static [Hint<'static>] {
        &[
            Hint { key: "Z/C", action: "Move" },
            Hint { key: "K/L", action: "Turn" },
            Hint { key: "F", action: "Drop" },
            Hint { key: "P", action: "Pause" },
        ]
    }

    fn keys(&self) -> &'static [(&'static str, &'static str)] {
        &[
            ("Z/C", "Move. Hold to run. A and D too."),
            ("X", "Hold to fall faster. S too."),
            ("K/L", "Turn left or right. W: right."),
            ("F", "Hard drop at once. Space too."),
            ("E", "Hold a piece for later."),
        ]
    }

    fn start(&mut self, seed: u64, _store: &Store) {
        self.rules = Rules::new(seed, STARTS[self.start].1);
        self.message_ms = 0;
    }

    fn step(&mut self, pad: &mut Pad, sound: &Sound) {
        self.message_ms = self.message_ms.saturating_sub(STEP_MS);
        while let Some((button, letter)) = pad.take_with_letter() {
            if let Some(order) = order(button, letter) {
                self.rules.obey(order);
            }
        }
        self.rules.step(Held {
            left: pad.is_down(Button::Left),
            right: pad.is_down(Button::Right),
            soft: pad.is_down(Button::Down),
        });
        while let Some(event) = self.rules.events.take_first() {
            sound.play(notes(event));
            if matches!(event, Event::Cleared(4, _) | Event::Cleared(_, 1..) | Event::Level) {
                self.say(event);
            }
        }
    }

    fn let_go(&mut self) {
        self.rules.let_go();
    }

    fn end(&self) -> Option<&'static str> {
        self.rules.is_over.then_some(Self::ENDS[0])
    }

    fn score(&self) -> u32 {
        self.rules.score
    }

    fn write_title(&self, text: &mut String) {
        let _ = write!(text, "Brickfall {}", self.rules.score);
    }

    fn write_result(&self, text: &mut String) {
        let _ = write!(text, "Level {}, Lines {}", self.rules.level, self.rules.lines.min(99_999));
    }

    fn draw(&self, picture: &mut Picture, theme: &Theme) {
        scene::draw(picture, &self.rules, theme);
    }

    fn write(&self, canvas: &mut Canvas, theme: &Theme, best: u32, text: &mut String) {
        let message = (self.message_ms > 0).then_some(self.message.as_str());
        scene::write(canvas, &self.rules, best, message, theme, text);
    }

    fn draw_sample(&self, picture: &mut Picture, area: Rect, theme: &Theme) {
        scene::draw_sample(picture, area, theme);
    }
}

type App = Shell<Brickfall>;

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::*;
    use arcade::testing;
    use qubix::{key, Key};

    #[test]
    fn it_stands_what_every_game_has_to_stand() {
        testing::exercise::<Brickfall>();
    }

    #[test]
    fn the_keys_do_what_the_hints_say_and_f_drops() {
        let ordered = |key: Key| {
            let mut pad = Pad::default();
            pad.handle(&key);
            let (button, letter) = pad.take_with_letter().unwrap();
            order(button, letter)
        };
        for (letter, wanted) in
            [('z', Order::Left), ('a', Order::Left), ('c', Order::Right), ('D', Order::Right), ('k', Order::TurnLeft)]
        {
            assert_eq!(ordered(Key::typed(letter)), Some(wanted));
        }
        for right in [Key::typed('l'), Key::typed('w'), Key::named(key::UP)] {
            assert_eq!(ordered(right), Some(Order::TurnRight));
        }
        for drop in [Key::typed('f'), Key::typed('F'), Key::named(key::SPACE)] {
            assert_eq!(ordered(drop), Some(Order::Drop));
        }
        assert_eq!(ordered(Key::typed('e')), Some(Order::Hold));
        // Enter is right above Space, so a slip there must do nothing.
        assert_eq!(ordered(Key::named(key::ENTER)), None);
    }
}
