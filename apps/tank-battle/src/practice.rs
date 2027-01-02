//! The guide for the first time: lessons over a battle for practice. Nothing in it counts.

use arcade::guide::{self, Answer};
use arcade::{Button, Guide, Lesson, Random};
use qubix::{Canvas, Context, Key};

use crate::battle::{Mode, Order, Setup, What};
use crate::menu::Menu;
use crate::play::Play;
use crate::screen::{Next, Screen};
use crate::shared::Shared;
use crate::view::{Pace, View, FRAME};

const FIRE: usize = 2;
const FIGHT: usize = 3;
/// So many shells show that the player knows how to fire.
const SHOTS: u32 = 3;
const LESSONS: &[Lesson] = &[
    Lesson::read(&[
        "Tanks come in waves. Destroy them",
        "all before they reach your base, the",
        "house with the wall around it.",
    ]),
    Lesson::keys(
        &["F, X, Z and C drive up, down, left", "and right. So do W, S, A and D.", "The tank shoots where it points."],
        "Drive around: press F, Z, X and C.",
        &[Button::Up, Button::Left, Button::Down, Button::Right],
    ),
    Lesson::game(
        &[
            "Hold Space to fire. Enter, L and K",
            "fire too. Shells break bricks, but",
            "no steel. Tanks can't cross water.",
        ],
        "Fire three shells with Space.",
    ),
    Lesson::game(
        &[
            "Now a wave comes. Stand in one line",
            "with a tank and fire. Your shell also",
            "stops one that comes at you.",
        ],
        "Destroy a tank.",
    ),
    Lesson::read(&[
        "A tank that blinks leaves a pickup:",
        "a shield, better shells, a repair, a",
        "freeze or a bomb. Drive over it.",
    ]),
    Lesson::read(&[
        "Three hits, and the base falls. So",
        "stay near it, shoot first at what",
        "comes close, and leave its own wall",
        "of bricks alone.",
    ]),
    guide::LAST,
];

pub struct Practice {
    guide: Guide,
    view: View,
    pace: Pace,
    /// What the lesson has seen so far.
    shots: u32,
    has_destroyed: bool,
    /// The game that waits in its pause, if the guide was opened from there.
    waiting: Option<Box<Play>>,
}

/// The first map, with a wave as it comes at the start.
fn new_view() -> View {
    View::new(Setup { mode: Mode::Waves, map: 0, seed: Random::from_clock().bits() }, 0)
}

impl Practice {
    pub fn new(waiting: Option<Box<Play>>) -> Practice {
        Practice {
            guide: Guide::new(LESSONS),
            view: new_view(),
            pace: Pace::default(),
            shots: 0,
            has_destroyed: false,
            waiting,
        }
    }

    fn begin_lesson(&mut self) {
        self.view.release();
        (self.shots, self.has_destroyed) = (0, false);
    }

    fn close(&mut self, shared: &mut Shared) -> Next {
        shared.keep_guide();
        Next::Open(match self.waiting.take() {
            Some(play) => Screen::Play(play),
            None => Screen::Menu(Menu::new(0)),
        })
    }

    pub fn handle_key(&mut self, key: &Key, shared: &mut Shared) -> Next {
        if !key.down {
            self.view.handle_key(key);
            return Next::Stay;
        }
        if key.repeat || key.ctrl || key.alt {
            return Next::Stay;
        }
        if key.character().is_some_and(|letter| letter.eq_ignore_ascii_case(&'m')) {
            shared.toggle_sound();
            return Next::Stay;
        }
        match self.guide.press(key) {
            Answer::Stay => self.view.release(),
            Answer::Play => drop(self.view.handle_key(key)),
            Answer::Begin => self.begin_lesson(),
            Answer::Leave => return self.close(shared),
        }
        Next::Stay
    }

    pub fn tick_interval(&self) -> Option<u32> {
        self.guide.needs_ticks().then_some(FRAME)
    }

    fn step(&mut self, shared: &Shared) {
        if self.guide.lesson() < FIGHT {
            self.view.hold_wave();
        }
        let order = self.view.take_order();
        self.view.step([order, Order::default()], &shared.sound);
        for event in self.view.battle().events() {
            match event.what {
                What::Shot { owner: 0, .. } => self.shots += 1,
                What::Explosion { of_player: false } => self.has_destroyed = true,
                _ => {}
            }
        }
    }

    pub fn tick(&mut self, elapsed_ms: u32, shared: &Shared) -> Next {
        if self.guide.is_running() {
            for _ in 0..self.pace.steps(elapsed_ms) {
                self.step(shared);
            }
            if self.view.battle().outcome().is_some() {
                self.guide.fail();
                self.view = new_view();
                self.begin_lesson();
                return Next::Stay;
            }
        }
        let is_done = match self.guide.lesson() {
            FIRE => self.shots >= SHOTS,
            _ => self.has_destroyed,
        };
        if self.guide.pass(elapsed_ms, is_done) == Answer::Begin {
            self.begin_lesson();
        }
        Next::Stay
    }

    /// Another app comes to the front, or the list of the keys.
    pub fn rest(&mut self) {
        self.guide.stop();
        self.view.release();
    }

    pub fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        self.view.render(canvas, context, self.guide.is_running());
        self.guide.draw(canvas, context.theme());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::tests::simple_player;
    use crate::draw::palette::tests::themes;
    use crate::shared::tests::quiet;
    use arcade::Direction;
    use qubix::key;

    const DRIVE: [char; 4] = ['w', 'z', 's', 'c'];

    #[test]
    fn a_simple_player_gets_through_the_guide() {
        guide::check(LESSONS);
        let mut shared = quiet();
        let mut practice = Practice::new(None);
        let mut ticks = 0;
        loop {
            if !practice.guide.is_running() {
                let next = practice.handle_key(&Key::named(key::ENTER), &mut shared);
                practice.handle_key(&Key { down: false, ..Key::named(key::ENTER) }, &mut shared);
                if matches!(next, Next::Open(Screen::Menu(_))) {
                    break;
                }
            }
            let order = simple_player(practice.view.battle(), 0);
            let order = match practice.guide.lesson() {
                1 => Order { direction: Direction::ALL.get(ticks / 10 % 4).copied(), fire: false },
                FIRE => Order { direction: None, fire: true },
                _ => order,
            };
            let mut keys = vec![];
            if let Some(direction) = order.direction {
                let letter = match direction {
                    Direction::Up => DRIVE[0],
                    Direction::Left => DRIVE[1],
                    Direction::Down => DRIVE[2],
                    Direction::Right => DRIVE[3],
                };
                keys.push(Key::typed(letter));
            }
            if order.fire {
                keys.push(Key::named(key::SPACE));
            }
            for key in &keys {
                practice.handle_key(key, &mut shared);
            }
            practice.tick(FRAME, &shared);
            for key in &keys {
                practice.handle_key(&Key { down: false, ..*key }, &mut shared);
            }
            if practice.guide.lesson() < FIGHT {
                assert_eq!(practice.view.battle().tanks().iter().flatten().count(), 1, "the wave waits");
            }
            if ticks % 20 == 0 {
                let theme = &themes()[ticks / 20 % 2];
                practice.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme));
            }
            ticks += 1;
            assert!(ticks < 30_000, "the guide hangs in lesson {}", practice.guide.lesson());
        }
        assert!(!shared.is_guide_new() && shared.best(0) == 0);
    }
}
