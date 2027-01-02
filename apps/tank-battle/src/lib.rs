//! Tank Battle: tanks on a field of bricks and steel, alone or for two devices.
//!
//! battle.rs has the rules, and view.rs shows a battle that runs. screen.rs lists the screens, and this file gives
//! them to the kit.

pub mod battle;
mod connect;
mod draw;
mod effects;
mod help;
mod menu;
mod net;
mod noises;
mod play;
mod practice;
mod screen;
mod shared;
mod two;
mod ui;
mod view;

use arcade::{Sound, Store};
use qubix::{key, Action, Canvas, Context, Key, Render};

use help::Help;
use menu::Menu;
use practice::Practice;
use screen::{Next, Screen};
use shared::Shared;

struct App {
    shared: Shared,
    screen: Screen,
    /// The cards that Fn+H opens over any screen.
    help: Option<Help>,
}

impl App {
    fn new(shared: Shared) -> App {
        let is_new = shared.is_guide_new();
        let mut app = App { shared, screen: Screen::Menu(Menu::new(0)), help: None };
        if is_new {
            app.open_guide();
        }
        app
    }

    /// Opens the guide. A game that runs waits for its end in a pause.
    fn open_guide(&mut self) {
        self.help = None;
        let waiting = match std::mem::replace(&mut self.screen, Screen::Menu(Menu::new(0))) {
            Screen::Play(play) => Some(play),
            _ => None,
        };
        self.screen = Screen::Practice(Box::new(Practice::new(waiting)));
    }

    fn go(&mut self, next: Next) -> Action {
        match next {
            Next::Stay => Action::Stay,
            Next::Open(screen) => {
                self.screen = screen;
                Action::Stay
            }
            Next::Guide => {
                self.open_guide();
                Action::Stay
            }
            Next::Quit => {
                self.shared.finish();
                Action::Quit
            }
        }
    }

    fn is_sound_key(key: &Key) -> bool {
        !key.ctrl && !key.alt && !key.repeat && matches!(key.character(), Some('m' | 'M'))
    }
}

impl Default for App {
    fn default() -> App {
        let about = "What Tank Battle keeps: the best scores, the map and the sound.";
        App::new(Shared::new(Store::load("tank-battle.conf", about), Sound::open(true)))
    }
}

impl Render for App {
    fn handle_key(&mut self, key: &Key) -> Action {
        if key.down {
            self.shared.sound.wake();
        }
        if let Some(help) = self.help.as_mut().filter(|_| key.down) {
            if App::is_sound_key(key) {
                self.shared.toggle_sound();
            } else if help.has_guide && key.is(key::ENTER) && !key.repeat && !key.ctrl && !key.alt {
                self.open_guide();
            } else if !help.handle_key(key) {
                self.help = None;
            }
            return Action::Stay;
        }
        if key.down && key.is(key::HELP) && !key.ctrl && !key.alt {
            if !key.repeat {
                self.screen.rest();
                // The guide has its own way on, so its keys don't lead to it again.
                let has_guide = matches!(self.screen, Screen::Menu(_) | Screen::Play(_));
                self.help = Some(Help::new(has_guide));
            }
            return Action::Stay;
        }
        // Releases go to the screen also under a card, or a key would stay down.
        let next = self.screen.handle_key(key, &mut self.shared);
        self.go(next)
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        match &mut self.help {
            Some(help) => help.render(canvas, context, &self.shared),
            None => self.screen.render(canvas, context, &self.shared),
        }
    }

    fn tick_interval(&self) -> Option<u32> {
        self.screen.tick_interval()
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        let next = self.screen.tick(elapsed_ms, &mut self.shared);
        self.go(next)
    }

    fn focused(&mut self, on: bool) {
        if on {
            self.screen.enter_front();
        } else {
            self.screen.leave_front();
        }
    }
}

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::{App, Shared};
    use crate::draw::palette::tests::themes;
    use crate::screen::Screen;
    use crate::shared::tests::quiet;
    use arcade::{Random, Sound, Store};
    use qubix::{key, Action, Canvas, Key, Render};

    fn press(app: &mut App, key: Key) -> bool {
        matches!(app.handle_key(&key), Action::Quit)
    }

    fn show(app: &mut App) {
        for theme in &themes() {
            app.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme));
        }
    }

    #[test]
    fn the_menu_opens_both_kinds_of_games_and_changes_the_map() {
        let mut app = App::new(quiet());
        assert!(app.tick_interval().is_none());
        press(&mut app, Key::typed('z'));
        assert_eq!(app.shared.map, 7);
        press(&mut app, Key::named(key::RIGHT));
        assert_eq!(app.shared.map, 0);
        press(&mut app, Key { ctrl: true, ..Key::typed('c') });
        press(&mut app, Key { down: false, ..Key::typed('c') });
        assert_eq!(app.shared.map, 0);
        show(&mut app);
        press(&mut app, Key::named(key::ENTER));
        assert!(matches!(app.screen, Screen::Play(_)) && app.tick_interval().is_some());
        show(&mut app);
        // Esc pauses and goes on, and the last row of the pause leaves.
        for _ in 0..3 {
            assert!(!press(&mut app, Key::named(key::ESC)) && matches!(app.screen, Screen::Play(_)));
            show(&mut app);
        }
        press(&mut app, Key::typed('f'));
        press(&mut app, Key::named(key::ENTER));
        assert!(matches!(app.screen, Screen::Menu(_)));
        press(&mut app, Key::typed('x'));
        press(&mut app, Key::named(key::ENTER));
        assert!(matches!(app.screen, Screen::Two(_)));
        show(&mut app);
        assert!(!press(&mut app, Key::named(key::ESC)) && press(&mut app, Key::named(key::ESC)));
    }

    #[test]
    fn help_pauses_the_game_and_esc_closes_it_first() {
        let mut app = App::new(quiet());
        press(&mut app, Key::named(key::ENTER));
        press(&mut app, Key::named(key::HELP));
        assert!(app.help.is_some() && app.tick_interval().is_none());
        for _ in 0..4 {
            show(&mut app);
            press(&mut app, Key::typed('c'));
        }
        press(&mut app, Key::typed('m'));
        assert_eq!(app.shared.sound_label(), "Sound Off");
        press(&mut app, Key::named(key::ESC));
        assert!(app.help.is_none() && matches!(app.screen, Screen::Play(_)));
        show(&mut app);
    }

    #[test]
    fn the_guide_opens_at_first_and_from_the_keys_and_the_game_waits_behind_it() {
        let mut app = App::new(Shared::new(Store::at(None, ""), Sound::silent()));
        assert!(matches!(app.screen, Screen::Practice(_)));
        show(&mut app);
        press(&mut app, Key::named(key::ESC));
        assert!(matches!(app.screen, Screen::Menu(_)) && !app.shared.is_guide_new());
        press(&mut app, Key::named(key::ENTER));
        for key in [key::HELP, key::ENTER] {
            press(&mut app, Key::named(key));
            show(&mut app);
        }
        assert!(matches!(app.screen, Screen::Practice(_)) && app.help.is_none());
        press(&mut app, Key::named(key::ESC));
        assert!(matches!(app.screen, Screen::Play(_)) && app.tick_interval().is_none(), "the game is still paused");
        // The other player would wait.
        app.screen = Screen::Two(Box::new(crate::two::Two::new()));
        press(&mut app, Key::named(key::HELP));
        press(&mut app, Key::named(key::ENTER));
        assert!(matches!(app.screen, Screen::Two(_)) && app.help.is_some());
    }

    #[test]
    fn leaving_the_front_pauses_the_game() {
        let mut app = App::new(quiet());
        press(&mut app, Key::named(key::ENTER));
        app.focused(true);
        assert!(app.tick_interval().is_some());
        app.focused(false);
        assert!(app.tick_interval().is_none());
    }

    #[test]
    fn thousands_of_random_keys_break_nothing() {
        let named = [key::ENTER, key::ESC, key::SPACE, key::HELP, key::UP, key::DOWN, key::LEFT, key::RIGHT, key::TAB];
        let mut random = Random::new(11);
        let mut app = App::new(quiet());
        for step in 0..60_000 {
            let key = if random.chance(30) {
                Key::named(named[random.below(named.len() as u32) as usize])
            } else {
                Key::typed(b"fxzcwasdlkepmFXZCWASDLKEPM1q"[random.below(28) as usize] as char)
            };
            let key = Key {
                down: random.chance(60),
                repeat: random.chance(15),
                ctrl: random.chance(4),
                alt: random.chance(4),
                ..key
            };
            if press(&mut app, key) {
                app = App::new(quiet());
            }
            if let Some(interval) = app.tick_interval() {
                app.tick(interval * random.below(4));
            }
            if random.chance(1) {
                app.focused(random.chance(50));
            }
            if step % 50 == 0 {
                show(&mut app);
            }
        }
    }
}
