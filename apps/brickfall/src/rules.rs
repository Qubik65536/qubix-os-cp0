//! The well: how a piece falls, moves, turns, waits and locks, and what full lines are worth. It knows neither a screen nor a
//! key, and goes on in steps of a fixed length.

use arcade::{Bounded, Repeat, STEP_MS};

use crate::piece::{Bag, Kind, Piece, COLUMNS, HIDDEN, ROWS};

/// How many of the next pieces are shown.
pub const NEXT: usize = 3;
/// A held key moves the piece again after the first time, and then after each second one.
const SHIFT_WAIT: u32 = 176;
const SHIFT_EVERY: u32 = 40;
/// Soft drop: a row takes at most so long.
const SOFT_MS: f32 = 36.0;
/// A piece that lies on something locks after this time. A move or a turn starts it again, but only so many times.
const LOCK_MS: u32 = 500;
const FASTEST_LOCK_MS: u32 = 280;
const LOCK_MOVES: u32 = 15;
/// Full lines are seen for so long before they go.
pub const CLEAR_MS: u32 = 240;
const LINES_PER_LEVEL: u32 = 10;

/// What a press of a key asks for.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Order {
    #[default]
    Left,
    Right,
    TurnLeft,
    TurnRight,
    Drop,
    Hold,
}

/// What the keys that are down ask for.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Held {
    pub left: bool,
    pub right: bool,
    pub soft: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Event {
    #[default]
    Turned,
    Kept,
    Locked,
    /// So many lines at once, and how many pieces in a row cleared some before.
    Cleared(u32, u32),
    Level,
    Over,
}

pub struct Rules {
    /// For each cell the piece that it came from.
    pub cells: [[Option<Kind>; COLUMNS as usize]; ROWS as usize],
    /// None while full lines are shown.
    pub piece: Option<Piece>,
    pub next: [Kind; NEXT],
    pub kept: Option<Kind>,
    /// A piece can be exchanged once before it locks.
    pub can_keep: bool,
    pub score: u32,
    pub lines: u32,
    pub level: u32,
    /// How many pieces in a row have cleared a line.
    pub combo: u32,
    /// The time until the full lines go.
    pub clear_ms: u32,
    pub is_over: bool,
    pub events: Bounded<Event, 8>,
    first_level: u32,
    /// The piece is the one of a lesson.
    has_prepared: bool,
    bag: Bag,
    /// Keys pressed while there was no piece. The next one gets them.
    waiting: Bounded<Order, 4>,
    /// The part of a row that the piece has fallen already. It stays right when the speed changes in the middle of a row.
    fallen: f32,
    /// The lowest row that the piece has reached.
    lowest: i32,
    lock_ms: u32,
    lock_moves: u32,
    /// The direction pressed last, which counts while both keys are down.
    is_left_last: bool,
    shift: Repeat,
}

impl Rules {
    pub fn new(seed: u64, first_level: u32) -> Rules {
        let mut bag = Bag::new(seed);
        let first = bag.take();
        Rules {
            cells: Default::default(),
            piece: Some(Piece::new(first)),
            next: [(); NEXT].map(|_| bag.take()),
            kept: None,
            can_keep: true,
            score: 0,
            lines: 0,
            level: first_level,
            combo: 0,
            clear_ms: 0,
            is_over: false,
            events: Bounded::default(),
            first_level,
            has_prepared: false,
            bag,
            waiting: Bounded::default(),
            fallen: 0.0,
            lowest: 0,
            lock_ms: 0,
            lock_moves: 0,
            is_left_last: false,
            shift: Repeat::new(SHIFT_WAIT, SHIFT_EVERY),
        }
    }

    /// Puts a long piece over a well whose lowest rows are full except for a gap, for a lesson of the guide. Without rows the
    /// well is empty.
    pub fn prepare(&mut self, rows: i32, gap: std::ops::Range<i32>) {
        self.cells = Default::default();
        for y in ROWS - rows..ROWS {
            for x in (0..COLUMNS).filter(|x| !gap.contains(x)) {
                self.cells[y as usize][x as usize] = Some(Kind::ALL[(x / 2 + y) as usize % Kind::ALL.len()]);
            }
        }
        self.waiting.clear();
        (self.clear_ms, self.combo, self.can_keep, self.is_over) = (0, 0, true, false);
        self.appear(Kind::I);
        self.has_prepared = true;
    }

    /// Whether the piece of a lesson has landed or was kept.
    pub fn is_spent(&self) -> bool {
        !self.has_prepared
    }

    /// How long a row takes. It gets shorter with each level, up to level 22, where a piece is down at once.
    pub fn row_ms(level: u32) -> f32 {
        (800.0 * 0.84f32.powi(level.saturating_sub(1).min(40) as i32)).max(20.0)
    }

    /// How long a piece waits before it locks. Only from level 20 on it is shorter, so there is always something to come.
    fn wait_ms(&self) -> u32 {
        LOCK_MS.saturating_sub(self.level.saturating_sub(20) * 10).max(FASTEST_LOCK_MS)
    }

    fn is_free(&self, piece: &Piece) -> bool {
        piece.cells().iter().all(|(x, y)| {
            (0..COLUMNS).contains(x) && (0..ROWS).contains(y) && self.cells[*y as usize][*x as usize].is_none()
        })
    }

    /// Where the piece would land.
    pub fn landing(&self) -> Option<Piece> {
        let mut piece = self.piece?;
        while self.is_free(&piece.moved(0, 1)) {
            piece = piece.moved(0, 1);
        }
        Some(piece)
    }

    /// Whether every cell of a row is taken.
    pub fn is_full(&self, row: i32) -> bool {
        self.cells[row as usize].iter().all(Option::is_some)
    }

    fn add(&mut self, points: u32) {
        self.score = self.score.saturating_add(points);
    }

    /// Puts the piece somewhere else, if there is room. A piece that waits on the ground gets its time again.
    fn place(&mut self, piece: Piece) -> bool {
        if !self.is_free(&piece) {
            return false;
        }
        self.piece = Some(piece);
        if self.lock_moves < LOCK_MOVES {
            self.lock_moves += (self.lock_ms > 0) as u32;
            self.lock_ms = 0;
        }
        true
    }

    fn turn(&mut self, piece: Piece, is_clockwise: bool) {
        // The O looks the same after a turn.
        if piece.kind != Kind::O && piece.turned(is_clockwise).into_iter().any(|place| self.place(place)) {
            self.events.push(Event::Turned);
        }
    }

    fn appear(&mut self, kind: Kind) {
        let piece = Piece::new(kind);
        (self.fallen, self.lowest, self.lock_ms, self.lock_moves) = (0.0, 0, 0, 0);
        self.piece = Some(piece);
        self.has_prepared = false;
        if !self.is_free(&piece) {
            self.end();
        }
    }

    fn end(&mut self) {
        self.is_over = true;
        self.events.push(Event::Over);
    }

    fn appear_next(&mut self) {
        let kind = self.next[0];
        self.next.rotate_left(1);
        self.next[NEXT - 1] = self.bag.take();
        self.can_keep = true;
        self.appear(kind);
    }

    fn keep(&mut self, piece: Piece) {
        if !self.can_keep {
            return;
        }
        self.events.push(Event::Kept);
        match self.kept.replace(piece.kind) {
            Some(kind) => self.appear(kind),
            None => self.appear_next(),
        }
        self.can_keep = false;
    }

    fn lock(&mut self, piece: Piece) {
        for (x, y) in piece.cells() {
            self.cells[y as usize][x as usize] = Some(piece.kind);
        }
        self.piece = None;
        self.events.push(Event::Locked);
        let count = (0..ROWS).filter(|row| self.is_full(*row)).count() as u32;
        if count == 0 {
            self.combo = 0;
            if piece.cells().iter().all(|(_, y)| *y < HIDDEN) {
                return self.end();
            }
            return self.appear_next();
        }
        self.events.push(Event::Cleared(count, self.combo));
        let lines = [100, 300, 500, 800][count as usize - 1];
        self.add((lines + 50 * self.combo) * self.level);
        self.combo += 1;
        self.lines = self.lines.saturating_add(count);
        self.clear_ms = CLEAR_MS;
        let level = self.first_level + self.lines / LINES_PER_LEVEL;
        if level > self.level {
            self.level = level;
            self.events.push(Event::Level);
        }
    }

    fn remove_full_rows(&mut self) {
        let mut to = ROWS - 1;
        for from in (0..ROWS).rev() {
            if !self.is_full(from) {
                self.cells[to as usize] = self.cells[from as usize];
                to -= 1;
            }
        }
        for row in 0..=to {
            self.cells[row as usize] = Default::default();
        }
    }

    fn follow(&mut self, piece: Piece, order: Order) {
        match order {
            Order::Left => drop(self.place(piece.moved(-1, 0))),
            Order::Right => drop(self.place(piece.moved(1, 0))),
            Order::TurnLeft => self.turn(piece, false),
            Order::TurnRight => self.turn(piece, true),
            Order::Hold => self.keep(piece),
            Order::Drop => {
                let landed = self.landing().unwrap_or(piece);
                self.add(2 * (landed.y - piece.y) as u32);
                self.lock(landed);
            }
        }
    }

    /// Does what a key asks for at once, or as soon as there is a piece again.
    pub fn obey(&mut self, order: Order) {
        if self.is_over {
            return;
        }
        if matches!(order, Order::Left | Order::Right) {
            self.is_left_last = order == Order::Left;
            self.shift.restart();
        }
        match self.piece {
            Some(piece) => self.follow(piece, order),
            None => drop(self.waiting.push(order)),
        }
    }

    /// Gives the keys that waited to the pieces that are there now, one after the other. The rest waits on if lines go again.
    /// The time that a key was held meanwhile still counts, so it repeats as if there had been a piece.
    fn catch_up(&mut self) {
        while let Some(piece) = self.piece.filter(|_| !self.is_over) {
            let Some(order) = self.waiting.take_first() else { return };
            self.follow(piece, order);
        }
    }

    /// Forgets the keys that wait for the next piece.
    pub fn let_go(&mut self) {
        self.waiting.clear();
    }

    fn slide(&mut self, held: Held) {
        let direction = match (held.left, held.right) {
            (true, true) if self.is_left_last => -1,
            (true, true) => 1,
            (left, right) => right as i32 - left as i32,
        };
        // It also counts while no piece is there, so a held key moves the next one at once.
        for _ in 0..self.shift.step(direction != 0, STEP_MS) {
            if let Some(piece) = self.piece {
                self.place(piece.moved(direction, 0));
            }
        }
    }

    fn fall(&mut self, is_soft: bool) {
        let row_ms = Rules::row_ms(self.level);
        let row_ms = if is_soft { row_ms.min(SOFT_MS) } else { row_ms };
        self.fallen += STEP_MS as f32 / row_ms;
        while let (true, Some(piece)) = (self.fallen >= 1.0, self.piece) {
            self.fallen -= 1.0;
            let below = piece.moved(0, 1);
            if !self.is_free(&below) {
                self.fallen = 0.0;
                break;
            }
            self.piece = Some(below);
            // A turn can lift the piece. Falling back to where it was gives neither more time nor points once more.
            let bottom = below.bottom();
            if bottom > self.lowest {
                (self.lowest, self.lock_ms) = (bottom, 0);
                self.add(is_soft as u32);
            }
        }
        let Some(piece) = self.piece.filter(|piece| !self.is_free(&piece.moved(0, 1))) else { return };
        self.lock_ms += STEP_MS;
        if self.lock_ms >= self.wait_ms() {
            self.lock(piece);
        }
    }

    pub fn step(&mut self, held: Held) {
        if self.is_over {
            return;
        }
        self.slide(held);
        if self.clear_ms > 0 {
            self.clear_ms = self.clear_ms.saturating_sub(STEP_MS);
            if self.clear_ms == 0 {
                self.remove_full_rows();
                self.appear_next();
                self.catch_up();
            }
            return;
        }
        self.fall(held.soft);
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use arcade::Random;

    const NOTHING: Held = Held { left: false, right: false, soft: false };

    /// Fills rows from the bottom, but for one column.
    pub fn fill(rules: &mut Rules, rows: i32, gap: usize) {
        for row in ROWS - rows..ROWS {
            rules.cells[row as usize] = [Some(Kind::J); COLUMNS as usize];
            rules.cells[row as usize][gap] = None;
        }
    }

    fn with(kind: Kind) -> Rules {
        let mut rules = Rules::new(1, 1);
        rules.piece = Some(Piece::new(kind));
        rules
    }

    fn run(rules: &mut Rules, ms: u32, held: Held) {
        (0..ms / STEP_MS).for_each(|_| rules.step(held));
    }

    /// An upright I in a column.
    fn stand(rules: &mut Rules, column: i32) {
        let piece = Piece { turns: 1, ..Piece::new(Kind::I) };
        let away = column - piece.cells()[0].0;
        rules.piece = Some(piece.moved(away, 0));
    }

    fn finish_clear(rules: &mut Rules) {
        run(rules, CLEAR_MS + STEP_MS, NOTHING);
        assert!(rules.piece.is_some());
    }

    #[test]
    fn a_turn_at_the_wall_moves_away_from_it() {
        let mut rules = with(Kind::I);
        stand(&mut rules, 0);
        rules.obey(Order::TurnRight);
        let cells = rules.piece.unwrap().cells();
        assert!(cells.iter().all(|(x, y)| *x >= 0 && *y == cells[0].1), "{cells:?}");
        // A T in a slot as wide as itself can't turn sideways, so it climbs out.
        let mut rules = with(Kind::T);
        rules.piece = Some(Piece { turns: 1, x: 3, y: 16, kind: Kind::T });
        fill(&mut rules, 4, 4);
        rules.cells[17][5] = None;
        assert!(rules.is_free(&rules.piece.unwrap()));
        rules.obey(Order::TurnLeft);
        let piece = rules.piece.unwrap();
        assert!(rules.is_free(&piece));
    }

    #[test]
    fn a_turn_without_any_room_changes_nothing() {
        let mut rules = with(Kind::I);
        fill(&mut rules, 18, 4);
        stand(&mut rules, 4);
        rules.piece = rules.piece.map(|piece| piece.moved(0, 10));
        let before = rules.piece;
        rules.obey(Order::TurnLeft);
        rules.obey(Order::TurnRight);
        assert_eq!(rules.piece, before);
        assert!(rules.events.is_empty());
    }

    #[test]
    fn a_piece_waits_on_the_ground_and_moves_make_it_wait_longer_but_not_forever() {
        let mut rules = with(Kind::T);
        rules.piece = rules.landing();
        run(&mut rules, LOCK_MS - 2 * STEP_MS, NOTHING);
        assert!(rules.piece.unwrap().kind == Kind::T && rules.events.is_empty());
        rules.obey(Order::Left);
        run(&mut rules, LOCK_MS - 2 * STEP_MS, NOTHING);
        assert!(rules.events.is_empty(), "the move gave it more time");
        run(&mut rules, 3 * STEP_MS, NOTHING);
        assert_eq!(rules.events[0], Event::Locked);

        let mut rules = with(Kind::T);
        rules.piece = rules.landing();
        let mut steps = 0;
        while rules.events.is_empty() {
            rules.obey(if steps % 2 == 0 { Order::Left } else { Order::Right });
            run(&mut rules, 160, NOTHING);
            steps += 1;
            assert!(steps < 40, "it never locks");
        }
        assert!(steps > LOCK_MOVES);
    }

    #[test]
    fn a_turn_that_lifts_a_piece_does_not_keep_it_from_locking() {
        let soft = Held { soft: true, ..NOTHING };
        let mut rules = with(Kind::I);
        rules.piece = rules.landing();
        let mut cycles = 0;
        while !rules.events.contains(&Event::Locked) {
            for order in [Order::TurnRight, Order::TurnLeft, Order::Left] {
                rules.obey(order);
                run(&mut rules, 48, soft);
            }
            rules.events.retain(|event| *event != Event::Turned);
            cycles += 1;
            assert!(cycles < 60, "it never locks");
        }
        assert!(cycles * 3 > LOCK_MOVES && rules.score < 200, "{cycles} {}", rules.score);
    }

    #[test]
    fn a_piece_that_is_lifted_again_and_again_gives_no_points_for_the_same_rows() {
        let soft = Held { soft: true, ..NOTHING };
        let mut rules = with(Kind::I);
        // High above the ground, so it never locks.
        for _ in 0..200 {
            rules.obey(Order::TurnRight);
            rules.obey(Order::TurnLeft);
            let before = rules.piece;
            rules.step(soft);
            if rules.piece.unwrap().y > 8 {
                rules.piece = before.map(|piece| piece.moved(0, -4));
            }
        }
        assert!(!rules.events.contains(&Event::Locked) && rules.piece.is_some());
        assert!((1..=ROWS as u32).contains(&rules.score), "{}", rules.score);
    }

    #[test]
    fn a_faster_fall_begins_where_the_slow_one_was() {
        let mut rules = with(Kind::T);
        run(&mut rules, 768, NOTHING);
        assert_eq!(rules.piece.unwrap().y, 0);
        rules.step(Held { soft: true, ..NOTHING });
        assert_eq!((rules.piece.unwrap().y, rules.score), (1, 1));
        // The other way around nothing is lost either.
        run(&mut rules, 2 * STEP_MS, Held { soft: true, ..NOTHING });
        let before = rules.piece.unwrap().y;
        run(&mut rules, 800, NOTHING);
        assert_eq!(rules.piece.unwrap().y, before + 1);
    }

    #[test]
    fn a_piece_is_exchanged_once_until_the_next_one_locks() {
        let mut rules = with(Kind::S);
        let next = rules.next[0];
        rules.obey(Order::Hold);
        assert_eq!((rules.kept, rules.piece.unwrap().kind, rules.can_keep), (Some(Kind::S), next, false));
        let before = rules.piece;
        rules.obey(Order::Hold);
        assert_eq!((rules.kept, rules.piece), (Some(Kind::S), before), "the second one does nothing");
        rules.obey(Order::Drop);
        assert!(rules.can_keep);
        let falling = rules.piece.unwrap().kind;
        rules.obey(Order::TurnRight);
        rules.obey(Order::Hold);
        assert_eq!((rules.kept, rules.piece), (Some(falling), Some(Piece::new(Kind::S))), "it comes back upright");
    }

    #[test]
    fn lines_give_points_for_their_number_the_level_and_the_combo() {
        for (count, points) in [(1, 100), (2, 300), (3, 500), (4, 800)] {
            let mut rules = Rules::new(1, 3);
            fill(&mut rules, count, 9);
            stand(&mut rules, 9);
            let fallen = rules.landing().unwrap().y - rules.piece.unwrap().y;
            rules.obey(Order::Drop);
            assert_eq!(rules.score, points * 3 + 2 * fallen as u32);
            assert!(rules.events.contains(&Event::Cleared(count as u32, 0)));
            finish_clear(&mut rules);
            let left = rules.cells.iter().flatten().filter(|cell| cell.is_some()).count();
            assert_eq!((rules.lines, left), (count as u32, 4 - count as usize));
        }
        let mut rules = with(Kind::I);
        for combo in 0..3 {
            fill(&mut rules, 1, 9);
            stand(&mut rules, 9);
            rules.piece = rules.landing();
            let before = rules.score;
            rules.obey(Order::Drop);
            assert_eq!((rules.score - before, rules.combo), (100 + 50 * combo, combo + 1));
            finish_clear(&mut rules);
            rules.cells = Default::default();
        }
        rules.obey(Order::Drop);
        assert_eq!(rules.combo, 0);
    }

    #[test]
    fn what_lies_above_a_full_line_comes_down() {
        let mut rules = with(Kind::I);
        fill(&mut rules, 3, 9);
        rules.cells[ROWS as usize - 2][0] = None;
        rules.cells[ROWS as usize - 4][5] = Some(Kind::Z);
        stand(&mut rules, 9);
        rules.obey(Order::Drop);
        finish_clear(&mut rules);
        let bottom = &rules.cells[ROWS as usize - 1];
        assert!(bottom[0].is_none() && bottom[1..].iter().all(Option::is_some));
        assert_eq!(rules.cells[ROWS as usize - 2][5], Some(Kind::Z));
    }

    #[test]
    fn a_held_key_waits_and_then_runs_to_the_wall() {
        let mut rules = with(Kind::O);
        let left = Held { left: true, ..NOTHING };
        rules.obey(Order::Left);
        run(&mut rules, SHIFT_WAIT - STEP_MS, left);
        assert_eq!(rules.piece.unwrap().x, 3);
        run(&mut rules, SHIFT_EVERY * 3, left);
        assert_eq!(rules.piece.unwrap().x, 0);
        // Both keys are down, and the later one counts.
        rules.obey(Order::Right);
        run(&mut rules, 320, Held { left: true, right: true, soft: false });
        assert!(rules.piece.unwrap().x > 2);
    }

    #[test]
    fn keys_pressed_while_lines_go_count_for_the_next_piece() {
        let mut rules = with(Kind::I);
        fill(&mut rules, 1, 9);
        stand(&mut rules, 9);
        rules.next[0] = Kind::T;
        rules.obey(Order::Drop);
        assert!(rules.piece.is_none());
        rules.obey(Order::TurnRight);
        rules.obey(Order::Left);
        finish_clear(&mut rules);
        let piece = rules.piece.unwrap();
        assert_eq!((piece.kind, piece.turns, piece.x), (Kind::T, 1, 2));
    }

    #[test]
    fn a_key_held_while_lines_go_repeats_as_soon_as_its_time_is_over() {
        let mut rules = with(Kind::I);
        fill(&mut rules, 1, 9);
        stand(&mut rules, 9);
        rules.next[0] = Kind::O;
        rules.obey(Order::Drop);
        // It goes down with the first step of the clear, which is longer than the wait of a held key.
        let left = Held { left: true, ..NOTHING };
        rules.obey(Order::Left);
        run(&mut rules, CLEAR_MS, left);
        let x = rules.piece.unwrap().x;
        run(&mut rules, SHIFT_EVERY + STEP_MS, left);
        assert!(rules.piece.unwrap().x < x, "it waits again");
    }

    #[test]
    fn keys_that_wait_can_be_forgotten() {
        let mut rules = with(Kind::I);
        fill(&mut rules, 1, 9);
        stand(&mut rules, 9);
        rules.obey(Order::Drop);
        rules.obey(Order::Drop);
        let score = rules.score;
        rules.let_go();
        finish_clear(&mut rules);
        assert_eq!((rules.score, rules.piece.unwrap().y), (score, 0));
    }

    #[test]
    fn hold_pressed_while_lines_go_follows_the_same_rule() {
        let clearing = || {
            let mut rules = with(Kind::I);
            fill(&mut rules, 1, 9);
            stand(&mut rules, 9);
            rules.next = [Kind::T, Kind::S, Kind::Z];
            rules.obey(Order::Drop);
            assert!(rules.piece.is_none());
            rules
        };
        let mut rules = clearing();
        rules.obey(Order::Hold);
        rules.obey(Order::Hold);
        finish_clear(&mut rules);
        assert_eq!((rules.kept, rules.piece.unwrap().kind, rules.can_keep), (Some(Kind::T), Kind::S, false));
        let mut rules = clearing();
        rules.obey(Order::Hold);
        rules.obey(Order::Drop);
        finish_clear(&mut rules);
        assert_eq!((rules.kept, rules.piece.unwrap().kind, rules.can_keep), (Some(Kind::T), Kind::Z, true));
    }

    #[test]
    fn it_gets_faster_without_a_jump_and_never_too_fast_to_move() {
        for level in 1..100 {
            let (now, next) = (Rules::row_ms(level), Rules::row_ms(level + 1));
            assert!(next <= now && next >= now * 0.8 && next >= 20.0);
            let rules = Rules::new(1, level);
            assert!((FASTEST_LOCK_MS..=LOCK_MS).contains(&rules.wait_ms()));
        }
        let mut rules = Rules::new(1, 1);
        rules.lines = 9;
        fill(&mut rules, 1, 9);
        stand(&mut rules, 9);
        rules.obey(Order::Drop);
        assert!(rules.level == 2 && rules.events.contains(&Event::Level));
    }

    #[test]
    fn the_game_ends_when_no_new_piece_has_room_and_then_nothing_moves() {
        let mut rules = Rules::new(2, 1);
        for _ in 0..200 {
            rules.obey(Order::Drop);
            rules.step(NOTHING);
        }
        assert!(rules.is_over);
        let score = rules.score;
        rules.obey(Order::Drop);
        run(&mut rules, 2000, NOTHING);
        assert_eq!(rules.score, score);
    }

    #[test]
    fn a_new_game_has_nothing_of_the_last_one() {
        let mut rules = Rules::new(2, 5);
        for order in [Order::Hold, Order::Drop, Order::Left, Order::Drop] {
            rules.obey(order);
        }
        rules = Rules::new(2, 5);
        assert!(rules.cells.iter().flatten().all(Option::is_none) && rules.kept.is_none() && rules.can_keep);
        assert_eq!((rules.score, rules.lines, rules.level, rules.combo, rules.is_over), (0, 0, 5, 0, false));
    }

    #[test]
    fn random_keys_never_put_a_piece_into_another_one() {
        let mut random = Random::new(9);
        for seed in 0..40 {
            let mut rules = Rules::new(seed, 1 + seed as u32 % 25);
            for _ in 0..4000 {
                const ORDERS: [Order; 6] =
                    [Order::Left, Order::Right, Order::TurnLeft, Order::TurnRight, Order::Hold, Order::Drop];
                if random.chance(15) {
                    rules.obey(ORDERS[random.below(6) as usize]);
                }
                rules.step(Held { left: random.chance(30), right: random.chance(30), soft: random.chance(20) });
                assert!(rules.is_over || rules.piece.is_none_or(|piece| rules.is_free(&piece)));
                rules.events.clear();
            }
            assert!(rules.is_over);
        }
    }
}
