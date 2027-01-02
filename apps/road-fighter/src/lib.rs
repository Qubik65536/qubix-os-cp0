//! Road Fighter: race up a road through traffic, and catch the fuel cars before the tank is empty.
//!
//! This file has the keys, the pages, the sounds and what is kept. The race itself is in race.rs, which knows neither a
//! screen nor a key.

mod art;
mod controls;
#[cfg(test)]
mod driver;
mod effects;
mod panel;
mod race;
mod road;
mod scene;
mod stage;
mod traffic;

use arcade::guide::{self, Answer};
use arcade::{pause, ui};
use arcade::{
    Button, Direction, Guide, Lesson, Note, PauseMenu, Picture, Random, Sound, Store, Wave, Wish, HEIGHT, WIDTH,
};
use qubix::{cap_height, key, text_width, Action, Canvas, Context, Font, Hint, Key, Rect, Render, Theme};

use controls::{Controls, Driving};
use effects::{Effects, Message};
use panel::Card;
use race::{Event, Phase, Race, FULL, STEP_MS};
use scene::{Inks, Scene};
use stage::LEVELS;
use traffic::{Kind, Thing};

const TITLE: &str = "Road Fighter";
/// About 30 pictures a second.
const TICK_MS: u32 = 33;
/// After a longer pause the race goes on where it was, and doesn't jump.
const MOST_MS: u32 = 100;
/// A race begins and goes on with half a step of time in hand. So a tick that comes a little early or late makes three steps too,
/// and the road moves evenly.
const IN_HAND_MS: u32 = STEP_MS / 2;
/// Enter starts the next race only so long after the end, because it may still be on its way to the brake.
const CALM_MS: u32 = 600;
/// The sounds. All are short, and none repeats by itself.
const PASS: [Note; 1] = [Note::new(Wave::Noise, 5200.0, 1500.0, 130, 0.3)];
const SKID: [Note; 2] =
    [Note::new(Wave::Noise, 2600.0, 3400.0, 120, 0.4), Note::new(Wave::Noise, 3400.0, 2000.0, 200, 0.3)];
const CAUGHT: [Note; 1] = [Note::new(Wave::Triangle, 520.0, 780.0, 90, 0.4)];
const SPIN: [Note; 1] = [Note::new(Wave::Noise, 3000.0, 900.0, 420, 0.4)];
const CRASH: [Note; 2] =
    [Note::new(Wave::Noise, 1500.0, 300.0, 180, 0.9), Note::new(Wave::Noise, 420.0, 90.0, 420, 0.7)];
const FUEL: [Note; 2] =
    [Note::new(Wave::Triangle, 660.0, 660.0, 70, 0.6), Note::new(Wave::Triangle, 990.0, 990.0, 130, 0.6)];
const CHECKPOINT: [Note; 4] = [
    Note::new(Wave::Triangle, 523.0, 523.0, 90, 0.6),
    Note::new(Wave::Triangle, 659.0, 659.0, 90, 0.6),
    Note::new(Wave::Triangle, 784.0, 784.0, 90, 0.6),
    Note::new(Wave::Triangle, 1047.0, 1047.0, 260, 0.6),
];
const LOW_FUEL: [Note; 3] = [
    Note::new(Wave::Triangle, 440.0, 440.0, 90, 0.6),
    Note::new(Wave::Triangle, 440.0, 440.0, 60, 0.0),
    Note::new(Wave::Triangle, 440.0, 440.0, 90, 0.6),
];
const LIGHT: [Note; 1] = [Note::new(Wave::Triangle, 440.0, 440.0, 90, 0.5)];
const GO: [Note; 1] = [Note::new(Wave::Triangle, 880.0, 880.0, 220, 0.5)];
const OVER: [Note; 3] = [
    Note::new(Wave::Triangle, 440.0, 415.0, 150, 0.5),
    Note::new(Wave::Triangle, 349.0, 330.0, 150, 0.5),
    Note::new(Wave::Triangle, 262.0, 247.0, 340, 0.5),
];

const OVER_CARD: Card = Card { x: 72, y: 30, width: 176, height: 106 };

/// The lesson of the guide for which a fuel car comes.
const FUEL_CAR: usize = 3;
const LESSONS: &[Lesson] = &[
    Lesson::read(&[
        "Race up the road through the traffic.",
        "You race against an empty tank: fuel",
        "falls all the time, and it falls",
        "faster when you are fast.",
    ]),
    Lesson::keys(
        &["Z and C steer. So do A and D.", "Hold a key to go on to that side."],
        "Steer with Z, and then with C.",
        &[Button::Left, Button::Right],
    ),
    Lesson::keys(
        &["The car accelerates by itself.", "Space brakes, under your right thumb.", "X and S brake too."],
        "Hold Space to brake.",
        &[Button::Space],
    ),
    Lesson::game(
        &[
            "A car that blinks and carries a can",
            "is a fuel car. Drive into it, and",
            "you get fuel. Each one more without",
            "a miss gives more points.",
        ],
        "Drive into the fuel car.",
    ),
    Lesson::read(&[
        "Signs at the top say what comes:",
        "an arrow is a car, a drop is fuel,",
        "and a triangle is oil, a rock or",
        "road works. Leave that lane.",
    ]),
    Lesson::read(&[
        "If the car slides, steer against it",
        "at once, and you catch it. Else it",
        "spins, and that costs fuel.",
    ]),
    Lesson::read(&[
        "In the menu, F and X choose how you",
        "drive. With Thumb Gas you hold Space",
        "for the gas, and Enter brakes.",
    ]),
    guide::LAST,
];

/// The notes of an event, if it has a sound.
fn notes(event: Event) -> Option<&'static [Note]> {
    Some(match event {
        Event::Light => &LIGHT,
        Event::Go => &GO,
        Event::Passed(_, true) => &PASS,
        Event::Skid => &SKID,
        Event::Caught(_) => &CAUGHT,
        Event::Spin => &SPIN,
        Event::Crash => &CRASH,
        Event::Fuel(_) => &FUEL,
        Event::Checkpoint(_) => &CHECKPOINT,
        Event::LowFuel => &LOW_FUEL,
        Event::Over => &OVER,
        Event::Passed(_, false) | Event::Missed | Event::Empty | Event::Lap => return None,
    })
}

/// Which page is open. The race stays behind a pause and behind the end.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Page {
    Start,
    Race,
    Paused,
    Over,
}

/// The guide, and what it took the place of.
struct Practice {
    guide: Guide,
    /// The race that waits behind it, with its page, its effects and its driving.
    aside: Box<(Race, Page, Effects, Driving)>,
    has_fuel: bool,
}

struct App {
    store: Store,
    /// The last time that something should have been kept, it was.
    is_saved: bool,
    sound: Sound,
    random: Random,
    level: usize,
    page: Page,
    pause_menu: PauseMenu,
    /// The guide, whose race is in `race` meanwhile.
    practice: Option<Practice>,
    /// The card with the keys, over any page.
    has_card: bool,
    race: Race,
    effects: Effects,
    controls: Controls,
    /// Milliseconds that no step was made for yet.
    rest: u32,
    /// Milliseconds after the end until Enter starts a race.
    calm: u32,
    is_new_best: bool,
    /// The best score before this race.
    best_before: u32,
    scene: Scene,
    picture: Picture,
}

impl App {
    fn new(store: Store, sound: Sound, random: Random) -> App {
        let level = store.text("level").and_then(|name| LEVELS.iter().position(|level| level.key == name)).unwrap_or(0);
        let controls = Controls::new(Driving::load(&store));
        let mut app = App {
            store,
            is_saved: true,
            sound,
            random,
            level,
            page: Page::Start,
            pause_menu: PauseMenu::default(),
            practice: None,
            has_card: false,
            race: Race::new(1, &LEVELS[level]),
            effects: Effects::new(1),
            controls,
            rest: 0,
            calm: 0,
            is_new_best: false,
            best_before: 0,
            scene: Scene::new(),
            picture: Picture::new(),
        };
        if Guide::is_new(&app.store) {
            app.open_guide();
        }
        app
    }

    fn save(&mut self) {
        self.is_saved = self.store.save();
    }

    fn start(&mut self) {
        let level = &LEVELS[self.level];
        self.race = Race::new(self.random.bits().into(), level);
        self.effects = Effects::new(self.random.bits().into());
        self.best_before = self.store.number(level.best_key);
        self.is_new_best = false;
        self.rest = IN_HAND_MS;
        // What is still down belongs to the start screen, and drives nothing until it goes down again.
        self.controls.clear();
        self.page = Page::Race;
    }

    /// Keeps the score if it is the best one, at the end and when the race is left.
    fn keep_score(&mut self) {
        self.is_new_best = self.store.set_best(self.race.level.best_key, self.race.score);
        // What couldn't be saved before is tried again too.
        if self.is_new_best || !self.is_saved {
            self.save();
        }
    }

    fn change_level(&mut self, by: i32) {
        self.level = (self.level as i32 + by).rem_euclid(LEVELS.len() as i32) as usize;
        self.store.set("level", LEVELS[self.level].key);
        self.save();
    }

    fn change_driving(&mut self) {
        self.controls.driving = self.controls.driving.other();
        self.controls.driving.keep(&mut self.store);
        self.save();
    }

    fn change_sound(&mut self) {
        self.sound.is_on = !self.sound.is_on;
        self.store.set_switch("sound", self.sound.is_on);
        self.save();
        self.sound.play(&LIGHT);
        self.effects.say(Message::Text(match (self.sound.is_on, self.is_saved) {
            (true, true) => "Sound On",
            (false, true) => "Sound Off",
            (true, false) => "Sound On, Not Saved",
            (false, false) => "Sound Off, Not Saved",
        }));
    }

    fn pause(&mut self) {
        if self.page == Page::Race {
            self.pause_menu = PauseMenu::default();
            self.page = Page::Paused;
        }
    }

    fn resume(&mut self) {
        self.page = Page::Race;
        self.rest = IN_HAND_MS;
        self.controls.forget();
    }

    fn leave(&mut self) {
        self.keep_score();
        self.page = Page::Start;
    }

    /// A race for practice at the easiest level, without the lights. The car accelerates by itself, as the lessons say.
    fn start_practice(&mut self) {
        self.race = Race::new(self.random.bits().into(), &LEVELS[0]);
        self.race.phase = Phase::Running;
        self.effects = Effects::new(self.random.bits().into());
        self.controls.driving = Driving::Auto;
        self.begin_lesson();
    }

    /// Puts a fuel car on the road, not far ahead, if there is none.
    fn send_fuel_car(&mut self) {
        let y = self.race.place.y;
        let has_one = self.race.traffic.things.iter().any(|thing| thing.kind == Kind::Fuel && thing.y > y - 30.0);
        if !has_one {
            self.race.traffic.things.push(Thing::new(Kind::Fuel, y + 260.0, 0, 190.0));
        }
    }

    fn begin_lesson(&mut self) {
        self.controls.clear();
        self.rest = IN_HAND_MS;
        self.race.fuel = FULL;
        if let Some(practice) = &mut self.practice {
            practice.has_fuel = false;
        }
    }

    fn open_guide(&mut self) {
        self.has_card = false;
        let race = std::mem::replace(&mut self.race, Race::new(1, &LEVELS[0]));
        let effects = std::mem::replace(&mut self.effects, Effects::new(1));
        let aside = Box::new((race, self.page, effects, self.controls.driving));
        self.practice = Some(Practice { guide: Guide::new(LESSONS), aside, has_fuel: false });
        self.page = Page::Race;
        self.start_practice();
    }

    /// The race and the page from before are back.
    fn close_guide(&mut self) {
        let Some(practice) = self.practice.take() else { return };
        (self.race, self.page, self.effects, self.controls.driving) = *practice.aside;
        self.controls.clear();
        if Guide::is_new(&self.store) {
            Guide::keep(&mut self.store);
            self.save();
        }
    }

    fn press_in_guide(&mut self, key: &Key) {
        let Some(practice) = &mut self.practice else { return };
        match practice.guide.press(key) {
            Answer::Stay => self.controls.clear(),
            // The controls have the key already.
            Answer::Play => {}
            Answer::Begin => self.begin_lesson(),
            Answer::Leave => self.close_guide(),
        }
    }

    fn update_guide(&mut self, elapsed_ms: u32) {
        if self.is_running() {
            if self.practice.as_ref().is_some_and(|practice| practice.guide.lesson() == FUEL_CAR && !practice.has_fuel)
            {
                self.send_fuel_car();
            }
            self.run(elapsed_ms);
            if self.page == Page::Over {
                self.page = Page::Race;
                if let Some(practice) = &mut self.practice {
                    practice.guide.fail();
                }
                return self.start_practice();
            }
        }
        let Some(practice) = &mut self.practice else { return };
        if practice.guide.pass(elapsed_ms, practice.has_fuel) == Answer::Begin {
            self.begin_lesson();
        }
    }

    /// Whether the race goes on now.
    fn is_running(&self) -> bool {
        self.page == Page::Race
            && !self.has_card
            && self.practice.as_ref().is_none_or(|practice| practice.guide.is_running())
    }

    /// Esc closes what is open, one thing at a time. A race that runs only stops.
    fn escape(&mut self) -> Action {
        match self.page {
            _ if self.has_card => self.has_card = false,
            Page::Start => {
                if !self.is_saved {
                    self.save();
                }
                self.sound.stop();
                return Action::Quit;
            }
            Page::Race => self.pause(),
            Page::Paused => self.resume(),
            Page::Over => self.page = Page::Start,
        }
        Action::Stay
    }

    fn press_in_pause(&mut self, key: &Key) {
        match self.pause_menu.press(key) {
            None => {}
            Some(Wish::GoOn) => self.resume(),
            Some(Wish::Restart) => {
                self.keep_score();
                self.start();
            }
            Some(Wish::Guide) => self.open_guide(),
            Some(Wish::Quit) => self.leave(),
        }
    }

    fn press(&mut self, key: &Key) -> Action {
        let letter = key.character().map(|letter| letter.to_ascii_lowercase());
        match (letter, key.named) {
            (Some('m'), _) => self.change_sound(),
            _ if self.practice.is_some() => self.press_in_guide(key),
            (None, key::ESC) => return self.escape(),
            (None, key::HELP) => {
                self.has_card = !self.has_card;
                self.pause();
            }
            (None, key::ENTER) if self.has_card => self.open_guide(),
            _ if self.has_card => {}
            _ if self.page == Page::Paused => self.press_in_pause(key),
            (None, key::ENTER) => match self.page {
                Page::Over if self.calm > 0 => {}
                Page::Start | Page::Over => self.start(),
                Page::Paused | Page::Race => {}
            },
            (Some('p'), _) if self.page == Page::Race => self.pause(),
            _ if self.page == Page::Start => match Direction::of(key) {
                Some(Direction::Left) => self.change_level(-1),
                Some(Direction::Right) => self.change_level(1),
                Some(Direction::Up | Direction::Down) => self.change_driving(),
                None => {}
            },
            _ => {}
        }
        Action::Stay
    }

    fn step(&mut self) {
        let input = self.controls.next();
        self.race.step(input);
        for event in &self.race.events {
            if let Some(practice) = &mut self.practice {
                practice.has_fuel |= matches!(event, Event::Fuel(_));
            }
            if let Some(notes) = notes(*event) {
                self.sound.play(notes);
            }
        }
        self.effects.step(&self.race, input.brake);
        self.race.events.clear();
        if self.race.phase == Phase::Over {
            // Practice counts nothing.
            if self.practice.is_none() {
                self.keep_score();
            }
            self.calm = CALM_MS;
            self.page = Page::Over;
        }
    }

    fn run(&mut self, elapsed_ms: u32) {
        self.rest += elapsed_ms.min(MOST_MS);
        while self.rest >= STEP_MS && self.is_running() {
            self.rest -= STEP_MS;
            self.step();
        }
    }

    fn update(&mut self, elapsed_ms: u32) {
        if self.practice.is_some() {
            return self.update_guide(elapsed_ms);
        }
        if self.page == Page::Over {
            self.calm = self.calm.saturating_sub(elapsed_ms);
        }
        if self.is_running() {
            self.run(elapsed_ms);
        }
    }

    /// Every key and what it does, over whatever is open.
    fn draw_keys(&mut self, canvas: &mut Canvas, theme: &Theme) {
        canvas.clear(theme.background);
        canvas.title_bar(TITLE);
        for (row, (key, action)) in self.controls.driving.keys().iter().enumerate() {
            let y = 28 + row as i32 * 20;
            let (width, height) = (32, cap_height(Font::Mono) + 5);
            canvas.fill(Rect::new(10, y, width, height), theme.main);
            canvas.text(10 + (width - text_width(key)) / 2, y + 2, key, theme.text_on_main);
            canvas.text(52, y + 2, action, theme.text);
        }
        canvas.hint_bar(&[guide::OPEN_HINT, Hint { key: "Esc", action: "Back" }], 0, 0);
    }

    fn draw_start(&mut self, canvas: &mut Canvas, theme: &Theme, inks: &Inks) {
        panel::draw_start(&mut self.picture, theme, inks, self.level, self.controls.driving);
        self.picture.show(canvas);
        let bests = LEVELS.each_ref().map(|level| self.store.number(level.best_key));
        panel::write_start(canvas, theme, self.level, self.controls.driving, bests);
        canvas.title_bar(if self.is_saved { TITLE } else { "Road Fighter  Not Saved" });
        let sound = if self.sound.is_on { "Mute" } else { "Sound" };
        let hints = [
            Hint { key: "Ent", action: "Race" },
            Hint { key: "Z/C", action: "Level" },
            Hint { key: "M", action: sound },
            Hint { key: "Fn+H", action: "Help" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }

    fn draw_pause(&self, canvas: &mut Canvas, theme: &Theme) {
        let chosen = format!("{}, {}", self.race.level.name, self.controls.driving.name());
        let score = self.race.score.to_string();
        let lines = [(chosen.as_str(), "", theme.text), ("Score", score.as_str(), theme.name)];
        self.pause_menu.draw(canvas, theme, !self.is_saved, &lines);
    }

    fn write_end(&self, canvas: &mut Canvas, theme: &Theme) {
        let Card { x, y, width, .. } = OVER_CARD;
        let middle = x + width / 2;
        panel::text_in_middle(canvas, middle, y + 9, "Out of Fuel", theme.highlight);
        let best = self.store.number(self.race.level.best_key).to_string();
        let rows =
            [("Distance", panel::distance(self.race.metres())), ("Score", self.race.score.to_string()), ("Best", best)];
        for (row, (label, value)) in rows.iter().enumerate() {
            let y = y + 30 + row as i32 * 16;
            canvas.text(x + 14, y, label, theme.text);
            canvas.text_right(x + width - 14, y, value, theme.name);
        }
        let last = match (self.is_new_best, self.is_saved) {
            (_, false) => "Not Saved",
            (true, true) => "New Best",
            (false, true) => return,
        };
        let width = text_width(last) + 16;
        let y = y + 82;
        canvas.fill(Rect::new(middle - width / 2, y, width, 16), theme.main);
        panel::text_in_middle(canvas, middle, y + 3, last, theme.text_on_main);
    }

    fn draw_race(&mut self, canvas: &mut Canvas, theme: &Theme, inks: &Inks) {
        self.scene.draw(&mut self.picture, &self.race, &self.effects, inks);
        panel::draw_instruments(&mut self.picture, &self.race, theme, inks);
        if self.page == Page::Over {
            panel::draw_card(&mut self.picture, theme, &OVER_CARD);
        }
        self.picture.show(canvas);
        panel::write_instruments(canvas, &self.race, theme, self.best_before);
        let hints: &[Hint] = match self.page {
            Page::Paused => {
                self.draw_pause(canvas, theme);
                &pause::HINTS
            }
            Page::Over => {
                self.write_end(canvas, theme);
                &[Hint { key: "Ent", action: "Race Again" }, Hint { key: "Esc", action: "Back" }]
            }
            _ => {
                let text = self.effects.text();
                panel::write_over_race(canvas, &self.race, &self.effects.points, text.as_deref(), theme);
                self.controls.driving.hints()
            }
        };
        canvas.title_bar(TITLE);
        if let Some(practice) = &self.practice {
            return practice.guide.draw(canvas, theme);
        }
        canvas.hint_bar(hints, 0, 0);
        if let (Page::Paused, Some(text)) = (self.page, self.effects.text()) {
            // The card covers the race, so what M did is in the place of the hints.
            canvas.hint_bar(&[], 0, 0);
            ui::text_in_middle(canvas, WIDTH / 2, ui::BODY.y + ui::BODY.h + 4, &text, theme.name);
        }
    }
}

impl Default for App {
    /// The game as it was left, with the choices from its file.
    fn default() -> App {
        let store = Store::load(
            "road-fighter.conf",
            "What Road Fighter keeps: the level, the driving, the sound and the best scores.",
        );
        let sound = Sound::open(store.switch("sound", true));
        App::new(store, sound, Random::from_clock())
    }
}

impl Render for App {
    fn handle_key(&mut self, key: &Key) -> Action {
        self.controls.handle(key, self.is_running());
        // A held key acts once, and one with Ctrl or Alt does nothing.
        if !key.down || key.repeat || key.ctrl || key.alt {
            return Action::Stay;
        }
        self.sound.wake();
        self.press(key)
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let inks = Inks::new(theme);
        if self.has_card {
            self.draw_keys(canvas, theme);
        } else if self.page == Page::Start {
            self.draw_start(canvas, theme, &inks);
        } else {
            self.draw_race(canvas, theme, &inks);
        }
    }

    fn tick_interval(&self) -> Option<u32> {
        if let Some(practice) = &self.practice {
            return practice.guide.needs_ticks().then_some(TICK_MS);
        }
        (self.is_running() || (self.page == Page::Over && self.calm > 0)).then_some(TICK_MS)
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        self.update(elapsed_ms);
        Action::Stay
    }

    fn focused(&mut self, on: bool) {
        if !on {
            match &mut self.practice {
                Some(practice) => practice.guide.stop(),
                None => self.pause(),
            }
            // Nobody tells the game about a key that comes up behind another app.
            self.controls.clear();
        }
    }
}

qubix::render_app!(App);

const _: () = assert!(HEIGHT > OVER_CARD.y + OVER_CARD.height && WIDTH > OVER_CARD.x + OVER_CARD.width);

#[cfg(test)]
mod tests {
    use super::*;
    use crate::race::{Input, Motion};
    use crate::stage::{Hazard, STAGES};
    use crate::traffic::{Kind, Thing, Turn};
    use qubix::Color;

    /// The two themes that come with the system, as kit/assets/themes has them.
    fn themes() -> [Theme; 2] {
        let color = |value: u32| Color { r: (value >> 16) as u8, g: (value >> 8) as u8, b: value as u8 };
        let theme = |roles: [u32; 11], selected_fill| Theme {
            main: color(roles[0]),
            text_on_main: color(roles[1]),
            highlight: color(roles[2]),
            background: color(roles[3]),
            tile: color(roles[4]),
            selected_tile: color(roles[5]),
            icon: color(roles[6]),
            name: color(roles[7]),
            text: color(roles[8]),
            wallpaper: color(roles[9]),
            disabled: color(roles[10]),
            selected_fill,
        };
        [
            theme(
                [
                    0x56728B, 0xFFFFFF, 0xFF7E30, 0x081018, 0x182029, 0x56728B, 0x7490A9, 0xCFDAE2, 0x94A9BA, 0x2F4252,
                    0x647A8E,
                ],
                true,
            ),
            theme(
                [
                    0xFF7E30, 0x16181A, 0x8CB4D5, 0x101010, 0x181C21, 0x292C31, 0xFF7E30, 0xE6E8EA, 0xA6ABB0, 0x3A3F44,
                    0x70757A,
                ],
                false,
            ),
        ]
    }

    /// The game with its guide closed, as on every day but the first one.
    fn app_with(mut store: Store) -> App {
        Guide::keep(&mut store);
        App::new(store, Sound::silent(), Random::new(1))
    }

    /// Goes back to the start with the last row of the pause.
    fn quit(app: &mut App) {
        if app.page == Page::Race {
            press(app, Key::typed('p'));
        }
        press(app, Key::typed('f'));
        press(app, Key::named(key::ENTER));
        assert_eq!(app.page, Page::Start);
    }

    fn app() -> App {
        app_with(Store::at(None, ""))
    }

    fn press(app: &mut App, key: Key) -> Action {
        app.handle_key(&key)
    }

    fn release(app: &mut App, key: Key) {
        assert_eq!(app.handle_key(&Key { down: false, ..key }), Action::Stay);
    }

    fn render(app: &mut App) {
        for theme in &themes() {
            app.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme));
        }
    }

    /// A race that runs, past its lights, with the gas by itself or on the thumb.
    fn racing_with(driving: Driving) -> App {
        let mut app = app();
        app.controls.driving = driving;
        press(&mut app, Key::named(key::ENTER));
        for _ in 0..60 {
            app.tick(TICK_MS);
        }
        release(&mut app, Key::named(key::ENTER));
        assert_eq!(app.race.phase, Phase::Running);
        app
    }

    fn racing() -> App {
        racing_with(Driving::Auto)
    }

    #[test]
    fn keys_count_while_they_are_held() {
        let mut app = racing_with(Driving::Thumb);
        press(&mut app, Key::typed('f'));
        press(&mut app, Key { shift: true, ..Key::typed('C') });
        assert_eq!(app.controls.held(), Input { gas: true, brake: false, steer: 1 });
        press(&mut app, Key { repeat: true, ..Key::typed('f') });
        press(&mut app, Key::typed('z'));
        assert_eq!(app.controls.held().steer, 0, "left and right together steer nowhere");
        release(&mut app, Key::typed('c'));
        // Ctrl went down in the meantime, and the key comes up all the same.
        release(&mut app, Key { ctrl: true, ..Key::typed('f') });
        assert_eq!(app.controls.held(), Input { gas: false, brake: false, steer: -1 });
        release(&mut app, Key::typed('z'));
        press(&mut app, Key::named(key::DOWN));
        assert_eq!(app.controls.held(), Input { gas: false, brake: true, steer: 0 });
    }

    #[test]
    fn the_car_accelerates_by_itself_unless_the_thumb_has_the_gas() {
        let fast = |app: &mut App| {
            (0..30).for_each(|_| assert_eq!(app.tick(TICK_MS), Action::Stay));
            app.race.speed
        };
        let space = Key::named(key::SPACE);
        let mut auto = racing();
        assert!(fast(&mut auto) > 100.0);
        press(&mut auto, space);
        assert!(fast(&mut auto) < 5.0 && auto.page == Page::Race, "Space brakes, and doesn't pause");
        release(&mut auto, space);
        assert!(fast(&mut auto) > 100.0);

        let mut thumb = racing_with(Driving::Thumb);
        assert_eq!(fast(&mut thumb), 0.0);
        press(&mut thumb, space);
        assert!(fast(&mut thumb) > 100.0 && thumb.page == Page::Race);
        press(&mut thumb, Key::named(key::ENTER));
        assert!(fast(&mut thumb) < 5.0);
    }

    #[test]
    fn a_tap_between_two_pictures_steers_and_the_first_step_has_it() {
        for driving in Driving::ALL {
            for (letter, side) in [('a', -1.0), ('d', 1.0)] {
                let mut app = racing_with(driving);
                app.race.speed = 200.0;
                app.rest = 0;
                press(&mut app, Key::typed(letter));
                release(&mut app, Key::typed(letter));
                app.tick(STEP_MS);
                assert!(app.race.drift * side > 1.0, "{driving:?} {letter}: {}", app.race.drift);
                let drift = app.race.drift;
                app.tick(STEP_MS);
                assert!(app.race.drift.abs() < drift.abs(), "one step, and no more");
            }
        }
    }

    #[test]
    fn a_key_that_started_a_race_or_ended_a_pause_drives_nothing() {
        let quiet = Input::default();
        let (space, enter) = (Key::named(key::SPACE), Key::named(key::ENTER));
        let mut app = app();
        press(&mut app, Key::typed('s'));
        assert_eq!(app.controls.driving, Driving::Thumb);
        press(&mut app, Key::typed('d'));
        press(&mut app, enter);
        assert_eq!((app.page, app.controls.held(), app.controls.next()), (Page::Race, quiet, quiet));
        for goes_on in [space, enter] {
            press(&mut app, Key::typed('p'));
            assert_eq!(app.page, Page::Paused);
            press(&mut app, goes_on);
            assert_eq!((app.page, app.controls.held(), app.controls.next()), (Page::Race, quiet, quiet));
            release(&mut app, goes_on);
        }
        // A thumb on its way to the brake doesn't start the next race.
        app.race.phase = Phase::Rolling;
        app.tick(TICK_MS);
        assert_eq!(app.page, Page::Over);
        press(&mut app, enter);
        assert_eq!(app.page, Page::Over);
        while app.tick_interval().is_some() {
            app.tick(TICK_MS);
        }
        press(&mut app, enter);
        assert_eq!(app.page, Page::Race);
    }

    #[test]
    fn a_key_with_ctrl_or_alt_and_a_repeat_do_nothing() {
        for mut app in [app(), racing()] {
            let before = (app.page, app.level, app.sound.is_on, app.has_card);
            for key in [Key::named(key::ENTER), Key::named(key::ESC), Key::named(key::HELP), Key::named(key::SPACE)]
                .into_iter()
                .chain("fxzcpm".chars().map(Key::typed))
            {
                for key in [Key { ctrl: true, ..key }, Key { alt: true, ..key }, Key { repeat: true, ..key }] {
                    assert_eq!(press(&mut app, key), Action::Stay);
                }
            }
            assert_eq!(before, (app.page, app.level, app.sound.is_on, app.has_card));
            assert_eq!(app.controls.held(), Input { gas: true, ..Input::default() });
        }
    }

    #[test]
    fn time_runs_only_in_a_race() {
        let mut app = app();
        assert_eq!(app.tick_interval(), None);
        press(&mut app, Key::named(key::ENTER));
        assert_eq!(app.tick_interval(), Some(TICK_MS));
        press(&mut app, Key::typed('p'));
        assert_eq!((app.page, app.tick_interval()), (Page::Paused, None));
        press(&mut app, Key::named(key::SPACE));
        assert_eq!((app.page, app.tick_interval()), (Page::Race, Some(TICK_MS)));
        press(&mut app, Key::named(key::HELP));
        assert_eq!(app.tick_interval(), None);
        // The card closes, and the race waits in a pause as in the other games.
        for page in [Page::Paused, Page::Race] {
            assert_eq!(press(&mut app, Key::named(key::ESC)), Action::Stay);
            assert_eq!(app.page, page);
        }
        assert_eq!(app.tick_interval(), Some(TICK_MS));
        press(&mut app, Key::typed('x'));
        assert!(app.controls.held().brake);
        app.focused(false);
        assert_eq!((app.page, app.tick_interval(), app.controls.held().brake), (Page::Paused, None, false));
        app.focused(true);
        assert_eq!(app.page, Page::Paused, "it waits until the player is ready");
    }

    #[test]
    fn esc_pauses_and_goes_on_and_only_the_last_row_leaves() {
        let mut app = racing();
        let y = app.race.place.y;
        for index in 0..20 {
            assert_eq!(press(&mut app, Key::named(key::ESC)), Action::Stay);
            assert_eq!(app.page, if index % 2 == 0 { Page::Paused } else { Page::Race });
            render(&mut app);
        }
        assert_eq!(app.race.place.y, y);
        quit(&mut app);
        assert_eq!(press(&mut app, Key::named(key::ESC)), Action::Quit);
    }

    #[test]
    fn the_guide_comes_once_and_a_simple_driver_gets_through_it() {
        guide::check(LESSONS);
        let mut app = App::new(Store::at(None, ""), Sound::silent(), Random::new(1));
        let lesson = |app: &App| app.practice.as_ref().map(|practice| practice.guide.lesson());
        let mut ticks = 0;
        while let Some(at) = lesson(&app) {
            if !app.is_running() {
                press(&mut app, Key::named(key::ENTER));
                release(&mut app, Key::named(key::ENTER));
            }
            // It presses what the card says, and then goes to the side of the fuel car.
            let fuel = app
                .race
                .traffic
                .things
                .iter()
                .find(|thing| thing.kind == Kind::Fuel)
                .map(|thing| thing.x(&app.race.road));
            let aim = fuel.map_or(0.0, |x| x - app.race.place.x);
            let key = match at {
                1 => Key::typed(['z', 'd'][ticks / 20 % 2]),
                2 => Key::named(key::SPACE),
                _ if aim < -3.0 => Key::typed('a'),
                _ if aim > 3.0 => Key::typed('c'),
                _ => Key::typed('q'),
            };
            press(&mut app, key);
            app.tick(TICK_MS);
            release(&mut app, key);
            if ticks % 10 == 0 {
                render(&mut app);
            }
            ticks += 1;
            assert!(ticks < 20_000, "the guide hangs in lesson {at}");
        }
        assert_eq!((app.page, app.tick_interval(), app.store.number("best-easy")), (Page::Start, None, 0));
        assert!(!Guide::is_new(&app.store));
    }

    #[test]
    fn the_guide_out_of_a_pause_leaves_the_race_as_it_was() {
        let mut app = racing_with(Driving::Thumb);
        app.race.score = 77;
        for key in [Key::typed('p'), Key::typed('x'), Key::typed('x'), Key::named(key::ENTER)] {
            press(&mut app, key);
        }
        assert!(app.practice.is_some() && app.race.score == 0 && app.controls.driving == Driving::Auto);
        press(&mut app, Key::named(key::ESC));
        assert_eq!((app.page, app.race.score, app.controls.driving), (Page::Paused, 77, Driving::Thumb));
    }

    #[test]
    fn a_long_delay_does_not_make_the_race_jump() {
        let mut app = racing();
        app.race.speed = 400.0;
        let y = app.race.place.y;
        app.tick(60_000);
        assert!(app.race.place.y - y < 25.0);
        // The steps are the same however the time is cut.
        let (mut one, mut two) = (racing(), racing());
        (one.rest, two.rest) = (0, 0);
        for _ in 0..30 {
            one.tick(33);
            (0..3).for_each(|_| two.update(11));
        }
        assert_eq!((one.race.place.y, one.race.time), (two.race.place.y, two.race.time));
    }

    /// Lets the tank run dry.
    fn finish(app: &mut App) {
        app.race.fuel = 0.01;
        for _ in 0..2000 {
            app.tick(TICK_MS);
        }
        assert_eq!((app.page, app.tick_interval()), (Page::Over, None));
    }

    #[test]
    fn the_best_score_of_each_level_and_the_choices_are_kept() {
        let folder = std::env::temp_dir().join(format!("qubix-road-fighter-{}", std::process::id()));
        let path = folder.join("road-fighter.conf");
        let open = || app_with(Store::at(Some(path.clone()), "The game."));
        let mut app = open();
        press(&mut app, Key::typed('c'));
        press(&mut app, Key::typed('m'));
        press(&mut app, Key::typed('w'));
        press(&mut app, Key::named(key::ENTER));
        app.race.score = 5000;
        finish(&mut app);
        assert!(app.is_new_best && app.is_saved);
        let best = app.race.score;
        assert!(best >= 5000);
        render(&mut app);
        // A worse one changes nothing.
        press(&mut app, Key::named(key::ENTER));
        assert_eq!(app.best_before, best);
        finish(&mut app);
        assert!(!app.is_new_best && app.race.score < best);
        let mut again = open();
        assert_eq!((again.level, again.store.switch("sound", true)), (1, false));
        assert_eq!(again.controls.driving, Driving::Thumb);
        assert_eq!((again.store.number("best-normal"), again.store.number("best-easy")), (best, 0));
        // To leave a race in the middle keeps its score too.
        press(&mut again, Key::typed('z'));
        press(&mut again, Key::named(key::ENTER));
        again.race.score = 777;
        quit(&mut again);
        assert_eq!((again.page, open().store.number("best-easy")), (Page::Start, 777));
        std::fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn it_says_when_nothing_can_be_kept() {
        let mut app = app_with(Store::at(Some("/dev/null/road-fighter.conf".into()), "The game."));
        press(&mut app, Key::typed('c'));
        assert!(!app.is_saved);
        render(&mut app);
        press(&mut app, Key::named(key::ENTER));
        press(&mut app, Key::typed('m'));
        assert_eq!(app.effects.text().as_deref(), Some("Sound Off, Not Saved"));
        app.race.score = 100;
        finish(&mut app);
        assert!(app.is_new_best && !app.is_saved);
        render(&mut app);
    }

    #[test]
    fn a_file_from_before_the_choice_of_driving_stays_valid() {
        let path = std::env::temp_dir().join(format!("qubix-road-fighter-old-{}.conf", std::process::id()));
        std::fs::write(&path, "level hard\nsound off\nbest-hard 1234\n").unwrap();
        let mut app = app_with(Store::at(Some(path.clone()), "The game."));
        assert_eq!((app.level, app.controls.driving, app.store.number("best-hard")), (2, Driving::Auto, 1234));
        press(&mut app, Key::typed('w'));
        let again = app_with(Store::at(Some(path.clone()), "The game."));
        std::fs::remove_file(path).unwrap();
        assert_eq!((again.level, again.controls.driving, again.store.number("best-hard")), (2, Driving::Thumb, 1234));
    }

    #[test]
    fn a_file_with_nonsense_gives_the_usual_choices() {
        let path = std::env::temp_dir().join(format!("qubix-road-fighter-broken-{}.conf", std::process::id()));
        std::fs::write(&path, "level impossible\nbest-easy many\nsound perhaps\n").unwrap();
        let app = app_with(Store::at(Some(path.clone()), "The game."));
        std::fs::remove_file(path).unwrap();
        assert_eq!((app.level, app.store.number("best-easy"), app.store.switch("sound", true)), (0, 0, true));
    }

    #[test]
    fn every_page_and_every_stage_is_drawn_in_both_themes() {
        let mut app = app();
        for _ in 0..LEVELS.len() {
            for _ in 0..2 {
                render(&mut app);
                press(&mut app, Key::typed('s'));
            }
            press(&mut app, Key::typed('c'));
        }
        press(&mut app, Key::named(key::ENTER));
        render(&mut app); // The lights.
        for _ in 0..60 {
            app.tick(TICK_MS);
        }
        for stage in 0..STAGES.len() + 2 {
            app.race.stage = stage;
            app.race.fuel = [100.0, 25.0, 5.0][stage % 3];
            app.race.speed = 300.0;
            // One of each thing in the picture, one above it for its sign, and a car in a change of lanes.
            let y = app.race.place.y;
            let kinds = [
                Kind::Car,
                Kind::Small,
                Kind::Weaver,
                Kind::Truck,
                Kind::Fuel,
                Kind::Lying(Hazard::Oil),
                Kind::Lying(Hazard::Rock),
                Kind::Lying(Hazard::Works),
            ];
            app.race.traffic.things = kinds.map(|kind| Thing::new(kind, y + 60.0, 0, 100.0)).to_vec();
            app.race.traffic.things.extend(kinds.map(|kind| Thing::new(kind, y + 160.0, -1, 100.0)));
            for turn in [Turn::Signal(0.1), Turn::Moving(0.3)] {
                let mut thing = Thing::new(Kind::Weaver, y + 30.0, 0, 100.0);
                (thing.to, thing.turn) = (1, turn);
                app.race.traffic.things.push(thing);
            }
            for motion in [
                Motion::Drive,
                Motion::Skid { side: 1, time: 0.3, against: 0.0 },
                Motion::Spin { side: -1, time: 0.5 },
                Motion::Crash(0.0),
                Motion::Crash(0.3),
                Motion::Crash(1.0),
            ] {
                app.race.motion = motion;
                app.race.events = vec![Event::Crash, Event::Fuel(500), Event::Checkpoint(1000)];
                app.effects.step(&app.race, true);
                render(&mut app);
            }
            app.race.events.clear();
            app.race.motion = Motion::Drive;
        }
        for driving in Driving::ALL {
            app.controls.driving = driving;
            for key in [Key::typed('p'), Key::named(key::HELP), Key::named(key::HELP), Key::typed('p')] {
                press(&mut app, key);
                render(&mut app);
            }
        }
    }

    #[test]
    fn the_picture_follows_the_theme() {
        let mut app = racing();
        let pictures = themes().map(|theme| {
            app.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(&theme));
            app.picture.pixels().to_vec()
        });
        assert_ne!(pictures[0], pictures[1]);
    }

    #[test]
    fn every_text_fits() {
        // 40 characters are a line, and the keys leave less of it.
        for driving in Driving::ALL {
            let fits = |(key, action): &(&str, &str)| text_width(key) <= 32 && 52 + text_width(action) <= WIDTH - 4;
            assert!(driving.keys().iter().all(fits));
            let bar: i32 = driving.hints().iter().map(|hint| text_width(hint.key) + text_width(hint.action) + 23).sum();
            assert!(bar <= WIDTH, "{bar}");
            let widest = LEVELS.iter().map(|level| level.name.len() + 2 + driving.name().len()).max().unwrap();
            assert!(widest as i32 * 8 <= pause::LINE_WIDTH);
        }
        assert!(STAGES.iter().all(|stage| stage.name.len() <= 8), "a name fits beside the road");
        let mut effects = Effects::new(1);
        for stage in [0, 7, 99, 9998, usize::MAX] {
            effects.say(Message::Stage(stage, "Forest"));
            assert!(effects.text().unwrap().len() <= 21);
            assert!(panel::stage_label(stage).len() <= 8);
        }
        assert_eq!((panel::stage_label(98), panel::stage_label(99)), ("Stage 99".to_string(), "St. 100".to_string()));
        assert!([999_999, 1_000_000, u32::MAX].iter().all(|metres| panel::distance(*metres).len() <= 9));
        assert!("Sound Off, Not Saved".len() <= 21);
        assert!(panel::distance(999_949).len() <= 8);
        assert_eq!((panel::distance(0), panel::distance(12_345)), ("0.0 km".to_string(), "12.3 km".to_string()));
    }

    #[test]
    fn random_keys_break_nothing() {
        let mut random = Random::new(3);
        for seed in 0..6 {
            let mut app = app();
            app.random = Random::new(seed);
            let named = [key::ENTER, key::ESC, key::HELP, key::SPACE, key::LEFT, key::UP, key::TAB, key::RIGHT];
            for step in 0..6000 {
                let mut key = if random.chance(25) {
                    Key::named(named[random.below(named.len() as u32) as usize])
                } else {
                    Key::typed(b"ffffxzczcpmqh1Fwasd"[random.below(19) as usize] as char)
                };
                key.down = random.chance(60);
                key.repeat = key.down && random.chance(20);
                key.ctrl = random.chance(4);
                key.alt = random.chance(4);
                press(&mut app, key);
                app.focused(!random.chance(1));
                app.tick(random.below(140));
                let is_calming = app.page == Page::Over && app.calm > 0;
                let is_moving = app.practice.is_some()
                    || app.tick_interval().is_some() == ((app.page == Page::Race && !app.has_card) || is_calming);
                assert!(is_moving);
                assert!((0.0..=100.0).contains(&app.race.fuel) && app.level < LEVELS.len());
                assert!(app.race.events.is_empty());
                if step % 40 == 0 {
                    render(&mut app);
                }
            }
        }
    }
}
