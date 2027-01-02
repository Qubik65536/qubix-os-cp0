//! Starwave: a formation of ships comes lower and lower, and some of them dive. This file has the keys, the choices and the
//! sounds.
//!
//! The rules are in rules.rs and shield.rs, and the drawing in scene.rs and art.rs. The pages around the game are those that
//! the games share, in ../arcade.

mod art;
mod rules;
mod scene;
mod shield;

use std::fmt::Write;

use arcade::{guide, Button, Choice, Game, Lesson, Note, Pad, Picture, Shell, Sound, Store, Wave, STEP_MS};
use qubix::{Canvas, Hint, Rect, Theme};

use rules::{Event, Gift, Input, Rules, HAVE_LANDED, NO_SHIP};

/// How long a message such as Wave 2 stays.
const MESSAGE_MS: u32 = 1300;

const SHOT: [Note; 1] = [Note::new(Wave::Triangle, 1250.0, 620.0, 55, 0.22)];
const HIT: [Note; 1] = [Note::new(Wave::Noise, 2600.0, 700.0, 80, 0.45)];
const ARMOUR: [Note; 1] = [Note::new(Wave::Square, 330.0, 300.0, 35, 0.15)];
const DIVE: [Note; 1] = [Note::new(Wave::Triangle, 900.0, 340.0, 360, 0.3)];
const SAUCER: [Note; 2] =
    [Note::new(Wave::Triangle, 740.0, 880.0, 110, 0.3), Note::new(Wave::Triangle, 880.0, 740.0, 110, 0.3)];
const SAUCER_HIT: [Note; 3] = [
    Note::new(Wave::Triangle, 784.0, 784.0, 60, 0.55),
    Note::new(Wave::Triangle, 988.0, 988.0, 60, 0.55),
    Note::new(Wave::Triangle, 1319.0, 1319.0, 130, 0.55),
];
const GIFT: [Note; 2] =
    [Note::new(Wave::Triangle, 660.0, 660.0, 70, 0.5), Note::new(Wave::Triangle, 990.0, 990.0, 130, 0.5)];
const SHIP_LOST: [Note; 2] =
    [Note::new(Wave::Noise, 1400.0, 300.0, 180, 0.8), Note::new(Wave::Noise, 420.0, 90.0, 420, 0.6)];
const NEXT_WAVE: [Note; 3] = [
    Note::new(Wave::Triangle, 523.0, 523.0, 90, 0.5),
    Note::new(Wave::Triangle, 659.0, 659.0, 90, 0.5),
    Note::new(Wave::Triangle, 784.0, 784.0, 200, 0.5),
];
const OVER: [Note; 3] = [
    Note::new(Wave::Triangle, 440.0, 415.0, 150, 0.5),
    Note::new(Wave::Triangle, 349.0, 330.0, 150, 0.5),
    Note::new(Wave::Triangle, 262.0, 247.0, 340, 0.5),
];

const LESSONS: &[Lesson] = &[
    Lesson::read(&[
        "Ships come down in a formation.",
        "Hit all of them before one lands.",
        "You have three ships of your own.",
    ]),
    Lesson::keys(
        &["Your ship is at the bottom.", "Z and C steer it. So do A and D."],
        "Hold Z, and then hold C.",
        &[Button::Left, Button::Right],
    ),
    Lesson::game(
        &["Space fires. Hold it to fire on.", "The shields stop your shots too,", "so stand in a gap between them."],
        "Hit three ships with Space.",
    ),
    Lesson::keys(
        &["Enter fires too, and steers slowly.", "So you can aim at the last ships."],
        "Hold Enter, and steer.",
        &[Button::Enter],
    ),
    Lesson::read(&[
        "An arrow marks a ship that dives.",
        "Step aside, and hit it from below:",
        "it gives three times the points.",
        "Touch the gifts that some ships drop.",
    ]),
    Lesson::read(&[
        "Each hit makes the formation faster.",
        "Clear the columns at one edge first:",
        "the way is longer then, and the ships",
        "come down later.",
    ]),
    guide::LAST,
];

fn notes(event: Event) -> &'static [Note] {
    match event {
        Event::Shot => &SHOT,
        Event::Hit => &HIT,
        Event::Armour => &ARMOUR,
        Event::Dive => &DIVE,
        Event::Saucer => &SAUCER,
        Event::SaucerHit(_) => &SAUCER_HIT,
        Event::Gift(_) | Event::Bonus(_) | Event::ExtraLife => &GIFT,
        Event::ShipLost => &SHIP_LOST,
        Event::Wave => &NEXT_WAVE,
        Event::Over => &OVER,
    }
}

struct Starwave {
    /// The ship fires without a key.
    is_auto: bool,
    rules: Rules,
    message: String,
    message_ms: u32,
    /// The ships that were there when the lesson began.
    were_alive: usize,
}

impl Starwave {
    fn say(&mut self, event: Event) {
        let start = self.message.len();
        // Writing to a string never fails.
        let _ = match event {
            Event::Wave => write!(self.message, "Wave {}", self.rules.wave + 1),
            Event::SaucerHit(points) => write!(self.message, "Saucer +{points}"),
            Event::Gift(Gift::Twin) => write!(self.message, "Twin Shots"),
            Event::Gift(Gift::Quick) => write!(self.message, "Quick Shots"),
            Event::Gift(Gift::Life) | Event::ExtraLife => write!(self.message, "Extra Ship"),
            Event::Bonus(points) => write!(self.message, "Bonus +{points}"),
            _ => return,
        };
        self.message.drain(..start);
        self.message_ms = MESSAGE_MS;
    }

    fn input(&self, pad: &Pad) -> Input {
        // Enter lies right above Space: the thumb rolls up for a shot with care, and down again to run. K is slow without a
        // shot, as the left thumb can't hold X while it steers.
        let slow = [Button::Enter, Button::Letter('k'), Button::Down].into_iter().any(|button| pad.is_down(button));
        Input {
            steer: pad.axis(Button::Left, Button::Right),
            fire: self.is_auto || pad.is_down(Button::Space) || pad.is_down(Button::Enter),
            slow,
        }
    }
}

impl Game for Starwave {
    const TITLE: &'static str = "Starwave";
    const FILE: &'static str = "starwave.conf";
    const ABOUT: &'static str = "What Starwave keeps: how it fires, the sound and the best scores.";
    const AIM: [&'static str; 2] = ["Stop the waves before they land.", "Divers give three times the points."];
    const CHOICES: usize = 1;
    const ENDS: &'static [&'static str] = &[HAVE_LANDED, NO_SHIP];

    const LESSONS: &'static [Lesson] = LESSONS;

    fn load(store: &Store) -> Starwave {
        let is_auto = store.switch("auto-fire", false);
        Starwave { is_auto, rules: Rules::new(1), message: String::with_capacity(48), message_ms: 0, were_alive: 0 }
    }

    fn choice(&self, _row: usize) -> Choice {
        match self.is_auto {
            false => Choice { name: "Fire", value: "Hold", about: "Hold Space to fire." },
            true => Choice { name: "Fire", value: "Auto", about: "The ship fires by itself." },
        }
    }

    fn change(&mut self, _row: usize, _by: i32, store: &mut Store) {
        self.is_auto = !self.is_auto;
        store.set_switch("auto-fire", self.is_auto);
    }

    fn best_key(&self) -> &'static str {
        if self.is_auto {
            "best-auto"
        } else {
            "best"
        }
    }

    fn hints(&self) -> &'static [Hint<'static>] {
        const STEER: Hint = Hint { key: "Z/C", action: "Steer" };
        // Enter fires too, so the key that only slows the ship stands here. The list of the keys has both.
        const SLOW: Hint = Hint { key: "K", action: "Slow" };
        const PAUSE: Hint = Hint { key: "P", action: "Pause" };
        match self.is_auto {
            false => &[STEER, Hint { key: "Spc", action: "Fire" }, SLOW, PAUSE],
            true => &[STEER, SLOW, PAUSE],
        }
    }

    fn keys(&self) -> &'static [(&'static str, &'static str)] {
        &[
            ("Z/C", "Steer. So do A and D."),
            ("Spc", "Hold to fire."),
            ("Ent", "Hold to fire and steer slowly."),
            ("K", "Steer slowly. X and S too."),
        ]
    }

    fn start(&mut self, seed: u64, _store: &Store) {
        self.rules = Rules::new(seed);
        self.message.clear();
        self.message.push_str("Wave 1");
        self.message_ms = MESSAGE_MS;
    }

    fn step(&mut self, pad: &mut Pad, sound: &Sound) {
        self.message_ms = self.message_ms.saturating_sub(STEP_MS);
        while pad.take().is_some() {}
        self.rules.step(self.input(pad));
        while let Some(event) = self.rules.events.take_first() {
            sound.play(notes(event));
            self.say(event);
        }
    }

    fn begin_lesson(&mut self, _lesson: usize) {
        self.were_alive = self.rules.alive();
    }

    fn has_learned(&mut self, _lesson: usize) -> bool {
        // A wave that was cleared is more than enough.
        self.rules.alive() + 3 <= self.were_alive || self.rules.alive() == 0
    }

    fn end(&self) -> Option<&'static str> {
        self.rules.end
    }

    fn score(&self) -> u32 {
        self.rules.score
    }

    fn write_title(&self, text: &mut String) {
        let _ = write!(text, "Starwave {}", self.rules.score);
    }

    fn write_result(&self, text: &mut String) {
        let _ = write!(text, "Wave {}", self.rules.wave);
    }

    fn draw(&self, picture: &mut Picture, theme: &Theme) {
        scene::draw(picture, &self.rules, theme);
    }

    fn message(&self) -> &str {
        if self.message_ms > 0 {
            &self.message
        } else {
            ""
        }
    }

    fn write(&self, canvas: &mut Canvas, theme: &Theme, best: u32, text: &mut String) {
        scene::write(canvas, &self.rules, best, theme, text);
    }

    fn draw_sample(&self, picture: &mut Picture, area: Rect, theme: &Theme) {
        scene::draw_sample(picture, area, theme);
    }
}

type App = Shell<Starwave>;

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::*;
    use arcade::testing;
    use qubix::{key, Key};

    #[test]
    fn it_stands_what_every_game_has_to_stand() {
        testing::exercise::<Starwave>();
    }

    #[test]
    fn space_fires_and_enter_fires_with_care() {
        let input = |is_auto: bool, keys: &[Key]| {
            let mut pad = Pad::default();
            keys.iter().for_each(|key| pad.handle(key));
            Starwave { is_auto, ..Starwave::load(&Store::at(None, "")) }.input(&pad)
        };
        let (space, enter) = (Key::named(key::SPACE), Key::named(key::ENTER));
        assert_eq!(input(false, &[space, Key::typed('z')]), Input { steer: -1, fire: true, slow: false });
        assert_eq!(input(false, &[enter, Key::typed('d')]), Input { steer: 1, fire: true, slow: true });
        for slow in ['k', 'x', 's'] {
            let keys = [Key::typed('z'), Key::typed(slow)];
            assert_eq!(input(false, &keys), Input { steer: -1, fire: false, slow: true });
        }
        assert_eq!(input(true, &[]), Input { steer: 0, fire: true, slow: false });
    }

    #[test]
    fn a_message_takes_the_place_of_the_last_one() {
        let mut game = Starwave::load(&Store::at(None, ""));
        game.say(Event::SaucerHit(300));
        game.say(Event::Shot);
        assert_eq!(game.message, "Saucer +300");
        game.say(Event::Wave);
        assert_eq!(game.message, "Wave 2");
    }
}
