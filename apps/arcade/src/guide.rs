//! The guide for the first time: a practice game with lessons. Each lesson is a card over the game, which stands still meanwhile.
//! Then the player tries it in the running game, and the next card comes as soon as it worked. It opens by itself the first time,
//! and Fn+H and the menu of a pause open it again. Nothing in it counts.

use qubix::{key, text_width, Canvas, Hint, Key, Rect, Theme};

use crate::held::Direction;
use crate::pad::Button;
use crate::picture::WIDTH;
use crate::store::Store;
use crate::ui::{text_in_middle, BODY};

/// Where the file of a game says that its guide was there.
const SEEN: &str = "guide-seen";
/// A card that has just come takes no key for so long. The key was still meant for the game.
const CALM_MS: u32 = 500;
/// The player sees for so long what a key did, before the next card comes.
const PRAISE_MS: u32 = 1100;
/// From then on the bar also says how to go on without having done it.
const LONG_MS: u32 = 20_000;

const MARGIN: i32 = 6;
const LINE: i32 = 14;
/// The widest line of a card, and the most of them.
const ROOM: i32 = WIDTH - 4 * MARGIN;
const MOST_LINES: usize = 5;

/// What ends a lesson.
#[derive(Clone, Copy, Debug)]
enum Goal {
    /// Enter, as there is nothing to do.
    Read,
    /// Each of these keys went down once.
    Keys(&'static [Button]),
    /// The game says so.
    Game,
}

/// One thing to learn.
#[derive(Clone, Copy, Debug)]
pub struct Lesson {
    /// The sentences on the card, line by line.
    pub text: &'static [&'static str],
    /// What to do, for the bar below the running game.
    pub task: &'static str,
    goal: Goal,
}

impl Lesson {
    /// A card that is only read.
    pub const fn read(text: &'static [&'static str]) -> Lesson {
        Lesson { text, task: "", goal: Goal::Read }
    }

    /// The player presses each of the keys once.
    pub const fn keys(text: &'static [&'static str], task: &'static str, keys: &'static [Button]) -> Lesson {
        Lesson { text, task, goal: Goal::Keys(keys) }
    }

    /// The game knows when it is done.
    pub const fn game(text: &'static [&'static str], task: &'static str) -> Lesson {
        Lesson { text, task, goal: Goal::Game }
    }
}

/// The last card of every guide, as these keys are the same in all games.
pub const LAST: Lesson = Lesson::read(&[
    "Esc pauses, and Esc goes on again.",
    "Only Quit to Menu ends a run.",
    "Fn+H has the keys and this guide.",
]);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum State {
    /// The card is open, for so many milliseconds.
    Card(u32),
    /// The game runs, for so many milliseconds, and the player tries it.
    Try(u32),
    /// It worked, and so many milliseconds are left until the next card.
    Praise(u32),
}

/// What the game has to do after a key.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Answer {
    Stay,
    /// The key is for the practice game.
    Play,
    /// Another lesson has begun.
    Begin,
    /// The guide is over.
    Leave,
}

#[derive(Clone, Debug)]
pub struct Guide {
    lessons: &'static [Lesson],
    at: usize,
    state: State,
    /// The keys of the lesson that went down, as bits.
    pressed: u32,
}

impl Guide {
    pub fn new(lessons: &'static [Lesson]) -> Guide {
        Guide { lessons, at: 0, state: State::Card(CALM_MS), pressed: 0 }
    }

    /// Whether the guide has to open by itself.
    pub fn is_new(store: &Store) -> bool {
        !store.switch(SEEN, false)
    }

    /// Also a guide that was skipped was seen. Someone who wants it opens it again.
    pub fn keep(store: &mut Store) {
        store.set_switch(SEEN, true);
    }

    /// The number of the lesson, from 0 on.
    pub fn lesson(&self) -> usize {
        self.at
    }

    /// Whether the practice game moves.
    pub fn is_running(&self) -> bool {
        !matches!(self.state, State::Card(_))
    }

    /// Whether time passes: also for a card that has just come, as its hints change.
    pub fn needs_ticks(&self) -> bool {
        !matches!(self.state, State::Card(ms) if ms >= CALM_MS)
    }

    fn open(&mut self, at: usize) -> Answer {
        if at >= self.lessons.len() {
            return Answer::Leave;
        }
        (self.at, self.state, self.pressed) = (at, State::Card(CALM_MS), 0);
        Answer::Begin
    }

    /// Takes a key that went down.
    pub fn press(&mut self, key: &Key) -> Answer {
        let lesson = &self.lessons[self.at];
        match self.state {
            State::Card(ms) if ms < CALM_MS => Answer::Stay,
            State::Card(_) => match (key.named, Direction::of(key)) {
                (key::ESC, _) => Answer::Leave,
                (key::ENTER | key::SPACE, _) => match lesson.goal {
                    Goal::Read => self.open(self.at + 1),
                    _ => {
                        self.state = State::Try(0);
                        Answer::Stay
                    }
                },
                (_, Some(Direction::Right)) if self.at + 1 < self.lessons.len() => self.open(self.at + 1),
                (_, Some(Direction::Left)) if self.at > 0 => self.open(self.at - 1),
                _ => Answer::Stay,
            },
            // The same as in a game: Esc and P stop it. On the card Esc leaves the guide.
            _ if key.is(key::ESC) || key.character().is_some_and(|letter| letter.eq_ignore_ascii_case(&'p')) => {
                self.stop();
                Answer::Stay
            }
            _ => {
                if let Goal::Keys(keys) = lesson.goal {
                    if let Some(index) = keys.iter().position(|button| button.is_of(key)) {
                        self.pressed |= 1 << index;
                    }
                }
                Answer::Play
            }
        }
    }

    /// Time passes. `is_done` says whether the game has seen what the lesson asks for.
    pub fn pass(&mut self, ms: u32, is_done: bool) -> Answer {
        let is_done = match self.lessons[self.at].goal {
            Goal::Keys(keys) => self.pressed.count_ones() as usize == keys.len(),
            _ => is_done,
        };
        self.state = match self.state {
            State::Card(shown) => State::Card((shown + ms).min(CALM_MS)),
            State::Try(_) if is_done => State::Praise(PRAISE_MS),
            State::Try(tried) => State::Try((tried + ms).min(LONG_MS)),
            State::Praise(left) if left > ms => State::Praise(left - ms),
            State::Praise(_) => {
                let answer = self.open(self.at + 1);
                if answer == Answer::Begin {
                    self.state = State::Card(0);
                }
                return answer;
            }
        };
        Answer::Stay
    }

    /// Opens the card of this lesson again, as when another app comes to the front.
    pub fn stop(&mut self) {
        if self.is_running() {
            self.state = State::Card(CALM_MS);
        }
    }

    /// The practice game came to its end. The card comes again, and the game starts anew.
    pub fn fail(&mut self) {
        if matches!(self.state, State::Try(_)) {
            (self.state, self.pressed) = (State::Card(0), 0);
        }
    }

    fn hints(&self) -> &'static [Hint<'static>] {
        const PAGE: Hint = Hint { key: "Z/C", action: "Page" };
        const LEAVE: Hint = Hint { key: "Esc", action: "Skip Guide" };
        const DONE: Hint = Hint { key: "Esc", action: "Close" };
        let is_last = self.at + 1 == self.lessons.len();
        match (self.lessons[self.at].goal, is_last) {
            (Goal::Read, true) => &[Hint { key: "Ent", action: "Done" }, PAGE, DONE],
            (Goal::Read, false) => &[Hint { key: "Ent", action: "Next" }, PAGE, LEAVE],
            _ => &[Hint { key: "Ent", action: "Try It" }, PAGE, LEAVE],
        }
    }

    /// Draws the card, and the bar below. The bar at the top is the game's.
    pub fn draw(&self, canvas: &mut Canvas, theme: &Theme) {
        let lesson = &self.lessons[self.at];
        let (bar, color) = match self.state {
            State::Card(_) => {
                let height = lesson.text.len() as i32 * LINE + 25;
                let area = Rect::new(MARGIN, BODY.y + BODY.h - height - 4, WIDTH - 2 * MARGIN, height);
                canvas.fill(Rect::new(area.x - 2, area.y - 2, area.w + 4, area.h + 4), theme.background);
                canvas.fill(area, theme.tile);
                canvas.stroke(area, 1, theme.highlight);
                canvas.text(area.x + MARGIN, area.y + 6, "How to Play", theme.highlight);
                let count = format!("{} of {}", self.at + 1, self.lessons.len());
                canvas.text_right(area.x + area.w - MARGIN, area.y + 6, &count, theme.text);
                for (index, line) in lesson.text.iter().enumerate() {
                    canvas.text(area.x + MARGIN, area.y + 22 + index as i32 * LINE, line, theme.name);
                }
                canvas.hint_bar(self.hints(), 0, 0);
                return;
            }
            State::Praise(_) => ("Well Done", theme.highlight),
            State::Try(ms) if ms >= LONG_MS => ("Esc and then C skip this step.", theme.text),
            State::Try(_) => (lesson.task, theme.name),
        };
        canvas.hint_bar(&[], 0, 0);
        text_in_middle(canvas, WIDTH / 2, BODY.y + BODY.h + 4, bar, color);
    }
}

/// The hint on the list of the keys, which opens the guide from there.
pub const OPEN_HINT: Hint = Hint { key: "Ent", action: "How to Play" };

/// Checks that the texts of a guide fit, for the tests of the games.
pub fn check(lessons: &[Lesson]) {
    assert!(lessons.len() >= 3, "a guide has an aim, something to try and an end");
    assert!(matches!(lessons[lessons.len() - 1].goal, Goal::Read), "the last card is only read");
    for lesson in lessons {
        assert!((1..=MOST_LINES).contains(&lesson.text.len()), "{:?}", lesson.text);
        for line in lesson.text {
            assert!(text_width(line) <= ROOM, "{line} is {} pixels too wide", text_width(line) - ROOM);
        }
        assert!(lesson.text.last().is_some_and(|line| line.ends_with(['.', '!'])), "{:?}", lesson.text);
        assert!(text_width(lesson.task) <= ROOM, "{}", lesson.task);
        assert_eq!(matches!(lesson.goal, Goal::Read), lesson.task.is_empty(), "{:?}", lesson.text);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LESSONS: &[Lesson] = &[
        Lesson::read(&["This is the aim."]),
        Lesson::keys(&["Steer."], "Steer to both sides.", &[Button::Left, Button::Right]),
        Lesson::game(&["Hit one."], "Hit one."),
        Lesson::read(&["That is all."]),
    ];

    fn enter() -> Key {
        Key::named(key::ENTER)
    }

    #[test]
    fn the_guide_goes_from_lesson_to_lesson_as_the_player_does_them() {
        check(LESSONS);
        let mut guide = Guide::new(LESSONS);
        assert!(!guide.is_running() && guide.press(&enter()) == Answer::Begin);
        assert_eq!((guide.lesson(), guide.press(&enter())), (1, Answer::Stay));
        assert!(guide.is_running());
        // Both groups of keys count, and one side alone isn't enough.
        assert_eq!(guide.press(&Key::typed('a')), Answer::Play);
        guide.pass(33, true);
        assert_eq!(guide.press(&Key::typed('z')), Answer::Play);
        guide.pass(PRAISE_MS, false);
        assert_eq!(guide.lesson(), 1);
        guide.press(&Key::typed('C'));
        guide.pass(33, false);
        assert_eq!(guide.pass(PRAISE_MS, false), Answer::Begin);
        assert_eq!(guide.lesson(), 2);
        // A key that was still meant for the game leaves the new card alone.
        assert_eq!(guide.press(&Key::named(key::SPACE)), Answer::Stay);
        assert!(!guide.is_running() && guide.needs_ticks());
        guide.pass(CALM_MS, false);
        assert!(!guide.needs_ticks());
        guide.press(&Key::named(key::SPACE));
        assert!(guide.is_running());
        guide.pass(33, true);
        assert_eq!(guide.pass(PRAISE_MS, false), Answer::Begin);
        guide.pass(CALM_MS, false);
        assert_eq!(guide.press(&enter()), Answer::Leave);
    }

    #[test]
    fn a_player_can_skip_a_step_go_back_or_leave() {
        let mut guide = Guide::new(LESSONS);
        for letter in ['c', 'd', 'c', 'c'] {
            guide.press(&Key::typed(letter));
        }
        assert_eq!(guide.lesson(), LESSONS.len() - 1);
        guide.press(&Key::typed('a'));
        assert_eq!(guide.lesson(), 2);
        // The first Esc stops the game, and the second one leaves.
        guide.press(&enter());
        assert_eq!((guide.press(&Key::named(key::ESC)), guide.is_running()), (Answer::Stay, false));
        assert_eq!(guide.press(&Key::named(key::ESC)), Answer::Leave);
    }

    #[test]
    fn a_practice_game_that_ends_brings_the_same_card_again() {
        let mut guide = Guide::new(LESSONS);
        guide.press(&enter());
        guide.press(&enter());
        guide.press(&Key::typed('z'));
        guide.fail();
        assert_eq!((guide.lesson(), guide.is_running(), guide.pressed), (1, false, 0));
    }

    #[test]
    fn the_file_remembers_that_it_was_there() {
        let mut store = Store::at(None, "");
        assert!(Guide::is_new(&store));
        Guide::keep(&mut store);
        assert!(!Guide::is_new(&store));
    }
}
