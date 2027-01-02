//! What the tests of the games share: the two themes that come with the system, and a run through every page of a game.

use qubix::{key, text_width, Action, Canvas, Color, Hint, Key, Render, Theme};

use crate::guide::{self, Guide};
use crate::picture::{Picture, WIDTH};
use crate::random::Random;
use crate::shell::{Game, Page, Shell, END_WIDTH};
use crate::sound::Sound;
use crate::store::Store;

/// The colours of the two themes, as kit/assets/themes has them.
pub fn themes() -> [Theme; 2] {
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
    let blue =
        [0x56728B, 0xFFFFFF, 0xFF7E30, 0x081018, 0x182029, 0x56728B, 0x7490A9, 0xCFDAE2, 0x94A9BA, 0x2F4252, 0x647A8E];
    let orange =
        [0xFF7E30, 0x16181A, 0x8CB4D5, 0x101010, 0x181C21, 0x292C31, 0xFF7E30, 0xE6E8EA, 0xA6ABB0, 0x3A3F44, 0x70757A];
    [theme(blue, true), theme(orange, false)]
}

/// A game that keeps nothing and makes no sound, and whose guide was seen.
pub fn shell<G: Game>() -> Shell<G> {
    let mut store = Store::at(None, "");
    Guide::keep(&mut store);
    Shell::new(store, Sound::silent(), Random::new(1))
}

/// Presses a key and lets it go. True when the game quits.
pub fn tap<G: Game>(shell: &mut Shell<G>, key: Key) -> bool {
    let action = shell.handle_key(&key);
    shell.handle_key(&Key { down: false, ..key });
    action == Action::Quit
}

/// Draws the page in both themes.
pub fn render<G: Game>(shell: &mut Shell<G>) {
    for theme in &themes() {
        shell.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme));
    }
}

fn check_hints(hints: &[Hint]) {
    let width: i32 = hints.iter().map(|hint| text_width(hint.key) + text_width(hint.action) + 23).sum();
    assert!(width <= WIDTH, "the hints are {} pixels too wide", width - WIDTH);
    assert!(hints.last().is_some_and(|hint| (hint.key, hint.action) == ("P", "Pause")), "P for a pause comes last");
}

/// The texts of a game fit, and the keys that all games share are free.
fn check_texts<G: Game>(shell: &mut Shell<G>) {
    check_hints(shell.game.hints());
    assert!(shell.game.keys().len() <= 5);
    for (name, action) in shell.game.keys() {
        assert!(!["P", "M", "R", "Esc", "Tab"].contains(name), "{name} belongs to all games");
        assert!(text_width(name) <= 32 && 52 + text_width(action) <= WIDTH, "{action}");
    }
    assert!(!G::ENDS.is_empty());
    for end in G::ENDS {
        assert!(text_width(end) <= END_WIDTH, "{end} is {} pixels too wide", text_width(end) - END_WIDTH);
    }
    assert!(text_width(G::SCORE) <= 72);
    assert!(G::AIM.iter().all(|line| text_width(line) <= WIDTH - 16));
    for row in 0..G::CHOICES {
        for _ in 0..12 {
            let choice = shell.game.choice(row);
            assert!(text_width(choice.value) <= 80 && text_width(choice.about) <= WIDTH - 16, "{}", choice.about);
            tap(shell, Key::typed('c'));
            render(shell);
        }
        tap(shell, Key::typed('x'));
    }
    tap(shell, Key::typed('x'));
}

fn check_title<G: Game>(shell: &Shell<G>) {
    let mut text = String::new();
    shell.game.write_title(&mut text);
    assert!(!text.is_empty() && text.len() <= 22, "{text}");
    assert!(text_width(shell.game.message()) <= WIDTH - 16, "{}", shell.game.message());
    text.clear();
    shell.game.write_result(&mut text);
    assert!(!text.is_empty() && text.len() <= 24, "{text}");
    assert!(shell.game.end().is_none_or(|end| G::ENDS.contains(&end)), "{:?} is not in ENDS", shell.game.end());
}

/// The same seed and the same way to play, once with F, X, Z and C and once with W, A, S and D. Every picture is the same.
fn check_letters<G: Game>() {
    let run = |letters: [char; 4]| {
        let mut shell = shell::<G>();
        tap(&mut shell, Key::named(key::ENTER));
        let (mut random, mut pictures) = (Random::new(9), Vec::new());
        for step in 0..1500 {
            let letter = letters[random.below(4) as usize];
            let key = if random.chance(85) { Key::typed(letter) } else { Key::named(key::SPACE) };
            shell.handle_key(&Key { down: random.chance(55), ..key });
            shell.tick(32);
            if step % 50 == 0 && shell.page == Page::Play {
                let mut picture = Picture::new();
                shell.game.draw(&mut picture, &themes()[0]);
                pictures.push(picture.pixels().to_vec());
            }
        }
        (pictures, shell.game.score())
    };
    assert!(
        run(['f', 'x', 'z', 'c']) == run(['w', 's', 'a', 'd']),
        "W, A, S and D play another game than F, Z, X and C"
    );
}

/// Goes through the guide without doing anything, from card to card, and then with keys by chance.
fn check_guide<G: Game>() {
    guide::check(G::LESSONS);
    let mut shell = Shell::<G>::new(Store::at(None, ""), Sound::silent(), Random::new(1));
    for lesson in G::LESSONS {
        assert!(shell.has_guide());
        render(&mut shell);
        if !lesson.task.is_empty() {
            // The game runs, and stops again at Esc.
            tap(&mut shell, Key::named(key::ENTER));
            (0..30).for_each(|_| _ = shell.tick(32));
            render(&mut shell);
            tap(&mut shell, Key::named(key::ESC));
        }
        tap(&mut shell, Key::typed('c'));
    }
    // The last card stays until it is closed, and the menu is behind it.
    assert!(!tap(&mut shell, Key::named(key::ENTER)) && !shell.has_guide() && shell.page == Page::Menu);
    let mut shell = Shell::<G>::new(Store::at(None, ""), Sound::silent(), Random::new(1));
    let mut random = Random::new(3);
    for step in 0..6000 {
        if !shell.has_guide() {
            break;
        }
        let letter = Key::typed(b"fxzcwasdekl"[random.below(11) as usize] as char);
        let named = Key::named([key::ENTER, key::SPACE][random.below(2) as usize]);
        let key = if random.chance(70) { letter } else { named };
        shell.handle_key(&Key { down: random.chance(60), ..key });
        shell.tick(32);
        if step % 40 == 0 {
            render(&mut shell);
        }
    }
    assert!(shell.page == Page::Menu, "practice is no game that counts");
}

/// Goes through every page of a game, and then presses thousands of random keys.
pub fn exercise<G: Game>() {
    check_letters::<G>();
    check_guide::<G>();
    let mut shell = shell::<G>();
    check_texts(&mut shell);
    assert!(!tap(&mut shell, Key::named(key::ENTER)) && shell.page == Page::Play);
    let mut random = Random::new(4);
    let names = [key::ENTER, key::SPACE, key::HELP, key::ESC, key::UP, key::LEFT, key::RIGHT, key::TAB];
    let mut was_over = 0;
    for step in 0..30_000 {
        let typed = Key::typed(b"fxzcwasdFXZCklekleklemnpqrv1"[random.below(28) as usize] as char);
        let key = if random.chance(25) { Key::named(names[random.below(8) as usize]) } else { typed };
        // The keys that leave a game come seldom, or none would get far.
        let leaves = key.is(key::ESC) || key.is(key::HELP) || matches!(key.character(), Some('p' | 'r' | 'm'));
        let key = Key { down: random.chance(65), repeat: random.chance(5), ctrl: random.chance(2), ..key };
        if random.chance(30) && (!leaves || random.chance(8)) && shell.handle_key(&key) == Action::Quit {
            assert_eq!(shell.page, Page::Menu);
        }
        if random.below(1500) == 0 {
            shell.focused(random.chance(50));
        }
        if shell.page != Page::Play && random.chance(10) {
            tap(&mut shell, Key::named(key::ENTER));
        }
        was_over += (shell.page == Page::Over) as u32;
        if shell.tick_interval().is_some() {
            shell.tick(20 + random.below(60));
        }
        if shell.page != Page::Menu {
            check_title(&shell);
        }
        if step % 25 == 0 {
            render(&mut shell);
        }
    }
    // A game that is too long for that is played once more without a break, by the keys that don't leave it.
    shell.focused(true);
    for _ in 0..30_000 {
        if was_over > 0 {
            break;
        }
        if shell.has_guide() || shell.page != Page::Play {
            let goes_back = shell.has_guide() || shell.page == Page::Paused;
            tap(&mut shell, Key::named(if goes_back { key::ESC } else { key::ENTER }));
        } else {
            let key = Key::typed(b"fxzck"[random.below(5) as usize] as char);
            shell.handle_key(&Key { down: random.chance(40), ..key });
        }
        shell.tick(32);
        was_over += (shell.page == Page::Over) as u32;
    }
    assert!(was_over > 0, "no game came to its end");
    render(&mut shell);
}
