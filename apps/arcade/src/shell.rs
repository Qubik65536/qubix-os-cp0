//! What is around a game: the menu with its choices, the pause, the end, the keys, the guide, the sound and the best scores. A
//! game brings its rules and its drawing as a `Game`, and the shell runs them in steps of a fixed length. So the same keys do the
//! same in all of them, and a game knows neither a file nor the App Switcher.

use std::fmt::{self, Write};

use qubix::{key, Action, Canvas, Context, Hint, Key, Rect, Render, Theme};

use crate::guide::{Answer, Guide, Lesson, OPEN_HINT};
use crate::held::Direction;
use crate::pad::Pad;
use crate::pause::{self, PauseMenu, Wish};
use crate::picture::{Picture, Sprite, WIDTH};
use crate::random::Random;
use crate::sound::Sound;
use crate::store::Store;
use crate::ui::{badge, card, darken, text_in_middle, BODY};

/// A step of every game, about 60 a second.
pub const STEP_MS: u32 = 16;
/// The same in seconds.
pub const STEP: f32 = STEP_MS as f32 / 1000.0;
/// About 30 pictures a second, each after two whole steps. With 33 ms every sixteenth picture would be three steps after the last
/// one, and whatever moves fast would jerk twice a second.
const TICK_MS: u32 = 2 * STEP_MS;
/// A game starts with half a step of time in hand. So a tick that comes some milliseconds early or late still makes two steps.
const IN_HAND_MS: u32 = STEP_MS / 2;
/// After a longer pause a game goes on where it was, and doesn't jump.
const MOST_MS: u32 = 100;
/// A game stands still for so long when it starts or goes on, so that both thumbs find their keys.
const READY_MS: u32 = 600;
/// After the end the scene is seen for so long, and then the card comes.
const LOOK_MS: u32 = 450;
/// From then on Enter starts the next game. A press that was still meant for the last one doesn't.
const CALM_MS: u32 = 900;
/// How long a message such as Sound Off stays.
const NOTICE_MS: u32 = 1200;

const ROW_LEFT: i32 = 6;
const ROW_WIDTH: i32 = 188;
const ROW_TOP: i32 = 24;
const ROW_HEIGHT: i32 = 19;
/// A menu with more rows than these has lower ones, and no sentences about the aim.
const FEW_ROWS: usize = 4;
const LOW_ROW_HEIGHT: i32 = 16;
/// The middle of the values of the rows, and how far their arrows are from it.
const VALUE: i32 = 132;
const REACH: i32 = 48;
/// The picture of a game in its menu.
const SAMPLE: Rect = Rect::new(206, 25, 106, 55);
/// The same in a menu with many rows.
const TALL_SAMPLE: Rect = Rect { h: 74, ..SAMPLE };
const SENTENCE_LEFT: i32 = 8;
const SENTENCE_TOP: i32 = 137;
const CARD_ROW: i32 = 18;
/// The most characters of the best score in the menu, beside its name.
const BEST_ROOM: usize = 8;
/// The same for every key, so that the texts line up.
const BADGE_WIDTH: i32 = 38;
const RESULT_WIDTH: i32 = 204;
/// The room beside the texts of that card.
const RESULT_PADDING: i32 = 12;
/// The widest sentence that fits on it.
pub(crate) const END_WIDTH: i32 = RESULT_WIDTH - 2 * RESULT_PADDING;

const ARROW: Sprite = Sprite::new(&["#....", "##...", "###..", "####.", "#####", "####.", "###..", "##...", "#...."]);

const MENU_HINTS: [Hint; 3] = [
    Hint { key: "Ent", action: "Start" },
    Hint { key: "FXZC", action: "Choose" },
    Hint { key: "Fn+H", action: "Help" },
];
/// Where a message is in the bar of the hints: at the height of their texts.
const NOTICE_TOP: i32 = BODY.y + BODY.h + 4;

const OVER_HINTS: [Hint; 3] =
    [Hint { key: "Ent", action: "Again" }, Hint { key: "Esc", action: "Menu" }, Hint { key: "Fn+H", action: "Help" }];
const CARD_HINTS: [Hint; 2] = [OPEN_HINT, Hint { key: "Esc", action: "Back" }];

/// A row of the menu: what it is called, what is chosen, and a sentence about that.
pub struct Choice {
    pub name: &'static str,
    pub value: &'static str,
    pub about: &'static str,
}

/// The rules and the drawing of one game.
pub trait Game {
    const TITLE: &'static str;
    /// The name of its file, such as "snake.conf", and what the first line of the file says.
    const FILE: &'static str;
    const ABOUT: &'static str;
    /// What the game is about, on two lines.
    const AIM: [&'static str; 2];
    /// How many rows of the menu are its own. The sound comes after them.
    const CHOICES: usize;
    /// Every way in which it can end, for the card of the end.
    const ENDS: &'static [&'static str];
    /// What the score is called. It is a time in milliseconds if less is better, and then 0 is none.
    const SCORE: &'static str = "Score";
    const IS_LESS_BETTER: bool = false;
    /// The guide for the first time.
    const LESSONS: &'static [Lesson];

    /// The game with the choices of its file.
    fn load(store: &Store) -> Self;
    fn choice(&self, row: usize) -> Choice;
    fn change(&mut self, row: usize, by: i32, store: &mut Store);
    /// Where the best score of these choices stands in the file.
    fn best_key(&self) -> &str;
    /// The keys in the bar while the game runs. P for a pause is the last one.
    fn hints(&self) -> &'static [Hint<'static>];
    /// Every key of the game and what it does, at most five.
    fn keys(&self) -> &'static [(&'static str, &'static str)];

    /// Starts from nothing. The same seed and the same keys give the same game.
    fn start(&mut self, seed: u64, store: &Store);
    /// One step of `STEP_MS`.
    fn step(&mut self, pad: &mut Pad, sound: &Sound);
    /// Forgets what keys have asked for and hasn't happened yet. It comes with a pause, the keys, the end and a change of the
    /// app, when the pad forgets its keys too.
    fn let_go(&mut self) {}
    /// Why the game is over, as a sentence. It is one of `ENDS`.
    fn end(&self) -> Option<&'static str>;
    fn score(&self) -> u32;
    /// Writes a score with at most so many characters.
    fn write_score<'a>(&self, text: &'a mut String, score: u32, room: usize) -> &'a str {
        put_score(text, score, room)
    }
    /// A lesson of the guide begins, in a game that was started for practice. So the game can put up what the lesson is about.
    fn begin_lesson(&mut self, _lesson: usize) {}
    /// Whether the player has done what the lesson asks for. It is asked after the steps, for a lesson that the game knows the
    /// end of.
    fn has_learned(&mut self, _lesson: usize) -> bool {
        false
    }
    fn write_title(&self, text: &mut String);
    /// How far the game got, for the card of a pause and of the end.
    fn write_result(&self, text: &mut String);
    /// Puts what else should last into the file. True when something changed.
    fn keep(&mut self, _store: &mut Store) -> bool {
        false
    }

    /// The shapes of the scene.
    fn draw(&self, picture: &mut Picture, theme: &Theme);
    /// What the game has to say for a moment, where the hints of the keys are, or an empty text.
    fn message(&self) -> &str {
        ""
    }
    /// The texts over the scene. `best` is the best score before this game.
    fn write(&self, canvas: &mut Canvas, theme: &Theme, best: u32, text: &mut String);
    /// The picture in the menu.
    fn draw_sample(&self, picture: &mut Picture, area: Rect, theme: &Theme);
}

/// Writes into a text that is there already, so that no frame needs new memory.
pub fn put<'a>(text: &'a mut String, what: fmt::Arguments) -> &'a str {
    text.clear();
    // Writing to a string never fails.
    let _ = text.write_fmt(what);
    text
}

/// Writes a score with at most so many characters, and at least five: whole if it fits, and else as 4.294B, 12.34M or 1.234K. It
/// rounds down, so that it never shows more than there is. The card of the end always has the whole score.
pub fn put_score(text: &mut String, score: u32, room: usize) -> &str {
    let digits = |number: u32| number.checked_ilog10().unwrap_or(0) as usize + 1;
    if digits(score) <= room {
        return put(text, format_args!("{score}"));
    }
    let units = [(1_000_000_000, 'B'), (1_000_000, 'M'), (1_000, 'K')];
    let (size, unit) = units.into_iter().find(|(size, _)| score >= *size).unwrap_or((1, ' '));
    let whole = score / size;
    // The point and the letter take two places.
    match room.saturating_sub(digits(whole) + 2).min(3) {
        0 => put(text, format_args!("{whole}{unit}")),
        places => {
            let part = u64::from(score % size) * 10u64.pow(places as u32) / u64::from(size);
            put(text, format_args!("{whole}.{part:0places$}{unit}"))
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Page {
    Menu,
    Play,
    Paused,
    Over,
}

/// A game for the guide, beside the one that counts.
struct Practice<G: Game> {
    game: G,
    pad: Pad,
    guide: Guide,
    owed: u32,
    seed: u64,
}

impl<G: Game> Practice<G> {
    fn new(store: &Store, seed: u64) -> Practice<G> {
        let mut practice =
            Practice { game: G::load(store), pad: Pad::default(), guide: Guide::new(G::LESSONS), owed: 0, seed };
        practice.restart(store);
        practice
    }

    fn restart(&mut self, store: &Store) {
        self.let_go();
        self.game.start(self.seed, store);
        self.game.begin_lesson(self.guide.lesson());
    }

    fn let_go(&mut self) {
        self.pad.clear();
        self.game.let_go();
        self.owed = IN_HAND_MS;
    }

    /// Takes a key that went down. True when the guide is over.
    fn press(&mut self, key: &Key) -> bool {
        match self.guide.press(key) {
            Answer::Stay => self.let_go(),
            Answer::Play => self.pad.handle(key),
            Answer::Begin => self.begin(),
            Answer::Leave => return true,
        }
        false
    }

    fn begin(&mut self) {
        self.let_go();
        self.game.begin_lesson(self.guide.lesson());
    }

    fn update(&mut self, elapsed_ms: u32, sound: &Sound, store: &Store) {
        let was_running = self.guide.is_running();
        if was_running {
            self.owed += elapsed_ms.min(MOST_MS);
            while self.owed >= STEP_MS {
                self.owed -= STEP_MS;
                self.game.step(&mut self.pad, sound);
                self.pad.settle();
                if self.game.end().is_some() {
                    self.guide.fail();
                    return self.restart(store);
                }
            }
        }
        let is_done = was_running && self.game.has_learned(self.guide.lesson());
        if self.guide.pass(elapsed_ms, is_done) == Answer::Begin {
            self.begin();
        }
    }
}

pub struct Shell<G: Game> {
    pub game: G,
    pub page: Page,
    store: Store,
    /// The last save failed.
    is_unsaved: bool,
    sound: Sound,
    random: Random,
    pad: Pad,
    row: usize,
    pause: PauseMenu,
    /// The guide with its own game, over everything else.
    practice: Option<Box<Practice<G>>>,
    /// The keys, over everything else.
    is_card_open: bool,
    /// Milliseconds that no step was made for yet.
    owed: u32,
    /// Milliseconds until the game moves.
    ready: u32,
    /// Milliseconds since the end.
    since_end: u32,
    best_before: u32,
    notice: &'static str,
    notice_ms: u32,
    picture: Picture,
    text: String,
}

impl<G: Game> Shell<G> {
    pub fn new(store: Store, sound: Sound, random: Random) -> Shell<G> {
        let mut shell = Shell {
            game: G::load(&store),
            page: Page::Menu,
            store,
            is_unsaved: false,
            sound,
            random,
            pad: Pad::default(),
            row: 0,
            pause: PauseMenu::default(),
            practice: None,
            is_card_open: false,
            owed: 0,
            ready: 0,
            since_end: 0,
            best_before: 0,
            notice: "",
            notice_ms: 0,
            picture: Picture::new(),
            text: String::with_capacity(64),
        };
        if Guide::is_new(&shell.store) {
            shell.open_guide();
        }
        shell
    }

    fn best(&self) -> u32 {
        self.store.number(self.game.best_key())
    }

    fn save(&mut self) {
        self.is_unsaved = !self.store.save();
    }

    /// Keeps the score as soon as the game stops for any reason, so that no way out of it loses a best score.
    fn keep(&mut self) {
        if self.page == Page::Menu {
            return;
        }
        let (key, score) = (self.game.best_key(), self.game.score());
        let is_best =
            if G::IS_LESS_BETTER { self.store.set_least(key, score) } else { self.store.set_best(key, score) };
        // What couldn't be saved before is tried again too.
        if self.game.keep(&mut self.store) | is_best | self.is_unsaved {
            self.save();
        }
    }

    fn say(&mut self, notice: &'static str) {
        (self.notice, self.notice_ms) = (notice, NOTICE_MS);
    }

    fn start(&mut self) {
        self.keep();
        self.best_before = self.best();
        // A seed for each game, as numbers from the same sequence would bring an earlier game again.
        self.game.start(self.random.bits().into(), &self.store);
        self.go_on();
    }

    /// No key that was pressed before does anything after this.
    fn let_go(&mut self) {
        self.pad.clear();
        self.game.let_go();
    }

    fn go_on(&mut self) {
        self.let_go();
        (self.owed, self.ready, self.since_end) = (IN_HAND_MS, READY_MS, 0);
        self.page = Page::Play;
    }

    fn pause(&mut self) {
        self.let_go();
        self.keep();
        self.pause = PauseMenu::default();
        self.page = Page::Paused;
    }

    fn open_menu(&mut self) {
        self.keep();
        self.page = Page::Menu;
    }

    /// The game behind it stays as it is.
    fn open_guide(&mut self) {
        self.is_card_open = false;
        self.notice_ms = 0;
        self.practice = Some(Box::new(Practice::new(&self.store, self.random.bits().into())));
    }

    pub fn has_guide(&self) -> bool {
        self.practice.is_some()
    }

    /// It opens by itself only once, whether the player went through it or not.
    fn close_guide(&mut self) {
        self.practice = None;
        if Guide::is_new(&self.store) {
            Guide::keep(&mut self.store);
            self.save();
        }
    }

    fn sound_name(&self) -> &'static str {
        match (self.sound.is_on, self.is_unsaved) {
            (true, false) => "Sound On",
            (false, false) => "Sound Off",
            (true, true) => "Sound On, Not Saved",
            (false, true) => "Sound Off, Not Saved",
        }
    }

    fn toggle_sound(&mut self) {
        self.sound.is_on = !self.sound.is_on;
        self.store.set_switch("sound", self.sound.is_on);
        self.save();
        // The menu and the keys show it anyway. A message from before would be wrong now.
        if self.page == Page::Menu || self.is_card_open || self.practice.is_some() {
            self.notice_ms = 0;
        } else {
            self.say(self.sound_name());
        }
    }

    fn move_in_menu(&mut self, direction: Direction) {
        let rows = G::CHOICES + 1;
        let by = match direction {
            Direction::Up => return self.row = (self.row + rows - 1) % rows,
            Direction::Down => return self.row = (self.row + 1) % rows,
            Direction::Left => -1,
            Direction::Right => 1,
        };
        if self.row == G::CHOICES {
            return self.toggle_sound();
        }
        self.game.change(self.row, by, &mut self.store);
        self.save();
    }

    /// Esc closes what is open: the keys, the pause, and in the menu the program. A game that runs only stops.
    fn back(&mut self) -> Action {
        if self.is_card_open {
            self.is_card_open = false;
            return Action::Stay;
        }
        match self.page {
            Page::Menu => {
                if self.is_unsaved {
                    self.save();
                }
                self.sound.stop();
                return Action::Quit;
            }
            Page::Play => self.pause(),
            Page::Paused => self.go_on(),
            Page::Over => self.open_menu(),
        }
        Action::Stay
    }

    fn press_in_pause(&mut self, key: &Key) {
        match self.pause.press(key) {
            None => {}
            Some(Wish::GoOn) => self.go_on(),
            Some(Wish::Restart) => self.start(),
            Some(Wish::Guide) => self.open_guide(),
            Some(Wish::Quit) => self.open_menu(),
        }
    }

    fn toggle_card(&mut self) {
        self.is_card_open = !self.is_card_open;
        if self.is_card_open && self.page == Page::Play {
            self.pause();
        }
    }

    fn press(&mut self, key: &Key) -> Action {
        let pressed = key.character().map(|character| character.to_ascii_lowercase());
        if let Some(practice) = self.practice.as_mut().filter(|_| pressed != Some('m')) {
            if practice.press(key) {
                self.close_guide();
            }
            return Action::Stay;
        }
        match (pressed, key.named, self.page) {
            (None, key::ESC, _) => return self.back(),
            (None, key::HELP, _) => self.toggle_card(),
            (Some('m'), ..) => self.toggle_sound(),
            (None, key::ENTER, _) if self.is_card_open => self.open_guide(),
            // Under the keys nothing else goes on.
            _ if self.is_card_open => {}
            (Some('p'), _, Page::Play) => self.pause(),
            (_, _, Page::Paused) => self.press_in_pause(key),
            (None, key::ENTER, Page::Menu) => self.start(),
            (Some('r'), _, Page::Over) | (None, key::ENTER, Page::Over) if self.since_end >= CALM_MS => self.start(),
            (_, _, Page::Play) => self.pad.handle(key),
            (_, _, Page::Menu) => {
                if let Some(direction) = Direction::of(key) {
                    self.move_in_menu(direction);
                }
            }
            _ => {}
        }
        Action::Stay
    }

    fn step(&mut self) {
        self.game.step(&mut self.pad, &self.sound);
        self.pad.settle();
        if self.game.end().is_some() {
            self.let_go();
            self.keep();
            self.since_end = 0;
            self.page = Page::Over;
        }
    }

    fn is_running(&self) -> bool {
        self.page == Page::Play && !self.is_card_open && self.practice.is_none()
    }

    fn update(&mut self, elapsed_ms: u32) {
        if let Some(practice) = &mut self.practice {
            return practice.update(elapsed_ms, &self.sound, &self.store);
        }
        self.notice_ms = self.notice_ms.saturating_sub(elapsed_ms);
        if self.page == Page::Over {
            self.since_end = (self.since_end + elapsed_ms.min(MOST_MS)).min(CALM_MS);
        }
        if !self.is_running() {
            return;
        }
        // The game gets what is left of the time after the wait, so it doesn't matter how the time was cut into ticks.
        let playing_ms = elapsed_ms.saturating_sub(self.ready);
        self.ready = self.ready.saturating_sub(elapsed_ms);
        self.owed += playing_ms.min(MOST_MS);
        while self.owed >= STEP_MS && self.is_running() {
            self.owed -= STEP_MS;
            self.step();
        }
    }

    fn row_of(&self, row: usize) -> Choice {
        if row < G::CHOICES {
            return self.game.choice(row);
        }
        match self.sound.is_on {
            true => Choice { name: "Sound", value: "On", about: "Short sounds go along with the game." },
            false => Choice { name: "Sound", value: "Off", about: "The game is quiet." },
        }
    }

    fn draw_menu(&mut self, canvas: &mut Canvas, theme: &Theme) {
        let has_few = G::CHOICES < FEW_ROWS;
        let (row_height, sample) = if has_few { (ROW_HEIGHT, SAMPLE) } else { (LOW_ROW_HEIGHT, TALL_SAMPLE) };
        self.picture.clear(theme.background);
        self.game.draw_sample(&mut self.picture, sample, theme);
        let chosen_text = if theme.selected_fill { theme.text_on_main } else { theme.name };
        // The texts are in the middle of their rows.
        let inset = (row_height - ROW_HEIGHT) / 2;
        let top = ROW_TOP + self.row as i32 * row_height;
        let chosen = Rect::new(ROW_LEFT, top, ROW_WIDTH, row_height - 1);
        self.picture.fill(chosen.x, chosen.y, chosen.w, chosen.h, theme.selected_tile);
        self.picture.sprite(&ARROW, VALUE - REACH, top + 5 + inset, 2, |_| Some(chosen_text));
        self.picture.sprite(&ARROW, VALUE + REACH - 5, top + 5 + inset, 0, |_| Some(chosen_text));
        if has_few {
            self.picture.fill(SENTENCE_LEFT, SENTENCE_TOP - 9, WIDTH - 2 * SENTENCE_LEFT, 1, theme.wallpaper);
        }
        self.picture.show(canvas);
        if !theme.selected_fill {
            canvas.stroke(chosen, 1, theme.main);
        }
        for index in 0..=G::CHOICES {
            let row = self.row_of(index);
            let y = ROW_TOP + index as i32 * row_height + 4 + inset;
            let is_chosen = index == self.row;
            canvas.text(ROW_LEFT + 8, y, row.name, if is_chosen { chosen_text } else { theme.text });
            text_in_middle(canvas, VALUE, y, row.value, if is_chosen { chosen_text } else { theme.name });
        }
        let best = self.best();
        let (value, color) = match best {
            0 => ("None", theme.disabled),
            _ => (self.game.write_score(&mut self.text, best, BEST_ROOM), theme.highlight),
        };
        let y = sample.y + sample.h + 6;
        canvas.text(sample.x, y, "Best", theme.text);
        canvas.text_right(sample.x + sample.w, y, value, color);
        for (line, aim) in G::AIM.iter().enumerate().filter(|_| has_few) {
            canvas.text(SENTENCE_LEFT, 101 + line as i32 * 13, aim, theme.name);
        }
        let (sentence, color) =
            if self.is_unsaved { ("Not Saved", theme.highlight) } else { (self.row_of(self.row).about, theme.text) };
        canvas.text(SENTENCE_LEFT, if has_few { SENTENCE_TOP } else { SENTENCE_TOP + 3 }, sentence, color);
        canvas.title_bar(G::TITLE);
        canvas.hint_bar(&MENU_HINTS, 0, 0);
    }

    /// Every key and what it does, with those that all games share after the game's own.
    fn draw_keys(&mut self, canvas: &mut Canvas, theme: &Theme) {
        self.picture.clear(theme.background);
        self.picture.show(canvas);
        let shared = [("Esc", "Pause, or go on. So does P."), ("M", self.sound_name())];
        for (index, (name, action)) in self.game.keys().iter().copied().chain(shared).enumerate() {
            let y = 24 + index as i32 * CARD_ROW;
            badge(canvas, SENTENCE_LEFT, y, name, theme);
            canvas.text(SENTENCE_LEFT + BADGE_WIDTH + 6, y + 2, action, theme.text);
        }
        canvas.title_bar(put(&mut self.text, format_args!("{} Keys", G::TITLE)));
        canvas.hint_bar(&CARD_HINTS, 0, 0);
    }

    /// The menu of a pause, with how far the game got.
    fn draw_pause(&mut self, canvas: &mut Canvas, theme: &Theme) {
        self.text.clear();
        self.game.write_result(&mut self.text);
        let score = self.game.score();
        let mut written = String::new();
        let written =
            if score == 0 && G::IS_LESS_BETTER { "None" } else { self.game.write_score(&mut written, score, 12) };
        let lines = [(self.text.as_str(), "", theme.text), (G::SCORE, written, theme.name)];
        self.pause.draw(canvas, theme, self.is_unsaved, &lines);
    }

    fn is_new_best(&self) -> bool {
        let (score, before) = (self.game.score(), self.best_before);
        if G::IS_LESS_BETTER {
            return score > 0 && (before == 0 || score < before);
        }
        score > before
    }

    /// The card of the end: what happened, how far the game got, the score and the best one.
    fn write_card(&mut self, canvas: &mut Canvas, theme: &Theme, area: Rect) {
        let middle = area.x + area.w / 2;
        text_in_middle(canvas, middle, area.y + 7, self.game.end().unwrap_or_default(), theme.name);
        canvas.fill(Rect::new(area.x + RESULT_PADDING, area.y + 22, END_WIDTH, 1), theme.wallpaper);
        self.text.clear();
        self.game.write_result(&mut self.text);
        text_in_middle(canvas, middle, area.y + 28, &self.text, theme.text);
        let score = self.game.score();
        let is_new = self.is_new_best();
        let (name, best, color) =
            if is_new { ("New Best", score, theme.highlight) } else { ("Best", self.best_before, theme.text) };
        for (y, name, value, color) in [(44, G::SCORE, score, theme.text), (59, name, best, color)] {
            canvas.text(area.x + 14, area.y + y, name, color);
            let value_color = if is_new { theme.highlight } else { theme.name };
            let written = match value {
                0 if G::IS_LESS_BETTER => "None",
                _ => self.game.write_score(&mut self.text, value, 12),
            };
            canvas.text_right(area.x + area.w - 14, area.y + y, written, value_color);
        }
        if self.is_unsaved {
            text_in_middle(canvas, middle, area.y + 75, "Not Saved", theme.highlight);
        }
    }

    /// The message in the bar below, or an empty text. Ready goes first, as it says why the game stands still. What else
    /// there is to say stays longer. In a pause and at the end the hints say how to go on, so the game is quiet there.
    fn notice(&self) -> &str {
        if self.is_running() && self.ready > 0 {
            "Ready"
        } else if self.notice_ms > 0 {
            self.notice
        } else if self.is_running() {
            self.game.message()
        } else {
            ""
        }
    }

    fn hints(&self) -> &'static [Hint<'static>] {
        match self.page {
            Page::Paused => &pause::HINTS,
            // Enter comes only when it does something.
            Page::Over if self.since_end < CALM_MS => &OVER_HINTS[1..],
            Page::Over => &OVER_HINTS,
            _ => self.game.hints(),
        }
    }

    fn draw_game(&mut self, canvas: &mut Canvas, theme: &Theme) {
        self.picture.clear(theme.background);
        self.game.draw(&mut self.picture, theme);
        self.picture.show(canvas);
        self.game.write(canvas, theme, self.best_before, &mut self.text);
        if self.page == Page::Paused {
            // The texts of the scene lie on the canvas already, so the picture goes over them once more, darker.
            darken(&mut self.picture, theme);
            self.picture.show(canvas);
            self.draw_pause(canvas, theme);
        }
        if self.page == Page::Over && self.since_end >= LOOK_MS {
            let height = if self.is_unsaved { 92 } else { 77 };
            let area = Rect::new((WIDTH - RESULT_WIDTH) / 2, BODY.y + 6 + (92 - height) / 2, RESULT_WIDTH, height);
            card(&mut self.picture, area, theme);
            self.picture.show(canvas);
            self.write_card(canvas, theme, area);
        }
        self.text.clear();
        self.game.write_title(&mut self.text);
        canvas.title_bar(&self.text);
        // A message takes the place of the hints for a moment, so that it never covers the game.
        let notice = self.notice();
        if notice.is_empty() {
            canvas.hint_bar(self.hints(), 0, 0);
        } else {
            canvas.hint_bar(&[], 0, 0);
            text_in_middle(canvas, WIDTH / 2, NOTICE_TOP, notice, theme.name);
        }
    }
}

impl<G: Game> Shell<G> {
    /// The practice game with the card or the bar of the guide.
    fn draw_guide(&mut self, canvas: &mut Canvas, theme: &Theme) {
        let Some(practice) = &self.practice else { return };
        self.picture.clear(theme.background);
        practice.game.draw(&mut self.picture, theme);
        self.picture.show(canvas);
        practice.game.write(canvas, theme, 0, &mut self.text);
        self.text.clear();
        practice.game.write_title(&mut self.text);
        canvas.title_bar(&self.text);
        practice.guide.draw(canvas, theme);
    }
}

impl<G: Game> Default for Shell<G> {
    /// Reads the file, which the kit does before the first frame.
    fn default() -> Shell<G> {
        let store = Store::load(G::FILE, G::ABOUT);
        let sound = Sound::open(store.switch("sound", true));
        Shell::new(store, sound, Random::from_clock())
    }
}

impl<G: Game> Drop for Shell<G> {
    /// The device can end a game that still runs. Its best score counts too.
    fn drop(&mut self) {
        self.keep();
    }
}

impl<G: Game> Render for Shell<G> {
    fn handle_key(&mut self, key: &Key) -> Action {
        if !key.down {
            self.pad.handle(key);
            if let Some(practice) = &mut self.practice {
                practice.pad.handle(key);
            }
            return Action::Stay;
        }
        if key.ctrl || key.alt || key.repeat {
            return Action::Stay;
        }
        self.sound.wake();
        self.press(key)
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        if self.practice.is_some() {
            self.draw_guide(canvas, theme);
        } else if self.is_card_open {
            self.draw_keys(canvas, theme);
        } else if self.page == Page::Menu {
            self.draw_menu(canvas, theme);
        } else {
            self.draw_game(canvas, theme);
        }
    }

    /// Pictures while the game moves, a few after the end, once to take a message away, and else none at all.
    fn tick_interval(&self) -> Option<u32> {
        if let Some(practice) = &self.practice {
            return practice.guide.needs_ticks().then_some(TICK_MS);
        }
        if self.is_running() || (self.page == Page::Over && self.since_end < CALM_MS) {
            return Some(TICK_MS);
        }
        (self.notice_ms > 0).then_some(self.notice_ms)
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        self.update(elapsed_ms);
        Action::Stay
    }

    fn focused(&mut self, on: bool) {
        if !on && self.page == Page::Play {
            self.pause();
        }
        if let Some(practice) = self.practice.as_mut().filter(|_| !on) {
            practice.guide.stop();
            practice.let_go();
        }
        self.let_go();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pad::Button;
    use crate::testing;
    use qubix::text_width;

    /// A game that counts its steps, and ends when Enter goes down.
    #[derive(Default)]
    struct Counter {
        steps: u32,
        is_over: bool,
        is_left_down: bool,
        /// Set by a key, and forgotten with the keys.
        is_asked: bool,
        level: i32,
        message: &'static str,
    }

    impl Game for Counter {
        const TITLE: &'static str = "Counter";
        const FILE: &'static str = "counter.conf";
        const ABOUT: &'static str = "What Counter keeps.";
        const AIM: [&'static str; 2] = ["Wait.", "Wait longer."];
        const CHOICES: usize = 1;
        const ENDS: &'static [&'static str] = &["You ended it."];
        const LESSONS: &'static [Lesson] = &[
            Lesson::read(&["You wait."]),
            Lesson::keys(&["Steer to both sides."], "Press Z, and then C.", &[Button::Left, Button::Right]),
            Lesson::game(&["Wait for ten steps."], "Wait."),
            Lesson::read(&["That is all."]),
        ];

        fn load(store: &Store) -> Counter {
            Counter { level: store.number("level") as i32, ..Counter::default() }
        }
        fn choice(&self, _: usize) -> Choice {
            Choice { name: "Level", value: ["Low", "High"][self.level as usize], about: "It changes nothing." }
        }
        fn change(&mut self, _: usize, by: i32, store: &mut Store) {
            self.level = (self.level + by).rem_euclid(2);
            store.set("level", self.level);
        }
        fn best_key(&self) -> &'static str {
            ["best-low", "best-high"][self.level as usize]
        }
        fn hints(&self) -> &'static [Hint<'static>] {
            &[Hint { key: "P", action: "Pause" }]
        }
        fn keys(&self) -> &'static [(&'static str, &'static str)] {
            &[("Ent", "End the game.")]
        }
        fn start(&mut self, _: u64, _: &Store) {
            (self.steps, self.is_over) = (0, false);
        }
        fn step(&mut self, pad: &mut Pad, _: &Sound) {
            self.steps += 1;
            self.is_left_down = pad.is_down(Button::Left);
            while let Some(button) = pad.take() {
                self.is_over |= button == Button::Enter;
                self.is_asked = true;
            }
        }
        fn let_go(&mut self) {
            self.is_asked = false;
        }
        fn has_learned(&mut self, _: usize) -> bool {
            self.steps >= 10
        }
        fn end(&self) -> Option<&'static str> {
            self.is_over.then_some("You ended it.")
        }
        fn score(&self) -> u32 {
            self.steps
        }
        fn write_title(&self, text: &mut String) {
            text.push_str("Counter");
        }
        fn write_result(&self, text: &mut String) {
            text.push_str("Steps");
        }
        fn draw(&self, _: &mut Picture, _: &Theme) {}
        fn message(&self) -> &str {
            self.message
        }
        fn write(&self, _: &mut Canvas, _: &Theme, _: u32, _: &mut String) {}
        fn draw_sample(&self, _: &mut Picture, _: Rect, _: &Theme) {}
    }

    /// Goes back to the menu with the last row of the pause.
    fn quit(shell: &mut Shell<Counter>) {
        if shell.page == Page::Play {
            testing::tap(shell, Key::typed('p'));
        }
        testing::tap(shell, Key::typed('f'));
        testing::tap(shell, Key::named(key::ENTER));
        assert_eq!(shell.page, Page::Menu);
    }

    fn run(shell: &mut Shell<Counter>, ms: u32) {
        (0..ms / 20).for_each(|_| assert_eq!(shell.tick(20), Action::Stay));
    }

    fn started() -> Shell<Counter> {
        let mut shell = testing::shell::<Counter>();
        testing::tap(&mut shell, Key::named(key::ENTER));
        run(&mut shell, READY_MS);
        shell
    }

    #[test]
    fn the_steps_have_a_fixed_length_and_a_long_pause_makes_no_jump() {
        let mut shell = started();
        run(&mut shell, 1600);
        assert_eq!(shell.game.steps, 100);
        shell.tick(60_000);
        assert!(shell.game.steps <= 100 + MOST_MS / STEP_MS + 1);
    }

    #[test]
    fn the_same_time_gives_the_same_steps_however_the_wait_is_cut_into_ticks() {
        for ticks in [vec![600, 64], vec![664], vec![590, 74], vec![599, 1, 64], vec![83; 8]] {
            assert_eq!(ticks.iter().sum::<u32>(), 664);
            let mut shell = testing::shell::<Counter>();
            testing::tap(&mut shell, Key::named(key::ENTER));
            ticks.iter().for_each(|ms| _ = shell.tick(*ms));
            assert_eq!((shell.game.steps, shell.owed), (4, IN_HAND_MS), "{ticks:?}");
        }
        // The game waits for the whole time first, and a long pause makes no jump here either.
        let mut shell = testing::shell::<Counter>();
        testing::tap(&mut shell, Key::named(key::ENTER));
        shell.tick(READY_MS + STEP_MS - IN_HAND_MS - 1);
        assert_eq!((shell.game.steps, shell.notice()), (0, ""));
        let mut shell = testing::shell::<Counter>();
        testing::tap(&mut shell, Key::named(key::ENTER));
        shell.tick(60_000);
        assert!(shell.game.steps <= (MOST_MS + IN_HAND_MS) / STEP_MS);
    }

    #[test]
    fn every_picture_is_two_steps_after_the_last_one() {
        let mut shell = started();
        run(&mut shell, 100);
        assert_eq!(shell.tick_interval(), Some(2 * STEP_MS));
        let mut random = Random::new(5);
        // The ticks come on time on the whole, and each one up to some milliseconds early or late.
        let mut late = 0;
        shell.owed = IN_HAND_MS;
        for _ in 0..2000 {
            let next = random.below(7) as i32 - 3;
            let before = shell.game.steps;
            shell.tick((TICK_MS as i32 + next - late) as u32);
            late = next;
            assert_eq!(shell.game.steps - before, 2);
        }
    }

    #[test]
    fn no_key_stays_down_after_a_pause_the_end_or_another_app() {
        let left = Key::typed('z');
        for stop in [Key::typed('p'), Key::named(key::ESC), Key::named(key::HELP)] {
            let mut shell = started();
            shell.handle_key(&left);
            run(&mut shell, 40);
            assert!(shell.game.is_left_down && shell.game.is_asked);
            shell.handle_key(&stop);
            assert!(shell.page == Page::Paused && shell.pad.is_clear() && shell.tick_interval().is_none());
            assert!(!shell.game.is_asked);
        }
        let mut shell = started();
        shell.handle_key(&left);
        run(&mut shell, 40);
        assert!(shell.game.is_asked);
        shell.focused(false);
        assert!(shell.page == Page::Paused && shell.pad.is_clear() && !shell.game.is_asked);
        shell.focused(true);
        assert_eq!(shell.page, Page::Paused);
        testing::tap(&mut shell, Key::named(key::SPACE));
        run(&mut shell, READY_MS + 100);
        assert!(shell.page == Page::Play && !shell.game.is_left_down);
        shell.handle_key(&left);
        shell.handle_key(&Key::named(key::ENTER));
        run(&mut shell, 40);
        assert!(shell.page == Page::Over && shell.pad.is_clear() && !shell.game.is_asked);
    }

    #[test]
    fn a_message_takes_the_place_of_the_hints_and_goes() {
        let mut shell = testing::shell::<Counter>();
        testing::tap(&mut shell, Key::named(key::ENTER));
        assert_eq!(shell.notice(), "Ready");
        run(&mut shell, READY_MS);
        assert_eq!(shell.notice(), "");
        testing::tap(&mut shell, Key::typed('m'));
        assert_eq!(shell.notice(), "Sound Off");
        run(&mut shell, NOTICE_MS);
        assert_eq!(shell.notice(), "");
        assert_eq!(shell.hints().len(), 1);
    }

    #[test]
    fn a_message_about_the_sound_is_never_an_old_one_and_never_hides_ready() {
        let help = Key::named(key::HELP);
        let mut shell = started();
        for key in [Key::typed('p'), Key::typed('m')] {
            testing::tap(&mut shell, key);
        }
        assert_eq!(shell.notice(), "Sound Off");
        // The keys show the sound themselves, so nothing is left to say after them.
        for key in [help, Key::typed('m'), Key::named(key::ESC)] {
            testing::tap(&mut shell, key);
        }
        assert!(shell.sound.is_on && shell.notice().is_empty());
        testing::tap(&mut shell, Key::typed('p'));
        assert_eq!(shell.notice(), "Ready");
        // The same through the menu.
        for key in [Key::typed('p'), Key::typed('m')] {
            testing::tap(&mut shell, key);
        }
        quit(&mut shell);
        for key in [Key::typed('m'), Key::named(key::ENTER)] {
            testing::tap(&mut shell, key);
        }
        run(&mut shell, READY_MS);
        assert!(shell.sound.is_on && shell.page == Page::Play && shell.notice().is_empty());
        // A message that is still right waits for Ready.
        for key in [Key::typed('p'), Key::typed('m'), Key::typed('p')] {
            testing::tap(&mut shell, key);
        }
        assert_eq!(shell.notice(), "Ready");
        run(&mut shell, READY_MS);
        assert_eq!(shell.notice(), "Sound Off");
    }

    #[test]
    fn what_the_game_says_is_there_only_while_it_runs() {
        let mut shell = started();
        shell.game.message = "Hello";
        assert_eq!(shell.notice(), "Hello");
        testing::tap(&mut shell, Key::typed('m'));
        assert_eq!(shell.notice(), "Sound Off");
        run(&mut shell, NOTICE_MS);
        testing::tap(&mut shell, Key::typed('p'));
        assert_eq!(shell.notice(), "");
        testing::tap(&mut shell, Key::typed('p'));
        assert_eq!(shell.notice(), "Ready");
        run(&mut shell, READY_MS);
        assert_eq!(shell.notice(), "Hello");
        testing::tap(&mut shell, Key::named(key::ENTER));
        run(&mut shell, 40);
        assert_eq!((shell.page, shell.notice()), (Page::Over, ""));
    }

    #[test]
    fn a_score_gets_shorter_only_when_it_has_no_room() {
        let mut text = String::new();
        for (score, room, wanted) in [
            (0, 6, "0"),
            (999_999, 6, "999999"),
            (1_000_000, 6, "1.000M"),
            (1_239_999, 6, "1.239M"),
            (12_345_678, 6, "12.34M"),
            (999_999_999, 6, "999.9M"),
            (u32::MAX, 6, "4.294B"),
            (9_999_999, 7, "9999999"),
            (10_056_789, 7, "10.056M"),
            (123_456_789, 7, "123.45M"),
            (99_999_999, 8, "99999999"),
            (123_006_789, 8, "123.006M"),
            (u32::MAX, 8, "4.294B"),
            (123_456, 5, "123K"),
        ] {
            assert_eq!(put_score(&mut text, score, room), wanted);
            assert!(text.len() <= room);
        }
        // Beside its name there is a gap, and the card has room for the whole one.
        assert!(text_width("Best") + 8 + BEST_ROOM as i32 * text_width("0") <= SAMPLE.w);
        assert!(text_width("New Best") + 8 + text_width(&u32::MAX.to_string()) <= RESULT_WIDTH - 28);
    }

    #[test]
    fn the_hint_for_another_game_comes_when_enter_works() {
        let has_enter = |shell: &Shell<Counter>| shell.hints().iter().any(|hint| hint.key == "Ent");
        let mut shell = started();
        testing::tap(&mut shell, Key::named(key::ENTER));
        run(&mut shell, 40);
        assert!(shell.page == Page::Over && !has_enter(&shell));
        run(&mut shell, CALM_MS);
        assert!(has_enter(&shell));
    }

    #[test]
    fn one_press_starts_again_but_not_the_one_that_ended_the_game() {
        for again in [Key::named(key::ENTER), Key::typed('R')] {
            let mut shell = started();
            testing::tap(&mut shell, Key::named(key::ENTER));
            run(&mut shell, 40);
            testing::tap(&mut shell, again);
            assert_eq!(shell.page, Page::Over);
            run(&mut shell, CALM_MS);
            assert_eq!(shell.tick_interval(), None);
            testing::tap(&mut shell, Key::named(key::SPACE));
            assert_eq!(shell.page, Page::Over);
            testing::tap(&mut shell, again);
            assert_eq!((shell.page, shell.game.steps), (Page::Play, 0));
        }
    }

    #[test]
    fn a_restart_is_a_row_of_the_pause() {
        let mut shell = started();
        run(&mut shell, 200);
        let steps = shell.game.steps;
        // R alone never costs a run.
        for key in [Key::typed('r'), Key::typed('p'), Key::typed('r')] {
            testing::tap(&mut shell, key);
        }
        assert_eq!((shell.page, shell.game.steps), (Page::Paused, steps));
        testing::tap(&mut shell, Key::typed('x'));
        testing::tap(&mut shell, Key::named(key::ENTER));
        assert_eq!((shell.page, shell.game.steps), (Page::Play, 0));
    }

    #[test]
    fn esc_pauses_and_goes_on_and_never_ends_a_run() {
        let mut shell = started();
        run(&mut shell, 200);
        let steps = shell.game.steps;
        for _ in 0..25 {
            assert!(!testing::tap(&mut shell, Key::named(key::ESC)));
            assert_eq!(shell.page, Page::Paused);
            testing::render(&mut shell);
            assert!(!testing::tap(&mut shell, Key::named(key::ESC)));
            assert_eq!(shell.page, Page::Play);
        }
        assert_eq!(shell.game.steps, steps);
        quit(&mut shell);
        // Only from the menu Esc leaves the program.
        assert!(shell.page == Page::Menu && testing::tap(&mut shell, Key::named(key::ESC)));
    }

    #[test]
    fn the_guide_opens_by_itself_once_and_from_the_keys_and_the_pause_again() {
        let mut shell = Shell::<Counter>::new(Store::at(None, ""), Sound::silent(), Random::new(1));
        assert!(shell.has_guide());
        assert!(!testing::tap(&mut shell, Key::named(key::ESC)) && !shell.has_guide());
        assert!(!Guide::is_new(&shell.store) && shell.page == Page::Menu);
        testing::tap(&mut shell, Key::named(key::HELP));
        testing::tap(&mut shell, Key::named(key::ENTER));
        assert!(shell.has_guide() && !shell.is_card_open);
        testing::tap(&mut shell, Key::named(key::ESC));
        // The run behind it waits, and its steps and its score are the same afterwards.
        testing::tap(&mut shell, Key::named(key::ENTER));
        run(&mut shell, READY_MS + 200);
        let steps = shell.game.steps;
        for key in [Key::typed('p'), Key::typed('x'), Key::typed('x'), Key::named(key::ENTER), Key::named(key::ENTER)] {
            testing::tap(&mut shell, key);
        }
        assert!(shell.has_guide());
        testing::tap(&mut shell, Key::named(key::ENTER));
        for key in [Key::typed('a'), Key::typed('d')] {
            testing::tap(&mut shell, key);
        }
        run(&mut shell, 2000);
        assert_eq!(shell.practice.as_ref().unwrap().guide.lesson(), 2);
        // Another app comes to the front, and the practice game stops too.
        testing::tap(&mut shell, Key::named(key::ENTER));
        shell.focused(false);
        assert_eq!(shell.tick_interval(), None);
        testing::tap(&mut shell, Key::named(key::ESC));
        assert_eq!((shell.has_guide(), shell.page, shell.game.steps), (false, Page::Paused, steps));
        assert_eq!(shell.best(), steps);
    }

    #[test]
    fn every_way_out_keeps_the_best_score_of_its_choice() {
        let folder = std::env::temp_dir().join(format!("qubix-shell-{}", std::process::id()));
        let path = folder.join("counter.conf");
        let open = || Shell::<Counter>::new(Store::at(Some(path.clone()), "Counter."), Sound::silent(), Random::new(1));
        let best = |name: &str| Store::at(Some(path.clone()), "").number(name);
        let mut shell = open();
        testing::tap(&mut shell, Key::named(key::ESC));
        testing::tap(&mut shell, Key::typed('c'));
        testing::tap(&mut shell, Key::named(key::ENTER));
        run(&mut shell, READY_MS + 160);
        shell.focused(false);
        assert_eq!((best("best-high"), best("best-low")), (10, 0));
        testing::tap(&mut shell, Key::typed('p'));
        run(&mut shell, READY_MS + 160);
        // The device ends the program.
        drop(shell);
        assert_eq!(best("best-high"), 20);
        let mut shell = open();
        assert_eq!((shell.game.level, shell.best()), (1, 20));
        testing::tap(&mut shell, Key::named(key::ENTER));
        testing::tap(&mut shell, Key::named(key::ESC));
        quit(&mut shell);
        assert_eq!((shell.page, best("best-high")), (Page::Menu, 20));
        std::fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_save_that_fails_says_so() {
        let store = Store::at(Some("/dev/null/counter.conf".into()), "");
        let mut shell = Shell::<Counter>::new(store, Sound::silent(), Random::new(1));
        testing::tap(&mut shell, Key::named(key::ESC));
        testing::tap(&mut shell, Key::typed('c'));
        assert!(shell.is_unsaved);
        testing::render(&mut shell);
        testing::tap(&mut shell, Key::named(key::ENTER));
        testing::tap(&mut shell, Key::typed('m'));
        assert_eq!(shell.notice, "Sound Off, Not Saved");
        testing::tap(&mut shell, Key::typed('p'));
        testing::render(&mut shell);
    }

    #[test]
    fn the_shell_stands_what_every_game_has_to_stand() {
        testing::exercise::<Counter>();
    }
}
