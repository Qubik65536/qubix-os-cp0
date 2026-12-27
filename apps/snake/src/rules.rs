//! The rules of the game, one step at a time: the snake, its turns, the food and the points. Nothing here knows
//! the time or the screen, so a test can play thousands of steps.

use std::collections::VecDeque;

use arcade::{Direction, Random};

use crate::field::{Cell, Field, TILES};

/// The snake at the start. Its head is on START, and it goes right.
pub const START: Cell = Cell::new(6, 5);
pub const START_LENGTH: usize = 4;
pub const FOOD_POINTS: u32 = 10;
/// How many looks the food has.
pub const FOOD_LOOKS: u32 = 3;
/// A bonus comes with every fifth food, and stays for so many steps. From one corner of the field to the other
/// it takes 35.
const BONUS_EVERY: u32 = 5;
pub const BONUS_STEPS: u32 = 45;
/// What a bonus is worth at least. Each step that is left adds a point.
const BONUS_POINTS: u32 = 15;
/// More rounds than this have no room in the title.
const MOST_ROUNDS: u32 = 999;
/// Turns that wait for their step. With two, a quick turn around fits into one step.
const MAX_TURNS: usize = 2;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Food {
    pub cell: Cell,
    pub look: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Bonus {
    pub cell: Cell,
    /// Steps until it goes.
    pub left: u32,
}

impl Bonus {
    pub fn points(&self) -> u32 {
        BONUS_POINTS + self.left
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum End {
    Wall,
    Itself,
    /// No tile is left: the round is won, and the next one can begin.
    Full,
}

/// What a step did.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Event {
    Moved,
    Ate(Food),
    TookBonus(Bonus),
    Ended(End),
}

pub struct Game {
    pub field: Field,
    /// The tiles of the snake, the head first.
    body: VecDeque<Cell>,
    covered: [bool; TILES],
    heading: Direction,
    turns: VecDeque<Direction>,
    /// The tile that the tail left with the last step. None when it stayed, as after a meal.
    vacated: Option<Cell>,
    food: Option<Food>,
    bonus: Option<Bonus>,
    /// Counts from 1. A full field ends a round.
    round: u32,
    /// In all rounds.
    eaten: u32,
    score: u32,
    steps: u32,
    end: Option<End>,
    random: Random,
}

impl Game {
    pub fn new(field: Field, random: Random) -> Game {
        let mut game = Game {
            field,
            body: VecDeque::with_capacity(TILES),
            covered: [false; TILES],
            heading: Direction::Right,
            turns: VecDeque::with_capacity(MAX_TURNS),
            vacated: None,
            food: None,
            bonus: None,
            round: 1,
            eaten: 0,
            score: 0,
            steps: 0,
            end: None,
            random,
        };
        game.begin_round();
        game
    }

    pub fn body(&self) -> &VecDeque<Cell> {
        &self.body
    }

    pub fn head(&self) -> Cell {
        self.body[0]
    }

    pub fn heading(&self) -> Direction {
        self.heading
    }

    /// Where the next step goes.
    pub fn next_heading(&self) -> Direction {
        self.turns.front().copied().unwrap_or(self.heading)
    }

    pub fn has_turns(&self) -> bool {
        !self.turns.is_empty()
    }

    pub fn vacated(&self) -> Option<Cell> {
        self.vacated
    }

    pub fn food(&self) -> Option<Food> {
        self.food
    }

    pub fn bonus(&self) -> Option<Bonus> {
        self.bonus
    }

    pub fn round(&self) -> u32 {
        self.round
    }

    pub fn eaten(&self) -> u32 {
        self.eaten
    }

    pub fn score(&self) -> u32 {
        self.score
    }

    pub fn steps(&self) -> u32 {
        self.steps
    }

    pub fn end(&self) -> Option<End> {
        self.end
    }

    /// A tile with nothing on it, each with the same chance.
    fn free_cell(&mut self) -> Option<Cell> {
        let (field, covered) = (self.field, self.covered);
        let taken = [self.food.map(|food| food.cell), self.bonus.map(|bonus| bonus.cell)];
        let is_free = |cell: &Cell| !covered[cell.index()] && !field.is_wall(*cell) && !taken.contains(&Some(*cell));
        let count = Cell::all().filter(is_free).count() as u32;
        let chosen = self.random.below(count) as usize;
        Cell::all().filter(is_free).nth(chosen)
    }

    fn place_food(&mut self) {
        let look = self.random.below(FOOD_LOOKS);
        self.food = self.free_cell().map(|cell| Food { cell, look });
    }

    /// Puts a small snake on the start of an empty field.
    fn begin_round(&mut self) {
        self.body.clear();
        self.covered = [false; TILES];
        for back in 0..START_LENGTH as i32 {
            let cell = Cell::new(START.x - back, START.y);
            self.body.push_back(cell);
            self.covered[cell.index()] = true;
        }
        self.heading = Direction::Right;
        self.turns.clear();
        (self.vacated, self.food, self.bonus, self.end) = (None, None, None, None);
        self.place_food();
    }

    /// Goes on after a full field: the snake is small again, and the score and the speed stay.
    pub fn next_round(&mut self) {
        self.round = (self.round + 1).min(MOST_ROUNDS);
        self.begin_round();
    }

    /// Asks for a turn. True when it counts: the same way again and straight back don't, seen from the turn that
    /// waits already.
    pub fn turn(&mut self, direction: Direction) -> bool {
        let last = self.turns.back().copied().unwrap_or(self.heading);
        let counts = direction != last && direction != last.opposite() && self.turns.len() < MAX_TURNS;
        if counts {
            self.turns.push_back(direction);
        }
        counts
    }

    /// Where the next step leads, or what ends the game there. The tail makes room in the same step, because there
    /// is never food on it.
    pub fn ahead(&self) -> Result<Cell, End> {
        let next = self.field.beside(self.head(), self.next_heading()).ok_or(End::Wall)?;
        let is_tail = self.body.back() == Some(&next);
        if self.covered[next.index()] && !is_tail {
            return Err(End::Itself);
        }
        Ok(next)
    }

    /// Moves the snake by one tile. After the end nothing moves any more.
    pub fn step(&mut self) -> Event {
        if let Some(end) = self.end {
            return Event::Ended(end);
        }
        let next = self.ahead();
        self.heading = self.next_heading();
        self.turns.pop_front();
        let next = match next {
            Ok(cell) => cell,
            Err(end) => {
                self.end = Some(end);
                return Event::Ended(end);
            }
        };
        self.steps = self.steps.saturating_add(1);
        let food = self.food.filter(|food| food.cell == next);
        let bonus = self.bonus.filter(|bonus| bonus.cell == next);
        self.vacated = if food.is_some() { None } else { self.body.pop_back() };
        if let Some(cell) = self.vacated {
            self.covered[cell.index()] = false;
        }
        self.body.push_front(next);
        self.covered[next.index()] = true;

        self.bonus = self.bonus.filter(|_| bonus.is_none()).and_then(|bonus| {
            let left = bonus.left - 1;
            (left > 0).then_some(Bonus { left, ..bonus })
        });
        if let Some(bonus) = bonus {
            self.score = self.score.saturating_add(bonus.points());
        }
        if food.is_some() {
            self.eaten = self.eaten.saturating_add(1);
            self.score = self.score.saturating_add(FOOD_POINTS);
            if self.body.len() == self.field.free_tiles() {
                self.food = None;
                self.end = Some(End::Full);
                return Event::Ended(End::Full);
            }
            self.food = None;
        }
        // A bonus may have the last free tile. Then the food waits until it is gone.
        if self.food.is_none() {
            self.place_food();
        }
        if food.is_some() && self.eaten.is_multiple_of(BONUS_EVERY) && self.bonus.is_none() {
            self.bonus = self.free_cell().map(|cell| Bonus { cell, left: BONUS_STEPS });
        }
        match (food, bonus) {
            (Some(food), _) => Event::Ate(food),
            (None, Some(bonus)) => Event::TookBonus(bonus),
            (None, None) => Event::Moved,
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::field::tests::all_fields;
    use crate::field::{Edge, Layout, COLUMNS, ROWS};

    const OPEN: Field = Field { edge: Edge::Walls, layout: Layout::Open };

    fn game(field: Field) -> Game {
        let mut game = Game::new(field, Random::new(1));
        // Out of the way.
        put_food(&mut game, Cell::new(0, 0));
        game
    }

    pub fn put_food(game: &mut Game, cell: Cell) {
        game.food = Some(Food { cell, look: 0 });
    }

    pub fn put_bonus(game: &mut Game, cell: Cell) {
        game.bonus = Some(Bonus { cell, left: BONUS_STEPS });
    }

    /// The way that visits every tile of the open field and ends where it began.
    pub fn round_trip(cell: Cell) -> Direction {
        let is_down = cell.x % 2 == 0;
        match cell.y {
            0 if cell.x > 0 => Direction::Left,
            y if is_down && y < ROWS - 1 => Direction::Down,
            1 if !is_down && cell.x < COLUMNS - 1 => Direction::Right,
            _ if is_down => Direction::Right,
            _ => Direction::Up,
        }
    }

    /// Every rule that holds after each step.
    pub fn check(game: &Game) {
        let body = game.body();
        if game.round() == 1 && game.eaten() < 1000 {
            assert_eq!(body.len(), START_LENGTH + game.eaten() as usize, "the length fits the food");
        }
        let mut seen = [false; TILES];
        for (index, cell) in body.iter().enumerate() {
            assert!(!std::mem::replace(&mut seen[cell.index()], true), "the snake overlaps at {cell:?}");
            assert!(!game.field.is_wall(*cell));
            if index > 0 {
                assert!(game.field.direction(*cell, body[index - 1]).is_some(), "the snake is torn at {cell:?}");
            }
        }
        assert_eq!(seen, game.covered);
        let (food, bonus) = (game.food().map(|food| food.cell), game.bonus().map(|bonus| bonus.cell));
        for cell in [food, bonus].into_iter().flatten() {
            assert!(!seen[cell.index()] && !game.field.is_wall(cell), "something lies on the snake or a wall");
        }
        assert!(food.is_none() || food != bonus);
        assert!(food.is_some() || game.end() == Some(End::Full) || bonus.is_some());
        assert!(game.bonus().is_none_or(|bonus| (1..=BONUS_STEPS).contains(&bonus.left)));
        assert!(game.vacated().is_none_or(|cell| game.field.direction(cell, *body.back().unwrap()).is_some()));
    }

    #[test]
    fn the_rules_hold_for_thousands_of_random_steps() {
        let mut steps = 0;
        let mut longest = 0;
        for field in all_fields() {
            for seed in 0..40 {
                let mut random = Random::new(seed);
                let mut game = Game::new(field, Random::new(seed + 1000));
                check(&game);
                for _ in 0..3000 {
                    // Towards the food where that is safe, or any other safe way, and now and then anywhere.
                    let food = game.food().map_or(START, |food| food.cell);
                    let mut ways = Direction::ALL;
                    ways.sort_by_key(|way| {
                        field.beside(game.head(), *way).map_or(1000, |next| {
                            if game.covered[next.index()] {
                                500
                            } else {
                                next.distance(food)
                            }
                        })
                    });
                    let way = if random.chance(1) { ways[random.below(4) as usize] } else { ways[0] };
                    game.turn(way);
                    let (score, eaten) = (game.score(), game.eaten());
                    let event = game.step();
                    check(&game);
                    steps += 1;
                    match event {
                        Event::Moved => assert_eq!((game.score(), game.eaten()), (score, eaten)),
                        Event::Ate(_) => assert_eq!((game.score(), game.eaten()), (score + FOOD_POINTS, eaten + 1)),
                        Event::TookBonus(bonus) => assert_eq!(game.score(), score + bonus.points()),
                        Event::Ended(end) => {
                            assert_eq!(game.end(), Some(end));
                            break;
                        }
                    }
                }
                longest = longest.max(game.body().len());
            }
        }
        assert!(steps > 20_000 && longest > 40, "{steps} steps, {longest} tiles");
    }

    #[test]
    fn two_quick_turns_both_count_one_after_the_other() {
        let mut game = game(OPEN);
        assert!(game.turn(Direction::Up) && game.turn(Direction::Left));
        assert!(!game.turn(Direction::Down), "two turns wait already");
        game.step();
        assert_eq!((game.head(), game.heading()), (Cell::new(START.x, START.y - 1), Direction::Up));
        game.step();
        assert_eq!((game.head(), game.heading()), (Cell::new(START.x - 1, START.y - 1), Direction::Left));
        game.step();
        assert_eq!(game.heading(), Direction::Left);
    }

    #[test]
    fn a_turn_straight_back_or_the_same_way_is_ignored() {
        let mut game = game(OPEN);
        assert!(!game.turn(Direction::Left) && !game.turn(Direction::Right));
        assert!(!game.has_turns());
        // What counts is the turn that waits, not the way of now.
        assert!(game.turn(Direction::Up));
        assert!(!game.turn(Direction::Down) && !game.turn(Direction::Up));
        assert!(game.turn(Direction::Right));
        game.step();
        game.step();
        assert_eq!((game.heading(), game.end()), (Direction::Right, None));
    }

    #[test]
    fn walls_end_the_game_and_wrap_goes_through() {
        let mut walls = game(OPEN);
        for _ in START.x..COLUMNS - 1 {
            assert_eq!(walls.step(), Event::Moved);
        }
        let body = walls.body().clone();
        assert_eq!(walls.step(), Event::Ended(End::Wall));
        assert_eq!((walls.body(), walls.end()), (&body, Some(End::Wall)));
        assert_eq!(walls.step(), Event::Ended(End::Wall));
        assert_eq!(walls.steps(), (COLUMNS - 1 - START.x) as u32);

        let mut wrap = game(Field { edge: Edge::Wrap, ..OPEN });
        for _ in 0..COLUMNS {
            assert_eq!(wrap.step(), Event::Moved);
            check(&wrap);
        }
        assert_eq!(wrap.head(), START);

        let mut rooms = game(Field { edge: Edge::Wrap, layout: Layout::Rooms });
        rooms.step();
        rooms.turn(Direction::Up);
        for _ in 0..5 {
            assert_eq!(rooms.step(), Event::Moved);
        }
        rooms.turn(Direction::Right);
        assert_eq!(rooms.step(), Event::Ended(End::Wall));
    }

    #[test]
    fn the_snake_may_follow_its_tail_but_not_bite_itself() {
        let mut game = game(OPEN);
        // Four tiles in a square: the head goes where the tail was.
        for way in [Direction::Up, Direction::Left, Direction::Down, Direction::Right].into_iter().cycle().take(40) {
            game.turn(way);
            assert_eq!(game.step(), Event::Moved);
            check(&game);
        }
        let below = Cell::new(game.head().x, game.head().y + 1);
        put_food(&mut game, below);
        game.turn(Direction::Down);
        assert!(matches!(game.step(), Event::Ate(_)));
        put_food(&mut game, Cell::new(0, 0));
        assert_eq!(game.vacated(), None);
        game.turn(Direction::Left);
        game.step();
        game.turn(Direction::Up);
        assert_eq!(game.step(), Event::Ended(End::Itself));
        check(&game);
    }

    #[test]
    fn a_bonus_comes_with_every_fifth_food_and_loses_a_point_each_step() {
        let mut game = Game::new(OPEN, Random::new(3));
        while game.eaten() < BONUS_EVERY {
            assert_eq!(game.bonus(), None);
            let next = game.field.beside(game.head(), round_trip(game.head())).unwrap();
            put_food(&mut game, next);
            game.turn(round_trip(game.head()));
            game.step();
        }
        put_bonus(&mut game, Cell::new(COLUMNS - 1, 0));
        put_food(&mut game, Cell::new(COLUMNS - 2, 0));
        for left in (1..BONUS_STEPS).rev() {
            game.turn(round_trip(game.head()));
            game.step();
            let bonus = game.bonus().unwrap();
            assert_eq!((bonus.left, bonus.points()), (left, 15 + left));
        }
        game.turn(round_trip(game.head()));
        game.step();
        assert_eq!(game.bonus(), None);

        let next = game.field.beside(game.head(), round_trip(game.head())).unwrap();
        put_bonus(&mut game, next);
        let (score, length) = (game.score(), game.body().len());
        game.turn(round_trip(game.head()));
        assert!(matches!(game.step(), Event::TookBonus(_)));
        // It gives points, but the snake doesn't grow.
        assert_eq!((game.score(), game.body().len(), game.bonus()), (score + 60, length, None));
    }

    #[test]
    fn after_a_full_field_the_snake_starts_small_and_the_score_goes_on() {
        let mut game = Game::new(OPEN, Random::new(5));
        let mut steps = 0;
        while game.end().is_none() {
            game.turn(round_trip(game.head()));
            game.step();
            check(&game);
            steps += 1;
            assert!(steps < TILES * TILES);
        }
        assert_eq!(game.end(), Some(End::Full));
        assert_eq!(game.body().len(), TILES);
        assert_eq!(game.eaten() as usize, TILES - START_LENGTH);
        assert!(game.score() > game.eaten() * FOOD_POINTS, "it took bonuses on the way");

        for round in 2..5 {
            let (score, eaten) = (game.score(), game.eaten());
            game.turn(Direction::Up);
            game.next_round();
            check(&game);
            assert_eq!((game.round(), game.score(), game.eaten(), game.end()), (round, score, eaten, None));
            assert_eq!((game.head(), game.heading(), game.body().len()), (START, Direction::Right, START_LENGTH));
            assert!(!game.has_turns() && game.field == OPEN);
            while game.end().is_none() {
                game.turn(round_trip(game.head()));
                game.step();
                check(&game);
            }
            assert_eq!(game.end(), Some(End::Full));
            assert_eq!(game.eaten() as usize, round as usize * (TILES - START_LENGTH));
            assert!(game.score() > score);
        }
    }

    #[test]
    fn counters_stop_at_their_highest_number() {
        let mut game = game(OPEN);
        (game.score, game.eaten, game.steps, game.round) = (u32::MAX - 3, u32::MAX, u32::MAX, MOST_ROUNDS);
        for ahead in 1..4 {
            put_food(&mut game, Cell::new(START.x + ahead, START.y));
            assert!(matches!(game.step(), Event::Ate(_)));
        }
        game.next_round();
        assert_eq!((game.score, game.eaten, game.steps, game.round), (u32::MAX, u32::MAX, u32::MAX, MOST_ROUNDS));
    }

    #[test]
    fn food_waits_while_a_bonus_has_the_last_tile() {
        let mut game = Game::new(OPEN, Random::new(5));
        while game.body().len() < TILES - 1 {
            game.turn(round_trip(game.head()));
            game.step();
        }
        let last = Cell::all().find(|cell| !game.covered[cell.index()]).unwrap();
        game.food = None;
        put_bonus(&mut game, last);
        while game.head() != last {
            check(&game);
            game.turn(round_trip(game.head()));
            game.step();
        }
        check(&game);
        assert!(game.food().is_some() && game.bonus().is_none() && game.end().is_none());
    }
}
