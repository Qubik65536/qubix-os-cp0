//! Road Fighter: race up a road through traffic, and catch the fuel cars before the tank is empty.
//!
//! This file has the keys, the pages, the sounds and what is kept. The race itself is in race.rs, which knows neither a
//! screen nor a key.

mod art;
#[cfg(test)]
mod driver;
mod effects;
mod panel;
mod race;
mod road;
mod scene;
mod stage;
mod traffic;

use arcade::{Direction, Held, Note, Picture, Random, Sound, Store, Wave, HEIGHT, WIDTH};
use qubix::{cap_height, key, text_width, Action, Canvas, Context, Font, Hint, Key, Rect, Render, Theme};

use effects::{Effects, Message};
use panel::Card;
use race::{Event, Input, Phase, Race, STEP_MS};
use scene::{Inks, Scene};
use stage::LEVELS;

const TITLE: &str = "Road Fighter";
/// About 30 pictures a second.
const TICK_MS: u32 = 33;
/// After a longer pause the race goes on where it was, and doesn't jump.
const MOST_MS: u32 = 100;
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

const PAUSE_CARD: Card = Card { x: 86, y: 52, width: 148, height: 62 };
const OVER_CARD: Card = Card { x: 72, y: 30, width: 176, height: 106 };

const KEYS: [(&str, &str); 6] = [
    ("F", "Accelerate while you hold it."),
    ("X", "Brake while you hold it."),
    ("Z/C", "Steer left or right."),
    ("P", "Pause, or go on. So does Space."),
    ("M", "Turn the sound on or off."),
    ("Esc", "Pause, then leave the race."),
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
        Event::Passed(_, false) | Event::Missed | Event::Empty => return None,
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

struct App {
    store: Store,
    /// The last time that something should have been kept, it was.
    is_saved: bool,
    sound: Sound,
    random: Random,
    level: usize,
    page: Page,
    /// The card with the keys, over any page.
    has_card: bool,
    race: Race,
    effects: Effects,
    held: Held,
    /// Milliseconds that no step was made for yet.
    rest: u32,
    is_new_best: bool,
    /// The best score before this race.
    best_before: u32,
    scene: Scene,
    picture: Picture,
}

impl App {
    fn new(store: Store, sound: Sound, random: Random) -> App {
        let level = store.text("level").and_then(|name| LEVELS.iter().position(|level| level.key == name)).unwrap_or(0);
        App {
            store,
            is_saved: true,
            sound,
            random,
            level,
            page: Page::Start,
            has_card: false,
            race: Race::new(1, &LEVELS[level]),
            effects: Effects::new(1),
            held: Held::default(),
            rest: 0,
            is_new_best: false,
            best_before: 0,
            scene: Scene::new(),
            picture: Picture::new(),
        }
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
        self.rest = 0;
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
            self.page = Page::Paused;
        }
    }

    fn resume(&mut self) {
        self.page = Page::Race;
        self.rest = 0;
    }

    /// Whether the race goes on now.
    fn is_running(&self) -> bool {
        self.page == Page::Race && !self.has_card
    }

    fn input(&self) -> Input {
        let is_down = |direction| self.held.is_down(direction);
        Input {
            gas: is_down(Direction::Up),
            brake: is_down(Direction::Down),
            steer: is_down(Direction::Right) as i32 - is_down(Direction::Left) as i32,
        }
    }

    /// Esc closes what is open, one thing at a time.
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
            Page::Paused => {
                self.keep_score();
                self.page = Page::Start;
            }
            Page::Over => self.page = Page::Start,
        }
        Action::Stay
    }

    fn press(&mut self, key: &Key) -> Action {
        let letter = key.character().map(|letter| letter.to_ascii_lowercase());
        match (letter, key.named) {
            (None, key::ESC) => return self.escape(),
            (None, key::HELP) => {
                self.has_card = !self.has_card;
                self.rest = 0;
            }
            (Some('m'), _) => self.change_sound(),
            _ if self.has_card => {}
            (None, key::ENTER) => match self.page {
                Page::Start | Page::Over => self.start(),
                Page::Paused => self.resume(),
                Page::Race => {}
            },
            (Some('p'), _) | (None, key::SPACE) => match self.page {
                Page::Race => self.pause(),
                Page::Paused => self.resume(),
                Page::Start | Page::Over => {}
            },
            _ if self.page == Page::Start => match Direction::of(key) {
                Some(Direction::Left) => self.change_level(-1),
                Some(Direction::Right) => self.change_level(1),
                _ => {}
            },
            _ => {}
        }
        Action::Stay
    }

    fn step(&mut self) {
        let input = self.input();
        self.race.step(input);
        for event in &self.race.events {
            if let Some(notes) = notes(*event) {
                self.sound.play(notes);
            }
        }
        self.effects.step(&self.race, input.brake);
        self.race.events.clear();
        if self.race.phase == Phase::Over {
            self.keep_score();
            self.page = Page::Over;
        }
    }

    fn update(&mut self, elapsed_ms: u32) {
        if !self.is_running() {
            return;
        }
        self.rest += elapsed_ms.min(MOST_MS);
        while self.rest >= STEP_MS && self.is_running() {
            self.rest -= STEP_MS;
            self.step();
        }
    }

    /// Every key and what it does, over whatever is open.
    fn draw_keys(&mut self, canvas: &mut Canvas, theme: &Theme) {
        canvas.clear(theme.background);
        canvas.title_bar(TITLE);
        for (row, (key, action)) in KEYS.iter().enumerate() {
            let y = 28 + row as i32 * 20;
            let (width, height) = (32, cap_height(Font::Mono) + 5);
            canvas.fill(Rect::new(10, y, width, height), theme.main);
            canvas.text(10 + (width - text_width(key)) / 2, y + 2, key, theme.text_on_main);
            canvas.text(52, y + 2, action, theme.text);
        }
        canvas.hint_bar(&[Hint { key: "Esc", action: "Back" }], 0, 0);
    }

    fn draw_start(&mut self, canvas: &mut Canvas, theme: &Theme, inks: &Inks) {
        panel::draw_start(&mut self.picture, theme, inks, self.level);
        self.picture.show(canvas);
        panel::write_start(canvas, theme, self.level, LEVELS.each_ref().map(|level| self.store.number(level.best_key)));
        canvas.title_bar(if self.is_saved { TITLE } else { "Road Fighter  Not Saved" });
        let sound = if self.sound.is_on { "Mute" } else { "Sound" };
        let hints = [
            Hint { key: "Ent", action: "Race" },
            Hint { key: "Z/C", action: "Level" },
            Hint { key: "M", action: sound },
            Hint { key: "Fn+H", action: "Keys" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }

    fn write_pause(&self, canvas: &mut Canvas, theme: &Theme) {
        let middle = PAUSE_CARD.x + PAUSE_CARD.width / 2;
        panel::text_in_middle(canvas, middle, PAUSE_CARD.y + 10, "Paused", theme.highlight);
        let sound = if self.sound.is_on { "Sound On" } else { "Sound Off" };
        let sound = if self.is_saved { sound } else { "Not Saved" };
        panel::text_in_middle(canvas, middle, PAUSE_CARD.y + 27, self.race.level.name, theme.text);
        panel::text_in_middle(canvas, middle, PAUSE_CARD.y + 42, sound, theme.text);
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
        match self.page {
            Page::Paused => panel::draw_card(&mut self.picture, theme, &PAUSE_CARD),
            Page::Over => panel::draw_card(&mut self.picture, theme, &OVER_CARD),
            _ => {}
        }
        self.picture.show(canvas);
        panel::write_instruments(canvas, &self.race, theme, self.best_before);
        let hints: &[Hint] = match self.page {
            Page::Paused => {
                self.write_pause(canvas, theme);
                &[
                    Hint { key: "Spc", action: "Go On" },
                    Hint { key: "M", action: "Sound" },
                    Hint { key: "Esc", action: "Leave" },
                ]
            }
            Page::Over => {
                self.write_end(canvas, theme);
                &[Hint { key: "Ent", action: "Race Again" }, Hint { key: "Esc", action: "Back" }]
            }
            _ => {
                let text = self.effects.text();
                panel::write_over_race(canvas, &self.race, &self.effects.points, text.as_deref(), theme);
                &[
                    Hint { key: "F", action: "Speed" },
                    Hint { key: "X", action: "Brake" },
                    Hint { key: "Z/C", action: "Steer" },
                    Hint { key: "P", action: "Pause" },
                ]
            }
        };
        canvas.title_bar(TITLE);
        canvas.hint_bar(hints, 0, 0);
    }
}

impl Default for App {
    /// The game as it was left, with the choices from its file.
    fn default() -> App {
        let store =
            Store::load("road-fighter.conf", "What Road Fighter keeps: the level, the sound and the best scores.");
        let sound = Sound::open(store.switch("sound", true));
        App::new(store, sound, Random::from_clock())
    }
}

impl Render for App {
    fn handle_key(&mut self, key: &Key) -> Action {
        self.held.handle(key);
        // A held key acts once, and one with Ctrl or Alt does nothing.
        if !key.down || key.repeat || key.ctrl || key.alt {
            return Action::Stay;
        }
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
        self.is_running().then_some(TICK_MS)
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        self.update(elapsed_ms);
        Action::Stay
    }

    fn focused(&mut self, on: bool) {
        if !on {
            self.pause();
            // Nobody tells the game about a key that comes up behind another app.
            self.held.clear();
        }
    }
}

qubix::render_app!(App);

const _: () = assert!(HEIGHT > OVER_CARD.y + OVER_CARD.height && WIDTH > OVER_CARD.x + OVER_CARD.width);

#[cfg(test)]
mod tests {
    use super::*;
    use crate::race::Motion;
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

    fn app_with(store: Store) -> App {
        App::new(store, Sound::silent(), Random::new(1))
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

    /// A race that runs, past its lights.
    fn racing() -> App {
        let mut app = app();
        press(&mut app, Key::named(key::ENTER));
        for _ in 0..60 {
            app.tick(TICK_MS);
        }
        assert_eq!(app.race.phase, Phase::Running);
        app
    }

    #[test]
    fn keys_count_while_they_are_held() {
        let mut app = racing();
        press(&mut app, Key::typed('f'));
        press(&mut app, Key { shift: true, ..Key::typed('C') });
        assert_eq!(app.input(), Input { gas: true, brake: false, steer: 1 });
        press(&mut app, Key { repeat: true, ..Key::typed('f') });
        press(&mut app, Key::typed('z'));
        assert_eq!(app.input().steer, 0, "left and right together steer nowhere");
        release(&mut app, Key::typed('c'));
        // Ctrl went down in the meantime, and the key comes up all the same.
        release(&mut app, Key { ctrl: true, ..Key::typed('f') });
        assert_eq!(app.input(), Input { gas: false, brake: false, steer: -1 });
        release(&mut app, Key::typed('z'));
        press(&mut app, Key::named(key::DOWN));
        assert_eq!(app.input(), Input { gas: false, brake: true, steer: 0 });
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
            assert_eq!(app.input(), Input::default());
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
        // Nothing but the card closes, and the race goes on.
        assert_eq!(press(&mut app, Key::named(key::ESC)), Action::Stay);
        assert_eq!((app.page, app.tick_interval()), (Page::Race, Some(TICK_MS)));
        press(&mut app, Key::typed('f'));
        app.focused(false);
        assert_eq!((app.page, app.tick_interval(), app.input()), (Page::Paused, None, Input::default()));
        app.focused(true);
        assert_eq!(app.page, Page::Paused, "it waits until the player is ready");
    }

    #[test]
    fn esc_goes_back_one_step_at_a_time() {
        let mut app = racing();
        for page in [Page::Paused, Page::Start] {
            assert_eq!(press(&mut app, Key::named(key::ESC)), Action::Stay);
            assert_eq!(app.page, page);
        }
        assert_eq!(press(&mut app, Key::named(key::ESC)), Action::Quit);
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
        assert_eq!((again.store.number("best-normal"), again.store.number("best-easy")), (best, 0));
        // To leave a race in the middle keeps its score too.
        press(&mut again, Key::typed('z'));
        press(&mut again, Key::named(key::ENTER));
        again.race.score = 777;
        press(&mut again, Key::named(key::ESC));
        press(&mut again, Key::named(key::ESC));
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
            render(&mut app);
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
        for key in [Key::typed('p'), Key::named(key::HELP)] {
            press(&mut app, key);
            render(&mut app);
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
        assert!(KEYS.iter().all(|(key, action)| text_width(key) <= 32 && 52 + text_width(action) <= WIDTH - 4));
        assert!(STAGES.iter().all(|stage| stage.name.len() <= 8), "a name fits beside the road");
        let mut effects = Effects::new(1);
        for stage in [0, 7, 99] {
            effects.say(Message::Stage(stage));
            assert!(effects.text().unwrap().len() <= 21);
        }
        assert!("Sound Off, Not Saved".len() <= 21);
        assert!(panel::distance(999_949).len() <= 8);
        assert_eq!((panel::distance(0), panel::distance(12_345)), ("0.0 km".to_string(), "12.3 km".to_string()));
    }

    #[test]
    fn random_keys_break_nothing() {
        let mut random = Random::new(3);
        for seed in 0..6 {
            let mut app = App::new(Store::at(None, ""), Sound::silent(), Random::new(seed));
            let named = [key::ENTER, key::ESC, key::HELP, key::SPACE, key::LEFT, key::UP, key::TAB, key::RIGHT];
            for step in 0..6000 {
                let mut key = if random.chance(25) {
                    Key::named(named[random.below(named.len() as u32) as usize])
                } else {
                    Key::typed(b"ffffxzczcpmqh1F"[random.below(15) as usize] as char)
                };
                key.down = random.chance(60);
                key.repeat = key.down && random.chance(20);
                key.ctrl = random.chance(4);
                key.alt = random.chance(4);
                press(&mut app, key);
                app.focused(!random.chance(1));
                app.tick(random.below(140));
                assert_eq!(app.tick_interval().is_some(), app.page == Page::Race && !app.has_card);
                assert!((0.0..=100.0).contains(&app.race.fuel) && app.level < LEVELS.len());
                assert!(app.race.events.is_empty());
                if step % 40 == 0 {
                    render(&mut app);
                }
            }
        }
    }
}
