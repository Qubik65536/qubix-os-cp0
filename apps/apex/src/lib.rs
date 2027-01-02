//! Apex: races on eight circuits and six rally stages, in five classes of cars. This file has the menu, the keys, the sounds, the
//! guide, and how the sessions of a weekend follow each other.
//!
//! The roads are in track.rs, the racing line in line.rs, the cars in car.rs, and a session with its rivals in race.rs. The
//! picture is made in view.rs, body.rs and scene.rs. The pages around the game are those that the games share, in ../arcade.

mod body;
mod car;
mod line;
mod race;
mod scene;
mod track;
mod view;

use std::fmt::Write;

use arcade::guide::LAST;
use arcade::{put, Button, Choice, Game, Lesson, Note, Pad, Picture, Random, Shell, Sound, Store, Wave, STEP_MS};
use qubix::{Canvas, Hint, Rect, Theme};

use car::{Class, Hands, Input, CLASSES};
use race::{Event, Kind, Marks, Race, Setup, MARKS, MOST_CARS, PLAYER, SKILLS};
use scene::{write_time, Extras};
use track::{Layout, Track, CIRCUITS, STAGES};

const MESSAGE_MS: u32 = 1800;
/// Room for the longest one, so that none needs new memory in a race.
const LONGEST: usize = 48;
/// The board between two sessions takes no key for so long. The key was still meant for the car.
const CALM_MS: u32 = 900;

const LAMP: [Note; 1] = [Note::new(Wave::Square, 440.0, 440.0, 110, 0.25)];
const GO: [Note; 1] = [Note::new(Wave::Square, 880.0, 880.0, 320, 0.28)];
const LAP: [Note; 2] =
    [Note::new(Wave::Triangle, 784.0, 784.0, 80, 0.5), Note::new(Wave::Triangle, 1047.0, 1047.0, 160, 0.5)];
const BEST: [Note; 3] = [
    Note::new(Wave::Triangle, 784.0, 784.0, 80, 0.55),
    Note::new(Wave::Triangle, 988.0, 988.0, 80, 0.55),
    Note::new(Wave::Triangle, 1319.0, 1319.0, 220, 0.55),
];
const GAIN: [Note; 1] = [Note::new(Wave::Triangle, 880.0, 1175.0, 90, 0.4)];
const LOSS: [Note; 1] = [Note::new(Wave::Triangle, 440.0, 330.0, 110, 0.4)];
const WALL: [Note; 1] = [Note::new(Wave::Noise, 520.0, 130.0, 170, 0.7)];
const HIT: [Note; 1] = [Note::new(Wave::Noise, 800.0, 300.0, 90, 0.5)];
const GRASS: [Note; 1] = [Note::new(Wave::Noise, 400.0, 260.0, 160, 0.4)];
const LANDING: [Note; 1] = [Note::new(Wave::Noise, 300.0, 120.0, 120, 0.6)];
const SQUEAL: [Note; 1] = [Note::new(Wave::Noise, 2100.0, 1600.0, 140, 0.18)];
const BOOST: [Note; 1] = [Note::new(Wave::Noise, 900.0, 2600.0, 260, 0.3)];
const FINISH: [Note; 4] = [
    Note::new(Wave::Triangle, 784.0, 784.0, 90, 0.55),
    Note::new(Wave::Triangle, 988.0, 988.0, 90, 0.55),
    Note::new(Wave::Triangle, 1175.0, 1175.0, 90, 0.55),
    Note::new(Wave::Triangle, 1568.0, 1568.0, 360, 0.55),
];

const WON: &str = "You won the race.";
const PODIUM: &str = "You are on the podium.";
const RACED: &str = "The race is over.";
const LATE: &str = "Time is up.";

/// What a run is made of.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Plan {
    One(Kind),
    Weekend,
}

const PLANS: [(Plan, &str, &str, &str); 4] = [
    (Plan::One(Kind::Practice), "practice", "Practice", "Alone, with your best lap beside you."),
    (Plan::One(Kind::Qualifying), "qualifying", "Qualifying", "Two flying laps for the best time."),
    (Plan::One(Kind::Race), "race", "Race", "Three laps. The grid is drawn by lot."),
    (Plan::Weekend, "weekend", "Weekend", "Practice, qualifying and the race."),
];

/// The other cars: a whole grid, or one rival that is drawn by lot.
const RIVALS: [(usize, &str, &str, &str); 2] = [
    (MOST_CARS - 1, "grid", "Grid of 8", "Seven rivals. Who it is changes."),
    (1, "duel", "Duel", "One rival, and nobody knows who."),
];

/// The number of the entry that a file names, or another one.
fn find(name: Option<&str>, keys: impl Iterator<Item = &'static str>, or: usize) -> usize {
    name.and_then(|name| keys.into_iter().position(|key| key == name)).unwrap_or(or)
}

fn turn(index: &mut usize, by: i32, count: usize) {
    *index = (*index as i32 + by).rem_euclid(count as i32) as usize;
}

/// The marks of a lap as a line of text: the time and the place at each of them.
fn write_marks(marks: &Marks) -> String {
    marks.iter().map(|(time, offset)| format!("{time}:{offset}")).collect::<Vec<String>>().join(",")
}

/// Nothing if the text is not a whole lap, as anybody can change the file.
fn read_marks(text: &str) -> Option<Marks> {
    let mut marks = [(0, 0); MARKS];
    let mut parts = text.split(',');
    for mark in &mut marks {
        let (time, offset) = parts.next()?.split_once(':')?;
        *mark = (time.trim().parse().ok()?, offset.trim().parse().ok()?);
    }
    let is_in_order = marks.windows(2).all(|pair| pair[0].0 < pair[1].0);
    (parts.next().is_none() && is_in_order).then_some(marks)
}

struct Apex {
    class: usize,
    circuit: usize,
    stage: usize,
    plan: usize,
    rivals: usize,
    skill: usize,
    is_auto: bool,
    /// The track of the menu.
    chosen: Track,
    /// Where the best time and its marks stand in the file.
    best_key: String,
    ghost_key: String,

    race: Race,
    seed: u64,
    hands: Hands,
    /// The best time of the file, or 0, and the one of this run with its marks.
    record: u32,
    best: u32,
    best_marks: Option<Marks>,
    /// Milliseconds since the board between two sessions came.
    board: Option<u32>,
    is_over: bool,
    message: String,
    message_ms: u32,
    was_sliding: bool,
    was_boosting: bool,
    /// What the player did in this lesson: milliseconds on the brake, and corners behind the car.
    braked_ms: u32,
    lesson_place: f32,
}

impl Apex {
    fn class(&self) -> Class {
        CLASSES[self.class]
    }

    fn layout(&self) -> &'static Layout {
        if self.class() == Class::Rally {
            &STAGES[self.stage]
        } else {
            &CIRCUITS[self.circuit]
        }
    }

    fn plan(&self) -> Plan {
        PLANS[self.plan].0
    }

    /// The first session of a run.
    fn first(&self) -> Kind {
        match self.plan() {
            Plan::One(kind) => kind,
            Plan::Weekend => Kind::Practice,
        }
    }

    /// After a choice: the track of the menu, and the names in the file.
    fn choose(&mut self) {
        let layout = self.layout();
        if layout.key != self.chosen.layout.key {
            self.chosen = Track::new(layout);
        }
        let name = match (self.class() == Class::Rally, self.plan()) {
            // The qualifying of a stage is only its first part, so it has a best time of its own.
            (true, Plan::One(Kind::Qualifying)) => format!("split-{}", layout.key),
            (true, _) => format!("stage-{}", layout.key),
            _ => format!("lap-{}-{}", self.class().spec().key, layout.key),
        };
        self.ghost_key = format!("ghost-{name}");
        self.best_key = name;
    }

    fn setup(&self, kind: Kind, grid: [u8; MOST_CARS]) -> Setup {
        let rivals = if kind == Kind::Practice { 0 } else { RIVALS[self.rivals].0 };
        Setup { class: self.class(), kind, rivals, skill: SKILLS[self.skill], grid }
    }

    fn open(&mut self, kind: Kind, grid: [u8; MOST_CARS], ghost: Option<Marks>) {
        self.race = Race::new(Track::new(self.layout()), self.setup(kind, grid), self.seed, ghost);
        self.hands = Hands::default();
        (self.board, self.message_ms) = (None, 0);
        (self.was_sliding, self.was_boosting) = (false, false);
    }

    /// The qualifying of a stage within a weekend ends early, so its time is none of a stage.
    fn counts(&self) -> bool {
        !(self.race.is_rally() && self.race.setup.kind == Kind::Qualifying && self.plan() == Plan::Weekend)
    }

    fn say(&mut self, what: std::fmt::Arguments) {
        put(&mut self.message, what);
        self.message_ms = MESSAGE_MS;
    }

    fn say_time(&mut self, name: &str, time: u32) {
        let mut text = String::new();
        self.say(format_args!("{name} {}", write_time(&mut text, time, true)));
    }

    fn hear(&mut self, event: Event, sound: &Sound) {
        match event {
            Event::Lamp => sound.play(&LAMP),
            Event::Go => {
                sound.play(&GO);
                self.say(format_args!("Go"));
            }
            Event::Lap(time, true) => {
                let is_best = self.counts() && (self.record == 0 || time < self.record) && time <= self.best;
                sound.play(if is_best { &BEST } else { &LAP });
                let name = match (self.race.is_rally(), is_best) {
                    (true, true) => "Best Time",
                    (true, false) => "Time",
                    (false, true) => "Best Lap",
                    (false, false) => "Lap",
                };
                self.say_time(name, time);
            }
            Event::Lap(time, false) => {
                sound.play(&LAP);
                self.say_time("Lap Not Counted", time);
            }
            // The time of the lap is there already, and it matters more.
            Event::LastLap => _ = self.message.write_str(", Last Lap"),
            // The place stands at the top, and a message would hide the keys at each start.
            Event::Place(is_gain) => sound.play(if is_gain { &GAIN } else { &LOSS }),
            Event::OffTrack => {
                sound.play(&GRASS);
                if self.race.track.is_ring && self.race.player().laps < self.race.setup.kind.laps() {
                    self.say(format_args!("Off the Road, Lap Doesn't Count"));
                }
            }
            Event::Wall => sound.play(&WALL),
            Event::Hit => sound.play(&HIT),
            Event::Landing => sound.play(&LANDING),
            Event::Finish => sound.play(&FINISH),
        }
    }

    fn input(&mut self, pad: &mut Pad) -> Input {
        while pad.take().is_some() {}
        let (space, enter) = (pad.is_down(Button::Space), pad.is_down(Button::Enter));
        let down = pad.is_down(Button::Down);
        // With the gas by itself both keys of the right thumb brake. By hand the larger one is the gas.
        let (gas, brake) = match self.is_auto {
            true => (true, space || enter || down),
            false => (space || pad.is_down(Button::Up), enter || down),
        };
        self.hands.follow(Input {
            steer: pad.axis(Button::Left, Button::Right) as f32,
            gas: gas as u8 as f32,
            brake: brake as u8 as f32,
            extra: pad.is_down(Button::Letter('k')) || pad.is_down(Button::Letter('l')),
        })
    }

    /// The session is over: the board of a weekend comes, or the end.
    fn finish(&mut self) {
        let is_late = self.race.is_late();
        self.race.run_out();
        if self.plan() == Plan::Weekend && self.race.setup.kind != Kind::Race && !is_late {
            self.board = Some(0);
        } else {
            self.is_over = true;
        }
    }

    /// The next session of a weekend. Who was fastest in the qualifying starts first.
    fn go_on(&mut self) {
        let ghost = self.best_marks.or(self.race.ghost).filter(|_| self.race.track.is_ring);
        match self.race.setup.kind {
            Kind::Practice => self.open(Kind::Qualifying, std::array::from_fn(|index| index as u8), ghost),
            _ => self.open(Kind::Race, self.race.order, ghost),
        }
    }

    fn step_board(&mut self, shown: u32, pad: &mut Pad) {
        self.board = Some(shown + STEP_MS);
        while let Some(button) = pad.take() {
            if button == Button::Enter && shown >= CALM_MS {
                return self.go_on();
            }
        }
    }

    fn extras(&self) -> Extras {
        let is_practice = self.race.setup.kind == Kind::Practice;
        Extras { has_line: is_practice || self.skill == 0, has_ghost: is_practice }
    }
}

impl Game for Apex {
    const TITLE: &'static str = "Apex";
    const FILE: &'static str = "apex.conf";
    const ABOUT: &'static str = "What Apex keeps: the choices, the sound, and the best times with their laps.";
    const AIM: [&'static str; 2] = ["Brake, turn in, and touch the apex.", "Win a race, or a whole weekend."];
    const CHOICES: usize = 6;
    const ENDS: &'static [&'static str] = &[
        WON,
        PODIUM,
        RACED,
        "Qualifying is over.",
        "Practice is over.",
        "You won the stage.",
        "The stage is over.",
        LATE,
    ];
    const SCORE: &'static str = "Time";
    const IS_LESS_BETTER: bool = true;
    const LESSONS: &'static [Lesson] = &[
        Lesson::read(&[
            "You race on real roads, seen from",
            "behind your car. The car follows the",
            "road, and you choose where on it.",
        ]),
        Lesson::keys(
            &["Z and C steer. A and D do the same.", "In a bend, steer towards its inside."],
            "Press Z, and then C.",
            &[Button::Left, Button::Right],
        ),
        Lesson::game(
            &[
                "A sign shows each corner. More arrows",
                "mean a tighter one. It lights up when",
                "you are too fast. Then hold Space.",
            ],
            "Hold Space to brake for a corner.",
        ),
        Lesson::game(
            &[
                "The marks on the road show the best",
                "way: from the outside to the inside",
                "and out again. Brake where they glow.",
            ],
            "Follow the marks for two corners.",
        ),
        Lesson::read(&[
            "On the grass you have little grip,",
            "and that lap doesn't count. Close",
            "behind another car you catch up.",
        ]),
        Lesson::read(&[
            "K is the handbrake of a rally car,",
            "for hairpins. F1 and Hypercar have a",
            "boost there, and braking fills it.",
        ]),
        LAST,
    ];

    fn load(store: &Store) -> Apex {
        let class = find(store.text("class"), CLASSES.iter().map(|class| class.spec().key), 1);
        let circuit = find(store.text("circuit"), CIRCUITS.iter().map(|layout| layout.key), 0);
        let stage = find(store.text("stage"), STAGES.iter().map(|layout| layout.key), 0);
        let skill = find(store.text("skill"), SKILLS.iter().map(|skill| skill.key), 0);
        let layout = if CLASSES[class] == Class::Rally { &STAGES[stage] } else { &CIRCUITS[circuit] };
        let setup = Setup {
            class: CLASSES[class],
            kind: Kind::Practice,
            rivals: 0,
            skill: SKILLS[skill],
            grid: [0; MOST_CARS],
        };
        let mut apex = Apex {
            class,
            circuit,
            stage,
            plan: find(store.text("session"), PLANS.iter().map(|plan| plan.1), 2),
            rivals: find(store.text("rivals"), RIVALS.iter().map(|rivals| rivals.1), 0),
            skill,
            is_auto: store.switch("auto-gas", true),
            chosen: Track::new(layout),
            best_key: String::new(),
            ghost_key: String::new(),
            race: Race::new(Track::new(layout), setup, 1, None),
            seed: 1,
            hands: Hands::default(),
            record: 0,
            best: 0,
            best_marks: None,
            board: None,
            is_over: false,
            message: String::with_capacity(LONGEST),
            message_ms: 0,
            was_sliding: false,
            was_boosting: false,
            braked_ms: 0,
            lesson_place: 0.0,
        };
        apex.choose();
        apex
    }

    fn choice(&self, row: usize) -> Choice {
        match row {
            0 => Choice { name: "Class", value: self.class().spec().name, about: self.class().spec().about },
            1 => Choice { name: "Track", value: self.layout().name, about: self.layout().about },
            2 => Choice { name: "Session", value: PLANS[self.plan].2, about: PLANS[self.plan].3 },
            3 => Choice { name: "Rivals", value: RIVALS[self.rivals].2, about: RIVALS[self.rivals].3 },
            4 => Choice { name: "Skill", value: SKILLS[self.skill].name, about: SKILLS[self.skill].about },
            _ if self.is_auto => Choice { name: "Gas", value: "Auto", about: "You steer and brake. Space brakes." },
            _ => Choice { name: "Gas", value: "By Hand", about: "Hold Space for gas. Enter brakes." },
        }
    }

    fn change(&mut self, row: usize, by: i32, store: &mut Store) {
        match row {
            0 => {
                turn(&mut self.class, by, CLASSES.len());
                store.set("class", self.class().spec().key);
            }
            1 if self.class() == Class::Rally => {
                turn(&mut self.stage, by, STAGES.len());
                store.set("stage", self.layout().key);
            }
            1 => {
                turn(&mut self.circuit, by, CIRCUITS.len());
                store.set("circuit", self.layout().key);
            }
            2 => {
                turn(&mut self.plan, by, PLANS.len());
                store.set("session", PLANS[self.plan].1);
            }
            3 => {
                turn(&mut self.rivals, by, RIVALS.len());
                store.set("rivals", RIVALS[self.rivals].1);
            }
            4 => {
                turn(&mut self.skill, by, SKILLS.len());
                store.set("skill", SKILLS[self.skill].key);
            }
            _ => {
                self.is_auto = !self.is_auto;
                store.set_switch("auto-gas", self.is_auto);
            }
        }
        self.choose();
    }

    fn best_key(&self) -> &str {
        &self.best_key
    }

    fn hints(&self) -> &'static [Hint<'static>] {
        const STEER: Hint = Hint { key: "Z/C", action: "Steer" };
        const BRAKE: Hint = Hint { key: "Spc", action: "Brake" };
        const GAS: Hint = Hint { key: "Spc", action: "Gas" };
        const PAUSE: Hint = Hint { key: "P", action: "Pause" };
        const SLIDE: Hint = Hint { key: "K", action: "Slide" };
        const PUSH: Hint = Hint { key: "K", action: "Boost" };
        match (self.is_auto, self.class() == Class::Rally, self.class().spec().has_boost) {
            (true, true, _) => &[STEER, BRAKE, SLIDE, PAUSE],
            (true, _, true) => &[STEER, BRAKE, PUSH, PAUSE],
            (true, ..) => &[STEER, BRAKE, PAUSE],
            (_, true, _) => &[STEER, GAS, SLIDE, PAUSE],
            (_, _, true) => &[STEER, GAS, PUSH, PAUSE],
            _ => &[STEER, GAS, PAUSE],
        }
    }

    fn keys(&self) -> &'static [(&'static str, &'static str)] {
        match self.is_auto {
            true => &[
                ("Z/C", "Steer. So do A and D."),
                ("Spc", "Brake. So do Enter, X and S."),
                ("K", "Handbrake or boost. So does L."),
            ],
            false => &[
                ("Z/C", "Steer. So do A and D."),
                ("Spc", "Gas. So do F and W."),
                ("Ent", "Brake. So do X and S."),
                ("K", "Handbrake or boost. So does L."),
            ],
        }
    }

    fn start(&mut self, seed: u64, store: &Store) {
        self.seed = seed;
        self.record = store.number(&self.best_key);
        (self.best, self.best_marks, self.is_over) = (0, None, false);
        let ghost = store.text(&self.ghost_key).and_then(read_marks).filter(|_| self.record > 0);
        // Who starts where is drawn by lot, among those who take part.
        let mut grid: [u8; MOST_CARS] = std::array::from_fn(|index| index as u8);
        let (mut random, count) = (Random::new(seed ^ 0x6772_6964), 1 + RIVALS[self.rivals].0);
        for index in (1..count).rev() {
            grid.swap(index, random.below(index as u32 + 1) as usize);
        }
        self.open(self.first(), grid, ghost);
    }

    fn step(&mut self, pad: &mut Pad, sound: &Sound) {
        self.message_ms = self.message_ms.saturating_sub(STEP_MS);
        if let Some(shown) = self.board {
            return self.step_board(shown, pad);
        }
        if self.is_over {
            return;
        }
        let input = self.input(pad);
        self.braked_ms += if input.brake > 0.0 { STEP_MS } else { 0 };
        self.race.step(input);
        if let Some(marks) = self.race.new_best.take().filter(|_| self.counts()) {
            let time = self.race.player().best;
            if self.best == 0 || time < self.best {
                (self.best, self.best_marks) = (time, Some(marks));
            }
        }
        while let Some(event) = self.race.events.take_first() {
            self.hear(event, sound);
        }
        let car = &self.race.player().car;
        let is_sliding = car.slide > 0.12 || car.has_handbrake;
        if is_sliding && !self.was_sliding {
            sound.play(&SQUEAL);
        }
        if car.is_boosting && !self.was_boosting {
            sound.play(&BOOST);
        }
        (self.was_sliding, self.was_boosting) = (is_sliding, car.is_boosting);
        if self.race.is_over() {
            self.finish();
        }
    }

    fn let_go(&mut self) {
        self.hands = Hands::default();
    }

    /// The guide always has the same road and car, and the line lies on it.
    fn begin_lesson(&mut self, lesson: usize) {
        if lesson == 0 {
            self.is_auto = true;
            let setup =
                Setup { class: Class::Gt3, kind: Kind::Practice, rivals: 0, skill: SKILLS[0], grid: [0; MOST_CARS] };
            self.race = Race::new(Track::new(&CIRCUITS[0]), setup, 1, None);
            self.board = None;
        }
        (self.braked_ms, self.lesson_place) = (0, self.race.player().car.place);
    }

    fn has_learned(&mut self, lesson: usize) -> bool {
        match lesson {
            2 => self.braked_ms >= 600,
            _ => {
                let (from, to) = (self.lesson_place, self.race.player().car.place);
                let corners = self.race.track.corners.iter();
                // Counted also in the laps after the first one.
                let length = self.race.track.length;
                corners.filter(|corner| ((corner.end - from).rem_euclid(length)) < to - from).count() >= 2
            }
        }
    }

    fn end(&self) -> Option<&'static str> {
        if !self.is_over {
            return None;
        }
        let place = self.race.place_of(PLAYER);
        Some(match (self.race.setup.kind, self.race.is_rally()) {
            _ if self.race.player().finish.is_none() => LATE,
            (Kind::Practice, _) => "Practice is over.",
            (Kind::Qualifying, _) => "Qualifying is over.",
            (Kind::Race, true) if place == 1 => "You won the stage.",
            (Kind::Race, true) => "The stage is over.",
            _ if place == 1 => WON,
            _ if place <= 3 && self.race.drivers.len() > 3 => PODIUM,
            _ => RACED,
        })
    }

    fn score(&self) -> u32 {
        self.best
    }

    fn write_score<'a>(&self, text: &'a mut String, score: u32, _room: usize) -> &'a str {
        write_time(text, score, true)
    }

    fn write_title(&self, text: &mut String) {
        let kind = match self.race.setup.kind {
            Kind::Practice => "Practice",
            Kind::Qualifying => "Qualifying",
            Kind::Race => "Race",
        };
        let _ = write!(text, "{} {kind}", self.race.track.layout.name);
    }

    fn write_result(&self, text: &mut String) {
        let race = &self.race;
        let _ = match race.setup.kind {
            Kind::Practice if race.track.is_ring => {
                write!(text, "{} of {} Laps", race.player().laps, race.setup.kind.laps())
            }
            Kind::Practice => write!(text, "{:.0}% of the Stage", race.part() * 100.0),
            _ => write!(text, "Place {} of {}", race.place_of(PLAYER), race.drivers.len()),
        };
    }

    /// Only the marks of the time that stands in the file, which the shell has just brought up to date.
    fn keep(&mut self, store: &mut Store) -> bool {
        let Some(marks) = self.best_marks.filter(|_| self.best > 0 && store.number(&self.best_key) == self.best) else {
            return false;
        };
        let text = write_marks(&marks);
        let is_new = store.text(&self.ghost_key) != Some(text.as_str());
        if is_new {
            store.set(&self.ghost_key, text);
        }
        is_new
    }

    fn draw(&self, picture: &mut Picture, theme: &Theme) {
        scene::draw(picture, &self.race, &self.extras(), theme);
        if self.board.is_some() {
            scene::draw_board(picture, theme);
        }
    }

    fn message(&self) -> &str {
        match self.board {
            Some(shown) if shown >= CALM_MS => "Press Enter for the next session.",
            _ if self.message_ms > 0 && self.board.is_none() => &self.message,
            _ => "",
        }
    }

    fn write(&self, canvas: &mut Canvas, theme: &Theme, _best: u32, text: &mut String) {
        if self.board.is_some() {
            scene::write_board(canvas, &self.race, theme, text);
        } else {
            scene::write(canvas, &self.race, theme, text);
        }
    }

    fn draw_sample(&self, picture: &mut Picture, area: Rect, theme: &Theme) {
        scene::draw_sample(picture, &self.chosen, self.class(), area, theme);
    }
}

type App = Shell<Apex>;

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::*;
    use arcade::testing;
    use qubix::{key, text_width, Key, Render};

    fn steps(game: &mut Apex, pad: &mut Pad, seconds: f32) {
        for _ in 0..(seconds / arcade::STEP) as u32 {
            game.step(pad, &Sound::silent());
            pad.settle();
        }
    }

    /// Lets the driver with two thumbs bring the session to its end.
    fn drive(game: &mut Apex) {
        let mut thumbs = race::tests::Thumbs::new(8, 0.84);
        let kind = game.race.setup.kind;
        while !game.is_over && game.board.is_none() && game.race.setup.kind == kind {
            let input = thumbs.drive(&game.race);
            let mut pad = Pad::default();
            for (is_down, letter) in [(input.steer < 0.0, 'z'), (input.steer > 0.0, 'c'), (input.brake > 0.0, 'x')] {
                if is_down {
                    pad.handle(&Key::typed(letter));
                }
            }
            game.step(&mut pad, &Sound::silent());
        }
    }

    /// A game with the lines of a file.
    fn with(conf: &str) -> (Apex, Store) {
        let mut store = Store::at(None, "");
        for (key, value) in conf.lines().filter_map(|line| line.split_once(' ')) {
            store.set(key, value);
        }
        (Apex::load(&store), store)
    }

    #[test]
    fn it_stands_what_every_game_has_to_stand() {
        testing::exercise::<Apex>();
    }

    #[test]
    fn a_weekend_goes_from_the_practice_to_the_race_and_the_best_times_make_the_grid() {
        let (mut game, store) = with("session weekend\nskill easy\n");
        game.start(3, &store);
        assert_eq!((game.race.setup.kind, game.race.drivers.len()), (Kind::Practice, 1));
        drive(&mut game);
        assert!(game.board.is_some() && game.end().is_none());
        let mut pad = Pad::default();
        // A press that was still meant for the car does nothing.
        pad.handle(&Key::named(key::ENTER));
        steps(&mut game, &mut pad, 0.1);
        assert!(game.board.is_some() && game.message().is_empty());
        steps(&mut game, &mut pad, 1.0);
        assert!(!game.message().is_empty());
        let go_on = |game: &mut Apex| {
            steps(game, &mut Pad::default(), 1.0);
            let mut pad = Pad::default();
            pad.handle(&Key::named(key::ENTER));
            steps(game, &mut pad, 0.02);
        };
        go_on(&mut game);
        assert_eq!((game.race.setup.kind, game.race.drivers.len()), (Kind::Qualifying, MOST_CARS));
        drive(&mut game);
        let order = game.race.order;
        go_on(&mut game);
        assert_eq!((game.race.setup.kind, game.race.setup.grid), (Kind::Race, order));
        assert_eq!(game.race.order, order, "everybody stands where they qualified");
        drive(&mut game);
        assert!(game.end().is_some() && game.score() > 0);
    }

    #[test]
    fn the_weekend_of_a_stage_keeps_only_the_time_of_the_whole_stage() {
        let (mut game, store) = with("class rally\nstage high-pass\nsession weekend\n");
        game.start(3, &store);
        drive(&mut game);
        let whole = game.score();
        game.go_on();
        drive(&mut game);
        assert!(game.race.player().best < whole && game.score() == whole);
    }

    #[test]
    fn each_class_and_track_has_its_own_best_time() {
        let (mut game, mut store) = with("");
        let mut keys = Vec::new();
        for _ in 0..CLASSES.len() {
            for _ in 0..if game.class() == Class::Rally { STAGES.len() } else { CIRCUITS.len() } {
                keys.push(game.best_key().to_string());
                game.change(1, 1, &mut store);
            }
            game.change(0, 1, &mut store);
        }
        let count = keys.len();
        keys.sort();
        keys.dedup();
        assert_eq!((count, keys.len()), (4 * CIRCUITS.len() + STAGES.len(), count));
        // The choices come back from the file.
        game.change(0, 2, &mut store);
        game.change(1, 3, &mut store);
        let again = Apex::load(&store);
        assert_eq!((again.best_key(), again.chosen.layout.key), (game.best_key(), game.chosen.layout.key));
        // The first part of a stage isn't the stage.
        let (split, _) = with("class rally\nsession qualifying\n");
        assert_eq!(split.best_key(), "split-lakes");
    }

    #[test]
    fn a_best_lap_is_kept_and_drives_along_the_next_time() {
        let (mut game, mut store) = with("session practice\n");
        game.start(1, &store);
        assert!(game.race.ghost.is_none());
        drive(&mut game);
        assert!(!game.keep(&mut store), "the time has to be in the file first");
        store.set_least(game.best_key(), game.score());
        assert!(game.keep(&mut store) && !game.keep(&mut store));
        game.start(2, &store);
        assert!(game.race.ghost.is_some());
        game.change(1, 1, &mut store);
        game.start(2, &store);
        assert!(game.race.ghost.is_none(), "another track has its own lap");
    }

    #[test]
    fn marks_come_back_from_the_file_as_they_were_and_broken_ones_do_not() {
        let mut marks: Marks = [(0, 0); MARKS];
        for (index, mark) in marks.iter_mut().enumerate() {
            *mark = (index as u32 * 1997, index as i8 - 12);
        }
        let text = write_marks(&marks);
        assert_eq!(read_marks(&text), Some(marks));
        for broken in ["", "1:2", &format!("{text},99999:1"), &text.replace("1997:", "x:")] {
            assert!(read_marks(broken).is_none(), "{broken}");
        }
        assert!(read_marks(&text.replacen("0:", "5000:", 1)).is_none(), "time doesn't go back");
    }

    #[test]
    fn every_message_fits_and_needs_no_new_memory() {
        let (mut game, store) = with("");
        game.start(1, &store);
        for event in [
            Event::Go,
            Event::Lap(599_999, true),
            Event::LastLap,
            Event::Lap(599_999, false),
            Event::LastLap,
            Event::OffTrack,
        ] {
            game.hear(event, &Sound::silent());
            assert!(!game.message.is_empty() && text_width(game.message()) <= 304, "{}", game.message);
        }
        assert_eq!(game.message.capacity(), LONGEST);
    }

    #[test]
    fn the_left_hand_steers_and_each_key_of_the_right_one_does_what_the_page_says() {
        let input = |conf: &str, keys: &[Key]| {
            let (mut game, _) = with(conf);
            let mut pad = Pad::default();
            keys.iter().for_each(|key| pad.handle(key));
            let input = game.input(&mut pad);
            (input.steer, input.gas > 0.0, input.brake > 0.0, input.extra)
        };
        let (space, enter) = (Key::named(key::SPACE), Key::named(key::ENTER));
        for brake in [space, enter, Key::typed('x'), Key::typed('s')] {
            assert_eq!(input("", &[Key::typed('z'), brake]), (-1.0, false, true, false));
        }
        for gas in [space, Key::typed('f'), Key::typed('w')] {
            assert_eq!(input("auto-gas off\n", &[Key::typed('d'), gas]), (1.0, true, false, false));
        }
        for brake in [enter, Key::typed('x'), Key::typed('s')] {
            assert_eq!(input("auto-gas off\n", &[space, brake]), (0.0, false, true, false), "the brake is stronger");
        }
        for extra in ['k', 'l'] {
            assert_eq!(input("", &[Key::typed(extra)]), (0.0, true, false, true));
        }
    }

    #[test]
    fn the_guide_waits_for_the_brake_and_for_two_corners() {
        let (mut game, store) = with("class rally\nauto-gas off\n");
        game.start(1, &store);
        game.begin_lesson(0);
        assert_eq!((game.race.setup.class, game.race.track.is_ring), (Class::Gt3, true));
        game.begin_lesson(2);
        steps(&mut game, &mut Pad::default(), 0.5);
        assert!(!game.has_learned(2));
        let mut pad = Pad::default();
        pad.handle(&Key::named(key::SPACE));
        steps(&mut game, &mut pad, 0.7);
        assert!(game.has_learned(2));
        game.begin_lesson(3);
        assert!(!game.has_learned(3));
        drive(&mut game);
        assert!(game.has_learned(3));
    }

    #[test]
    fn a_race_that_is_paused_stands_still() {
        let mut shell = testing::shell::<Apex>();
        testing::tap(&mut shell, Key::named(key::ENTER));
        (0..200).for_each(|_| _ = shell.tick(32));
        let place = shell.game.race.player().car.place;
        testing::tap(&mut shell, Key::named(key::ESC));
        (0..50).for_each(|_| _ = shell.tick(32));
        assert_eq!(shell.game.race.player().car.place, place);
        testing::tap(&mut shell, Key::named(key::ESC));
        (0..50).for_each(|_| _ = shell.tick(32));
        assert!(shell.game.race.player().car.place > place);
    }
}
