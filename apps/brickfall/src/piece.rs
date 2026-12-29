//! The seven pieces: their cells, how they turn, and where a turn may push them when something is in the way.

use arcade::Random;

/// How wide the well is, and how high with the two rows above it that nobody sees.
pub const COLUMNS: i32 = 10;
pub const ROWS: i32 = 20;
pub const HIDDEN: i32 = 2;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Kind {
    #[default]
    I,
    O,
    T,
    S,
    Z,
    J,
    L,
}

impl Kind {
    pub const ALL: [Kind; 7] = [Kind::I, Kind::O, Kind::T, Kind::S, Kind::Z, Kind::J, Kind::L];

    /// The side of the square in which it turns.
    pub fn side(self) -> i32 {
        match self {
            Kind::I => 4,
            Kind::O => 2,
            _ => 3,
        }
    }

    /// The cells as it appears, down being larger.
    fn cells(self) -> [(i32, i32); 4] {
        match self {
            Kind::I => [(0, 1), (1, 1), (2, 1), (3, 1)],
            Kind::O => [(0, 0), (1, 0), (0, 1), (1, 1)],
            Kind::T => [(1, 0), (0, 1), (1, 1), (2, 1)],
            Kind::S => [(1, 0), (2, 0), (0, 1), (1, 1)],
            Kind::Z => [(0, 0), (1, 0), (1, 1), (2, 1)],
            Kind::J => [(0, 0), (0, 1), (1, 1), (2, 1)],
            Kind::L => [(2, 0), (0, 1), (1, 1), (2, 1)],
        }
    }

    /// The offsets of each way that it can stand, up being larger. The way from one to another is their difference.
    fn offsets(self, turns: u8) -> [(i32, i32); 5] {
        match (self, turns) {
            (Kind::I, 0) => [(0, 0), (-1, 0), (2, 0), (-1, 0), (2, 0)],
            (Kind::I, 1) => [(-1, 0), (0, 0), (0, 0), (0, 1), (0, -2)],
            (Kind::I, 2) => [(-1, 1), (1, 1), (-2, 1), (1, 0), (-2, 0)],
            (Kind::I, _) => [(0, 1), (0, 1), (0, 1), (0, -1), (0, 2)],
            (Kind::O, _) | (_, 0 | 2) => [(0, 0); 5],
            (_, 1) => [(0, 0), (1, 0), (1, -1), (0, 2), (1, 2)],
            (_, _) => [(0, 0), (-1, 0), (-1, -1), (0, 2), (-1, 2)],
        }
    }
}

/// A piece in the well. `x` and `y` are the top left corner of the square in which it turns.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Piece {
    pub kind: Kind,
    pub turns: u8,
    pub x: i32,
    pub y: i32,
}

impl Piece {
    /// A new piece, above what can be seen.
    pub fn new(kind: Kind) -> Piece {
        Piece { kind, turns: 0, x: (COLUMNS - kind.side()) / 2, y: 0 }
    }

    pub fn cells(&self) -> [(i32, i32); 4] {
        let side = self.kind.side();
        self.kind.cells().map(|(mut x, mut y)| {
            for _ in 0..self.turns {
                (x, y) = (side - 1 - y, x);
            }
            (self.x + x, self.y + y)
        })
    }

    /// The row of its lowest cell.
    pub fn bottom(&self) -> i32 {
        self.cells().iter().fold(0, |lowest, (_, y)| lowest.max(*y))
    }

    pub fn moved(self, x: i32, y: i32) -> Piece {
        Piece { x: self.x + x, y: self.y + y, ..self }
    }

    /// The places that a turn tries, one after the other. The first one turns on the spot.
    pub fn turned(self, is_clockwise: bool) -> [Piece; 5] {
        let turns = (self.turns + if is_clockwise { 1 } else { 3 }) % 4;
        let (from, to) = (self.kind.offsets(self.turns), self.kind.offsets(turns));
        let way = |test: usize| (from[test].0 - to[test].0, from[test].1 - to[test].1);
        [0, 1, 2, 3, 4].map(|test| {
            let (x, y) = (way(test).0 - way(0).0, way(test).1 - way(0).1);
            Piece { turns, ..self.moved(x, -y) }
        })
    }
}

/// Gives the pieces: all seven in a random order, and then all seven again. So no piece stays away for long.
#[derive(Clone, Debug)]
pub struct Bag {
    random: Random,
    kinds: [Kind; 7],
    taken: usize,
}

impl Bag {
    pub fn new(seed: u64) -> Bag {
        Bag { random: Random::new(seed), kinds: Kind::ALL, taken: 7 }
    }

    pub fn take(&mut self) -> Kind {
        if self.taken == self.kinds.len() {
            for last in (1..self.kinds.len()).rev() {
                self.kinds.swap(last, self.random.below(last as u32 + 1) as usize);
            }
            self.taken = 0;
        }
        self.taken += 1;
        self.kinds[self.taken - 1]
    }
}

#[cfg(test)]
mod tests {
    use super::{Bag, Kind, Piece};

    #[test]
    fn every_bag_has_each_piece_once() {
        let mut bag = Bag::new(3);
        let mut firsts = [0; 7];
        for _ in 0..700 {
            let mut seen = [0; 7];
            for place in 0..7 {
                let kind = bag.take() as usize;
                seen[kind] += 1;
                firsts[kind] += (place == 0) as u32;
            }
            assert_eq!(seen, [1; 7]);
        }
        assert!(firsts.iter().all(|count| (60..140).contains(count)), "{firsts:?}");
        let order = |seed| {
            let mut bag = Bag::new(seed);
            [(); 14].map(|_| bag.take())
        };
        assert!(order(5) == order(5) && order(5) != order(6));
    }

    #[test]
    fn a_turn_there_and_back_ends_where_it_began() {
        for kind in Kind::ALL {
            let piece = Piece::new(kind).moved(0, 5);
            let mut turned = piece;
            for _ in 0..4 {
                turned = turned.turned(true)[0];
                assert_eq!(turned.turned(false)[0].turned(true)[0], turned);
            }
            assert_eq!(turned, piece);
            let mut cells = piece.cells();
            cells.sort();
            cells.windows(2).for_each(|pair| assert_ne!(pair[0], pair[1]));
        }
    }

    #[test]
    fn the_places_of_a_turn_are_the_ones_that_players_know() {
        let ways = |kind, turns, is_clockwise| {
            let piece = Piece { turns, ..Piece::new(kind) };
            piece.turned(is_clockwise).map(|place| (place.x - piece.x, piece.y - place.y))
        };
        assert_eq!(ways(Kind::T, 0, true), [(0, 0), (-1, 0), (-1, 1), (0, -2), (-1, -2)]);
        assert_eq!(ways(Kind::T, 0, false), [(0, 0), (1, 0), (1, 1), (0, -2), (1, -2)]);
        assert_eq!(ways(Kind::J, 3, true), [(0, 0), (-1, 0), (-1, -1), (0, 2), (-1, 2)]);
        assert_eq!(ways(Kind::I, 0, true), [(0, 0), (-2, 0), (1, 0), (-2, -1), (1, 2)]);
        assert_eq!(ways(Kind::I, 1, true), [(0, 0), (-1, 0), (2, 0), (-1, 2), (2, -1)]);
    }
}
