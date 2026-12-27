//! The field: 26 by 11 tiles, its walls, and which tile is beside which.

use arcade::Direction;

pub const COLUMNS: i32 = 26;
pub const ROWS: i32 = 11;
pub const TILES: usize = (COLUMNS * ROWS) as usize;

/// Blocks to go around, which leave wide lanes.
const PILLARS: [&str; ROWS as usize] = [
    "..........................",
    "..........................",
    "....##......##......##....",
    "....##......##......##....",
    "..........................",
    "..........................",
    "..........................",
    "....##......##......##....",
    "....##......##......##....",
    "..........................",
    "..........................",
];

/// Three rooms side by side, with a wide door between them.
const ROOMS: [&str; ROWS as usize] = [
    "........#........#........",
    "........#........#........",
    "........#........#........",
    "..........................",
    "..........................",
    "..........................",
    "..........................",
    "..........................",
    "........#........#........",
    "........#........#........",
    "........#........#........",
];

/// A tile, counted from the top left.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Cell {
    pub x: i32,
    pub y: i32,
}

impl Cell {
    pub const fn new(x: i32, y: i32) -> Cell {
        Cell { x, y }
    }

    pub fn index(self) -> usize {
        (self.y * COLUMNS + self.x) as usize
    }

    /// Every tile, row by row.
    pub fn all() -> impl Iterator<Item = Cell> {
        (0..COLUMNS * ROWS).map(|index| Cell::new(index % COLUMNS, index / COLUMNS))
    }

    /// The steps between two tiles, without a way through the edge.
    pub fn distance(self, other: Cell) -> i32 {
        (self.x - other.x).abs() + (self.y - other.y).abs()
    }
}

/// What happens at the edge of the field.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Edge {
    /// The snake must not hit it.
    Walls,
    /// The snake leaves on one side and comes back on the other.
    Wrap,
}

/// What stands in the field.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Layout {
    Open,
    Pillars,
    Rooms,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Field {
    pub edge: Edge,
    pub layout: Layout,
}

impl Field {
    pub fn is_wall(&self, cell: Cell) -> bool {
        let rows = match self.layout {
            Layout::Open => return false,
            Layout::Pillars => &PILLARS,
            Layout::Rooms => &ROOMS,
        };
        rows[cell.y as usize].as_bytes()[cell.x as usize] == b'#'
    }

    /// The tile one step further, wall or not. None behind an edge with walls.
    fn step(&self, cell: Cell, direction: Direction) -> Option<Cell> {
        let (dx, dy) = direction.step();
        let (x, y) = (cell.x + dx, cell.y + dy);
        match self.edge {
            Edge::Wrap => Some(Cell::new(x.rem_euclid(COLUMNS), y.rem_euclid(ROWS))),
            Edge::Walls => ((0..COLUMNS).contains(&x) && (0..ROWS).contains(&y)).then_some(Cell::new(x, y)),
        }
    }

    /// The tile that a snake reaches with one step. None when a wall is in the way.
    pub fn beside(&self, cell: Cell, direction: Direction) -> Option<Cell> {
        self.step(cell, direction).filter(|next| !self.is_wall(*next))
    }

    /// The way from a tile to the one beside it, through the edge too.
    pub fn direction(&self, from: Cell, to: Cell) -> Option<Direction> {
        Direction::ALL.into_iter().find(|direction| self.step(from, *direction) == Some(to))
    }

    /// The tiles that a snake can cover.
    pub fn free_tiles(&self) -> usize {
        Cell::all().filter(|cell| !self.is_wall(*cell)).count()
    }
}

#[cfg(test)]
pub mod tests {
    use super::{Cell, Edge, Field, Layout, COLUMNS, ROWS, TILES};
    use arcade::Direction;

    pub fn all_fields() -> Vec<Field> {
        let layouts = [Layout::Open, Layout::Pillars, Layout::Rooms];
        layouts.into_iter().flat_map(|layout| [Edge::Walls, Edge::Wrap].map(|edge| Field { edge, layout })).collect()
    }

    #[test]
    fn every_free_tile_can_be_reached_and_left_again() {
        for field in all_fields() {
            let mut seen = [false; TILES];
            let mut found = vec![Cell::new(6, 5)];
            seen[found[0].index()] = true;
            let mut next = 0;
            while next < found.len() {
                let ways: Vec<Cell> =
                    Direction::ALL.into_iter().filter_map(|way| field.beside(found[next], way)).collect();
                // With one way in and none out, the food there would be a trap.
                assert!(ways.len() >= 2, "{field:?} {:?}", found[next]);
                for cell in ways {
                    if !std::mem::replace(&mut seen[cell.index()], true) {
                        found.push(cell);
                    }
                }
                next += 1;
            }
            assert_eq!(found.len(), field.free_tiles(), "{field:?}");
        }
    }

    #[test]
    fn the_layouts_look_the_same_from_every_side() {
        for field in all_fields() {
            for cell in Cell::all() {
                let across = Cell::new(COLUMNS - 1 - cell.x, cell.y);
                let below = Cell::new(cell.x, ROWS - 1 - cell.y);
                assert_eq!(field.is_wall(cell), field.is_wall(across));
                assert_eq!(field.is_wall(cell), field.is_wall(below));
            }
        }
    }

    #[test]
    fn the_edge_stops_or_leads_to_the_other_side() {
        let (corner, far) = (Cell::new(0, 0), Cell::new(COLUMNS - 1, ROWS - 1));
        let walls = Field { edge: Edge::Walls, layout: Layout::Open };
        let wrap = Field { edge: Edge::Wrap, ..walls };
        assert_eq!(walls.beside(corner, Direction::Left), None);
        assert_eq!(walls.beside(far, Direction::Down), None);
        assert_eq!(wrap.beside(corner, Direction::Left), Some(Cell::new(COLUMNS - 1, 0)));
        assert_eq!(wrap.beside(far, Direction::Down), Some(Cell::new(COLUMNS - 1, 0)));
        assert_eq!(wrap.direction(corner, Cell::new(0, ROWS - 1)), Some(Direction::Up));
        assert_eq!(walls.direction(corner, far), None);
        for cell in Cell::all() {
            for direction in Direction::ALL {
                let next = wrap.beside(cell, direction).unwrap();
                assert_eq!(wrap.beside(next, direction.opposite()), Some(cell));
                assert_eq!(wrap.direction(cell, next), Some(direction));
            }
        }
    }
}
