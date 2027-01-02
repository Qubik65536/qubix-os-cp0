//! Apex: a rally in which the car slides through the bends. This file has the keys, the choices, the sounds and the ghosts.
//!
//! The rules are in rules.rs, the tires in car.rs, the road in track.rs, and the drawing in scene.rs. The pages around the game
//! are those that the games share, in ../arcade.

mod car;
mod rules;
mod scene;
mod track;

use std::fmt::Write;

use arcade::{Button, Choice, Game, Note, Pad, Picture, Shell, Sound, Store, Wave, STEP, STEP_MS};
use qubix::{Canvas, Hint, Rect, Theme};

use car::Input;
use rules::{Event, Ghost, Loss, Rules, GOAL, MARKS};

const MESSAGE_MS: u32 = 1500;
/// Room for the longest one, so that none needs new memory in a rally.
const LONGEST: usize = 48;
/// A tap of the handbrake lasts at least so long, so that a short one starts a slide too.
const TAP_MS: u32 = 130;
/// The stages with a ghost. Few runs get further, and it keeps the file small.
const GHOSTS: usize = 6;

const SLIDE: [Note; 1] = [Note::new(Wave::Noise, 2100.0, 1500.0, 160, 0.22)];
const WALL: [Note; 1] = [Note::new(Wave::Noise, 520.0, 130.0, 170, 0.7)];
const CHECKPOINT: [Note; 2] =
    [Note::new(Wave::Triangle, 784.0, 784.0, 80, 0.5), Note::new(Wave::Triangle, 1047.0, 1047.0, 160, 0.5)];
const STAGE: [Note; 3] = [
    Note::new(Wave::Triangle, 784.0, 784.0, 80, 0.55),
    Note::new(Wave::Triangle, 988.0, 988.0, 80, 0.55),
    Note::new(Wave::Triangle, 1319.0, 1319.0, 220, 0.55),
];
const WON: [Note; 5] = [
    Note::new(Wave::Triangle, 784.0, 784.0, 90, 0.55),
    Note::new(Wave::Triangle, 988.0, 988.0, 90, 0.55),
    Note::new(Wave::Triangle, 1175.0, 1175.0, 90, 0.55),
    Note::new(Wave::Triangle, 988.0, 988.0, 90, 0.55),
    Note::new(Wave::Triangle, 1568.0, 1568.0, 360, 0.55),
];
const BOOST: [Note; 2] =
    [Note::new(Wave::Triangle, 880.0, 1175.0, 80, 0.4), Note::new(Wave::Noise, 900.0, 2600.0, 260, 0.35)];
const BANKED: [Note; 1] = [Note::new(Wave::Triangle, 880.0, 1175.0, 80, 0.35)];
const HURRY: [Note; 1] = [Note::new(Wave::Square, 988.0, 988.0, 50, 0.2)];
const OVER: [Note; 3] = [
    Note::new(Wave::Triangle, 440.0, 415.0, 150, 0.5),
    Note::new(Wave::Triangle, 349.0, 330.0, 150, 0.5),
    Note::new(Wave::Triangle, 262.0, 247.0, 340, 0.5),
];

/// The rallies. Each is a road of its own that is the same each time, so its best score and its ghosts stay fair.
const RALLIES: [(&str, &str); 9] = [
    ("1", "best-1"),
    ("2", "best-2"),
    ("3", "best-3"),
    ("4", "best-4"),
    ("5", "best-5"),
    ("6", "best-6"),
    ("7", "best-7"),
    ("8", "best-8"),
    ("9", "best-9"),
];

fn notes(event: Event) -> &'static [Note] {
    match event {
        Event::Slide => &SLIDE,
        Event::Wall(_) => &WALL,
        Event::Checkpoint(_) => &CHECKPOINT,
        Event::Stage(stage, ..) if stage == GOAL + 1 => &WON,
        Event::Stage(..) => &STAGE,
        Event::Banked(_, true) => &BOOST,
        Event::Banked(_, false) => &BANKED,
        Event::Hurry => &HURRY,
        Event::Over => &OVER,
    }
}

fn ghost_key(rally: usize, stage: usize) -> String {
    format!("ghost-{}-{}", rally + 1, stage + 1)
}

/// A ghost as a line of text: the time and the place at each mark.
fn write_ghost(ghost: &Ghost) -> String {
    ghost.iter().map(|(time, offset)| format!("{time}:{offset}")).collect::<Vec<String>>().join(",")
}

/// Nothing if the text is not a whole ghost, as anybody can change the file.
fn read_ghost(text: &str) -> Option<Ghost> {
    let mut ghost = [(0, 0); MARKS];
    let mut parts = text.split(',');
    for mark in &mut ghost {
        let (time, offset) = parts.next()?.split_once(':')?;
        *mark = (time.trim().parse().ok()?, offset.trim().parse().ok()?);
    }
    let is_in_order = ghost.windows(2).all(|pair| pair[0].0 < pair[1].0);
    (parts.next().is_none() && is_in_order).then_some(ghost)
}

struct Apex {
    rally: usize,
    is_auto: bool,
    rules: Rules,
    /// The best runs of the first stages of this rally, and which of them are new.
    ghosts: [Option<Ghost>; GHOSTS],
    is_new: [bool; GHOSTS],
    /// What is in the middle of the picture. It follows the road ahead and the car.
    camera: f32,
    tap_ms: u32,
    message: String,
    message_ms: u32,
    /// The message says how much time a checkpoint gave. The points of a drift don't take its place.
    is_about_time: bool,
}

impl Apex {
    fn say(&mut self, event: Event) {
        self.message_ms = MESSAGE_MS;
        self.message.clear();
        self.is_about_time = matches!(event, Event::Checkpoint(_) | Event::Stage(..));
        // Writing to a string never fails.
        let _ = match event {
            Event::Checkpoint(seconds) => write!(self.message, "Checkpoint +{seconds:.0}s"),
            Event::Stage(stage, more, _) => {
                let won = if stage == GOAL + 1 { "Rally Won, " } else { "" };
                write!(self.message, "{won}Stage {stage} +{more:.0}s")
            }
            Event::Banked(points, true) => write!(self.message, "Drift +{points}, Boost"),
            Event::Banked(points, false) => write!(self.message, "Drift +{points}"),
            Event::Wall(Loss::Boost) => write!(self.message, "Boost Lost"),
            Event::Wall(Loss::Chain) => write!(self.message, "Chain Lost"),
            _ => Ok(()),
        };
        // The comparison has a line of its own, so that it doesn't take the place of the time.
        let _ = match event {
            Event::Stage(.., Some(ahead)) if ahead > 0.0 => write!(self.message, "\nBest Time -{ahead:.1}s"),
            Event::Stage(.., Some(ahead)) => write!(self.message, "\nStage Time +{:.1}s", ahead.abs()),
            _ => Ok(()),
        };
    }

    fn keep_ghost(&mut self) {
        if let Some((stage, run)) = self.rules.best_run.take() {
            if let Some(index) = Some(stage as usize - 1).filter(|index| *index < GHOSTS) {
                (self.ghosts[index], self.is_new[index]) = (Some(run), true);
            }
        }
    }

    fn input(&mut self, pad: &mut Pad) -> Input {
        while let Some(button) = pad.take() {
            if button == Button::Space {
                self.tap_ms = TAP_MS;
            }
        }
        let input = Input {
            steer: pad.axis(Button::Left, Button::Right) as f32,
            gas: self.is_auto || pad.is_down(Button::Up) || pad.is_down(Button::Enter),
            // The left thumb steers, so the right one has a brake too.
            brake: pad.is_down(Button::Letter('k')) || pad.is_down(Button::Down),
            handbrake: pad.is_down(Button::Space) || self.tap_ms > 0,
        };
        // This step counts too, so the time goes only after it.
        self.tap_ms = self.tap_ms.saturating_sub(STEP_MS);
        input
    }
}

impl Game for Apex {
    /// Its guide comes with the new tracks.
    const LESSONS: &'static [arcade::guide::Lesson] = &[];
    const TITLE: &'static str = "Apex";
    const FILE: &'static str = "apex.conf";
    const ABOUT: &'static str = "What Apex keeps: the rally, the gas, the sound, the best scores and the ghosts.";
    const AIM: [&'static str; 2] = ["Finish Stage 5 before time is up.", "Link slides in bends for a boost."];
    const CHOICES: usize = 2;
    const ENDS: &'static [&'static str] = &["Time is up.", "You won the rally."];

    fn load(store: &Store) -> Apex {
        Apex {
            rally: (store.number("rally").max(1) as usize - 1).min(RALLIES.len() - 1),
            is_auto: store.switch("auto-gas", true),
            rules: Rules::new(1),
            ghosts: [None; GHOSTS],
            is_new: [false; GHOSTS],
            camera: 0.0,
            tap_ms: 0,
            message: String::with_capacity(LONGEST),
            message_ms: 0,
            is_about_time: false,
        }
    }

    fn choice(&self, row: usize) -> Choice {
        match (row, self.is_auto) {
            (0, _) => {
                Choice { name: "Rally", value: RALLIES[self.rally].0, about: "Each has its own road and best score." }
            }
            (_, true) => Choice { name: "Gas", value: "Auto", about: "The car drives by itself. You steer." },
            (_, false) => Choice { name: "Gas", value: "By Hand", about: "Hold Enter or F to drive." },
        }
    }

    fn change(&mut self, row: usize, by: i32, store: &mut Store) {
        if row == 0 {
            self.rally = (self.rally as i32 + by).rem_euclid(RALLIES.len() as i32) as usize;
            store.set("rally", self.rally + 1);
        } else {
            self.is_auto = !self.is_auto;
            store.set_switch("auto-gas", self.is_auto);
        }
    }

    fn best_key(&self) -> &'static str {
        RALLIES[self.rally].1
    }

    fn hints(&self) -> &'static [Hint<'static>] {
        const STEER: Hint = Hint { key: "Z/C", action: "Steer" };
        const DRIFT: Hint = Hint { key: "Spc", action: "Drift" };
        const PAUSE: Hint = Hint { key: "P", action: "Pause" };
        match self.is_auto {
            true => &[STEER, DRIFT, Hint { key: "K", action: "Brake" }, PAUSE],
            false => &[STEER, DRIFT, Hint { key: "Ent", action: "Gas" }, PAUSE],
        }
    }

    fn keys(&self) -> &'static [(&'static str, &'static str)] {
        &[
            ("Z/C", "Steer. So do A and D."),
            ("Spc", "Handbrake. Tap it to slide."),
            ("K", "Brake. X and S too."),
            ("Ent", "Gas, if it is by hand. F too."),
        ]
    }

    fn start(&mut self, _seed: u64, store: &Store) {
        self.rules = Rules::new(self.rally as u64 + 1);
        for stage in 0..GHOSTS {
            self.ghosts[stage] = store.text(&ghost_key(self.rally, stage)).and_then(read_ghost);
        }
        self.is_new = [false; GHOSTS];
        self.rules.ghost = self.ghosts[0];
        (self.camera, self.tap_ms, self.message_ms) = (0.0, 0, 0);
    }

    fn step(&mut self, pad: &mut Pad, sound: &Sound) {
        self.message_ms = self.message_ms.saturating_sub(STEP_MS);
        let input = self.input(pad);
        self.rules.step(input);
        self.keep_ghost();
        let ahead = self.rules.track.at(self.rules.car.y + 50.0).middle;
        let wanted = ahead * 0.6 + self.rules.car.x * 0.4;
        self.camera += (wanted - self.camera) * (4.0 * STEP);
        while let Some(event) = self.rules.events.take_first() {
            sound.play(notes(event));
            if matches!(event, Event::Stage(..)) {
                self.rules.ghost = self.ghosts.get(self.rules.stage as usize - 1).copied().flatten();
            }
            // A short slide says nothing, so that the messages stay worth reading.
            let is_quiet = match event {
                Event::Slide | Event::Hurry | Event::Over | Event::Wall(Loss::Nothing) => true,
                Event::Banked(points, has_boost) => {
                    (points < 50 && !has_boost) || (self.is_about_time && self.message_ms > 0)
                }
                _ => false,
            };
            if !is_quiet {
                self.say(event);
            }
        }
    }

    fn let_go(&mut self) {
        self.tap_ms = 0;
    }

    fn end(&self) -> Option<&'static str> {
        self.rules.is_over.then_some(Self::ENDS[self.rules.is_won() as usize])
    }

    fn score(&self) -> u32 {
        self.rules.score
    }

    fn write_title(&self, text: &mut String) {
        let _ = write!(text, "Apex {}", self.rules.score);
    }

    fn write_result(&self, text: &mut String) {
        let won = if self.rules.is_won() { " Won" } else { "" };
        let _ = write!(text, "Rally {}{won}, Stage {}", self.rally + 1, self.rules.stage);
    }

    fn keep(&mut self, store: &mut Store) -> bool {
        let mut has_new = false;
        for stage in 0..GHOSTS {
            if let Some(ghost) = self.ghosts[stage].filter(|_| std::mem::take(&mut self.is_new[stage])) {
                store.set(&ghost_key(self.rally, stage), write_ghost(&ghost));
                has_new = true;
            }
        }
        has_new
    }

    fn draw(&self, picture: &mut Picture, theme: &Theme) {
        scene::draw(picture, &self.rules, self.camera, theme);
    }

    fn write(&self, canvas: &mut Canvas, theme: &Theme, best: u32, text: &mut String) {
        let message = (self.message_ms > 0).then_some(self.message.as_str());
        scene::write(canvas, &self.rules, best, message, theme, text);
    }

    fn draw_sample(&self, picture: &mut Picture, area: Rect, theme: &Theme) {
        scene::draw_sample(picture, area, theme);
    }
}

type App = Shell<Apex>;

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::*;
    use arcade::testing;
    use qubix::{key, text_width, Key, Render};

    #[test]
    fn it_stands_what_every_game_has_to_stand() {
        testing::exercise::<Apex>();
    }

    #[test]
    fn every_message_fits_and_the_time_of_a_checkpoint_is_always_said() {
        let mut game = Apex::load(&Store::at(None, ""));
        for (event, wanted) in [
            (Event::Checkpoint(12.1), "Checkpoint +12s"),
            (Event::Stage(2, 11.1, None), "Stage 2 +11s"),
            (Event::Stage(4, 9.6, Some(0.44)), "Stage 4 +10s\nBest Time -0.4s"),
            (Event::Stage(GOAL + 1, 9.0, Some(-655.0)), "Rally Won, Stage 6 +9s\nStage Time +655.0s"),
            (Event::Banked(999_999, true), "Drift +999999, Boost"),
            (Event::Banked(480, false), "Drift +480"),
            (Event::Wall(Loss::Boost), "Boost Lost"),
            (Event::Wall(Loss::Chain), "Chain Lost"),
        ] {
            game.say(event);
            assert_eq!(game.message, wanted);
            assert!(game.message.lines().all(|line| text_width(line) < 320 - 2 * scene::PANEL));
        }
        assert_eq!(game.message.capacity(), LONGEST);
    }

    #[test]
    fn the_points_of_a_drift_do_not_hide_the_time_of_a_checkpoint() {
        let sound = Sound::silent();
        let mut game = Apex::load(&Store::at(None, ""));
        game.start(1, &Store::at(None, ""));
        game.say(Event::Stage(2, 11.0, None));
        game.rules.events.push(Event::Banked(500, true));
        game.step(&mut Pad::default(), &sound);
        assert_eq!(game.message, "Stage 2 +11s");
        game.message_ms = 0;
        game.rules.events.push(Event::Banked(500, true));
        game.step(&mut Pad::default(), &sound);
        assert_eq!(game.message, "Drift +500, Boost");
    }

    #[test]
    fn a_won_rally_ends_with_another_sentence() {
        let mut game = Apex::load(&Store::at(None, ""));
        let mut text = String::new();
        game.rules.is_over = true;
        for (stage, end, result) in
            [(GOAL, "Time is up.", "Rally 1, Stage 5"), (GOAL + 1, "You won the rally.", "Rally 1 Won, Stage 6")]
        {
            game.rules.stage = stage;
            text.clear();
            game.write_result(&mut text);
            assert_eq!((game.end(), text.as_str()), (Some(end), result));
        }
    }

    #[test]
    fn a_ghost_comes_back_from_the_file_as_it_was_and_a_broken_one_does_not() {
        let mut ghost: Ghost = [(0, 0); MARKS];
        for (index, mark) in ghost.iter_mut().enumerate() {
            *mark = (index as u16 * 97, index as i8 - 12);
        }
        let text = write_ghost(&ghost);
        assert_eq!(read_ghost(&text), Some(ghost));
        for broken in ["", "1:2", &text[1..], &format!("{text},9999:1"), &text.replace("97:", "x:")] {
            assert_eq!(read_ghost(broken).filter(|read| *read == ghost), None, "{broken}");
        }
        assert!(read_ghost(&text.replacen("0:", "5000:", 1)).is_none(), "time doesn't go back");
    }

    #[test]
    fn a_new_best_run_is_kept_and_drives_along_the_next_time() {
        let mut store = Store::at(None, "");
        let mut game = Apex::load(&store);
        game.start(1, &store);
        let run = [0; MARKS].map(|_| (0u16, 0i8));
        let mut run = run;
        run.iter_mut().enumerate().for_each(|(index, mark)| mark.0 = index as u16 * 100);
        game.rules.best_run = Some((1, run));
        game.keep_ghost();
        assert!(game.keep(&mut store) && !game.keep(&mut store));
        game.start(2, &store);
        assert_eq!(game.rules.ghost, Some(run));
        game.change(0, 1, &mut store);
        game.start(2, &store);
        assert_eq!(game.rules.ghost, None, "another rally has its own ghosts");
    }

    #[test]
    fn a_short_tap_of_the_handbrake_is_enough_and_a_restart_forgets_it() {
        let store = Store::at(None, "");
        let mut game = Apex::load(&store);
        game.start(1, &store);
        let mut pad = Pad::default();
        let space = Key::named(key::SPACE);
        pad.handle(&space);
        pad.handle(&Key { down: false, ..space });
        let mut count = 0;
        for _ in 0..60 {
            count += game.input(&mut pad).handbrake as u32;
            pad.settle();
        }
        assert_eq!(count, TAP_MS.div_ceil(STEP_MS));
        pad.handle(&space);
        assert!(game.input(&mut pad).handbrake);
        pad.clear();
        game.start(1, &store);
        assert!(!game.input(&mut pad).handbrake);
        assert_eq!(game.input(&mut pad), Input { gas: true, ..Input::default() });
    }

    #[test]
    fn a_pause_forgets_the_tap_of_the_handbrake() {
        let mut shell = testing::shell::<Apex>();
        testing::tap(&mut shell, Key::named(key::ENTER));
        while shell.game.tap_ms == 0 {
            testing::tap(&mut shell, Key::named(key::SPACE));
            shell.tick(20);
        }
        shell.focused(false);
        assert_eq!(shell.game.tap_ms, 0);
    }

    #[test]
    fn each_thumb_can_brake_while_the_left_one_steers() {
        let mut game = Apex::load(&Store::at(None, ""));
        for brake in ['k', 'x', 's'] {
            let mut pad = Pad::default();
            pad.handle(&Key::typed('z'));
            pad.handle(&Key::typed(brake));
            assert_eq!(game.input(&mut pad), Input { steer: -1.0, gas: true, brake: true, handbrake: false });
        }
    }

    #[test]
    fn a_short_tap_while_steering_starts_a_slide() {
        let store = Store::at(None, "");
        let mut game = Apex::load(&store);
        game.start(1, &store);
        let car = &mut game.rules.car;
        (car.y, car.velocity) = (40.0, (0.0, 105.0));
        let mut pad = Pad::default();
        let space = Key::named(key::SPACE);
        pad.handle(&Key::typed('c'));
        pad.handle(&space);
        pad.handle(&Key { down: false, ..space });
        let mut has_slid = false;
        for _ in 0..30 {
            let input = game.input(&mut pad);
            game.rules.car.step(input, &game.rules.track);
            pad.settle();
            has_slid |= game.rules.car.is_sliding;
        }
        assert!(has_slid);
    }
}
