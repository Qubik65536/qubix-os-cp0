//! A game for two devices on the screen: the connection, the wait for the other player, and the battle, which runs all the
//! time or in rounds. net/duo.rs has the game itself.

use arcade::{Direction, Note, Random, Wave};
use qubix::{key, Canvas, Color, Context, Hint, Key, Rect, Role as Paint, Space, Theme, Ui};

use crate::battle::field::{PIXEL, TANK};
use crate::battle::{Mode, Order, Outcome};
use crate::connect::{Connect, Opened, Went};
use crate::draw::{FIELD, FIELD_HEIGHT, FIELD_WIDTH};
use crate::menu::Menu;
use crate::net::duo::{Duo, Game, Status};
use crate::net::packet::ROUND_ORDERS;
use crate::net::rounds::Phase;
use crate::screen::{Next, Screen};
use crate::shared::Shared;
use crate::ui;
use crate::view::{self, Pace, View, FRAME};

/// After the end the field is seen for so long before the card comes.
const LAST_LOOK_MS: u32 = 1200;
/// A shorter wait isn't worth a word.
const LONG_WAIT_MS: u32 = 700;
/// Whoever waits for a plan is told after this time how long that can still take.
const PATIENT_MS: u32 = 10_000;
/// The one who still plans is told so long before the other one stops waiting.
const HURRY_MS: u32 = 60_000;
const SLOT: i32 = 17;
const CLICK: [Note; 1] = [Note::new(Wave::Triangle, 700.0, 760.0, 30, 0.2)];
const JOINED: [Note; 2] =
    [Note::new(Wave::Triangle, 520.0, 520.0, 70, 0.25), Note::new(Wave::Triangle, 780.0, 780.0, 110, 0.25)];

struct Match {
    duo: Duo,
    code: Option<String>,
    notes: Vec<String>,
    /// What is hosted, if the list of the network has it.
    listed: Option<(Mode, u8)>,
    /// None until both have met.
    view: Option<View>,
    pace: Pace,
    /// The time since the end.
    over_ms: u32,
    /// How long the question whether to leave has been open. The battle goes on behind it.
    asks_ms: Option<u32>,
}

/// A line at the bottom of the field.
fn strip(canvas: &mut Canvas, theme: &Theme, text: &str, color: Color) {
    let width = qubix::text_width(text) + 16;
    let area = Rect::new(FIELD.0 + (FIELD_WIDTH - width) / 2, FIELD.1 + FIELD_HEIGHT - 21, width, 19);
    canvas.fill(area, theme.tile);
    canvas.stroke(area, 1, theme.main);
    canvas.text(area.x + 8, area.y + 5, text, color);
}

/// The six orders of a plan, in the title bar: an arrow, or a square for standing still. A shot fills the box.
fn draw_plan(canvas: &mut Canvas, theme: &Theme, left: i32, plan: &[Order]) {
    for slot in 0..ROUND_ORDERS {
        let area = Rect::new(left + slot as i32 * SLOT, 2, SLOT - 2, SLOT - 2);
        let Some(order) = plan.get(slot) else {
            canvas.stroke(area, 1, theme.disabled);
            continue;
        };
        let color = if order.fire { theme.text_on_main } else { theme.name };
        canvas.fill(area, if order.fire { theme.main } else { theme.tile });
        let (x, y) = ((area.x + area.w / 2) as f32 + 0.5, (area.y + area.h / 2) as f32 + 0.5);
        match order.direction.map(Direction::step) {
            // The tip, and two corners across the way.
            Some((dx, dy)) => {
                let (dx, dy) = (dx as f32 * 4.0, dy as f32 * 4.0);
                canvas.polygon(&[x + dx, y + dy, x - dx - dy, y - dy + dx, x - dx + dy, y - dy - dx], color);
            }
            None => canvas.fill(Rect::new(area.x + area.w / 2 - 2, area.y + area.h / 2 - 2, 5, 5), color),
        }
    }
}

/// Where the plan leads: a dot after each order, and a frame at the end.
fn draw_way(canvas: &mut Canvas, theme: &Theme, places: &[(i32, i32)]) {
    let on_screen = |(x, y): (i32, i32)| (FIELD.0 + x / PIXEL, FIELD.1 + y / PIXEL);
    let side = TANK / PIXEL;
    for place in places {
        let (x, y) = on_screen(*place);
        canvas.fill(Rect::new(x + side / 2 - 2, y + side / 2 - 2, 4, 4), theme.highlight);
    }
    if let Some((x, y)) = places.last().map(|place| on_screen(*place)) {
        canvas.stroke(Rect::new(x, y, side, side), 1, theme.highlight);
    }
}

impl Match {
    fn new(opened: Opened, random: Random) -> Match {
        Match {
            duo: Duo::new(opened.transport, opened.role, random),
            code: opened.code,
            notes: opened.notes,
            listed: opened.listed,
            view: None,
            pace: Pace::default(),
            over_ms: 0,
            asks_ms: None,
        }
    }

    fn is_battle(&self) -> bool {
        self.view.is_some() && matches!(self.duo.status(), Status::Playing | Status::Finished)
    }

    fn is_card_open(&self) -> bool {
        self.duo.status() == Status::Finished && self.over_ms >= LAST_LOOK_MS
    }

    /// The keys of a round's plan. True when the key was one of them.
    fn plan(&mut self, key: &Key) -> bool {
        let Some(rounds) = self.duo.rounds() else { return false };
        if rounds.phase() != Phase::Planning {
            return false;
        }
        if let Some(direction) = Direction::of(key) {
            return rounds.add(Order { direction: Some(direction), fire: false });
        }
        match key.named {
            key::BACKSPACE => rounds.take_back(),
            _ if key.repeat => false,
            key::ENTER => rounds.commit(),
            _ if view::is_fire(key) => rounds.toggle_fire(),
            _ if key.character().is_some_and(|letter| letter.eq_ignore_ascii_case(&'e')) => {
                rounds.add(Order::default())
            }
            _ => false,
        }
    }

    /// False when the player leaves.
    fn handle_key(&mut self, key: &Key, shared: &mut Shared) -> bool {
        let is_playing = self.is_battle() && self.duo.status() == Status::Playing;
        // Enter fires in a battle, and answers a question and a card.
        let is_answer = key.is(key::ENTER) && key.down && (self.asks_ms.is_some() || !is_playing);
        let is_live = self.is_battle() && self.duo.rounds().is_none() && !is_answer;
        if is_live && self.view.as_mut().is_some_and(|view| view.handle_key(key)) || !key.down || key.ctrl || key.alt {
            return true;
        }
        if key.is(key::ESC) && !key.repeat {
            // A slip of the finger doesn't end the game of two people.
            if !is_playing {
                return false;
            }
            self.asks_ms = if self.asks_ms.is_none() { Some(0) } else { None };
        } else if let Some(open_ms) = self.asks_ms.filter(|_| is_playing) {
            return !key.is(key::ENTER) || key.repeat || open_ms < ui::CARD_PAUSE_MS;
        } else if self.duo.is_unheard() && key.is(key::ENTER) {
            // Nothing else can go out before the other side knows of the game.
            if !key.repeat {
                self.duo.retry();
            }
        } else if self.plan(key) {
            shared.play(&CLICK);
        } else if key.is(key::ENTER) && !key.repeat {
            if self.duo.status() != Status::Finished || self.over_ms >= LAST_LOOK_MS + ui::CARD_PAUSE_MS {
                self.duo.retry();
            }
        } else if !key.repeat && key.character().is_some_and(|letter| letter.eq_ignore_ascii_case(&'m')) {
            shared.toggle_sound();
            if let Some(view) = &mut self.view {
                view.say(shared.sound_label());
            }
        }
        true
    }

    fn tick_interval(&self) -> Option<u32> {
        let moves = self.view.as_ref().is_some_and(|view| !view.is_quiet()) || self.is_battle() && !self.is_card_open();
        let is_planning = matches!(self.duo.game(), Some(Game::Rounds(rounds)) if rounds.phase() != Phase::Playing);
        let own = if moves && !is_planning { Some(FRAME) } else { None };
        own.into_iter().chain(self.duo.tick_interval()).min()
    }

    fn tick(&mut self, elapsed_ms: u32, shared: &Shared) {
        self.asks_ms = self.asks_ms.map(|open_ms| open_ms.saturating_add(elapsed_ms));
        let order = self.view.as_mut().map_or(Order::default(), View::take_order);
        let own = self.duo.player();
        let view = &mut self.view;
        let mut has_stepped = false;
        self.duo.tick(elapsed_ms, order, &mut |battle| {
            let is_new = view.as_ref().is_none_or(|view| view.battle().setup() != battle.setup());
            let view = if is_new {
                view.insert(View::new(battle.setup(), own))
            } else {
                view.as_mut().expect("There is one.")
            };
            // After the end the battle stands still, and its last sounds aren't played again.
            if battle.steps() > view.battle().steps() {
                view.show_step(battle, &shared.sound);
                has_stepped = true;
            }
        });
        let Some(game) = self.duo.game() else { return };
        if self.view.as_ref().is_none_or(|view| view.battle().setup() != game.battle().setup()) {
            self.view = Some(View::new(game.battle().setup(), own));
        }
        let Some(view) = &mut self.view else { return };
        if !has_stepped {
            (0..self.pace.steps(elapsed_ms)).for_each(|_| view.settle());
        }
        view.title = match game {
            Game::Live(_) => None,
            Game::Rounds(rounds) => Some(format!("Round {}", rounds.number())),
        };
        if view.battle().steps() == 0 && self.over_ms != 0 || view.battle().outcome().is_none() {
            self.over_ms = 0;
        } else {
            self.over_ms = self.over_ms.saturating_add(elapsed_ms);
        }
    }

    /// What the player waits for.
    fn word(&self) -> Option<(String, bool)> {
        let waiting = ("Waiting for the other player.".to_string(), false);
        if self.duo.is_unheard() {
            return Some((self.duo.notice().unwrap_or("No answer. Enter tries again.").into(), true));
        }
        match self.duo.game()? {
            Game::Live(live) => {
                (live.waiting_ms() >= LONG_WAIT_MS && live.battle().outcome().is_none()).then_some(waiting)
            }
            Game::Rounds(rounds) => match rounds.phase() {
                Phase::Planning if rounds.patience_ms() <= HURRY_MS => {
                    Some((format!("The other one waits {} s more.", rounds.patience_ms() / 1000), true))
                }
                Phase::Planning => rounds.is_other_ready().then(|| ("The other player is ready.".into(), false)),
                Phase::Sending if self.duo.notice().is_some() => self.duo.notice().map(|notice| (notice.into(), true)),
                Phase::Sending if rounds.has_stopped() => Some(("No answer. Enter tries again.".into(), true)),
                Phase::Sending => Some(match self.duo.wait_ms().div_ceil(1000) {
                    0 | 1 => ("Sending your plan.".into(), false),
                    seconds => (format!("The radio may send in {seconds} s."), false),
                }),
                // The word that the other player has left may be lost. So it is said that this has an end.
                Phase::Waiting if rounds.waited_ms() >= PATIENT_MS => {
                    Some((format!("Waiting for {} s more at most.", rounds.patience_ms().div_ceil(1000)), false))
                }
                Phase::Waiting => Some(waiting),
                Phase::Playing | Phase::Over => None,
            },
        }
    }

    fn result(&self, theme: &Theme) -> Vec<(String, Color)> {
        let Some(battle) = self.duo.game().map(Game::battle) else { return Vec::new() };
        let own = self.duo.player();
        if battle.setup().mode == Mode::Duel {
            let word = if battle.outcome() == Some(Outcome::Winner(own)) { "You Won" } else { "You Lost" };
            return vec![
                (word.to_string(), theme.highlight),
                (format!("{} : {}", battle.score(own), battle.score(1 - own)), theme.name),
            ];
        }
        let reason = if battle.base() == 0 { "The Base Fell" } else { "No Tanks Left" };
        vec![
            (reason.to_string(), theme.highlight),
            (format!("Wave {}", battle.wave()), theme.text),
            (format!("Score {}", battle.total()), theme.name),
        ]
    }

    fn render_battle(&mut self, canvas: &mut Canvas, context: &Context) {
        let theme = *context.theme();
        let is_card_open = self.is_card_open();
        let is_finished = self.duo.status() == Status::Finished;
        let word = self.word();
        let asks = self.asks_ms.is_some() && !is_finished;
        let is_unheard = self.duo.is_unheard();
        let Some(view) = &mut self.view else { return };
        view.render(canvas, context, !is_card_open && !asks);
        let mut hints = vec![
            Hint { key: "WASD", action: "Drive" },
            Hint { key: "Spc/Ent", action: "Fire" },
            Hint { key: "Esc", action: "Leave" },
        ];
        if let Some(Game::Rounds(rounds)) = self.duo.game() {
            if !is_finished {
                let title = format!("Round {}", rounds.number());
                draw_plan(canvas, &theme, 14 + qubix::text_width(&title), rounds.plan());
            }
            hints = match rounds.phase() {
                _ if is_unheard => vec![Hint { key: "Ent", action: "Try Again" }, Hint { key: "Esc", action: "Leave" }],
                Phase::Planning => {
                    draw_way(canvas, &theme, &rounds.preview());
                    vec![
                        Hint { key: "WASD", action: "Plan" },
                        Hint { key: "Spc", action: "Fire" },
                        Hint { key: "E", action: "Stand" },
                        Hint { key: "Ent", action: "Send" },
                    ]
                }
                Phase::Sending if rounds.has_stopped() => {
                    vec![Hint { key: "Ent", action: "Try Again" }, Hint { key: "Esc", action: "Leave" }]
                }
                _ => vec![Hint { key: "Esc", action: "Leave" }],
            };
        }
        if let Some((text, is_urgent)) = word {
            strip(canvas, &theme, &text, if is_urgent { theme.highlight } else { theme.text });
        }
        if is_card_open {
            ui::card(canvas, &theme, &self.result(&theme));
            hints = vec![Hint { key: "Ent", action: "Play Again" }, Hint { key: "Esc", action: "Leave" }];
        } else if asks {
            let mut lines =
                vec![("Leave the Game?".to_string(), theme.highlight), ("It ends for both.".to_string(), theme.text)];
            // The radio may have to be silent now, and light may miss.
            if matches!(self.duo.game(), Some(Game::Rounds(_))) {
                lines.push(("The other one may see it".to_string(), theme.text));
                lines.push(("up to 3 minutes later.".to_string(), theme.text));
            }
            ui::card(canvas, &theme, &lines);
            hints = vec![Hint { key: "Ent", action: "Leave" }, Hint { key: "Esc", action: "Go On" }];
        }
        canvas.hint_bar(&hints, 0, 0);
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        if self.is_battle() {
            return self.render_battle(canvas, context);
        }
        canvas.clear(context.theme().background);
        let status = self.duo.status();
        let (title, sentence) = match &status {
            Status::Opening => ("Two Devices", "Connecting."),
            Status::Waiting => ("Two Devices", "Waiting for the other player."),
            // Two different caps can't hear each other, and no device can tell.
            Status::NoAnswer if self.duo.has_radio() => {
                ("No Answer", "Nobody has answered. Is a game hosted there, with the same cap as here?")
            }
            Status::NoAnswer => ("No Answer", "Nobody has answered. Is a game hosted there?"),
            Status::Closed(why) => ("The Game Has Ended", why.as_str()),
            _ => ("Two Devices", "Asking to join."),
        };
        // Why nobody comes, if this side knows more.
        let notice = self.duo.notice();
        let sentence = notice.filter(|_| status == Status::NoAnswer).unwrap_or(sentence);
        let is_closed = matches!(status, Status::Closed(_));
        let about = if is_closed { String::new() } else { self.duo.about() };
        let code = self.code.as_ref().filter(|_| !is_closed);
        let warning = notice.filter(|_| status == Status::Waiting);
        let notes: &[String] = if is_closed || warning.is_some() { &[] } else { &self.notes };
        Ui::frame(canvas, context, |ui| {
            ui.title(title);
            let mut column = ui.column().fill_width().padding(Space::Medium).gap(Space::Medium);
            column =
                column.child(ui.text(sentence).wrap().color(if is_closed { Paint::Highlight } else { Paint::Name }));
            column = column.child(code.map(|code| ui.text(code).font(qubix::Font::Clock).color(Paint::Highlight)));
            column = column.child(warning.map(|text| ui.text(text).wrap().color(Paint::Highlight)));
            for note in notes {
                column = column.child(ui.text(note).wrap().color(Paint::Text));
            }
            ui.add(column.child((!about.is_empty()).then(|| ui.text(&about).color(Paint::Text))));
            if status == Status::NoAnswer {
                ui.hint("Ent", "Try Again");
            }
            ui.hint("Esc", if is_closed { "Back" } else { "Stop" });
        });
    }
}

pub struct Two {
    connect: Connect,
    /// In a box, because it is much larger than the lists.
    game: Option<Box<Match>>,
    /// Another app is in front. This one isn't paused then, so it has to be quiet by itself.
    is_away: bool,
}

impl Two {
    pub fn new() -> Two {
        Two { connect: Connect::new(), game: None, is_away: false }
    }

    /// The lookup of Connect may end only now. Then a host that waits gets its name and its other addresses.
    fn learn(&mut self) {
        if !self.connect.learn() {
            return;
        }
        if let Some((game, (mode, map))) = self.game.as_mut().and_then(|game| game.listed.map(|listed| (game, listed)))
        {
            let (here, notes) = self.connect.listing(mode, map);
            game.duo.relist(&here);
            game.notes = notes;
        }
    }

    fn leave(&mut self) {
        if let Some(mut game) = self.game.take() {
            game.duo.leave();
        }
    }

    fn go(&mut self, went: Went) -> Next {
        match went {
            Went::Stay => {}
            Went::Back => return Next::Open(Screen::Menu(Menu::new(1))),
            Went::Play(opened) => self.game = Some(Box::new(Match::new(opened, Random::from_clock()))),
        }
        Next::Stay
    }

    pub fn handle_key(&mut self, key: &Key, shared: &mut Shared) -> Next {
        match &mut self.game {
            Some(game) => {
                if !game.handle_key(key, shared) {
                    self.leave();
                }
                Next::Stay
            }
            None => {
                let went = self.connect.handle_key(key, shared);
                self.go(went)
            }
        }
    }

    pub fn render(&mut self, canvas: &mut Canvas, context: &Context, shared: &Shared) {
        match &mut self.game {
            Some(game) => game.render(canvas, context),
            None => self.connect.render(canvas, context, shared),
        }
    }

    pub fn tick_interval(&self) -> Option<u32> {
        match &self.game {
            _ if self.is_away => None,
            Some(game) => game.tick_interval(),
            None => self.connect.tick_interval(),
        }
    }

    pub fn tick(&mut self, elapsed_ms: u32, shared: &mut Shared) -> Next {
        self.learn();
        match &mut self.game {
            Some(game) => {
                let was_waiting = game.view.is_none();
                game.tick(elapsed_ms, shared);
                if was_waiting && game.view.is_some() {
                    shared.play(&JOINED);
                }
                Next::Stay
            }
            None => {
                let went = self.connect.tick(elapsed_ms);
                self.go(went)
            }
        }
    }

    /// A card covers the screen. The game goes on behind it, as the other player can't be asked to wait.
    pub fn rest(&mut self) {
        self.connect.rest();
        if let Some(view) = self.game.as_mut().and_then(|game| game.view.as_mut()) {
            view.release();
        }
    }

    pub fn enter_front(&mut self) {
        self.is_away = false;
    }

    /// Another app comes to the front. Nobody plays here then, so the game is over, and the other player hears it.
    pub fn leave_front(&mut self) {
        self.is_away = true;
        self.rest();
        if self.game.is_some() {
            self.leave();
            self.connect.problem = Some("The game has ended, as another app came to the front.".into());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::tests::simple_player;
    use crate::draw::palette::tests::themes;
    use crate::net::duo::tests::wired;
    use crate::net::ip::Addresses;
    use crate::net::packet::Packet;
    use crate::net::transport::Pace as Kind;
    use crate::shared::tests::quiet;

    fn pair(pace: Kind) -> [Two; 2] {
        wired(pace, 0).map(|duo| {
            let game = Match {
                duo,
                code: Some("271828".into()),
                notes: vec!["A note.".into()],
                listed: None,
                view: None,
                pace: Pace::default(),
                over_ms: 0,
                asks_ms: None,
            };
            Two { connect: Connect::new(), game: Some(Box::new(game)), is_away: false }
        })
    }

    fn show(two: &mut Two) {
        for theme in &themes() {
            two.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme), &quiet());
        }
    }

    fn press(two: &mut Two, key: Key) {
        two.handle_key(&key, &mut quiet());
        two.handle_key(&Key { down: false, ..key }, &mut quiet());
    }

    fn run(both: &mut [Two; 2], ms: u32) {
        for _ in (0..ms).step_by(FRAME as usize) {
            both.iter_mut().for_each(|two| _ = two.tick(FRAME, &mut quiet()));
        }
    }

    fn battle(two: &Two) -> &crate::battle::Battle {
        two.game.as_ref().unwrap().duo.game().unwrap().battle()
    }

    #[test]
    fn a_live_battle_shows_the_same_on_both_sides() {
        let mut both = pair(Kind::Live);
        both.iter_mut().for_each(show);
        run(&mut both, 500);
        both[0].handle_key(&Key::typed('d'), &mut quiet());
        press(&mut both[1], Key::named(key::ENTER));
        run(&mut both, 1000);
        both.iter_mut().for_each(show);
        for two in &both {
            let game = two.game.as_ref().unwrap();
            assert_eq!(game.view.as_ref().unwrap().battle().checksum(), battle(two).checksum());
            assert!(battle(two).steps() > 30 && two.tick_interval() == Some(FRAME));
        }
        // Esc asks first, and the battle goes on behind the question.
        let steps = battle(&both[0]).steps();
        press(&mut both[0], Key::named(key::ESC));
        run(&mut both, 300);
        show(&mut both[0]);
        assert!(battle(&both[0]).steps() > steps);
        press(&mut both[0], Key::named(key::ESC));
        assert!(both[0].game.as_ref().unwrap().asks_ms.is_none());
        press(&mut both[0], Key::named(key::ESC));
        // This one was still for the gun.
        press(&mut both[0], Key::named(key::ENTER));
        assert!(both[0].game.is_some());
        run(&mut both, 600);
        press(&mut both[0], Key::named(key::ENTER));
        assert!(both[0].game.is_none());
        run(&mut both, 100);
        show(&mut both[1]);
        assert!(matches!(both[1].game.as_ref().unwrap().duo.status(), Status::Closed(_)));
        press(&mut both[1], Key::named(key::ESC));
        assert!(both[1].game.is_none());
    }

    #[test]
    fn rounds_are_planned_with_the_keys_and_played_by_both() {
        for pace in [Kind::Answered, Kind::Repeated] {
            let mut both = pair(pace);
            run(&mut both, 3000);
            let keys = [
                Key::typed('d'),
                Key::typed('l'),
                Key::named(key::SPACE),
                Key::named(key::SPACE),
                Key::typed('f'),
                Key::typed('e'),
                Key::typed('x'),
                Key::named(key::BACKSPACE),
            ];
            keys.into_iter().for_each(|key| press(&mut both[0], key));
            show(&mut both[0]);
            let plan = both[0].game.as_mut().unwrap().duo.rounds().unwrap().plan().to_vec();
            let order = |direction, fire| Order { direction, fire };
            assert_eq!(
                plan,
                [order(Some(Direction::Right), true), order(Some(Direction::Up), false), order(None, false)]
            );
            press(&mut both[0], Key::named(key::ENTER));
            run(&mut both, 1500);
            both.iter_mut().for_each(show);
            assert_eq!(battle(&both[0]).steps(), 0);
            assert!(both.iter().all(|two| two.game.as_ref().unwrap().word().is_some()));
            press(&mut both[1], Key::named(key::ENTER));
            run(&mut both, 6000);
            both.iter_mut().for_each(show);
            assert_eq!((battle(&both[0]).steps(), battle(&both[1]).steps()), (90, 90));
            assert_eq!(battle(&both[0]).checksum(), battle(&both[1]).checksum());
        }
    }

    #[test]
    fn whoever_waits_for_a_plan_knows_how_long_and_can_leave() {
        let mut both = pair(Kind::Answered);
        let word = |two: &Two| two.game.as_ref().unwrap().word().unwrap().0;
        run(&mut both, 1000);
        press(&mut both[0], Key::named(key::ENTER));
        run(&mut both, 1000);
        assert_eq!(word(&both[0]), "Waiting for the other player.");
        run(&mut both, 70_000);
        assert!(word(&both[0]).starts_with("Waiting for ") && word(&both[1]).starts_with("The other one waits "));
        press(&mut both[0], Key::named(key::ESC));
        both.iter_mut().for_each(show);
        press(&mut both[0], Key::named(key::ESC));
        run(&mut both, 60_000);
        both.iter_mut().for_each(show);
        let status = |two: &Two| two.game.as_ref().unwrap().duo.status();
        // The time of the one who still planned is over, and the other one hears it.
        assert!(matches!(status(&both[1]), Status::Closed(why) if why.contains("2 minutes")));
        assert!(matches!(status(&both[0]), Status::Closed(why) if why.contains("has left")));
    }

    #[test]
    fn after_the_end_both_see_the_result_and_can_play_again() {
        let mut both = pair(Kind::Live);
        let mut random = Random::new(6);
        for _ in 0..100_000 {
            for two in both.iter_mut() {
                let game = two.game.as_mut().unwrap();
                let own = game.duo.player();
                let order = game.duo.game().map(|game| simple_player(game.battle(), own));
                // The host is the better player. A turn now and then frees both when steel is between them.
                let mut order = order.filter(|_| own == 0 || random.chance(30)).unwrap_or_default();
                if random.chance(10) {
                    order.direction = Some(Direction::ALL[random.below(4) as usize]);
                }
                game.duo.tick(FRAME, order, &mut |_| ());
                game.tick(0, &quiet());
            }
            if both.iter().all(|two| two.game.as_ref().unwrap().duo.status() == Status::Finished) {
                break;
            }
        }
        run(&mut both, 3000);
        both.iter_mut().for_each(show);
        let words = both.each_ref().map(|two| two.game.as_ref().unwrap().result(&themes()[0])[0].0.clone());
        let states = both.each_ref().map(|two| two.game.as_ref().unwrap().duo.status());
        assert!(words[0] != words[1], "{states:?} {}", battle(&both[0]).steps());
        press(&mut both[1], Key::named(key::ENTER));
        run(&mut both, 1500);
        assert!(both.iter().all(|two| two.game.as_ref().unwrap().duo.status() == Status::Playing));
        assert!(both.iter().all(|two| battle(two).steps() < 60));
    }

    #[test]
    fn a_host_that_was_faster_than_the_lookup_still_shows_its_address() {
        let mut both = pair(Kind::Live);
        // The guest isn't there yet.
        both[0].game.as_mut().unwrap().listed = Some((Mode::Duel, 3));
        let addresses = Addresses {
            name: "ada".into(),
            network: Some([192, 0, 2, 7].into()),
            tailscale: Some([100, 101, 0, 7].into()),
            others: Vec::new(),
        };
        let host = &mut both[0];
        // The network needs no lookup, and the name can wait.
        let (here, notes) = host.connect.listing(Mode::Duel, 3);
        assert!(matches!(here, Packet::Here { name, .. } if name == "a Cardputer") && notes[0].contains("a Cardputer"));
        host.connect.stand_in(move |_| addresses);
        for _ in 0..500 {
            host.tick(FRAME, &mut quiet());
            if host.game.as_ref().unwrap().notes.len() == 3 {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        show(host);
        let notes = &host.game.as_ref().unwrap().notes;
        assert!(notes[0].contains("ada") && notes[1].contains("192.0.2.7") && notes[2].contains("100.101.0.7"));
    }

    #[test]
    fn leaving_the_front_ends_the_game_and_a_card_does_not() {
        let mut both = pair(Kind::Live);
        run(&mut both, 500);
        both[0].rest();
        assert!(both[0].game.is_some());
        both[0].leave_front();
        assert!(both[0].game.is_none() && both[0].connect.problem.is_some());
        assert_eq!(both[0].tick_interval(), None);
        show(&mut both[0]);
        run(&mut both, 100);
        assert!(matches!(both[1].game.as_ref().unwrap().duo.status(), Status::Closed(_)));
    }

    #[test]
    fn every_line_fits_on_the_field() {
        for text in [
            "No answer. Enter tries again.",
            "The radio may send in 12 s.",
            "No airtime is left in this hour.",
            "Waiting for 110 s more at most.",
            "The other one waits 60 s more.",
        ] {
            assert!(text.len() as i32 * 8 + 16 <= FIELD_WIDTH, "{text}");
        }
    }
}
