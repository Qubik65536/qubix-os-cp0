//! Overclock: the player is the scheduler of a machine with two cores. This file has the keys, the choices and the sounds.
//!
//! The rules are in rules.rs, the tasks and the policies in task.rs, and the drawing in scene.rs. The pages around the game are
//! those that the games share, in ../arcade.

mod rules;
mod scene;
mod task;

use std::fmt::Write;

use arcade::{guide, Button, Choice, Game, Lesson, Note, Pad, Picture, Repeat, Shell, Sound, Store, Wave, STEP_MS};
use qubix::{Canvas, Hint, Rect, Theme};

use rules::{reaped_points, Clock, Event, Rules};

/// How long a message such as Cold Cache stays.
const MESSAGE_MS: u32 = 1400;
/// Room for the longest one, so that none needs new memory in a game.
const LONGEST: usize = 32;
/// These say what the next seconds bring, so for their time no other message takes their place. The next one waits.
fn is_kept(event: Event) -> bool {
    matches!(event, Event::Wave(_) | Event::SpikeAhead(_))
}

/// What cost some of the SLA. Of the messages that wait it is the most important one.
fn is_loss(event: Event) -> bool {
    matches!(event, Event::Missed | Event::Starved | Event::Refused)
}

/// A held key goes through the queue after a moment.
const CHOOSE_WAIT: u32 = 260;
const CHOOSE_EVERY: u32 = 110;

/// Two notes that rise, higher by a factor.
const fn done(higher: f32) -> [Note; 2] {
    let (low, high) = (784.0 * higher, 1047.0 * higher);
    [Note::new(Wave::Triangle, low, low, 45, 0.4), Note::new(Wave::Triangle, high, high, 80, 0.4)]
}

const DISPATCH: [Note; 1] = [Note::new(Wave::Triangle, 620.0, 820.0, 45, 0.35)];
const COLD: [Note; 2] =
    [Note::new(Wave::Triangle, 520.0, 520.0, 45, 0.35), Note::new(Wave::Triangle, 390.0, 390.0, 70, 0.35)];
const NOTHING: [Note; 1] = [Note::new(Wave::Square, 180.0, 180.0, 50, 0.12)];
const HOT_CACHE: [Note; 2] =
    [Note::new(Wave::Triangle, 659.0, 659.0, 35, 0.4), Note::new(Wave::Triangle, 988.0, 988.0, 60, 0.4)];
/// It climbs a scale with the combo, so one hears what the next mistake would cost.
const DONE: [[Note; 2]; 5] = [done(1.0), done(1.122), done(1.26), done(1.498), done(1.682)];
const COMBO: [Note; 3] = [
    Note::new(Wave::Triangle, 784.0, 784.0, 40, 0.45),
    Note::new(Wave::Triangle, 988.0, 988.0, 40, 0.45),
    Note::new(Wave::Triangle, 1175.0, 1175.0, 110, 0.45),
];
const CLEAN_BURST: [Note; 4] = [
    Note::new(Wave::Triangle, 1047.0, 1047.0, 50, 0.5),
    Note::new(Wave::Triangle, 1319.0, 1319.0, 50, 0.5),
    Note::new(Wave::Triangle, 1568.0, 1568.0, 50, 0.5),
    Note::new(Wave::Triangle, 2093.0, 2093.0, 160, 0.5),
];
const URGENT: [Note; 2] =
    [Note::new(Wave::Square, 988.0, 988.0, 40, 0.16), Note::new(Wave::Square, 988.0, 988.0, 40, 0.16)];
const HEAT_RISES: [Note; 2] =
    [Note::new(Wave::Square, 587.0, 587.0, 60, 0.18), Note::new(Wave::Square, 698.0, 698.0, 90, 0.18)];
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

/// The lessons that the rules know the end of.
const DONE_LESSON: usize = 2;
const ZOMBIES: usize = 5;
const LESSONS: &[Lesson] = &[
    Lesson::read(&[
        "You are the scheduler: two cores",
        "run tasks, and you choose which.",
        "SLA falls when somebody waits for too",
        "long. The game is over at 0%.",
    ]),
    Lesson::keys(
        &[
            "Z or A sends the chosen task to C0,",
            "the core at the left. C or D sends it",
            "to C1, the core at the right.",
        ],
        "Press Z, and then C.",
        &[Button::Left, Button::Right],
    ),
    Lesson::game(
        &[
            "A task that is done gives points, and",
            "then its core says Idle. Send it the",
            "next one: no task starts by itself.",
        ],
        "Get three tasks done.",
    ),
    Lesson::keys(
        &[
            "F and X choose a task, or W and S.",
            "RT and its seconds are a deadline,",
            "so it goes first. CPU can wait.",
            "A stripe blinks when it is urgent.",
        ],
        "Press X, and then F.",
        &[Button::Down, Button::Up],
    ),
    Lesson::keys(
        &[
            "Space doubles the clock, and tasks",
            "give half more points. But it heats",
            "the cores: press it again to stop.",
            "K is slow, and cools them down.",
        ],
        "Press Space, and then K.",
        &[Button::Space, Button::Letter('k')],
    ),
    Lesson::game(
        &[
            "Each cross in PID is a zombie: a task",
            "that is done but keeps its place.",
            "Enter clears all. Many at once give",
            "far more points.",
        ],
        "Clear the zombies with Enter.",
    ),
    Lesson::read(&[
        "C0 or C1 beside a task is the core",
        "that still has its data. Send it",
        "there: it runs half as fast again,",
        "and the combo grows twice as fast.",
    ]),
    guide::LAST,
];

/// The sound of an event. `multiplier` is what a task is worth now.
fn notes(event: Event, multiplier: u32) -> &'static [Note] {
    match event {
        Event::Dispatched => &DISPATCH,
        Event::Cold => &COLD,
        Event::Hot => &HOT_CACHE,
        Event::Nothing | Event::Blocked => &NOTHING,
        Event::Done => &DONE[(multiplier as usize - 1).min(DONE.len() - 1)],
        Event::Combo(_) => &COMBO,
        Event::CleanBurst => &CLEAN_BURST,
        Event::Urgent(..) | Event::SpikeAhead(_) => &URGENT,
        Event::HeatRises => &HEAT_RISES,
        Event::Missed | Event::Starved | Event::Refused | Event::Hung => &LOST,
        Event::Reaped(_) => &REAP,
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
    /// The message on the screen may not be replaced, and this one comes after it.
    is_kept: bool,
    next: Option<Event>,
    /// The tasks that were done when the lesson began.
    done_before: u32,
}

impl Overclock {
    fn say(&mut self, event: Event) {
        let words = match event {
            Event::Cold => "Cold Cache",
            Event::Hot => "L1 Cache Hit",
            Event::Blocked => "It Hangs: Press Ent",
            Event::CleanBurst => "Clean Burst: Cooler Now",
            Event::HeatRises => "It Gets Hot",
            Event::SpikeAhead(true) => "Load Spike in 5s: Free PIDs",
            Event::SpikeAhead(false) => "Load Spike in 5s",
            Event::Combo(_) | Event::Urgent(..) => "",
            Event::Reaped(zombies) if zombies > 1 => "",
            Event::Missed => "Deadline Missed",
            Event::Starved => "A Task Starved",
            Event::Refused => "No Free PID",
            Event::Hung => "A Task Hangs",
            Event::TooHot => "Too Hot",
            Event::Policy(policy) => policy.about(),
            Event::Wave(_) => "",
            _ => return,
        };
        if self.is_kept && self.message_ms > 0 && !is_kept(event) {
            if is_loss(event) || !self.next.is_some_and(is_loss) {
                self.next = Some(event);
            }
            return;
        }
        (self.message_ms, self.is_kept) = (MESSAGE_MS, is_kept(event));
        self.message.clear();
        self.message.push_str(words);
        // Writing to a string never fails.
        let _ = match event {
            Event::Combo(multiplier) => write!(self.message, "Combo x{multiplier}"),
            Event::Urgent(class, pid) => write!(self.message, "Hurry: {} {pid}", class.name()),
            Event::Reaped(zombies) if zombies > 1 => {
                write!(self.message, "{zombies} Zombies: {} Points", reaped_points(zombies))
            }
            // Each of the first waves brings something new.
            Event::Wave(2) => write!(self.message, "Load Wave 2: Zombies"),
            Event::Wave(3) => write!(self.message, "Load Wave 3: Tasks May Hang"),
            Event::Wave(wave) => write!(self.message, "Load Wave {wave}"),
            _ => Ok(()),
        };
    }

    /// Counts the time of a message down, and shows the one that waited for its end.
    fn pass_message(&mut self) {
        self.message_ms = self.message_ms.saturating_sub(STEP_MS);
        if self.message_ms == 0 {
            if let Some(event) = self.next.take() {
                self.say(event);
            }
        }
    }

    fn forget_messages(&mut self) {
        (self.message_ms, self.is_kept, self.next) = (0, false, None);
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
    const AIM: [&'static str; 2] = ["Give every task a core in time.", "The core named beside it is faster."];
    const CHOICES: usize = 1;
    const ENDS: &'static [&'static str] = &["The SLA is broken."];

    const LESSONS: &'static [Lesson] = LESSONS;

    fn load(store: &Store) -> Overclock {
        let start = STARTS.iter().position(|(_, wave, _)| *wave == store.number("wave")).unwrap_or(0);
        Overclock {
            start,
            rules: Rules::new(1, 1),
            choosing: Repeat::new(CHOOSE_WAIT, CHOOSE_EVERY),
            message: String::with_capacity(LONGEST),
            message_ms: 0,
            is_kept: false,
            next: None,
            done_before: 0,
        }
    }

    fn choice(&self, _row: usize) -> Choice {
        let about =
            ["It begins calmly, without zombies.", "More tasks, and some of them hang.", "A machine under heavy load."];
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
            ("Z/C", "Send it to C0 or C1."),
            ("Spc", "Fast clock. K: slow and cool."),
            ("L", "Change the order of the queue."),
            ("Ent", "Reap zombies, or end a hung task."),
        ]
    }

    fn start(&mut self, seed: u64, _store: &Store) {
        self.rules = Rules::new(seed, STARTS[self.start].1);
        self.choosing.restart();
        self.forget_messages();
    }

    fn step(&mut self, pad: &mut Pad, sound: &Sound) {
        self.pass_message();
        while let Some(button) = pad.take() {
            self.obey(button);
        }
        let direction = pad.axis(Button::Up, Button::Down);
        for _ in 0..self.choosing.step(direction != 0, STEP_MS) {
            self.rules.choose(direction);
        }
        self.rules.step();
        while let Some(event) = self.rules.events.take_first() {
            sound.play(notes(event, self.rules.multiplier()));
            self.say(event);
        }
    }

    fn begin_lesson(&mut self, lesson: usize) {
        self.done_before = self.rules.done;
        if lesson == ZOMBIES {
            self.rules.prepare_zombies();
        }
    }

    fn has_learned(&mut self, lesson: usize) -> bool {
        match lesson {
            DONE_LESSON => self.rules.done >= self.done_before + 3,
            ZOMBIES => self.rules.zombies.is_empty(),
            _ => false,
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
    fn every_message_fits() {
        let mut game = Overclock::load(&Store::at(None, ""));
        let class = task::Class::Cpu;
        for event in [
            Event::Cold,
            Event::Hot,
            Event::Blocked,
            Event::CleanBurst,
            Event::HeatRises,
            Event::SpikeAhead(true),
            Event::SpikeAhead(false),
            Event::Combo(5),
            Event::Urgent(class, 999),
            Event::Reaped(12),
            Event::Wave(2),
            Event::Wave(3),
            Event::Wave(u32::MAX),
            Event::Missed,
            Event::TooHot,
        ] {
            game.forget_messages();
            game.say(event);
            assert!(!game.message.is_empty() && game.message.len() <= LONGEST && game.message_ms > 0, "{event:?}");
        }
        assert_eq!(game.message.capacity(), LONGEST);
        // These come all the time, or say all there is with their sound.
        game.forget_messages();
        game.message.clear();
        for event in [Event::Done, Event::Dispatched, Event::Reaped(0), Event::Reaped(1)] {
            game.say(event);
        }
        assert!(game.message_ms == 0 && game.message.is_empty());
    }

    #[test]
    fn nothing_hides_the_message_of_a_new_wave() {
        let mut game = Overclock::load(&Store::at(None, ""));
        let pass = |game: &mut Overclock, time: u32| (0..time.div_ceil(STEP_MS)).for_each(|_| game.pass_message());
        game.say(Event::Hot);
        for event in [Event::Wave(3), Event::Refused, Event::Hot] {
            game.say(event);
        }
        assert_eq!(game.message, "Load Wave 3: Tasks May Hang");
        pass(&mut game, MESSAGE_MS - 100);
        assert_eq!(game.message, "Load Wave 3: Tasks May Hang");
        // What cost something comes after it, and not the less important message that came later.
        pass(&mut game, 100);
        assert_eq!((game.message.as_str(), game.message_ms > 0), ("No Free PID", true));
        game.say(Event::Hot);
        assert_eq!(game.message, "L1 Cache Hit", "the others take turns at once");
        game.say(Event::Wave(4));
        game.say(Event::Refused);
        game.start(5, &Store::at(None, ""));
        pass(&mut game, 100);
        assert_eq!((game.message_ms, game.next), (0, None));
    }

    #[test]
    fn the_sound_of_a_task_that_is_done_climbs_with_the_combo() {
        let pitch = |multiplier| notes(Event::Done, multiplier)[0].from;
        assert!((1..5).all(|multiplier| pitch(multiplier + 1) > pitch(multiplier)));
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
