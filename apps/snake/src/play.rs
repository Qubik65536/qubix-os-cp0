//! A game as it goes on in time: when the next step comes, and what still moves on the screen after a step, such as
//! crumbs and the end. It draws nothing.

use std::collections::VecDeque;

use arcade::{Direction, Random};

use crate::choices::Choices;
use crate::field::Cell;
use crate::rules::{Bonus, End, Event, Food, Game};

/// The size of a tile in pixels.
pub const TILE: i32 = 12;
/// More time than this at once is dropped, so that nothing jumps after a delay.
const MAX_ELAPSED_MS: u32 = 100;
/// The snake waits before it goes, at the start, after a pause and in a new round. A turn ends the wait.
const WAIT_MS: u32 = 450;
/// Before a crash the snake stops for a moment, and a turn still saves it.
const LATE_MS: f32 = 80.0;
/// A direction held for so long makes the snake hurry.
const HOLD_MS: u32 = 260;
const HURRY: f32 = 0.5;
const SHORTEST_STEP_MS: f32 = 55.0;
/// The end goes along the snake, and then the result shows.
const CRASH_MS: u32 = 700;
const WIN_MS: u32 = 1500;
const CRUMB_MS: u32 = 420;
const MAX_CRUMBS: usize = 32;
pub const LABEL_MS: u32 = 650;
/// The part of a step after which the mouth is at the food.
const BITE_AT: f32 = 0.5;

/// What a crumb is from, which gives its colour.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Matter {
    Food,
    Bonus,
    Wall,
}

/// A pixel or two that flies away. Places are in pixels of the field.
#[derive(Clone, Copy, Debug)]
pub struct Crumb {
    pub x: f32,
    pub y: f32,
    dx: f32,
    dy: f32,
    pub left_ms: u32,
    pub matter: Matter,
}

/// What the mouth is about to reach. It is gone from the rules, but not yet from the screen.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Bite {
    Food(Food),
    Bonus(Bonus),
}

impl Bite {
    fn cell(&self) -> Cell {
        match self {
            Bite::Food(food) => food.cell,
            Bite::Bonus(bonus) => bonus.cell,
        }
    }
}

/// The points of a meal, which rise from its place.
#[derive(Clone, Copy, Debug)]
pub struct Label {
    pub cell: Cell,
    pub points: u32,
    pub age_ms: u32,
}

/// What happened while the time went on, for the sounds and the end.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct News {
    pub ate: bool,
    pub bonus_came: bool,
    pub took_bonus: bool,
    pub ended: Option<End>,
    pub new_round: bool,
}

pub struct Play {
    pub game: Game,
    choices: Choices,
    /// How much of the step has passed, from 0 to 1. The head slides that far into its tile.
    part: f32,
    wait_ms: u32,
    late_ms: f32,
    held_ms: u32,
    /// The time of everything that moves by itself.
    pub clock_ms: u32,
    /// How long the food and the bonus have been there.
    pub food_ms: u32,
    pub bonus_ms: u32,
    pub bite: Option<Bite>,
    /// The step of each meal that still goes down the snake.
    meals: VecDeque<u32>,
    pub crumbs: Vec<Crumb>,
    pub label: Option<Label>,
    end_ms: u32,
    random: Random,
}

/// The middle of a tile, in pixels of the field.
pub fn middle(cell: Cell) -> (i32, i32) {
    (cell.x * TILE + TILE / 2, cell.y * TILE + TILE / 2)
}

impl Play {
    pub fn new(choices: Choices, mut random: Random) -> Play {
        let seed = random.bits() as u64;
        Play {
            game: Game::new(choices.field, random),
            choices,
            part: 0.0,
            wait_ms: WAIT_MS,
            late_ms: 0.0,
            held_ms: 0,
            clock_ms: 0,
            food_ms: 0,
            bonus_ms: 0,
            bite: None,
            meals: VecDeque::with_capacity(16),
            crumbs: Vec::with_capacity(MAX_CRUMBS),
            label: None,
            end_ms: 0,
            random: Random::new(seed),
        }
    }

    /// How far the head is into its tile, in pixels.
    pub fn moved(&self) -> i32 {
        if self.game.end().is_some_and(|end| end != End::Full) {
            return TILE;
        }
        (self.part * TILE as f32) as i32
    }

    /// Where the meals are, in pixels behind the head, the last one nearest and at the end. A meal stays at its place while the snake moves on.
    pub fn meals(&self) -> impl DoubleEndedIterator<Item = i32> + '_ {
        let behind = self.moved() - TILE;
        self.meals.iter().map(move |step| (self.game.steps() - step) as i32 * TILE + behind)
    }

    /// How far the end has come, from 0 to 1.
    pub fn end_part(&self) -> f32 {
        let whole = if self.game.end() == Some(End::Full) { WIN_MS } else { CRASH_MS };
        (self.end_ms as f32 / whole as f32).min(1.0)
    }

    /// True once the game is over and nothing moves any more. After a full field the next round comes instead.
    pub fn is_still(&self) -> bool {
        self.end_part() >= 1.0
    }

    /// Asks for a turn. Who turns, or presses the way that the snake goes, is ready, so the wait is over.
    pub fn turn(&mut self, direction: Direction) {
        if self.game.turn(direction) || direction == self.game.next_heading() {
            self.wait_ms = 0;
        }
    }

    fn next_round(&mut self) {
        self.game.next_round();
        self.meals.clear();
        (self.part, self.late_ms) = (0.0, 0.0);
        (self.end_ms, self.food_ms, self.bonus_ms) = (0, 0, 0);
        self.rest();
    }

    /// Whether the mouth is open for what is in front of it.
    pub fn is_mouth_open(&self) -> bool {
        let is_near = self.game.end().is_none()
            && self.part > BITE_AT
            && self.game.ahead().is_ok_and(|next| {
                self.game.food().is_some_and(|food| food.cell == next)
                    || self.game.bonus().is_some_and(|bonus| bonus.cell == next)
            });
        self.bite.is_some() || is_near
    }

    /// Before the snake goes on after a pause, it waits a little.
    pub fn rest(&mut self) {
        self.wait_ms = WAIT_MS;
        self.held_ms = 0;
    }

    fn step_ms(&self) -> f32 {
        let usual = self.choices.speed.step_ms(self.game.eaten());
        if self.held_ms >= HOLD_MS {
            (usual * HURRY).max(SHORTEST_STEP_MS)
        } else {
            usual
        }
    }

    fn scatter(&mut self, (x, y): (i32, i32), matter: Matter, count: usize) {
        for _ in 0..count.min(MAX_CRUMBS - self.crumbs.len()) {
            let angle = self.random.range(0.0, std::f32::consts::TAU);
            let speed = self.random.range(18.0, 60.0);
            let left_ms = CRUMB_MS - self.random.below(CRUMB_MS / 3);
            let (dx, dy) = (angle.cos() * speed, angle.sin() * speed);
            self.crumbs.push(Crumb { x: x as f32, y: y as f32, dx, dy, left_ms, matter });
        }
    }

    /// The mouth closes: crumbs fly, and the points show.
    fn swallow(&mut self) {
        let Some(bite) = self.bite.take() else { return };
        let (matter, count, points) = match bite {
            Bite::Food(_) => (Matter::Food, 8, crate::rules::FOOD_POINTS),
            Bite::Bonus(bonus) => (Matter::Bonus, 16, bonus.points()),
        };
        self.scatter(middle(bite.cell()), matter, count);
        self.label = Some(Label { cell: bite.cell(), points, age_ms: 0 });
    }

    fn step(&mut self, news: &mut News) {
        self.swallow();
        let had_bonus = self.game.bonus().is_some();
        let nose = {
            let ((x, y), (dx, dy)) = (middle(self.game.head()), self.game.next_heading().step());
            (x + dx * TILE / 2, y + dy * TILE / 2)
        };
        match self.game.step() {
            Event::Moved => {}
            Event::Ate(food) => {
                self.bite = Some(Bite::Food(food));
                self.meals.push_back(self.game.steps());
                self.food_ms = 0;
                news.ate = true;
            }
            Event::TookBonus(bonus) => {
                self.bite = Some(Bite::Bonus(bonus));
                news.took_bonus = true;
            }
            Event::Ended(end) => {
                news.ended = Some(end);
                if end != End::Full {
                    self.scatter(nose, Matter::Wall, 14);
                }
            }
        }
        if self.game.bonus().is_some() && !had_bonus {
            self.bonus_ms = 0;
            news.bonus_came = true;
        }
        let (steps, length) = (self.game.steps(), self.game.body().len() as u32);
        self.meals.retain(|step| steps - step <= length);
    }

    fn animate(&mut self, ms: u32) {
        self.clock_ms = self.clock_ms.wrapping_add(ms);
        self.food_ms = self.food_ms.saturating_add(ms);
        self.bonus_ms = self.bonus_ms.saturating_add(ms);
        let seconds = ms as f32 / 1000.0;
        self.crumbs.retain_mut(|crumb| {
            crumb.x += crumb.dx * seconds;
            crumb.y += crumb.dy * seconds;
            crumb.left_ms = crumb.left_ms.saturating_sub(ms);
            crumb.left_ms > 0
        });
        if let Some(label) = &mut self.label {
            label.age_ms += ms;
        }
        self.label = self.label.filter(|label| label.age_ms < LABEL_MS);
    }

    /// Lets time pass, with the direction that is held. After the end only the pictures move.
    pub fn advance(&mut self, elapsed_ms: u32, held: Option<Direction>) -> News {
        let mut news = News::default();
        let elapsed = elapsed_ms.min(MAX_ELAPSED_MS);
        self.animate(elapsed);
        if self.game.end().is_some() {
            self.end_ms = self.end_ms.saturating_add(elapsed);
            if self.part < 1.0 {
                self.part = (self.part + elapsed as f32 / 150.0).min(1.0);
            } else {
                self.swallow();
            }
            if self.game.end() == Some(End::Full) && self.is_still() {
                self.next_round();
                news.new_round = true;
            }
            return news;
        }
        let waited = elapsed.min(self.wait_ms);
        self.wait_ms -= waited;
        let elapsed = elapsed - waited;
        let is_onward = held == Some(self.game.heading()) && !self.game.has_turns();
        self.held_ms = if is_onward { self.held_ms.saturating_add(elapsed) } else { 0 };
        self.part += elapsed as f32 / self.step_ms();
        while self.part >= 1.0 && news.ended.is_none() {
            if self.game.ahead().is_err() && self.late_ms < LATE_MS {
                self.late_ms += elapsed as f32;
                self.part = 1.0;
                break;
            }
            self.late_ms = 0.0;
            self.part -= 1.0;
            self.step(&mut news);
        }
        if self.part >= BITE_AT && news.ended.is_none() {
            self.swallow();
        }
        news
    }
}

#[cfg(test)]
pub mod tests {
    use super::{Bite, News, Play, CRASH_MS, HOLD_MS, LATE_MS, TILE, WAIT_MS, WIN_MS};
    use crate::choices::{Choices, Speed};
    use crate::field::{Cell, Edge, Field, Layout, COLUMNS, TILES};
    use crate::rules::tests::{check, put_bonus, put_food, round_trip};
    use crate::rules::{End, START};
    use arcade::{Direction, Random};

    const CHOICES: Choices = Choices { speed: Speed::Normal, field: Field { edge: Edge::Walls, layout: Layout::Open } };

    fn play() -> Play {
        let mut play = Play::new(CHOICES, Random::new(1));
        put_food(&mut play.game, Cell::new(0, 0));
        play
    }

    /// Lets time pass until something happens.
    fn until(play: &mut Play, is_done: impl Fn(&Play, News) -> bool) -> News {
        for _ in 0..100_000 {
            let news = play.advance(33, None);
            if is_done(play, news) {
                return news;
            }
        }
        panic!("nothing happened");
    }

    /// A game that fills the field, up to its last step.
    pub fn nearly_full() -> Play {
        let mut play = Play::new(CHOICES, Random::new(2));
        while play.game.body().len() < TILES - 1 {
            play.game.turn(round_trip(play.game.head()));
            play.game.step();
        }
        play
    }

    #[test]
    fn the_snake_waits_and_then_goes_at_its_speed() {
        let mut play = play();
        for _ in 0..WAIT_MS / 10 {
            play.advance(10, None);
        }
        assert_eq!((play.game.steps(), play.moved()), (0, 0));
        for _ in 0..1700 {
            play.advance(1, None);
        }
        assert!((9..=10).contains(&play.game.steps()), "{} steps of 170 ms", play.game.steps());
        assert!((0..TILE).contains(&play.moved()));
    }

    #[test]
    fn a_long_delay_moves_the_snake_by_one_step_at_most() {
        let mut play = play();
        play.advance(WAIT_MS, None);
        while play.wait_ms > 0 {
            play.advance(100, None);
        }
        let steps = play.game.steps();
        play.advance(60_000, None);
        assert!(play.game.steps() <= steps + 1);
    }

    #[test]
    fn holding_the_direction_hurries_after_a_moment() {
        let steps = |held| {
            let mut play = play();
            for _ in 0..(WAIT_MS + 1500) / 10 {
                play.advance(10, held);
            }
            assert_eq!(play.held_ms >= HOLD_MS, held == Some(Direction::Right));
            play.game.steps()
        };
        assert!(steps(Some(Direction::Right)) > steps(None) + 4);
        assert_eq!(steps(Some(Direction::Up)), steps(None));
    }

    #[test]
    fn a_late_turn_still_saves_the_snake() {
        for (is_saved, late) in [(true, LATE_MS as u32 / 20), (false, LATE_MS as u32 / 5)] {
            let mut play = play();
            until(&mut play, |play, _| play.game.head().x == COLUMNS - 1 && play.part > 0.99);
            for _ in 0..late {
                play.advance(10, None);
            }
            play.game.turn(Direction::Up);
            for _ in 0..30 {
                play.advance(10, None);
            }
            assert_eq!(play.game.end().is_none(), is_saved);
        }
    }

    #[test]
    fn a_meal_shows_its_points_and_goes_down_the_snake() {
        let mut play = play();
        put_food(&mut play.game, Cell::new(START.x + 2, START.y));
        until(&mut play, |play, _| play.is_mouth_open());
        let news = until(&mut play, |_, news| news.ate);
        assert_eq!(news, News { ate: true, ..News::default() });
        assert!(matches!(play.bite, Some(Bite::Food(_))) && play.label.is_none());
        until(&mut play, |play, _| play.bite.is_none());
        assert_eq!(play.label.map(|label| label.points), Some(10));
        assert_eq!(play.crumbs.len(), 8);
        let before = play.meals().next().unwrap();
        play.advance(100, None);
        assert!(play.meals().next().unwrap() > before);
        until(&mut play, |play, _| play.meals().next().is_none());
        assert!(play.crumbs.is_empty() && play.label.is_none());

        let next = Cell::new(play.game.head().x + 1, START.y);
        put_bonus(&mut play.game, next);
        let news = until(&mut play, |_, news| news.took_bonus);
        assert!(!news.ate);
        until(&mut play, |play, _| play.label.is_some());
        assert_eq!(play.label.unwrap().points, 60);
    }

    #[test]
    fn the_end_comes_to_rest() {
        let mut play = play();
        let news = until(&mut play, |_, news| news.ended.is_some());
        assert_eq!((news.ended, play.moved(), play.is_still()), (Some(End::Wall), TILE, false));
        for _ in 0..CRASH_MS / 10 {
            play.advance(10, None);
        }
        assert!(play.is_still() && play.crumbs.is_empty() && play.label.is_none());

        let mut full = nearly_full();
        full.game.turn(round_trip(full.game.head()));
        let mut news = News::default();
        while news.ended.is_none() {
            full.game.turn(round_trip(full.game.head()));
            news = full.advance(33, None);
        }
        assert_eq!(news.ended, Some(End::Full));
        let score = full.game.score();
        for _ in 0..WIN_MS / 10 - 1 {
            assert!(!full.advance(10, None).new_round);
        }
        assert!(full.bite.is_none() && full.moved() == TILE);
        assert!(full.crumbs.is_empty() && full.label.is_none());
        full.turn(Direction::Up);
        assert_eq!(full.advance(10, None), News { new_round: true, ..News::default() });
        assert_eq!((full.game.round(), full.game.score(), full.moved()), (2, score, 0));
        // It waits as at the start, and then it goes on.
        full.advance(100, None);
        assert_eq!((full.moved(), full.meals().count(), full.end_part()), (0, 0, 0.0));
        put_food(&mut full.game, Cell::new(0, 0));
        until(&mut full, |play, _| play.game.head() != START);
        assert!(!full.is_still() && full.game.end().is_none());
    }

    #[test]
    fn a_turn_ends_the_wait_and_two_quick_ones_both_count() {
        for (first, second) in [(Direction::Up, Direction::Left), (Direction::Right, Direction::Up)] {
            let mut play = play();
            play.turn(Direction::Left);
            assert_eq!(play.wait_ms, WAIT_MS, "straight back is no turn");
            play.turn(first);
            play.turn(second);
            // The first step comes after the time of one step, and no later.
            let step = play.step_ms() as u32 + 1;
            for _ in 0..step {
                play.advance(1, None);
            }
            assert_eq!(play.game.steps(), 1);
            for _ in 0..step {
                play.advance(1, None);
            }
            assert_eq!((play.game.steps(), play.game.heading()), (2, second));
        }
    }

    #[test]
    fn thousands_of_frames_with_random_turns_break_nothing() {
        let mut random = Random::new(9);
        for seed in 0..60 {
            let edge = [Edge::Walls, Edge::Wrap][seed as usize % 2];
            let field = Field { edge, layout: [Layout::Open, Layout::Pillars, Layout::Rooms][seed as usize % 3] };
            let mut play = Play::new(Choices { speed: Speed::Fast, field }, Random::new(seed));
            for _ in 0..1500 {
                let way = Direction::ALL[random.below(4) as usize];
                if random.chance(15) && play.game.field.beside(play.game.head(), way).is_some() {
                    play.game.turn(way);
                }
                play.advance(random.below(120), random.chance(30).then_some(way));
                check(&play.game);
                assert!((0..=TILE).contains(&play.moved()));
                assert!(play.crumbs.len() <= super::MAX_CRUMBS);
                if play.is_still() {
                    break;
                }
            }
        }
    }
}
