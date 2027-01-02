//! Snake: eat, grow, and hit neither yourself nor a wall. This file has the keys, the texts and the sounds.
//!
//! The rules are in rules.rs, the time in play.rs and the drawing in scene.rs.

mod choices;
mod field;
mod play;
mod rules;
mod scene;
mod sprites;

use std::fmt::Write;

use arcade::guide::{self, Answer};
use arcade::pause;
use arcade::{Button, Direction, Guide, Held, Lesson, Note, PauseMenu, Random, Sound, Store, Wave, Wish, WIDTH};
use qubix::{key, text_width, Action, Canvas, Color, Context, Hint, Key, Rect, Render, Theme};

use choices::{Choice, Choices, Speed};
use field::{Cell, Edge, Field, Layout};
use play::{middle, News, Play, LABEL_MS};
use rules::End;
use scene::{Scene, BODY, LEFT, TOP};

/// About 30 frames a second while something moves.
const FRAME_MS: u32 = 33;
/// How long a message such as Sound Off stays.
const NOTICE_MS: u32 = 1200;
/// The rows of the menu.
const ROWS: usize = 4;
const ROW_LEFT: i32 = 6;
const ROW_WIDTH: i32 = 184;
const ROW_TOP: i32 = 24;
const ROW_HEIGHT: i32 = 19;
/// The small field and the best score, right of the rows.
const SIDE_LEFT: i32 = 206;
const SIDE_RIGHT: i32 = 310;
/// The row of tiles in the menu where the snake lies.
const SAMPLE_ROW: i32 = 7;
/// The sentence at the bottom of the menu and of the keys.
const SENTENCE_LEFT: i32 = 8;
const SENTENCE_TOP: i32 = 137;
/// Letters that the title has room for, before the signal and the clock.
const TITLE_ROOM: usize = 22;
const PANEL_WIDTH: i32 = 184;
const PANEL_HEIGHT: i32 = 57;
/// The same for every key, so that the texts line up.
const BADGE_WIDTH: i32 = 42;
const CARD_TOP: i32 = 27;
const CARD_ROW: i32 = 21;

const EAT_SOUND: [Note; 1] = [Note::new(Wave::Triangle, 520.0, 780.0, 60, 0.6)];
const BONUS_CAME_SOUND: [Note; 2] =
    [Note::new(Wave::Triangle, 880.0, 880.0, 45, 0.3), Note::new(Wave::Triangle, 1175.0, 1175.0, 70, 0.3)];
const BONUS_SOUND: [Note; 3] = [
    Note::new(Wave::Triangle, 659.0, 659.0, 50, 0.6),
    Note::new(Wave::Triangle, 880.0, 880.0, 50, 0.6),
    Note::new(Wave::Triangle, 1319.0, 1319.0, 110, 0.6),
];
const END_SOUND: [Note; 2] =
    [Note::new(Wave::Noise, 2400.0, 500.0, 70, 0.4), Note::new(Wave::Triangle, 240.0, 110.0, 260, 0.6)];
const BEST_SOUND: [Note; 4] = [
    Note::new(Wave::Triangle, 523.0, 523.0, 80, 0.5),
    Note::new(Wave::Triangle, 659.0, 659.0, 80, 0.5),
    Note::new(Wave::Triangle, 784.0, 784.0, 80, 0.5),
    Note::new(Wave::Triangle, 1047.0, 1047.0, 240, 0.5),
];

const MENU_HINTS: [Hint; 3] = [
    Hint { key: "Ent", action: "Start" },
    Hint { key: "FXZC", action: "Choose" },
    Hint { key: "Fn+H", action: "Help" },
];
const PLAY_HINTS: [Hint; 3] =
    [Hint { key: "FXZC", action: "Steer" }, Hint { key: "P", action: "Pause" }, Hint { key: "Fn+H", action: "Help" }];
const OVER_HINTS: [Hint; 3] =
    [Hint { key: "Ent", action: "Again" }, Hint { key: "Esc", action: "Menu" }, Hint { key: "Fn+H", action: "Help" }];
const CARD_HINTS: [Hint; 2] = [guide::OPEN_HINT, Hint { key: "Esc", action: "Back" }];
const POINTS_SENTENCE: &str = "Food gives 10 points, a star up to 60.";

/// The lessons of the guide that the game knows the end of.
const EAT: usize = 2;
const HURRY: usize = 3;
/// The snake has to hurry for so long.
const HURRY_MS: u32 = 900;
const LESSONS: &[Lesson] = &[
    Lesson::read(&[
        "Steer the snake to its food.",
        "It gets longer with each meal, and",
        "must hit neither a wall nor itself.",
    ]),
    Lesson::keys(
        &["F, X, Z and C are up, down, left and", "right, as the arrows on them say.", "W, S, A and D do the same."],
        "Go around: press F, Z, X and C.",
        &[Button::Up, Button::Left, Button::Down, Button::Right],
    ),
    Lesson::game(
        &[
            "An apple gives 10 points.",
            "Two quick turns both count, one after",
            "the other. A turn straight back does",
            "nothing.",
        ],
        "Eat an apple.",
    ),
    Lesson::game(
        &["The snake hurries while you hold the", "key of the direction that it goes."],
        "Hold the key of its direction.",
    ),
    Lesson::read(&[
        "Every fifth meal brings a star. It is",
        "worth 60 points, and one less with",
        "each step. It makes the snake no",
        "longer, so get it on a short way.",
    ]),
    Lesson::read(&[
        "When the snake is long, go in rows,",
        "and keep one edge free as the way",
        "back. Where the tail was there is",
        "room again, so follow it.",
    ]),
    guide::LAST,
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Screen {
    Menu,
    Play,
    Paused,
    /// The game has ended. Its last pictures still move at first.
    Over,
}

fn on_off(on: bool) -> &'static str {
    if on {
        "On"
    } else {
        "Off"
    }
}

fn end_sentence(end: Option<End>) -> &'static str {
    match end {
        Some(End::Wall) => "You hit the wall.",
        Some(End::Itself) => "You bit yourself.",
        Some(End::Full) => "The field is full.",
        None => "Paused",
    }
}

/// A box at the top or at the bottom of the field, whichever leaves the head of the snake in sight.
fn far_from(head: Cell, width: i32, height: i32) -> Rect {
    let is_low = head.y > field::ROWS / 2;
    let y = if is_low { BODY.y + 3 } else { BODY.y + BODY.h - 3 - height };
    Rect::new((WIDTH - width) / 2, y, width, height)
}

fn draw_centered(canvas: &mut Canvas, area: Rect, y: i32, text: &str, color: Color) {
    canvas.text(area.x + (area.w - text_width(text)) / 2, y, text, color);
}

/// The guide, and what it took the place of.
struct Practice {
    guide: Guide,
    /// The game that waits behind it, and its screen.
    aside: (Option<Play>, Screen),
    /// The food that was eaten when the lesson began.
    eaten: u32,
    hurried_ms: u32,
}

struct App {
    store: Store,
    choices: Choices,
    sound: Sound,
    random: Random,
    held: Held,
    scene: Scene,
    screen: Screen,
    /// The row of the menu.
    row: usize,
    pause_menu: PauseMenu,
    /// The guide, whose game is in `play` meanwhile.
    practice: Option<Practice>,
    /// The keys, over everything else.
    is_card_open: bool,
    /// The game that goes on or has just ended.
    play: Option<Play>,
    /// The best score before this game.
    best_before: u32,
    /// The last save failed.
    is_unsaved: bool,
    notice: &'static str,
    notice_ms: u32,
    /// Kept between the frames, so that a text needs no new memory.
    text: String,
}

impl App {
    fn new(store: Store, sound: Sound, random: Random) -> App {
        let mut app = App {
            choices: Choices::load(&store),
            store,
            sound,
            random,
            held: Held::default(),
            scene: Scene::new(),
            screen: Screen::Menu,
            row: 0,
            pause_menu: PauseMenu::default(),
            practice: None,
            is_card_open: false,
            play: None,
            best_before: 0,
            is_unsaved: false,
            notice: "",
            notice_ms: 0,
            text: String::with_capacity(48),
        };
        if Guide::is_new(&app.store) {
            app.open_guide();
        }
        app
    }

    fn best(&self) -> u32 {
        self.store.number(&self.choices.best_key())
    }

    fn save(&mut self) {
        self.is_unsaved = !self.store.save();
    }

    /// Keeps the score of the game as soon as it stops for any reason, so that no way out of it loses a best score.
    fn keep_best(&mut self) {
        // Practice counts nothing.
        if self.practice.is_some() {
            return;
        }
        let score = self.play.as_ref().map_or(0, |play| play.game.score());
        // What couldn't be saved before is tried again too.
        if self.store.set_best(&self.choices.best_key(), score) || self.is_unsaved {
            self.save();
        }
    }

    fn is_new_best(&self) -> bool {
        self.play.as_ref().is_some_and(|play| play.game.score() > self.best_before)
    }

    fn start(&mut self) {
        self.best_before = self.best();
        // A seed for each game. Numbers from the same sequence would bring the food of an earlier game again.
        self.play = Some(Play::new(self.choices, Random::new(self.random.bits().into())));
        self.held.clear();
        self.screen = Screen::Play;
    }

    fn pause(&mut self) {
        self.held.clear();
        self.keep_best();
        self.pause_menu = PauseMenu::default();
        self.screen = Screen::Paused;
    }

    fn go_on(&mut self) {
        if let Some(play) = &mut self.play {
            play.rest();
            self.screen = Screen::Play;
        }
    }

    fn open_menu(&mut self) {
        self.keep_best();
        self.play = None;
        self.screen = Screen::Menu;
    }

    /// A game for practice: slow, and with no wall at the edge.
    fn start_practice(&mut self) {
        let field = Field { edge: Edge::Wrap, layout: Layout::Open };
        self.held.clear();
        self.play = Some(Play::new(Choices { speed: Speed::Slow, field }, Random::new(self.random.bits().into())));
        self.screen = Screen::Play;
        self.begin_lesson();
    }

    fn begin_lesson(&mut self) {
        self.held.clear();
        let eaten = self.play.as_ref().map_or(0, |play| play.game.eaten());
        if let Some(practice) = &mut self.practice {
            (practice.eaten, practice.hurried_ms) = (eaten, 0);
        }
    }

    fn open_guide(&mut self) {
        self.is_card_open = false;
        self.notice_ms = 0;
        let aside = (self.play.take(), self.screen);
        self.practice = Some(Practice { guide: Guide::new(LESSONS), aside, eaten: 0, hurried_ms: 0 });
        self.start_practice();
    }

    /// The game and the screen from before are back.
    fn close_guide(&mut self) {
        let Some(practice) = self.practice.take() else { return };
        (self.play, self.screen) = practice.aside;
        self.held.clear();
        if Guide::is_new(&self.store) {
            Guide::keep(&mut self.store);
            self.save();
        }
    }

    fn press_in_guide(&mut self, key: &Key) {
        let Some(practice) = &mut self.practice else { return };
        match practice.guide.press(key) {
            Answer::Stay => self.held.clear(),
            Answer::Play => {
                if let Some(direction) = Direction::of(key) {
                    self.steer(direction);
                    self.held.handle(key);
                }
            }
            Answer::Begin => self.begin_lesson(),
            Answer::Leave => self.close_guide(),
        }
    }

    /// The practice goes on, and the next lesson comes when this one is done.
    fn update_guide(&mut self, elapsed_ms: u32) {
        let held = self.held.direction();
        if self.practice.as_ref().is_some_and(|practice| practice.guide.is_running()) {
            if let Some(play) = &mut self.play {
                let news = play.advance(elapsed_ms, held);
                self.tell(news);
            }
            if self.screen == Screen::Over {
                if let Some(practice) = &mut self.practice {
                    practice.guide.fail();
                }
                return self.start_practice();
            }
        }
        let (Some(practice), Some(play)) = (&mut self.practice, &self.play) else { return };
        let is_hurrying = practice.guide.is_running() && held == Some(play.game.heading());
        practice.hurried_ms = if is_hurrying { practice.hurried_ms + elapsed_ms } else { 0 };
        let is_done = match practice.guide.lesson() {
            EAT => play.game.eaten() > practice.eaten,
            HURRY => practice.hurried_ms >= HURRY_MS,
            _ => false,
        };
        if practice.guide.pass(elapsed_ms, is_done) == Answer::Begin {
            self.begin_lesson();
        }
    }

    fn toggle_sound(&mut self) {
        self.sound.is_on = !self.sound.is_on;
        self.store.set_switch("sound", self.sound.is_on);
        self.save();
        // The menu and the keys show it anyway.
        if self.screen != Screen::Menu && !self.is_card_open && self.practice.is_none() {
            self.notice = match (self.sound.is_on, self.is_unsaved) {
                (true, false) => "Sound On",
                (false, false) => "Sound Off",
                (true, true) => "Sound On, Not Saved",
                (false, true) => "Sound Off, Not Saved",
            };
            self.notice_ms = NOTICE_MS;
        }
    }

    /// Changes the value of the row that is chosen.
    fn change(&mut self, by: i32) {
        match self.row {
            0 => self.choices.speed = self.choices.speed.moved(by),
            1 => self.choices.field.edge = self.choices.field.edge.moved(by),
            2 => self.choices.field.layout = self.choices.field.layout.moved(by),
            _ => return self.toggle_sound(),
        }
        self.choices.keep(&mut self.store);
        self.save();
    }

    fn steer(&mut self, direction: Direction) {
        match self.screen {
            Screen::Menu => match direction {
                Direction::Up => self.row = (self.row + ROWS - 1) % ROWS,
                Direction::Down => self.row = (self.row + 1) % ROWS,
                Direction::Left => self.change(-1),
                Direction::Right => self.change(1),
            },
            Screen::Play => {
                if let Some(play) = &mut self.play {
                    play.turn(direction);
                }
            }
            Screen::Paused | Screen::Over => {}
        }
    }

    /// Esc closes what is open: the keys, the pause, and in the menu the program. A game that runs only stops.
    fn back(&mut self) -> Action {
        if self.is_card_open {
            self.is_card_open = false;
            return Action::Stay;
        }
        match self.screen {
            Screen::Menu => {
                if self.is_unsaved {
                    self.save();
                }
                self.sound.stop();
                return Action::Quit;
            }
            Screen::Play => self.pause(),
            Screen::Paused => self.go_on(),
            Screen::Over => self.open_menu(),
        }
        Action::Stay
    }

    fn press_in_pause(&mut self, key: &Key) {
        match self.pause_menu.press(key) {
            None => {}
            Some(Wish::GoOn) => self.go_on(),
            Some(Wish::Restart) => self.start(),
            Some(Wish::Guide) => self.open_guide(),
            Some(Wish::Quit) => self.open_menu(),
        }
    }

    fn toggle_card(&mut self) {
        self.is_card_open = !self.is_card_open;
        if self.is_card_open && self.screen == Screen::Play {
            self.pause();
        }
    }

    fn press(&mut self, key: &Key) -> Action {
        let pressed = key.character().map(|character| character.to_ascii_lowercase());
        match (pressed, key.named) {
            (Some('m'), _) => self.toggle_sound(),
            _ if self.practice.is_some() => self.press_in_guide(key),
            (None, key::ESC) => return self.back(),
            (None, key::HELP) => self.toggle_card(),
            (None, key::ENTER) if self.is_card_open => self.open_guide(),
            // Under the keys nothing else goes on.
            _ if self.is_card_open => {}
            _ if self.screen == Screen::Paused => self.press_in_pause(key),
            (None, key::ENTER) if self.screen != Screen::Play => self.start(),
            (None, key::SPACE) | (Some('p'), _) if self.screen == Screen::Play => self.pause(),
            _ => {
                if let Some(direction) = Direction::of(key) {
                    self.steer(direction);
                    self.held.handle(key);
                }
            }
        }
        Action::Stay
    }

    fn handle_key(&mut self, key: &Key) -> Action {
        if !key.down {
            self.held.handle(key);
            return Action::Stay;
        }
        if key.ctrl || key.alt || key.repeat {
            return Action::Stay;
        }
        self.sound.wake();
        self.press(key)
    }

    fn tell(&mut self, news: News) {
        if news.ate {
            self.sound.play(&EAT_SOUND);
        }
        if news.bonus_came {
            self.sound.play(&BONUS_CAME_SOUND);
        }
        if news.took_bonus {
            self.sound.play(&BONUS_SOUND);
        }
        if let Some(end) = news.ended {
            self.held.clear();
            self.keep_best();
            // After a full field the next round begins by itself.
            if end != End::Full {
                self.screen = Screen::Over;
            }
            self.sound.play(if end == End::Full || self.is_new_best() { &BEST_SOUND } else { &END_SOUND });
        }
        if news.new_round {
            self.notice = "Next Round";
            self.notice_ms = NOTICE_MS;
        }
    }

    /// Whether anything on the screen changes by itself.
    fn is_moving(&self) -> bool {
        match (self.is_card_open, self.screen, &self.play) {
            (false, Screen::Play, Some(_)) => true,
            (false, Screen::Over, Some(play)) => !play.is_still(),
            _ => false,
        }
    }

    fn update(&mut self, elapsed_ms: u32) {
        if self.practice.is_some() {
            return self.update_guide(elapsed_ms);
        }
        self.notice_ms = self.notice_ms.saturating_sub(elapsed_ms);
        if !self.is_moving() {
            return;
        }
        let held = self.held.direction();
        if let Some(play) = &mut self.play {
            let news = play.advance(elapsed_ms, held);
            self.tell(news);
        }
    }

    /// The sentence that explains the row of the menu.
    fn row_sentence(&self) -> &'static str {
        match (self.row, self.choices.field.edge, self.choices.field.layout) {
            (0, _, _) => "The snake gets faster as it eats.",
            (1, Edge::Walls, _) => "The edge is a wall.",
            (1, Edge::Wrap, _) => "The edge leads to the other side.",
            (2, _, Layout::Open) => "Nothing is in the way.",
            (2, _, Layout::Pillars) => "Six pillars stand in the way.",
            (2, _, Layout::Rooms) => "Three rooms have wide doors.",
            _ if self.sound.is_on => "Short sounds go along with the game.",
            _ => "The game is quiet.",
        }
    }

    fn rows(&self) -> [(&'static str, &'static str); ROWS] {
        [
            ("Speed", self.choices.speed.name()),
            ("Edge", self.choices.field.edge.name()),
            ("Field", self.choices.field.layout.name()),
            ("Sound", on_off(self.sound.is_on)),
        ]
    }

    fn draw_menu(&mut self, canvas: &mut Canvas, theme: &Theme) {
        self.scene.draw_plain(theme);
        self.scene.draw_small(theme, self.choices.field, SIDE_LEFT, ROW_TOP + 4);
        self.scene.draw_sample(theme, SAMPLE_ROW);
        let value_middle = ROW_LEFT + 122;
        let chosen_text = if theme.selected_fill { theme.text_on_main } else { theme.name };
        let chosen_top = ROW_TOP + self.row as i32 * ROW_HEIGHT;
        let chosen = Rect::new(ROW_LEFT, chosen_top, ROW_WIDTH, ROW_HEIGHT - 1);
        self.scene.picture.fill(chosen.x, chosen.y, chosen.w, chosen.h, theme.selected_tile);
        self.scene.draw_arrow(value_middle - 46, chosen_top + 5, true, chosen_text);
        self.scene.draw_arrow(value_middle + 41, chosen_top + 5, false, chosen_text);
        self.scene.picture.show(canvas);
        if !theme.selected_fill {
            canvas.stroke(chosen, 1, theme.main);
        }
        for (index, (name, value)) in self.rows().into_iter().enumerate() {
            let y = ROW_TOP + index as i32 * ROW_HEIGHT + 4;
            let is_chosen = index == self.row;
            canvas.text(ROW_LEFT + 8, y, name, if is_chosen { chosen_text } else { theme.text });
            let color = if is_chosen { chosen_text } else { theme.name };
            canvas.text(value_middle - text_width(value) / 2, y, value, color);
        }
        let best = self.best();
        let y = ROW_TOP + 58;
        canvas.text(SIDE_LEFT - 2, y, "Best", theme.text);
        self.text.clear();
        // Writing to a string never fails.
        let _ = if best > 0 { write!(self.text, "{best}") } else { write!(self.text, "None") };
        canvas.text_right(SIDE_RIGHT + 2, y, &self.text, if best > 0 { theme.highlight } else { theme.disabled });
        let (sentence, color) =
            if self.is_unsaved { ("Not Saved", theme.highlight) } else { (self.row_sentence(), theme.text) };
        canvas.text(SENTENCE_LEFT, SENTENCE_TOP, sentence, color);
        canvas.title_bar("Snake");
        canvas.hint_bar(&MENU_HINTS, 0, 0);
    }

    /// Every key and what it does, with its value now.
    fn card_rows(&self) -> [(&'static str, &'static str, &'static str); 5] {
        [
            ("FXZC", "Steer", "Hold to Hurry"),
            ("Esc", "Pause or Go On", "Also Spc, P"),
            ("Ent", "Start", ""),
            ("M", "Sound", on_off(self.sound.is_on)),
            ("Fn+H", "These Keys", ""),
        ]
    }

    fn draw_card(&mut self, canvas: &mut Canvas, theme: &Theme) {
        self.scene.draw_plain(theme);
        self.scene.picture.show(canvas);
        for (index, (name, action, value)) in self.card_rows().into_iter().enumerate() {
            let y = CARD_TOP + index as i32 * CARD_ROW;
            canvas.fill(Rect::new(SENTENCE_LEFT, y - 2, BADGE_WIDTH, 15), theme.main);
            canvas.text(SENTENCE_LEFT + (BADGE_WIDTH - text_width(name)) / 2, y, name, theme.text_on_main);
            canvas.text(SENTENCE_LEFT + BADGE_WIDTH + 10, y, action, theme.name);
            canvas.text_right(WIDTH - SENTENCE_LEFT, y, value, theme.highlight);
        }
        let sentence = if self.is_unsaved { "Not Saved" } else { POINTS_SENTENCE };
        canvas.text(SENTENCE_LEFT, SENTENCE_TOP, sentence, theme.text);
        canvas.title_bar("Snake Keys");
        canvas.hint_bar(&CARD_HINTS, 0, 0);
    }

    /// The score as the title has it, and what a bonus is worth now, or else the round after the first one.
    fn write_title(&mut self) {
        self.text.clear();
        let Some(game) = self.play.as_ref().map(|play| &play.game) else { return };
        // Writing to a string never fails.
        let _ = write!(self.text, "Snake {}", game.score());
        let _ = match (game.bonus(), game.round()) {
            (Some(bonus), _) => write!(self.text, "  Bonus {}", bonus.points()),
            (None, 1) => Ok(()),
            (None, round) => write!(self.text, "  Round {round}"),
        };
        if self.text.len() > TITLE_ROOM {
            self.text.drain(.."Snake ".len());
        }
    }

    /// The points that rise from a meal.
    fn draw_label(&mut self, canvas: &mut Canvas, theme: &Theme) {
        let Some(label) = self.play.as_ref().and_then(|play| play.label) else { return };
        self.text.clear();
        let _ = write!(self.text, "+{}", label.points);
        let (x, y) = middle(label.cell);
        let width = text_width(&self.text);
        let part = label.age_ms as f32 / LABEL_MS as f32;
        let x = (LEFT + x - width / 2).clamp(LEFT, WIDTH - LEFT - width);
        let y = TOP + y - 16 - (part * 10.0) as i32;
        // Under the top there is no room above the snake.
        let y = if y < TOP + 2 { y + 34 } else { y };
        let fade = ((part - 0.5).max(0.0) * 2.0 * 200.0) as u8;
        canvas.text(x + 1, y + 1, &self.text, theme.background);
        canvas.text(x, y, &self.text, arcade::mix(theme.name, theme.background, fade));
    }

    fn draw_pause(&mut self, canvas: &mut Canvas, theme: &Theme) {
        let score = self.play.as_ref().map_or(0, |play| play.game.score());
        self.text.clear();
        let _ = write!(self.text, "{score}");
        self.pause_menu.draw(canvas, theme, self.is_unsaved, &[("Score", self.text.as_str(), theme.name)]);
    }

    /// The panel of the end: what happened, the score and the best one.
    fn draw_result(&mut self, canvas: &mut Canvas, theme: &Theme, area: Rect) {
        let Some(play) = &self.play else { return };
        let (score, end) = (play.game.score(), play.game.end());
        let is_new = self.is_new_best();
        draw_centered(canvas, area, area.y + 7, end_sentence(end), theme.name);
        canvas.fill(Rect::new(area.x + 12, area.y + 21, area.w - 24, 1), theme.wallpaper);
        let best_name = if is_new { "New Best" } else { "Best" };
        let color = if is_new { theme.highlight } else { theme.text };
        for (y, name, value, color) in
            [(area.y + 26, "Score", score, theme.text), (area.y + 41, best_name, self.best_before.max(score), color)]
        {
            canvas.text(area.x + 14, y, name, color);
            self.text.clear();
            let _ = write!(self.text, "{value}");
            let value_color = if is_new { theme.highlight } else { theme.name };
            canvas.text_right(area.x + area.w - 14, y, &self.text, value_color);
        }
        if self.is_unsaved {
            draw_centered(canvas, area, area.y + 57, "Not Saved", theme.highlight);
        }
    }

    fn draw_game(&mut self, canvas: &mut Canvas, theme: &Theme) {
        let Some(play) = &self.play else { return };
        self.scene.draw_play(play, theme);
        let has_panel = self.screen == Screen::Over && play.is_still();
        // The practice has its own card below, and its own words for what happens.
        let notice_ms = if self.practice.is_some() { 0 } else { self.notice_ms };
        let head = play.game.head();
        let panel = far_from(head, PANEL_WIDTH, if self.is_unsaved { 73 } else { PANEL_HEIGHT });
        if has_panel {
            self.scene.dim(theme);
            self.scene.draw_panel(theme, panel);
        } else if self.screen == Screen::Paused {
            self.scene.dim(theme);
        }
        // The panel takes the far side, and then a message goes to the other one.
        let other = Cell::new(head.x, if panel.y > BODY.y + 3 { field::ROWS - 1 } else { 0 });
        let notice = far_from(if has_panel { other } else { head }, text_width(self.notice) + 20, 19);
        if notice_ms > 0 && self.screen != Screen::Paused {
            self.scene.draw_panel(theme, notice);
        }
        self.scene.picture.show(canvas);
        if has_panel {
            self.draw_result(canvas, theme, panel);
        } else {
            self.draw_label(canvas, theme);
        }
        if notice_ms > 0 && self.screen != Screen::Paused {
            canvas.text(notice.x + 10, notice.y + 5, self.notice, theme.name);
        }
        self.write_title();
        canvas.title_bar(&self.text);
        if let Some(practice) = &self.practice {
            return practice.guide.draw(canvas, theme);
        }
        if self.screen == Screen::Paused {
            self.draw_pause(canvas, theme);
            // Its rows cover the field, so a message takes the place of the hints for a moment.
            if notice_ms > 0 {
                canvas.hint_bar(&[], 0, 0);
                let bar = Rect::new(0, 0, WIDTH, 0);
                return draw_centered(canvas, bar, BODY.y + BODY.h + 4, self.notice, theme.name);
            }
        }
        let hints = match self.screen {
            Screen::Paused => &pause::HINTS,
            Screen::Over => &OVER_HINTS,
            _ => &PLAY_HINTS,
        };
        canvas.hint_bar(hints, 0, 0);
    }
}

impl Default for App {
    /// Reads the file, which the kit does before the first frame.
    fn default() -> App {
        let store = Store::load("snake.conf", "What Snake keeps.");
        let sound = Sound::open(store.switch("sound", true));
        App::new(store, sound, Random::from_clock())
    }
}

impl Render for App {
    fn handle_key(&mut self, key: &Key) -> Action {
        App::handle_key(self, key)
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        if self.is_card_open {
            self.draw_card(canvas, theme);
        } else if self.screen == Screen::Menu {
            self.draw_menu(canvas, theme);
        } else {
            self.draw_game(canvas, theme);
        }
    }

    /// Frames while the snake moves, once to take a message away, and else none at all.
    fn tick_interval(&self) -> Option<u32> {
        if let Some(practice) = &self.practice {
            return practice.guide.needs_ticks().then_some(FRAME_MS);
        }
        if self.is_moving() {
            return Some(FRAME_MS);
        }
        (self.notice_ms > 0).then_some(self.notice_ms)
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        self.update(elapsed_ms);
        Action::Stay
    }

    fn focused(&mut self, on: bool) {
        match &mut self.practice {
            Some(practice) if !on => practice.guide.stop(),
            None if !on && self.screen == Screen::Play => self.pause(),
            _ => {}
        }
        self.held.clear();
    }
}

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::*;
    use crate::play::tests::nearly_full;
    use crate::rules::tests::{put_bonus, put_food, round_trip};
    use crate::scene::tests::themes;
    use std::path::PathBuf;

    const FIRST_KEY: &str = "best-normal-walls-open";

    /// The game with its guide closed, as on every day but the first one.
    fn with(mut store: Store) -> App {
        Guide::keep(&mut store);
        App::new(store, Sound::silent(), Random::new(1))
    }

    fn app() -> App {
        with(Store::at(None, ""))
    }

    fn app_with(path: &std::path::Path) -> App {
        with(Store::at(Some(path.into()), "What Snake keeps."))
    }

    /// Goes back to the menu with the last row of the pause.
    fn quit(app: &mut App) {
        if app.screen == Screen::Play {
            letter(app, 'p');
        }
        letter(app, 'f');
        press(app, Key::named(key::ENTER));
        assert_eq!(app.screen, Screen::Menu);
    }

    /// A folder for one test, which is gone after it.
    struct Folder(PathBuf);

    impl Folder {
        fn new(name: &str) -> Folder {
            let path = std::env::temp_dir().join(format!("qubix-snake-{name}-{}", std::process::id()));
            std::fs::create_dir_all(&path).unwrap();
            Folder(path)
        }
    }

    impl Drop for Folder {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn press(app: &mut App, key: Key) -> bool {
        matches!(App::handle_key(app, &key), Action::Quit)
    }

    fn letter(app: &mut App, character: char) {
        press(app, Key::typed(character));
        press(app, Key { down: false, ..Key::typed(character) });
    }

    /// A game that runs, with the food out of the way.
    fn started() -> App {
        let mut app = app();
        press(&mut app, Key::named(key::ENTER));
        put_food(&mut game(&mut app).game, Cell::new(0, 0));
        app
    }

    fn game(app: &mut App) -> &mut Play {
        app.play.as_mut().unwrap()
    }

    fn run(app: &mut App, ms: u32) {
        for _ in 0..ms / 25 {
            app.tick(25);
        }
    }

    fn crash(app: &mut App) {
        run(app, 6000);
        assert_eq!((app.screen, app.tick_interval()), (Screen::Over, None));
    }

    fn render(app: &mut App) {
        for theme in &themes() {
            Render::render(app, &mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme));
        }
    }

    #[test]
    fn the_menu_changes_its_rows_and_keeps_the_choices() {
        let folder = Folder::new("menu");
        let path = folder.0.join("snake.conf");
        let mut app = app_with(&path);
        letter(&mut app, 'C');
        press(&mut app, Key::named(key::DOWN));
        press(&mut app, Key::named(key::RIGHT));
        letter(&mut app, 'x');
        letter(&mut app, 'z');
        letter(&mut app, 'x');
        letter(&mut app, 'c');
        let values = app.rows().map(|(_, value)| value);
        assert_eq!(values, ["Fast", "Wrap", "Rooms", "Off"]);
        letter(&mut app, 'x');
        assert_eq!(app.row, 0);
        letter(&mut app, 'f');
        assert_eq!(app.row, ROWS - 1);

        let store = Store::at(Some(path), "");
        assert_eq!(Choices::load(&store), app.choices);
        assert!(!store.switch("sound", true));
        assert_eq!(app.tick_interval(), None);
    }

    #[test]
    fn two_quick_keys_turn_the_snake_twice() {
        let mut app = started();
        letter(&mut app, 'f');
        press(&mut app, Key::named(key::LEFT));
        run(&mut app, 900);
        let play = game(&mut app);
        assert_eq!((play.game.heading(), play.game.end()), (Direction::Left, None));
        assert_eq!(play.game.head().y, rules::START.y - 1);
    }

    #[test]
    fn releases_repeats_and_keys_with_ctrl_or_alt_do_nothing() {
        let mut app = started();
        for named in [key::ENTER, key::SPACE, key::ESC, key::HELP, key::UP] {
            let key = Key::named(named);
            for other in [
                Key { down: false, ..key },
                Key { repeat: true, ..key },
                Key { ctrl: true, ..key },
                Key { alt: true, ..key },
            ] {
                assert!(!press(&mut app, other));
            }
        }
        press(&mut app, Key { ctrl: true, ..Key::typed('m') });
        press(&mut app, Key { alt: true, ..Key::typed('f') });
        assert!(app.screen == Screen::Play && !app.is_card_open && app.sound.is_on);
        assert!(!game(&mut app).game.has_turns() && app.held.direction().is_none());
        // Letting go counts with Ctrl too, or the snake would hurry on.
        press(&mut app, Key::typed('f'));
        assert_eq!(app.held.direction(), Some(Direction::Up));
        press(&mut app, Key { down: false, ctrl: true, ..Key::typed('f') });
        assert_eq!(app.held.direction(), None);
    }

    #[test]
    fn a_pause_stops_everything_and_the_same_key_goes_on() {
        let mut app = started();
        run(&mut app, 700);
        assert_eq!(app.tick_interval(), Some(FRAME_MS));
        for pause in [Key::named(key::SPACE), Key::typed('p'), Key::named(key::ESC)] {
            press(&mut app, pause);
            assert_eq!((app.screen, app.tick_interval()), (Screen::Paused, None));
            let steps = game(&mut app).game.steps();
            run(&mut app, 1000);
            assert_eq!(game(&mut app).game.steps(), steps);
            press(&mut app, pause);
            assert_eq!(app.screen, Screen::Play);
        }
        // A direction chooses a row, and doesn't steer.
        letter(&mut app, 'p');
        letter(&mut app, 'x');
        assert_eq!((app.screen, game(&mut app).game.next_heading()), (Screen::Paused, Direction::Right));
        press(&mut app, Key::named(key::ENTER));
        assert_eq!((app.screen, game(&mut app).game.steps()), (Screen::Play, 0));
    }

    #[test]
    fn esc_never_ends_a_game() {
        let mut app = started();
        run(&mut app, 700);
        let steps = game(&mut app).game.steps();
        for index in 0..21 {
            assert!(!press(&mut app, Key::named(key::ESC)));
            assert_eq!(app.screen, if index % 2 == 0 { Screen::Paused } else { Screen::Play });
            render(&mut app);
        }
        assert_eq!(game(&mut app).game.steps(), steps);
        quit(&mut app);
        assert!(press(&mut app, Key::named(key::ESC)));
    }

    #[test]
    fn the_guide_comes_once_and_can_be_done_with_both_groups_of_keys() {
        guide::check(LESSONS);
        for around in ["fzxc", "wasd"] {
            let mut app = App::new(Store::at(None, ""), Sound::silent(), Random::new(1));
            press(&mut app, Key::named(key::ENTER));
            press(&mut app, Key::named(key::ENTER));
            for character in around.chars() {
                letter(&mut app, character);
                run(&mut app, 300);
                render(&mut app);
            }
            run(&mut app, 2500);
            assert_eq!(app.practice.as_ref().unwrap().guide.lesson(), EAT);
            press(&mut app, Key::named(key::ENTER));
            for _ in 0..60 {
                let ahead = game(&mut app).game.ahead().unwrap();
                put_food(&mut game(&mut app).game, ahead);
                run(&mut app, 100);
            }
            assert_eq!(app.practice.as_ref().unwrap().guide.lesson(), HURRY);
            press(&mut app, Key::named(key::ENTER));
            let heading = game(&mut app).game.heading();
            press(&mut app, Key::named([key::UP, key::RIGHT, key::DOWN, key::LEFT][heading as usize]));
            run(&mut app, 4000);
            assert_eq!(app.practice.as_ref().unwrap().guide.lesson(), HURRY + 1);
            for _ in HURRY + 1..LESSONS.len() {
                press(&mut app, Key::named(key::ENTER));
                render(&mut app);
            }
            assert!(app.practice.is_none() && app.play.is_none() && app.screen == Screen::Menu);
            assert!(!Guide::is_new(&app.store) && app.best() == 0);
        }
    }

    #[test]
    fn the_guide_out_of_a_pause_leaves_the_game_as_it_was() {
        let mut app = started();
        run(&mut app, 700);
        let steps = game(&mut app).game.steps();
        for key in [Key::typed('p'), Key::typed('x'), Key::typed('s'), Key::named(key::ENTER)] {
            press(&mut app, key);
        }
        assert!(app.practice.is_some() && game(&mut app).game.steps() == 0);
        app.focused(false);
        press(&mut app, Key::named(key::ESC));
        assert_eq!((app.screen, game(&mut app).game.steps()), (Screen::Paused, steps));
        // The keys lead there too.
        press(&mut app, Key::named(key::HELP));
        press(&mut app, Key::named(key::ENTER));
        assert!(app.practice.is_some() && !app.is_card_open);
    }

    #[test]
    fn the_game_pauses_when_it_leaves_the_front() {
        let mut app = started();
        press(&mut app, Key::typed('c'));
        app.focused(false);
        assert_eq!((app.screen, app.held.direction(), app.tick_interval()), (Screen::Paused, None, None));
        app.focused(true);
        assert_eq!(app.screen, Screen::Paused);
        quit(&mut app);
        app.focused(false);
        assert_eq!(app.screen, Screen::Menu);
    }

    #[test]
    fn the_keys_open_over_the_game_and_esc_closes_them_first() {
        let mut app = started();
        press(&mut app, Key::named(key::HELP));
        assert!(app.is_card_open && app.screen == Screen::Paused && app.tick_interval().is_none());
        letter(&mut app, 'x');
        press(&mut app, Key::named(key::SPACE));
        assert!(app.is_card_open && app.screen == Screen::Paused, "under the keys nothing goes on");
        letter(&mut app, 'm');
        assert_eq!(app.card_rows()[3].2, "Off");
        assert!(!press(&mut app, Key::named(key::ESC)));
        assert!(!app.is_card_open && app.screen == Screen::Paused);
        assert!(!press(&mut app, Key::named(key::ESC)));
        assert_eq!(app.screen, Screen::Play);
    }

    #[test]
    fn the_end_comes_to_rest_and_enter_starts_again() {
        let mut app = started();
        let mut frames = 0;
        while app.screen == Screen::Play {
            app.tick(33);
            frames += 1;
            assert!(frames < 1000);
        }
        assert_eq!(app.tick_interval(), Some(FRAME_MS), "the end still moves");
        crash(&mut app);
        // Space was for a pause, so it doesn't start a game by mistake.
        press(&mut app, Key::named(key::SPACE));
        assert_eq!(app.screen, Screen::Over);
        press(&mut app, Key::named(key::ENTER));
        assert_eq!((app.screen, game(&mut app).game.score()), (Screen::Play, 0));
        press(&mut app, Key::named(key::ENTER));
        assert_eq!(app.screen, Screen::Play);
    }

    #[test]
    fn each_mode_keeps_its_own_best_score() {
        let folder = Folder::new("best");
        let path = folder.0.join("snake.conf");
        let mut app = app_with(&path);
        press(&mut app, Key::named(key::ENTER));
        put_food(&mut game(&mut app).game, Cell::new(9, 5));
        run(&mut app, 1200);
        put_food(&mut game(&mut app).game, Cell::new(0, 0));
        crash(&mut app);
        assert!(app.is_new_best());
        assert_eq!(Store::at(Some(path.clone()), "").number(FIRST_KEY), 10);

        // No food this time, so the best score stays.
        press(&mut app, Key::named(key::ENTER));
        put_food(&mut game(&mut app).game, Cell::new(0, 0));
        crash(&mut app);
        assert!(!app.is_new_best() && app.best() == 10);

        // A score counts when a game is left, too.
        press(&mut app, Key::named(key::ESC));
        letter(&mut app, 'c');
        assert_eq!(app.best(), 0);
        press(&mut app, Key::named(key::ENTER));
        put_bonus(&mut game(&mut app).game, Cell::new(8, 5));
        run(&mut app, 900);
        app.focused(false);
        let store = Store::at(Some(path), "");
        assert_eq!((store.number("best-fast-walls-open"), store.number(FIRST_KEY)), (59, 10));
    }

    #[test]
    fn a_best_score_that_could_not_be_saved_is_saved_on_the_way_out() {
        let folder = std::env::temp_dir().join(format!("qubix-snake-later-{}", std::process::id()));
        let path = folder.join("snake.conf");
        let mut app = app_with(&path);
        // A file stands where the folder has to be.
        std::fs::write(&folder, "").unwrap();
        app.store.set_best(FIRST_KEY, 40);
        app.save();
        assert!(app.is_unsaved);
        std::fs::remove_file(&folder).unwrap();
        assert!(press(&mut app, Key::named(key::ESC)));
        assert_eq!(Store::at(Some(path), "").number(FIRST_KEY), 40);
        std::fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_choice_that_cannot_be_saved_says_so() {
        let mut app = app_with(std::path::Path::new("/dev/null/snake.conf"));
        letter(&mut app, 'c');
        assert!(app.is_unsaved);
        press(&mut app, Key::named(key::ENTER));
        letter(&mut app, 'm');
        assert_eq!(app.notice, "Sound Off, Not Saved");
        crash(&mut app);
        render(&mut app);
        press(&mut app, Key::named(key::ESC));
        render(&mut app);
    }

    #[test]
    fn a_message_in_a_pause_needs_one_tick_to_go() {
        let mut app = started();
        letter(&mut app, 'p');
        letter(&mut app, 'm');
        assert_eq!((app.notice, app.tick_interval()), ("Sound Off", Some(NOTICE_MS)));
        app.tick(NOTICE_MS);
        assert_eq!(app.tick_interval(), None);
    }

    #[test]
    fn every_state_renders_in_both_themes() {
        let mut app = app();
        // The edge changes with each game, so that both come up with each field.
        for _ in 0..2 {
            for _ in 0..ROWS {
                letter(&mut app, 'c');
                render(&mut app);
                letter(&mut app, 'x');
            }
            for layout in Layout::ALL {
                app.choices.field.layout = *layout;
                app.choices.field.edge = app.choices.field.edge.moved(1);
                press(&mut app, Key::named(key::ENTER));
                put_food(&mut game(&mut app).game, Cell::new(9, 5));
                put_bonus(&mut game(&mut app).game, Cell::new(11, 5));
                let mut frames = 0;
                while app.tick_interval().is_some() && frames < 400 {
                    app.tick(33);
                    render(&mut app);
                    frames += 1;
                }
                for named in [key::SPACE, key::HELP, key::HELP, key::ESC, key::ESC] {
                    press(&mut app, Key::named(named));
                    render(&mut app);
                }
                app.screen = Screen::Menu;
            }
        }
        let mut full = app;
        full.play = Some(nearly_full());
        full.screen = Screen::Play;
        let mut was_full = false;
        while game(&mut full).game.round() == 1 {
            let play = game(&mut full);
            play.game.turn(round_trip(play.game.head()));
            full.tick(33);
            was_full |= game(&mut full).game.end() == Some(End::Full);
            assert_eq!((full.screen, full.tick_interval()), (Screen::Play, Some(FRAME_MS)));
            render(&mut full);
        }
        assert!(was_full && full.notice == "Next Round" && full.best() == game(&mut full).game.score());
        full.write_title();
        assert!(full.text.ends_with("  Round 2"), "{}", full.text);
        render(&mut full);
    }

    #[test]
    fn a_panel_leaves_the_head_in_sight() {
        for cell in Cell::all() {
            let (_, y) = middle(cell);
            let panel = far_from(cell, PANEL_WIDTH, PANEL_HEIGHT);
            assert!(TOP + y + 7 <= panel.y || TOP + y - 7 >= panel.y + panel.h, "{cell:?}");
            assert!(panel.y > BODY.y && panel.y + panel.h < BODY.y + BODY.h);
        }
    }

    #[test]
    fn every_text_fits() {
        let mut app = started();
        // The highest numbers that there are.
        for text in ["4294967295  Bonus 60", "4294967295  Round 999", "Snake 999999  Bonus 60", "Snake Keys"] {
            assert!(text.len() <= TITLE_ROOM);
        }
        put_bonus(&mut game(&mut app).game, Cell::new(1, 1));
        app.write_title();
        assert_eq!(app.text, "Snake 0  Bonus 60");

        for hints in [&MENU_HINTS, &PLAY_HINTS, &pause::HINTS, &OVER_HINTS] {
            let width: i32 = hints.iter().map(|hint| text_width(hint.key) + text_width(hint.action) + 23).sum();
            assert!(width + 4 <= WIDTH);
        }
        for end in [None, Some(End::Wall), Some(End::Itself), Some(End::Full)] {
            assert!(text_width(end_sentence(end)) <= PANEL_WIDTH - 28);
        }
        for (_, action, value) in app.card_rows() {
            let left = SENTENCE_LEFT + BADGE_WIDTH + 10 + text_width(action);
            assert!(left + 8 <= WIDTH - SENTENCE_LEFT - text_width(value), "{action}");
        }
        let mut sentences = vec![POINTS_SENTENCE];
        for row in 0..ROWS {
            for _ in 0..3 {
                app.row = row;
                app.change(1);
                sentences.push(app.row_sentence());
            }
        }
        for sentence in sentences {
            assert!(text_width(sentence) <= WIDTH - 2 * SENTENCE_LEFT, "{sentence}");
        }
    }

    #[test]
    fn no_game_repeats_the_food_of_an_earlier_one() {
        let mut app = app();
        let meals: Vec<Vec<_>> = (0..8)
            .map(|_| {
                app.start();
                let game = &mut app.play.as_mut().unwrap().game;
                let mut seen = vec![game.food().unwrap()];
                while seen.len() < 8 {
                    let eaten = game.eaten();
                    game.turn(round_trip(game.head()));
                    game.step();
                    if game.eaten() > eaten {
                        seen.push(game.food().unwrap());
                    }
                }
                seen
            })
            .collect();
        for (game, later) in (0..8).flat_map(|game| (game + 1..8).map(move |later| (game, later))) {
            for from in 0..6 {
                let start = &meals[later][..3];
                assert!(
                    meals[game].get(from..from + 3) != Some(start),
                    "game {game} from meal {from}, and game {later}"
                );
            }
        }
    }

    #[test]
    fn random_keys_for_thousands_of_steps_break_nothing() {
        let mut random = Random::new(4);
        let mut app = app();
        let theme = &themes()[0];
        let names = [key::ENTER, key::SPACE, key::HELP, key::ESC, key::UP, key::TAB];
        for step in 0..40_000 {
            let typed = Key::typed(b"fxzcWASDpmq1"[random.below(12) as usize] as char);
            let key = if random.chance(4) { Key::named(names[random.below(6) as usize]) } else { typed };
            let key = Key {
                down: random.chance(70),
                repeat: random.chance(10),
                ctrl: random.chance(3),
                alt: random.chance(3),
                ..key
            };
            if random.chance(20) && press(&mut app, key) {
                assert_eq!(app.screen, Screen::Menu);
            }
            if random.chance(1) {
                app.focused(random.chance(50));
            }
            if app.tick_interval().is_some() {
                app.tick(random.below(140));
            }
            if let Some(play) = &app.play {
                rules::tests::check(&play.game);
            }
            assert!(app.practice.is_some() || app.play.is_none() == (app.screen == Screen::Menu));
            if step % 40 == 0 {
                Render::render(&mut app, &mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme));
            }
        }
    }
}
