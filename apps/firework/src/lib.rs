//! Firework: a New Year sky over a city by the water, with a show that runs by itself and rockets that you launch. Every
//! pixel of the scene is worked out here and drawn by the kit as an image. The colours of the scene come from a palette
//! (palette.rs), and those of all that lies over it from the theme.
//!
//! Space and Enter launch any pattern, 1 to 9 and 0 a certain one, Z and C move the boat that launches them, F and X
//! make the show livelier or calmer, P changes the colours, A stops the automatic show, S pauses, M turns the sound on,
//! Fn+H shows all keys and the patterns, and Esc leaves.

mod light;
mod midnight;
mod paint;
mod palette;
mod particles;
mod patterns;
mod scene;
mod settings;
mod show;
mod sounds;

use std::time::{SystemTime, UNIX_EPOCH};

use arcade::season::{self, Date};
use arcade::{mix, Random, Sound, Store, WIDTH};
use qubix::{cap_height, key, text_width, Action, Canvas, Color, Context, DateTime, Font, Hint, Key, Rect};
use qubix::{Render, Status, Theme};

use light::Light;
use palette::{color, rgb, Palette};
use particles::STEP;
use patterns::{Pattern, DIGITS};
use scene::Scene;
use settings::Settings;
use show::{Show, PACES, PLACES, PLACE_STEP};
use sounds::Ear;

const FILE: &str = "firework.conf";
const ABOUT: &str = "What Firework keeps. You can change it here too.";
/// Milliseconds from one frame to the next, and in a quiet sky, where only the stars and the water move.
const FRAME_MS: u32 = 33;
const QUIET_FRAME_MS: u32 = 100;
/// The most seconds that one tick moves. After a longer delay the show goes on where it was.
const MAX_ELAPSED: f32 = 0.1;
/// Seconds from one rocket to the next while a key is held.
const HELD_GAP: f32 = 0.16;
/// How long a notice stays, and how long it then takes to fade.
const NOTICE_SECONDS: f32 = 1.8;
const HINT_SECONDS: f32 = 5.0;
const FADE_SECONDS: f32 = 0.5;
/// The keys for a first look. The keys card has the rest.
const HINTS: [Hint; 3] = [
    Hint { key: "Spc", action: "Launch" },
    Hint { key: "1-0", action: "Choose" },
    Hint { key: "Fn+H", action: "Keys" },
];
const GREETING: &str = "Happy New Year";
const GREETING_Y: i32 = 7;
const LETTER: i32 = 8;
const COUNTDOWN_Y: i32 = 48;
/// The size of a dot of the countdown, with the gap after it.
const DOT: i32 = 6;
/// A notice sits where the hint bar of other apps is.
const NOTICE_Y: i32 = 153;
const NOTICE_HEIGHT: i32 = 17;
/// How much the scene darkens behind text, towards the background of the theme.
const NOTICE_SHADE: f32 = 0.8;
const CARD_SHADE: f32 = 0.86;
const COUNTDOWN_SHADE: f32 = 0.7;
const CARD_TOP: i32 = 22;
const CARD_ROW: i32 = 16;
const PATTERN_ROW: i32 = 24;
const CARD_MARGIN: i32 = 10;
/// The same for every key, so that what they do lines up.
const BADGE_WIDTH: i32 = 40;

/// The time of the device, down to the second.
fn device_clock() -> DateTime {
    let since = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default();
    qubix::local_time(since.as_secs() as i64)
}

fn on_off(on: bool) -> String {
    if on { "On" } else { "Off" }.to_string()
}

/// A key in a badge, as the hint bar draws it. Returns the x after it.
fn draw_badge(canvas: &mut Canvas, x: i32, y: i32, width: i32, key: &str, fill: Color, text: Color) -> i32 {
    canvas.fill(Rect::new(x, y, width, cap_height(Font::Mono) + 5), fill);
    canvas.text(x + (width - text_width(key)) / 2, y + 2, key, text);
    x + width
}

/// What the bottom of the screen says for a moment.
#[derive(Clone, PartialEq, Debug)]
enum Notice {
    /// What changed and its value now, such as "Show" and "Lively".
    Changed(&'static str, String),
    /// The first keys to try.
    Hints,
}

impl Notice {
    fn width(&self) -> i32 {
        match self {
            Notice::Changed(what, value) => text_width(what) + 8 + text_width(value),
            Notice::Hints => {
                HINTS.iter().map(|hint| text_width(hint.key) + 8 + 5 + text_width(hint.action) + 10).sum::<i32>() - 10
            }
        }
    }

    fn draw(&self, canvas: &mut Canvas, theme: &Theme, opacity: f32) {
        let fade = |role: Color| mix(theme.background, role, (opacity * 255.0) as u8);
        let y = NOTICE_Y + (NOTICE_HEIGHT - cap_height(Font::Mono)) / 2;
        let mut x = (WIDTH - self.width()) / 2;
        match self {
            Notice::Changed(what, value) => {
                canvas.text(x, y, what, fade(theme.text));
                canvas.text(x + text_width(what) + 8, y, value, fade(theme.highlight));
            }
            Notice::Hints => {
                for hint in HINTS {
                    let width = text_width(hint.key) + 8;
                    x = draw_badge(canvas, x, y - 2, width, hint.key, fade(theme.main), fade(theme.text_on_main)) + 5;
                    canvas.text(x, y, hint.action, fade(theme.text));
                    x += text_width(hint.action) + 10;
                }
            }
        }
    }
}

/// The two pages that Fn+H opens, one after the other.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Card {
    Keys,
    Patterns,
}

struct App {
    show: Show,
    scene: Scene,
    light: Light,
    settings: Settings,
    store: Store,
    /// The last choice could not be written.
    is_lost: bool,
    sound: Sound,
    ear: Ear,
    /// In seconds of the show. It stands still in a pause.
    time: f32,
    /// Time that has passed and is less than a step.
    rest: f32,
    /// The steps since the last drawing.
    steps: u32,
    last_launch: f32,
    is_paused: bool,
    is_in_front: bool,
    card: Option<Card>,
    notice: Notice,
    notice_until: f32,
    /// What the system said in the last frame, with the date that counts. None while nobody knows the date.
    status: Option<Status>,
    /// A date instead of that of the device.
    stand_in: Option<Date>,
    clock: fn() -> DateTime,
    countdown: Option<u8>,
    /// The year whose grand finale has begun.
    welcomed: Option<u16>,
    /// The greeting with its year, made anew only when the year changes.
    greeting: (Option<u16>, String),
}

impl App {
    fn new(store: Store, mut sound: Sound, random: Random) -> App {
        let settings = Settings::read(&store);
        sound.is_on = settings.sound;
        let mut show = Show::new(random);
        show.preferred = palette::preferred(settings.palette);
        App {
            show,
            scene: Scene::new(),
            light: Light::new(),
            settings,
            store,
            is_lost: false,
            sound,
            ear: Ear::default(),
            time: 0.0,
            rest: 0.0,
            steps: 0,
            last_launch: 0.0,
            is_paused: false,
            is_in_front: true,
            card: None,
            notice: Notice::Hints,
            notice_until: HINT_SECONDS,
            status: None,
            stand_in: None,
            clock: device_clock,
            countdown: None,
            welcomed: None,
            greeting: (None, GREETING.to_string()),
        }
    }

    fn say(&mut self, notice: Notice, seconds: f32) {
        self.notice = notice;
        self.notice_until = self.time + seconds;
    }

    /// The notice and how visible it is, from 0 to 1, while it shows.
    fn visible_notice(&self) -> Option<(&Notice, f32)> {
        let opacity = ((self.notice_until - self.time) / FADE_SECONDS).min(1.0);
        (opacity > 0.0 && self.card.is_none()).then_some((&self.notice, opacity))
    }

    fn palette_label(&self) -> String {
        format!("{} {}/{}", palette::name_of(self.settings.palette), self.settings.palette + 1, palette::COUNT)
    }

    /// Keeps a changed choice and says what changed, and when it will be forgotten.
    fn changed(&mut self, what: &'static str, value: String) {
        self.is_lost = !self.settings.save(&mut self.store);
        let value = if self.is_lost { format!("{value}, Not Saved") } else { value };
        self.say(Notice::Changed(what, value), NOTICE_SECONDS);
    }

    /// A rocket from the boat. It ends a pause and closes the card, as nobody would see it otherwise. A key that is only
    /// still held does neither, as whoever stopped the show or opened the card meanwhile wants that.
    fn launch(&mut self, pattern: Option<Pattern>, is_repeat: bool) {
        let is_stopped = self.is_paused || self.card.is_some();
        if is_repeat && (is_stopped || self.time - self.last_launch < HELD_GAP) {
            return;
        }
        if self.is_paused && matches!(self.notice, Notice::Changed("Pause", _)) {
            // It says that the pause is on.
            self.notice_until = self.time;
        }
        self.is_paused = false;
        self.card = None;
        self.last_launch = self.time;
        self.show.launch(pattern);
        if let (Some(pattern), false) = (pattern, is_repeat) {
            self.say(Notice::Changed("Launch", pattern.name().to_string()), NOTICE_SECONDS);
        }
    }

    fn change_pace(&mut self, pace: usize) {
        self.settings.pace = pace.min(PACES.len() - 1);
        self.changed("Show", PACES[self.settings.pace].to_string());
    }

    /// Returns true when the app should quit.
    fn handle_key(&mut self, key: &Key) -> bool {
        // A key with Ctrl or Alt means nothing here, and letting go does nothing.
        if !key.down || key.ctrl || key.alt {
            return false;
        }
        self.sound.wake();
        let pressed = key.character().map(|character| character.to_ascii_lowercase());
        // These go on while the key is held. All others act once for each press.
        match (pressed, key.named) {
            (None, key::SPACE | key::ENTER) => {
                self.launch(None, key.repeat);
                return false;
            }
            (Some(digit @ '0'..='9'), _) => {
                // The keys are in this order on the keyboard: 1 to 9, then 0.
                let index = (digit as usize - '0' as usize + 9) % 10;
                self.launch(Some(Pattern::ALL[index]), key.repeat);
                return false;
            }
            (Some('z'), _) | (None, key::LEFT) => {
                self.show.place = (self.show.place - PLACE_STEP).max(PLACES.0);
                return false;
            }
            (Some('c'), _) | (None, key::RIGHT) => {
                self.show.place = (self.show.place + PLACE_STEP).min(PLACES.1);
                return false;
            }
            _ if key.repeat => return false,
            _ => {}
        }
        match (pressed, key.named) {
            (None, key::ESC) if self.card.is_some() => self.card = None,
            (None, key::ESC) => return true,
            (Some('h'), _) | (None, key::HELP) => {
                self.card = match self.card {
                    None => Some(Card::Keys),
                    Some(Card::Keys) => Some(Card::Patterns),
                    Some(Card::Patterns) => None,
                };
            }
            (Some('f'), _) | (None, key::UP) => self.change_pace(self.settings.pace + 1),
            (Some('x'), _) | (None, key::DOWN) => self.change_pace(self.settings.pace.saturating_sub(1)),
            (Some('p'), _) => {
                self.settings.palette = (self.settings.palette + 1) % palette::COUNT;
                self.show.preferred = palette::preferred(self.settings.palette);
                self.changed("Colour", self.palette_label());
            }
            (Some('a'), _) => {
                self.settings.automatic = !self.settings.automatic;
                if !self.settings.automatic {
                    self.show.stop();
                }
                self.changed("Automatic", on_off(self.settings.automatic));
            }
            (Some('m'), _) => {
                self.settings.sound = !self.settings.sound;
                self.sound.is_on = self.settings.sound;
                self.changed("Sound", on_off(self.settings.sound));
                Ear::sample(&self.sound);
            }
            (Some('s'), _) => {
                self.is_paused = !self.is_paused;
                self.say(Notice::Changed("Pause", on_off(self.is_paused)), NOTICE_SECONDS);
            }
            _ if self.card.is_none() => self.say(Notice::Hints, HINT_SECONDS),
            _ => {}
        }
        false
    }

    /// The grand finale for a new year, once.
    fn welcome(&mut self, year: u16) {
        if self.welcomed != Some(year) {
            self.welcomed = Some(year);
            self.show.grand_finale(Some(year));
        }
    }

    /// Counts the last seconds of the year. The rockets of the grand finale rise in the last one, and so they burst at
    /// midnight.
    fn count_down(&mut self) {
        let Some(status) = self.status.filter(midnight::is_near) else {
            self.countdown = None;
            return;
        };
        let mut clock = (self.clock)();
        if let Some(Date { year, month, day }) = self.stand_in {
            (clock.year, clock.month, clock.day) = (year, month, day);
        }
        self.countdown = midnight::seconds_left(&status, &clock);
        if self.countdown == Some(1) {
            self.welcome(status.year + 1);
        }
    }

    fn update(&mut self, seconds: f32) {
        self.count_down();
        self.rest += seconds.min(MAX_ELAPSED);
        while self.rest >= STEP {
            self.rest -= STEP;
            self.time += STEP;
            self.steps += 1;
            self.show.step(self.settings.automatic, self.settings.pace);
        }
        self.ear.listen(&self.show.effects, &self.sound, self.time);
    }

    /// Takes in the date of a frame. A new year that began in a pause or behind another app gets its finale too.
    fn look_at(&mut self, status: &Status) {
        let status = midnight::dated(self.stand_in, status);
        let looks = self.status.zip(status);
        if let Some(year) = looks.and_then(|(before, now)| midnight::new_year(&before, &now)) {
            self.welcome(year);
        }
        self.status = status;
        // In a pause nobody counts, and a number must not stay on after midnight.
        self.countdown = self.countdown.filter(|_| status.as_ref().is_some_and(midnight::is_near));
        let year = status.map(|status| midnight::greeted_year(status.year, status.month));
        if year != self.greeting.0 {
            let text = year.map_or(GREETING.to_string(), |year| format!("{GREETING} {year}"));
            self.greeting = (year, text);
        }
    }

    /// The greeting, whose letters go from one colour to another. It is part of the picture, like the printing on a
    /// card, so it has the colours of the palette.
    fn draw_greeting(&self, canvas: &mut Canvas, palette: &Palette) {
        let text = &self.greeting.1;
        let shadow = color(palette.night);
        let left = (WIDTH - text_width(text)) / 2;
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1), (1, 1)] {
            canvas.text(left + dx, GREETING_Y + dy, text, shadow);
        }
        let last = (text.len() - 1) as f32;
        for (index, _) in text.char_indices() {
            let ink = palette::mix(palette.greeting.0, palette.greeting.1, index as f32 / last);
            canvas.text(left + index as i32 * LETTER, GREETING_Y, &text[index..index + 1], color(ink));
        }
    }

    /// The seconds that are left, in large dots like those of the year in the sky.
    fn draw_countdown(&self, canvas: &mut Canvas, palette: &Palette, seconds: u8) {
        let digits = [seconds / 10, seconds % 10];
        let digits = if seconds < 10 { &digits[1..] } else { &digits[..] };
        let left = (WIDTH - (digits.len() as i32 * 6 - 1) * DOT) / 2;
        let ink = color(palette.greeting.0);
        for (place, digit) in digits.iter().enumerate() {
            for (row, bits) in DIGITS[*digit as usize].iter().enumerate() {
                for column in (0..5).filter(|column| bits >> (4 - column) & 1 == 1) {
                    let (x, y) = (left + (place as i32 * 6 + column) * DOT, COUNTDOWN_Y + row as i32 * DOT);
                    canvas.fill(Rect::new(x, y, DOT - 1, DOT - 1), ink);
                }
            }
        }
    }

    /// Each key, what it does, and its value now.
    fn key_rows(&self) -> [(&'static str, &'static str, String); 8] {
        let along = (self.show.place - PLACES.0) / (PLACES.1 - PLACES.0) * 100.0;
        [
            ("Spc", "Launch", "Any Pattern".to_string()),
            ("1-0", "Launch", "One Pattern".to_string()),
            ("Z/C", "Boat", format!("{along:.0}%")),
            ("F/X", "Show", PACES[self.settings.pace].to_string()),
            ("A", "Automatic", on_off(self.settings.automatic)),
            ("P", "Colour", self.palette_label()),
            ("M", "Sound", on_off(self.settings.sound)),
            ("S", "Pause", on_off(self.is_paused)),
        ]
    }

    /// A page of the card over the darkened scene, with the title and the hints of the system.
    fn draw_card(&self, canvas: &mut Canvas, theme: &Theme, card: Card) {
        canvas.title_bar(if self.is_lost { "Not Saved" } else { "Firework" });
        match card {
            Card::Keys => {
                for (row, (key, action, value)) in self.key_rows().iter().enumerate() {
                    let y = CARD_TOP + row as i32 * CARD_ROW;
                    let after = draw_badge(canvas, CARD_MARGIN, y, BADGE_WIDTH, key, theme.main, theme.text_on_main);
                    canvas.text(after + 10, y + 2, action, theme.text);
                    canvas.text_right(WIDTH - CARD_MARGIN, y + 2, value, theme.highlight);
                }
            }
            Card::Patterns => {
                for (index, pattern) in Pattern::ALL.into_iter().enumerate() {
                    let (column, row) = (index as i32 / 5, index as i32 % 5);
                    let (x, y) = (CARD_MARGIN + column * WIDTH / 2, CARD_TOP + 5 + row * PATTERN_ROW);
                    let number = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"][index];
                    let after = draw_badge(canvas, x, y, 16, number, theme.main, theme.text_on_main);
                    canvas.text(after + 8, y + 2, pattern.name(), theme.name);
                }
            }
        }
        let next = if card == Card::Keys { "Patterns" } else { "Close" };
        canvas.hint_bar(&[Hint { key: "Esc", action: "Back" }, Hint { key: "Fn+H", action: next }], 2, card as u32);
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        self.look_at(&context.status);
        let theme = context.theme();
        let palette = palette::palette(self.settings.palette, theme);
        let steps = std::mem::take(&mut self.steps);
        paint::draw(&mut self.light, &mut self.scene, &mut self.show, &palette, self.time, steps);
        let background = rgb(theme.background);
        if self.card.is_some() {
            let all = Rect::new(0, 0, WIDTH, arcade::HEIGHT);
            self.light.shade(all, background, CARD_SHADE, 0);
        }
        if self.card.is_none() && self.countdown.is_some() {
            let area = Rect::new(WIDTH / 2 - 52, COUNTDOWN_Y - 16, 104, 7 * DOT + 32);
            self.light.shade(area, palette.night, COUNTDOWN_SHADE, 16);
        }
        if let Some((width, opacity)) = self.visible_notice().map(|(notice, part)| (notice.width() + 24, part)) {
            let area = Rect::new((WIDTH - width) / 2, NOTICE_Y - 2, width, NOTICE_HEIGHT + 4);
            self.light.shade(area, background, NOTICE_SHADE * opacity, 6);
        }
        canvas.image(Rect::new(0, 0, WIDTH, arcade::HEIGHT), self.light.finish());
        if let Some(card) = self.card {
            return self.draw_card(canvas, theme, card);
        }
        self.draw_greeting(canvas, &palette);
        if let Some(seconds) = self.countdown {
            self.draw_countdown(canvas, &palette, seconds);
        }
        if let Some((notice, opacity)) = self.visible_notice() {
            notice.draw(canvas, theme, opacity);
        }
    }
}

impl Default for App {
    /// Reads the file with the choices, which the kit does before the first frame.
    fn default() -> App {
        let app = App::new(Store::load(FILE, ABOUT), Sound::open(false), Random::from_clock());
        App { stand_in: season::stand_in(), ..app }
    }
}

impl Render for App {
    fn handle_key(&mut self, key: &Key) -> Action {
        if App::handle_key(self, key) {
            // The last chance for what couldn't be saved.
            if self.is_lost {
                self.settings.save(&mut self.store);
            }
            self.sound.stop();
            Action::Quit
        } else {
            Action::Stay
        }
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        App::render(self, canvas, context);
    }

    /// In a pause, behind the card and behind another app nothing moves, and the processor can sleep.
    fn tick_interval(&self) -> Option<u32> {
        if self.is_paused || !self.is_in_front || self.card.is_some() {
            None
        } else if self.show.is_quiet() && self.visible_notice().is_none() {
            Some(QUIET_FRAME_MS)
        } else {
            Some(FRAME_MS)
        }
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        self.update(elapsed_ms as f32 / 1000.0);
        Action::Stay
    }

    fn focused(&mut self, on: bool) {
        self.is_in_front = on;
    }
}

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::{midnight, on_off, App, Card, Notice, HINT_SECONDS, NOTICE_SECONDS, QUIET_FRAME_MS};
    use crate::palette::{self, tests::themes};
    use crate::patterns::Pattern;
    use crate::settings::Settings;
    use crate::show::{PACES, PLACES};
    use arcade::season::Date;
    use arcade::{Random, Sound, Store, WIDTH};
    use qubix::{key, text_width, Canvas, DateTime, Key, Render, Status};

    fn app() -> App {
        App::new(Store::at(None, ""), Sound::silent(), Random::new(1))
    }

    fn press(app: &mut App, key: Key) -> bool {
        app.handle_key(&key)
    }

    fn draw(app: &mut App, status: Status) {
        let theme = themes()[0];
        let mut context = qubix::stand_ins::context(&theme);
        context.status = status;
        app.render(&mut Canvas::new(std::ptr::null_mut()), &context);
    }

    fn run(app: &mut App, seconds: f32) {
        for _ in 0..(seconds / 0.05) as usize {
            app.update(0.05);
        }
    }

    #[test]
    fn digits_launch_their_pattern_and_say_its_name() {
        let mut app = app();
        for (digit, pattern) in "1234567890".chars().zip(Pattern::ALL) {
            press(&mut app, Key::typed(digit));
            assert_eq!(app.show.rockets.last().unwrap().pattern, pattern);
            assert_eq!(app.notice, Notice::Changed("Launch", pattern.name().to_string()));
        }
        press(&mut app, Key::named(key::SPACE));
        press(&mut app, Key::named(key::ENTER));
        assert_eq!(app.show.rockets.len(), 12);
    }

    #[test]
    fn a_held_key_launches_one_after_the_other() {
        let mut app = app();
        app.settings.automatic = false;
        press(&mut app, Key::named(key::SPACE));
        for _ in 0..30 {
            app.update(1.0 / 30.0);
            press(&mut app, Key { repeat: true, ..Key::named(key::SPACE) });
        }
        assert!((5..=8).contains(&app.show.effects.launches), "{}", app.show.effects.launches);
        // A held P would run through all palettes.
        press(&mut app, Key { repeat: true, ..Key::typed('p') });
        assert_eq!(app.settings.palette, 0);
    }

    #[test]
    fn only_a_new_press_ends_a_pause_or_closes_the_card() {
        for launch in [Key::named(key::SPACE), Key::named(key::ENTER), Key::typed('4')] {
            for stop in [Key::typed('s'), Key::named(key::HELP)] {
                let mut app = app();
                press(&mut app, launch);
                run(&mut app, 0.5);
                press(&mut app, stop);
                let rockets = app.show.rockets.len();
                for _ in 0..9 {
                    press(&mut app, Key { repeat: true, ..launch });
                }
                assert!(app.is_paused || app.card.is_some());
                assert_eq!(app.show.rockets.len(), rockets);
                press(&mut app, launch);
                assert!(!app.is_paused && app.card.is_none());
                assert_eq!(app.show.rockets.len(), rockets + 1);
            }
        }
    }

    #[test]
    fn a_rocket_that_ends_a_pause_takes_its_notice_away() {
        let mut app = app();
        press(&mut app, Key::typed('s'));
        assert_eq!(app.visible_notice().map(|(notice, _)| notice), Some(&Notice::Changed("Pause", on_off(true))));
        press(&mut app, Key::named(key::SPACE));
        assert!(app.visible_notice().is_none());
        // Another notice stays for its time, and a pause that a key ended says so.
        press(&mut app, Key::typed('s'));
        press(&mut app, Key::typed('p'));
        press(&mut app, Key::named(key::SPACE));
        assert!(matches!(app.visible_notice(), Some((Notice::Changed("Colour", _), _))));
        press(&mut app, Key::typed('s'));
        press(&mut app, Key::typed('s'));
        press(&mut app, Key::named(key::SPACE));
        assert_eq!(app.visible_notice().map(|(notice, _)| notice), Some(&Notice::Changed("Pause", on_off(false))));
    }

    #[test]
    fn letters_change_the_show_in_either_case() {
        let mut app = app();
        press(&mut app, Key::typed('F'));
        assert_eq!(app.notice, Notice::Changed("Show", "Lively".to_string()));
        for _ in 0..9 {
            press(&mut app, Key::named(key::UP));
        }
        assert_eq!(PACES[app.settings.pace], "Wild");
        for _ in 0..9 {
            press(&mut app, Key::typed('x'));
        }
        assert_eq!(app.settings.pace, 0);
        press(&mut app, Key::typed('p'));
        assert_eq!(app.notice, Notice::Changed("Colour", format!("Red-Gold 2/{}", palette::COUNT)));
        press(&mut app, Key::typed('A'));
        press(&mut app, Key::typed('m'));
        assert!(!app.settings.automatic && app.settings.sound && app.sound.is_on);
        for _ in 0..99 {
            press(&mut app, Key::typed('z'));
        }
        assert_eq!(app.show.place, PLACES.0);
        press(&mut app, Key::named(key::RIGHT));
        assert!(app.show.place > PLACES.0);
    }

    #[test]
    fn modified_keys_and_releases_do_nothing() {
        let mut app = app();
        let before = app.settings;
        for key in [Key::typed('p'), Key::typed('a'), Key::typed('3'), Key::named(key::SPACE), Key::named(key::ESC)] {
            for modified in [Key { ctrl: true, ..key }, Key { alt: true, ..key }, Key { down: false, ..key }] {
                assert!(!press(&mut app, modified));
            }
        }
        assert_eq!((app.settings, app.show.rockets.len()), (before, 0));
    }

    #[test]
    fn fn_h_goes_through_the_card_and_esc_closes_it_before_leaving() {
        let mut app = app();
        press(&mut app, Key::named(key::HELP));
        assert_eq!(app.card, Some(Card::Keys));
        press(&mut app, Key::typed('f')); // The card shows the new value.
        assert_eq!(app.key_rows()[3].2, "Lively");
        press(&mut app, Key::typed('h'));
        assert_eq!(app.card, Some(Card::Patterns));
        assert!(!press(&mut app, Key::named(key::ESC)));
        assert_eq!(app.card, None);
        press(&mut app, Key::named(key::HELP));
        press(&mut app, Key::typed('4')); // Nobody would see the rocket behind the card.
        assert_eq!((app.card, app.show.rockets.len()), (None, 1));
        assert!(press(&mut app, Key::named(key::ESC)));
    }

    #[test]
    fn nothing_ticks_in_a_pause_behind_the_card_or_behind_another_app() {
        let mut app = app();
        assert!(app.tick_interval().is_some());
        press(&mut app, Key::typed('s'));
        assert_eq!(app.tick_interval(), None);
        press(&mut app, Key::named(key::SPACE)); // A rocket ends the pause.
        assert!(app.tick_interval().is_some());
        press(&mut app, Key::named(key::HELP));
        assert_eq!(app.tick_interval(), None);
        press(&mut app, Key::named(key::ESC));
        app.focused(false);
        assert_eq!(app.tick_interval(), None);
        app.focused(true);
        assert!(app.tick_interval().is_some());
        // An empty sky needs fewer frames.
        press(&mut app, Key::typed('a'));
        run(&mut app, 15.0);
        assert_eq!(app.tick_interval(), Some(QUIET_FRAME_MS));
    }

    #[test]
    fn a_long_delay_moves_the_show_only_a_little() {
        let mut app = app();
        app.tick(60_000);
        assert!(app.time <= 0.11);
        // A short one is not lost.
        let before = app.time;
        for _ in 0..100 {
            app.tick(5);
        }
        assert!((app.time - before - 0.5).abs() < 0.05);
    }

    #[test]
    fn notices_fade_and_an_unknown_key_brings_back_the_hints() {
        let mut app = app();
        assert!(app.visible_notice().is_some());
        run(&mut app, HINT_SECONDS + 1.0);
        assert!(app.visible_notice().is_none());
        press(&mut app, Key::typed('q'));
        assert_eq!(app.visible_notice().map(|(notice, _)| notice), Some(&Notice::Hints));
        press(&mut app, Key::typed('p'));
        run(&mut app, NOTICE_SECONDS - 0.25);
        let (_, opacity) = app.visible_notice().unwrap();
        assert!(opacity > 0.0 && opacity < 1.0, "{opacity}");
    }

    #[test]
    fn every_text_fits() {
        let mut app = app();
        assert!(Notice::Hints.width() + 24 <= WIDTH);
        for (key, action, value) in app.key_rows() {
            assert!(text_width(key) <= super::BADGE_WIDTH - 8);
            assert!(60 + text_width(action) + 16 + text_width(&value) + 10 <= WIDTH);
        }
        for pattern in Pattern::ALL {
            assert!(10 + 16 + 8 + text_width(pattern.name()) <= WIDTH / 2);
        }
        for index in 0..palette::COUNT {
            app.settings.palette = index;
            let longest = Notice::Changed("Colour", format!("{}, Not Saved", app.palette_label()));
            assert!(longest.width() + 24 <= WIDTH);
        }
    }

    #[test]
    fn a_choice_is_saved_at_once_and_a_pause_is_not() {
        let path = std::env::temp_dir().join(format!("qubix-firework-app-{}.conf", std::process::id()));
        let mut app = App::new(Store::at(Some(path.clone()), ""), Sound::silent(), Random::new(1));
        for letter in "ppmfas".chars() {
            press(&mut app, Key::typed(letter));
        }
        let again = App::new(Store::at(Some(path.clone()), ""), Sound::silent(), Random::new(1));
        std::fs::remove_file(path).unwrap();
        assert_eq!(again.settings, Settings { palette: 2, pace: 2, automatic: false, sound: true });
        assert_eq!(again.settings, app.settings);
        assert!(again.sound.is_on && !again.is_paused);
    }

    #[test]
    fn a_choice_that_cannot_be_saved_says_so() {
        let store = Store::at(Some("/dev/null/firework.conf".into()), "");
        let mut app = App::new(store, Sound::silent(), Random::new(1));
        press(&mut app, Key::typed('a'));
        assert_eq!(app.notice, Notice::Changed("Automatic", "Off, Not Saved".to_string()));
        assert!(app.is_lost);
    }

    #[test]
    fn the_greeting_names_the_right_year() {
        let mut app = app();
        for (date, expected) in [
            ((2026, 11, 30), "Happy New Year 2026"),
            ((2026, 12, 1), "Happy New Year 2027"),
            ((2026, 12, 31), "Happy New Year 2027"),
            ((2027, 1, 1), "Happy New Year 2027"),
            ((2027, 11, 30), "Happy New Year 2027"),
            ((1970, 1, 1), "Happy New Year"),
        ] {
            draw(&mut app, midnight::tests::status(date, (12, 0)));
            assert_eq!(app.greeting.1, expected);
        }
        app.stand_in = Some(Date { year: 2030, month: 12, day: 31 });
        draw(&mut app, midnight::tests::status((1970, 1, 1), (0, 0)));
        assert_eq!(app.greeting.1, "Happy New Year 2031");
    }

    #[test]
    fn a_stand_in_counts_down_with_the_time_of_the_device() {
        let mut app = app();
        press(&mut app, Key::typed('a'));
        app.stand_in = Some(Date { year: 2026, month: 12, day: 31 });
        app.clock = || DateTime { year: 2026, month: 5, day: 4, hour: 23, minute: 59, second: 59 };
        draw(&mut app, midnight::tests::status((2026, 5, 4), (23, 59)));
        app.tick(33);
        assert_eq!((app.countdown, app.welcomed), (Some(1), Some(2027)));
        draw(&mut app, midnight::tests::status((2026, 5, 5), (0, 0)));
        assert_eq!((app.countdown, app.greeting.1.as_str()), (None, "Happy New Year 2027"));
    }

    #[test]
    fn midnight_is_counted_down_to_and_has_one_grand_finale() {
        let mut app = app();
        press(&mut app, Key::typed('a'));
        app.clock = || DateTime { year: 2026, month: 12, day: 31, hour: 23, minute: 59, second: 53 };
        draw(&mut app, midnight::tests::status((2026, 12, 31), (23, 58)));
        app.tick(33);
        assert_eq!(app.countdown, None);
        draw(&mut app, midnight::tests::status((2026, 12, 31), (23, 59)));
        app.tick(33);
        assert_eq!((app.countdown, app.show.effects.launches), (Some(7), 0));
        app.clock = || DateTime { year: 2026, month: 12, day: 31, hour: 23, minute: 59, second: 59 };
        app.tick(33);
        assert_eq!((app.countdown, app.welcomed), (Some(1), Some(2027)));
        assert!(app.show.rockets.iter().any(|rocket| rocket.pattern == Pattern::Year(2027)));
        draw(&mut app, midnight::tests::status((2027, 1, 1), (0, 0)));
        run(&mut app, 60.0);
        let launches = app.show.effects.launches;
        assert!(app.countdown.is_none() && launches > 40);
        draw(&mut app, midnight::tests::status((2027, 1, 1), (0, 1)));
        run(&mut app, 20.0);
        assert_eq!(app.show.effects.launches, launches);
    }

    #[test]
    fn a_new_year_that_began_behind_another_app_is_welcomed_later() {
        let mut app = app();
        draw(&mut app, midnight::tests::status((2026, 12, 31), (22, 0)));
        app.focused(false);
        app.focused(true);
        draw(&mut app, midnight::tests::status((2027, 1, 1), (0, 20)));
        assert_eq!(app.welcomed, Some(2027));
    }

    #[test]
    fn every_palette_renders_with_and_without_the_card() {
        for theme in &themes() {
            let context = qubix::stand_ins::context(theme);
            let mut app = app();
            for _ in 0..palette::COUNT {
                run(&mut app, 3.0);
                for _ in 0..3 {
                    app.countdown = Some(10);
                    app.render(&mut Canvas::new(std::ptr::null_mut()), &context);
                    press(&mut app, Key::named(key::HELP));
                }
                press(&mut app, Key::typed('p'));
            }
        }
    }

    #[test]
    fn thousands_of_random_keys_break_nothing() {
        let mut random = Random::new(2027);
        let mut app = app();
        let days = [(2026, 12, 31), (2027, 1, 1), (2027, 7, 1), (1970, 1, 1)];
        for _ in 0..12_000 {
            let key = if random.chance(60) {
                Key::typed(random.between(32, 126) as u8 as char)
            } else {
                Key::named(random.between(1, 37) as u32)
            };
            let key = Key {
                down: random.chance(75),
                repeat: random.chance(20),
                ctrl: random.chance(5),
                alt: random.chance(5),
                shift: random.chance(20),
                ..key
            };
            press(&mut app, key);
            assert!(app.settings.palette < palette::COUNT && app.settings.pace < PACES.len());
            assert!((PLACES.0..=PLACES.1).contains(&app.show.place));
            if app.tick_interval().is_some() {
                app.tick(random.below(140));
            }
            if random.chance(12) {
                let day = days[random.below(4) as usize];
                draw(&mut app, midnight::tests::status(day, (23, random.between(58, 59) as u8)));
            }
            if random.chance(2) {
                app.focused(random.chance(70));
            }
        }
        assert_eq!(on_off(true), "On");
    }
}
