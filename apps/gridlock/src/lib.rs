//! Gridlock: the player has the lights of a crossing. This file has the keys, the choices and the sounds.
//!
//! The rules are in rules.rs, the light in signal.rs, the ways through the crossing in road.rs, and the drawing in scene.rs.
//! The pages around the game are those that the games share, in ../arcade.

mod road;
mod rules;
mod scene;
mod signal;

use std::fmt::Write;

use arcade::{guide, Button, Choice, Game, Lesson, Note, Pad, Picture, Shell, Sound, Store, Wave, STEP_MS};
use qubix::{Canvas, Hint, Rect, Theme};

use rules::{Event, Kind, Rules, AMBULANCE_LATE, QUEUE_TOO_LONG};
use signal::Phase;

/// How long a message such as Too Late stays.
const MESSAGE_MS: u32 = 2000;

const LIGHT: [Note; 1] = [Note::new(Wave::Square, 1100.0, 1100.0, 18, 0.12)];
const NOTHING: [Note; 1] = [Note::new(Wave::Square, 180.0, 180.0, 50, 0.12)];
const PASSED: [Note; 1] = [Note::new(Wave::Triangle, 700.0, 760.0, 35, 0.2)];
const CHAIN: [Note; 2] =
    [Note::new(Wave::Triangle, 784.0, 784.0, 50, 0.4), Note::new(Wave::Triangle, 1047.0, 1047.0, 90, 0.4)];
const AMBULANCE: [Note; 4] = [
    Note::new(Wave::Triangle, 660.0, 660.0, 130, 0.35),
    Note::new(Wave::Triangle, 880.0, 880.0, 130, 0.35),
    Note::new(Wave::Triangle, 660.0, 660.0, 130, 0.35),
    Note::new(Wave::Triangle, 880.0, 880.0, 130, 0.35),
];
const RESCUED: [Note; 3] = [
    Note::new(Wave::Triangle, 784.0, 784.0, 60, 0.5),
    Note::new(Wave::Triangle, 988.0, 988.0, 60, 0.5),
    Note::new(Wave::Triangle, 1319.0, 1319.0, 130, 0.5),
];
const STRIKE: [Note; 2] =
    [Note::new(Wave::Square, 330.0, 330.0, 120, 0.25), Note::new(Wave::Square, 220.0, 220.0, 240, 0.25)];
const STALL: [Note; 2] =
    [Note::new(Wave::Noise, 500.0, 200.0, 90, 0.4), Note::new(Wave::Noise, 400.0, 150.0, 140, 0.4)];
const TOW: [Note; 1] = [Note::new(Wave::Triangle, 260.0, 520.0, 160, 0.4)];
const RUSH: [Note; 1] = [Note::new(Wave::Triangle, 440.0, 880.0, 180, 0.4)];
const SHIFT: [Note; 2] =
    [Note::new(Wave::Triangle, 523.0, 523.0, 90, 0.5), Note::new(Wave::Triangle, 784.0, 784.0, 180, 0.5)];
const OVER: [Note; 3] = [
    Note::new(Wave::Triangle, 440.0, 415.0, 150, 0.5),
    Note::new(Wave::Triangle, 349.0, 330.0, 150, 0.5),
    Note::new(Wave::Triangle, 262.0, 247.0, 340, 0.5),
];

/// The shifts to start at: the name, the shift, and where the best score stands.
const STARTS: [(&str, u32, &str); 3] = [("Shift 1", 1, "best-1"), ("Shift 4", 4, "best-4"), ("Shift 8", 8, "best-8")];

/// The lessons for which somebody has to come.
const THROUGH: usize = 3;
const AMBULANCE_LESSON: usize = 4;
const TOW_LESSON: usize = 5;
const LESSONS: &[Lesson] = &[
    Lesson::read(&[
        "You have the lights of a crossing.",
        "Let everybody through in time.",
        "A lane that stays full is a strike,",
        "and the third strike ends the game.",
    ]),
    Lesson::keys(
        &["F or W is green for north and south.", "C or D is green for east and west.", "North is up, as on a map."],
        "Press C, and then F.",
        &[Button::Right, Button::Up],
    ),
    Lesson::keys(
        &["Who turns left has an own light.", "X or S is for north and south,", "and Z or A for east and west."],
        "Press X, and then Z.",
        &[Button::Down, Button::Left],
    ),
    Lesson::game(
        &[
            "The bars at the edge show how full",
            "the lanes are. Give the longest one",
            "green, and wait for the whole group:",
            "each change costs time.",
        ],
        "Let five vehicles through.",
    ),
    Lesson::game(
        &["A cross marks an ambulance. It must", "not stand for more than 9 seconds.", "Enter gives it the way."],
        "Press Enter for the ambulance.",
    ),
    Lesson::game(
        &["A mark is a car that broke down.", "Nobody gets past it. L tows it away."],
        "Press L to tow the car.",
    ),
    Lesson::read(&[
        "Space goes to the other road at once.",
        "K is Rush: all drive faster while",
        "the charge lasts. Save it for when",
        "two lanes are nearly full.",
    ]),
    guide::LAST,
];

fn notes(event: Event) -> &'static [Note] {
    match event {
        Event::Nothing => &NOTHING,
        Event::Light => &LIGHT,
        Event::Passed => &PASSED,
        Event::Chain(_) => &CHAIN,
        Event::Ambulance | Event::Siren => &AMBULANCE,
        Event::Rescued(_) => &RESCUED,
        Event::Spill | Event::Late => &STRIKE,
        Event::Stall => &STALL,
        Event::Tow => &TOW,
        Event::Rush => &RUSH,
        Event::Shift(_) => &SHIFT,
        Event::Over => &OVER,
    }
}

/// What the corner says about an event. Nothing for one that can be seen anyway.
fn message(event: Event, rules: &Rules) -> Option<&'static str> {
    Some(match event {
        // The points follow it.
        Event::Ambulance | Event::Rescued(_) => "Ambulance",
        Event::Spill => "Queue Too Long",
        Event::Late => "Too Late",
        Event::Stall => "Broken Down",
        Event::Siren => "Siren",
        Event::Shift(_) if rules.is_wet() => "Rain",
        Event::Shift(_) => "New Shift",
        _ => return None,
    })
}

struct Gridlock {
    start: usize,
    rules: Rules,
    message: String,
    message_ms: u32,
    /// Steps since the start, for what blinks.
    ticks: u32,
    /// The vehicles that were through when the lesson began.
    passed_before: u32,
}

impl Gridlock {
    fn say(&mut self, event: Event) {
        let Some(message) = message(event, &self.rules) else { return };
        self.message_ms = MESSAGE_MS;
        self.message.clear();
        self.message.push_str(message);
        if let Event::Rescued(points) = event {
            // Writing to a string never fails.
            let _ = write!(self.message, " +{points}");
        }
    }

    fn obey(&mut self, button: Button) {
        let rules = &mut self.rules;
        match button {
            Button::Up => rules.ask(Phase::NsThrough),
            Button::Down => rules.ask(Phase::NsLeft),
            Button::Right => rules.ask(Phase::EwThrough),
            Button::Left => rules.ask(Phase::EwLeft),
            Button::Space => rules.flip(),
            Button::Letter('k') => rules.rush(),
            Button::Letter('l') => rules.tow(),
            Button::Enter => rules.call_siren(),
            _ => {}
        }
    }
}

impl Game for Gridlock {
    const TITLE: &'static str = "Gridlock";
    const FILE: &'static str = "gridlock.conf";
    const ABOUT: &'static str = "What Gridlock keeps: the first shift, the sound and the best scores.";
    const AIM: [&'static str; 2] = ["Give each road its green in time.", "Three strikes end the game."];
    const CHOICES: usize = 1;
    const ENDS: &'static [&'static str] = &[QUEUE_TOO_LONG, AMBULANCE_LATE];

    const LESSONS: &'static [Lesson] = LESSONS;

    fn load(store: &Store) -> Gridlock {
        let start = STARTS.iter().position(|(_, shift, _)| *shift == store.number("shift")).unwrap_or(0);
        Gridlock {
            start,
            rules: Rules::new(1, 1),
            message: String::with_capacity(16),
            message_ms: 0,
            ticks: 0,
            passed_before: 0,
        }
    }

    fn choice(&self, _row: usize) -> Choice {
        let about = ["A quiet morning.", "More trucks, and more ambulances.", "The whole city is on its way."];
        Choice { name: "Start", value: STARTS[self.start].0, about: about[self.start] }
    }

    fn change(&mut self, _row: usize, by: i32, store: &mut Store) {
        self.start = (self.start as i32 + by).rem_euclid(STARTS.len() as i32) as usize;
        store.set("shift", STARTS[self.start].1);
    }

    fn best_key(&self) -> &'static str {
        STARTS[self.start].2
    }

    fn hints(&self) -> &'static [Hint<'static>] {
        &[
            Hint { key: "FXZC", action: "Go" },
            Hint { key: "Spc", action: "Flip" },
            Hint { key: "Ent", action: "Siren" },
            Hint { key: "P", action: "Pause" },
        ]
    }

    fn keys(&self) -> &'static [(&'static str, &'static str)] {
        &[
            ("F/X", "North and south: on, or left."),
            ("C/Z", "East and west: on, or left."),
            ("Spc", "The other road, straight on."),
            ("K/L", "Rush. Tow a car that broke down."),
            ("Ent", "Clear the way for an ambulance."),
        ]
    }

    fn start(&mut self, seed: u64, _store: &Store) {
        self.rules = Rules::new(seed, STARTS[self.start].1);
        (self.message_ms, self.ticks) = (0, 0);
    }

    fn step(&mut self, pad: &mut Pad, sound: &Sound) {
        self.ticks = self.ticks.wrapping_add(1);
        self.message_ms = self.message_ms.saturating_sub(STEP_MS);
        while let Some(button) = pad.take() {
            self.obey(button);
        }
        self.rules.step();
        while let Some(event) = self.rules.events.take_first() {
            sound.play(notes(event));
            self.say(event);
        }
    }

    fn begin_lesson(&mut self, lesson: usize) {
        self.passed_before = self.rules.passed;
        match lesson {
            AMBULANCE_LESSON => self.rules.prepare(Kind::Ambulance),
            TOW_LESSON => self.rules.prepare(Kind::Car),
            _ => {}
        }
    }

    fn has_learned(&mut self, lesson: usize) -> bool {
        match lesson {
            THROUGH => self.rules.passed >= self.passed_before + 5,
            AMBULANCE_LESSON => self.rules.siren.is_some(),
            TOW_LESSON => self.rules.tow_wait > 0.0,
            _ => false,
        }
    }

    fn end(&self) -> Option<&'static str> {
        self.rules.end
    }

    fn score(&self) -> u32 {
        self.rules.score
    }

    fn write_title(&self, text: &mut String) {
        let _ = write!(text, "Gridlock {}", self.rules.score);
    }

    fn write_result(&self, text: &mut String) {
        let _ = write!(text, "Shift {}, Vehicles {}", self.rules.shift, self.rules.passed);
    }

    fn draw(&self, picture: &mut Picture, theme: &Theme) {
        scene::draw(picture, &self.rules, self.ticks, theme);
    }

    fn write(&self, canvas: &mut Canvas, theme: &Theme, best: u32, text: &mut String) {
        let message = (self.message_ms > 0).then_some(self.message.as_str());
        scene::write(canvas, &self.rules, best, message, theme, text);
    }

    fn draw_sample(&self, picture: &mut Picture, area: Rect, theme: &Theme) {
        scene::draw_sample(picture, area, theme);
    }
}

type App = Shell<Gridlock>;

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::*;
    use arcade::testing;

    #[test]
    fn it_stands_what_every_game_has_to_stand() {
        testing::exercise::<Gridlock>();
    }

    #[test]
    fn the_message_of_a_rescue_has_the_points_that_it_gave() {
        let mut game = Gridlock::load(&Store::at(None, ""));
        game.say(Event::Rescued(120));
        assert_eq!(game.message, "Ambulance +120");
        game.say(Event::Passed);
        assert_eq!(game.message, "Ambulance +120");
        game.say(Event::Late);
        assert_eq!(game.message, "Too Late");
    }

    #[test]
    fn the_keys_for_up_and_down_are_for_the_road_that_goes_up_and_down() {
        let mut game = Gridlock::load(&Store::at(None, ""));
        for (button, phase) in [
            (Button::Down, Phase::NsLeft),
            (Button::Up, Phase::NsThrough),
            (Button::Left, Phase::EwLeft),
            (Button::Right, Phase::EwThrough),
            (Button::Space, Phase::NsThrough),
            (Button::Space, Phase::EwThrough),
        ] {
            game.obey(button);
            assert_eq!(game.rules.signal.wanted(), phase);
        }
    }
}
