//! The field: cells of 8 x 8 pixels, of which bricks break in quarters. Places are whole numbers, 16 to a pixel.

use arcade::Direction;

use super::checksum::Checksum;
use super::maps::{Symmetry, MAPS};

/// Parts of a pixel. Places and speeds count in them.
pub const PIXEL: i32 = 16;
/// The side of a cell, and of a quarter of one.
pub const CELL: i32 = 8 * PIXEL;
pub const QUARTER: i32 = CELL / 2;
/// The side of a tank.
pub const TANK: i32 = 2 * CELL;
pub const COLUMNS: usize = 34;
pub const ROWS: usize = 16;
pub const WIDTH: i32 = COLUMNS as i32 * CELL;
pub const HEIGHT: i32 = ROWS as i32 * CELL;

/// A tank covers two by two cells, so it has one place less than there are cells.
pub const PLACES_ACROSS: usize = COLUMNS - 1;
pub const PLACES_DOWN: usize = ROWS - 1;
/// The way of a tank from each place, counted in cells.
pub type Distances = [[u16; PLACES_ACROSS]; PLACES_DOWN];
/// The distance of a place that no way leads from.
pub const NO_WAY: u16 = u16::MAX;
/// What it costs to shoot a way through a cell of bricks, compared with a free one.
const BRICK_COST: u16 = 4;

/// The base, and the wall of bricks around it.
pub const BASE: (usize, usize) = (0, 7);
const WALL_COLUMNS: std::ops::Range<usize> = 0..3;
const WALL_ROWS: std::ops::Range<usize> = 6..10;

/// All quarters of a cell of bricks.
pub const WHOLE: u8 = 0b1111;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cell {
    Floor,
    /// The quarters that still stand: 1 and 2 at the top, 4 and 8 below them.
    Brick(u8),
    Steel,
    Water,
    Bush,
    Ice,
    Base,
}

/// What a shell broke.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Damage {
    pub brick: bool,
    pub steel: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Field {
    cells: [[Cell; COLUMNS]; ROWS],
}

impl Cell {
    fn from_mark(mark: u8) -> Cell {
        match mark {
            b'#' => Cell::Brick(WHOLE),
            b'@' => Cell::Steel,
            b'~' => Cell::Water,
            b'%' => Cell::Bush,
            b'-' => Cell::Ice,
            _ => Cell::Floor,
        }
    }

    fn to_bits(self) -> u32 {
        match self {
            Cell::Floor => 0,
            Cell::Brick(quarters) => 16 + quarters as u32,
            Cell::Steel => 1,
            Cell::Water => 2,
            Cell::Bush => 3,
            Cell::Ice => 4,
            Cell::Base => 5,
        }
    }

    /// The cost of a tank's way over it, or none when only a strong shell or nothing opens it.
    fn cost(self) -> Option<u16> {
        match self {
            Cell::Floor | Cell::Bush | Cell::Ice | Cell::Base | Cell::Brick(0) => Some(1),
            Cell::Brick(_) => Some(BRICK_COST),
            Cell::Steel | Cell::Water => None,
        }
    }
}

impl Field {
    /// A map by its number, and with a base on the left. A number that is too large starts over.
    pub fn new(map: u8, has_base: bool) -> Field {
        let map = &MAPS[map as usize % MAPS.len()];
        let half = COLUMNS / 2;
        let mut field = Field { cells: [[Cell::Floor; COLUMNS]; ROWS] };
        for (row, cells) in field.cells.iter_mut().enumerate() {
            for (column, cell) in cells.iter_mut().enumerate() {
                let (from_column, from_row) = match map.symmetry {
                    _ if column < half => (column, row),
                    Symmetry::Mirror => (COLUMNS - 1 - column, row),
                    Symmetry::Turn => (COLUMNS - 1 - column, ROWS - 1 - row),
                };
                *cell = Cell::from_mark(map.rows[from_row].as_bytes()[from_column]);
            }
        }
        if has_base {
            for row in WALL_ROWS {
                for column in WALL_COLUMNS {
                    let is_base = column < BASE.0 + 2 && (BASE.1..BASE.1 + 2).contains(&row);
                    field.cells[row][column] = if is_base { Cell::Base } else { Cell::Brick(WHOLE) };
                }
            }
        }
        field
    }

    pub fn rows(&self) -> &[[Cell; COLUMNS]; ROWS] {
        &self.cells
    }

    #[cfg(test)]
    pub fn cells_mut(&mut self) -> &mut [[Cell; COLUMNS]; ROWS] {
        &mut self.cells
    }

    /// The cell that a quarter belongs to, and the bit of the quarter. None outside.
    fn quarter(&self, across: i32, down: i32) -> Option<(usize, usize, u8)> {
        let inside = (0..2 * COLUMNS as i32).contains(&across) && (0..2 * ROWS as i32).contains(&down);
        inside.then(|| (across as usize / 2, down as usize / 2, 1 << (across % 2 + down % 2 * 2)))
    }

    /// Whether a tank can't stand on a quarter.
    fn stops_tank(&self, across: i32, down: i32) -> bool {
        let Some((column, row, bit)) = self.quarter(across, down) else { return true };
        match self.cells[row][column] {
            Cell::Brick(quarters) => quarters & bit != 0,
            Cell::Steel | Cell::Water | Cell::Base => true,
            Cell::Floor | Cell::Bush | Cell::Ice => false,
        }
    }

    /// What stops a shell at a place, or none. Outside is steel.
    pub fn stops_shell(&self, x: i32, y: i32) -> Option<Cell> {
        let Some((column, row, bit)) = self.quarter(x.div_euclid(QUARTER), y.div_euclid(QUARTER)) else {
            return Some(Cell::Steel);
        };
        match self.cells[row][column] {
            Cell::Brick(quarters) if quarters & bit == 0 => None,
            Cell::Floor | Cell::Bush | Cell::Ice | Cell::Water => None,
            cell => Some(cell),
        }
    }

    /// Whether a tank with its top left corner at a place stands on free ground.
    pub fn fits(&self, x: i32, y: i32) -> bool {
        let (left, right) = (x.div_euclid(QUARTER), (x + TANK - 1).div_euclid(QUARTER));
        let (top, bottom) = (y.div_euclid(QUARTER), (y + TANK - 1).div_euclid(QUARTER));
        (top..=bottom).all(|down| (left..=right).all(|across| !self.stops_tank(across, down)))
    }

    /// The four cells under a tank, by the nearest place on the grid.
    fn under(&self, x: i32, y: i32) -> [Cell; 4] {
        let column = ((x + CELL / 2) / CELL).clamp(0, PLACES_ACROSS as i32 - 1) as usize;
        let row = ((y + CELL / 2) / CELL).clamp(0, PLACES_DOWN as i32 - 1) as usize;
        [(0, 0), (1, 0), (0, 1), (1, 1)].map(|(right, below)| self.cells[row + below][column + right])
    }

    pub fn is_hidden(&self, x: i32, y: i32) -> bool {
        self.under(x, y).iter().all(|cell| *cell == Cell::Bush)
    }

    pub fn is_ice(&self, x: i32, y: i32) -> bool {
        self.under(x, y).iter().filter(|cell| **cell == Cell::Ice).count() >= 2
    }

    /// Breaks a slab as wide as a tank where a shell hits. A strong shell breaks twice as deep, and steel too.
    pub fn blast(&mut self, x: i32, y: i32, direction: Direction, is_strong: bool) -> Damage {
        let (ahead_x, ahead_y) = direction.step();
        let across = x.div_euclid(QUARTER);
        let down = y.div_euclid(QUARTER);
        // The slab has two quarters on each side of the line that the shell flies along.
        let line = if ahead_x == 0 { x } else { y };
        let first = (line + QUARTER / 2).div_euclid(QUARTER) - 2;
        let mut damage = Damage::default();
        for depth in 0..if is_strong { 2 } else { 1 } {
            for side in first..first + 4 {
                let place =
                    if ahead_x == 0 { (side, down + ahead_y * depth) } else { (across + ahead_x * depth, side) };
                let Some((column, row, bit)) = self.quarter(place.0, place.1) else { continue };
                match self.cells[row][column] {
                    Cell::Brick(quarters) if quarters & bit != 0 => {
                        self.cells[row][column] = Cell::Brick(quarters & !bit);
                        damage.brick = true;
                    }
                    Cell::Steel if is_strong => {
                        self.cells[row][column] = Cell::Floor;
                        damage.steel = true;
                    }
                    _ => {}
                }
            }
        }
        damage
    }

    /// Puts back what was broken in a part of the field, except where something as large as a tank is, by its corner.
    pub fn rebuild(&mut self, original: &Field, only_wall: bool, taken: impl Iterator<Item = (i32, i32)> + Clone) {
        for row in 0..ROWS {
            for column in 0..COLUMNS {
                if only_wall && !(WALL_ROWS.contains(&row) && WALL_COLUMNS.contains(&column)) {
                    continue;
                }
                let (left, top) = (column as i32 * CELL, row as i32 * CELL);
                let is_covered =
                    taken.clone().any(|(x, y)| x < left + CELL && left < x + TANK && y < top + CELL && top < y + TANK);
                if !is_covered {
                    self.cells[row][column] = original.cells[row][column];
                }
            }
        }
    }

    /// What it costs a tank to cross into a place of the grid.
    fn cost(&self, column: usize, row: usize) -> Option<u16> {
        let cells =
            [(0, 0), (1, 0), (0, 1), (1, 1)].map(|(right, below)| self.cells[row + below][column + right].cost());
        cells.into_iter().try_fold(1, |most, cost| cost.map(|cost| cost.max(most)))
    }

    /// How far every place is from a goal, for a tank that shoots its way through bricks.
    pub fn distances(&self, goal: (usize, usize)) -> Distances {
        const LENGTH: usize = PLACES_ACROSS * PLACES_DOWN;
        let mut distances = [[NO_WAY; PLACES_ACROSS]; PLACES_DOWN];
        // A ring of places to look at again. Each is in it at most once, so it never overflows.
        let mut waiting = [(0u8, 0u8); LENGTH];
        let mut is_waiting = [[false; PLACES_ACROSS]; PLACES_DOWN];
        let (mut first, mut count) = (0, 1);
        waiting[0] = (goal.0 as u8, goal.1 as u8);
        distances[goal.1][goal.0] = 0;
        while count > 0 {
            let (column, row) = (waiting[first].0 as usize, waiting[first].1 as usize);
            first = (first + 1) % LENGTH;
            count -= 1;
            is_waiting[row][column] = false;
            for direction in Direction::ALL {
                let (next_column, next_row) = (column as i32 + direction.step().0, row as i32 + direction.step().1);
                if !(0..PLACES_ACROSS as i32).contains(&next_column) || !(0..PLACES_DOWN as i32).contains(&next_row) {
                    continue;
                }
                let (next_column, next_row) = (next_column as usize, next_row as usize);
                let Some(cost) = self.cost(next_column, next_row) else { continue };
                let distance = distances[row][column] + cost;
                if distance < distances[next_row][next_column] {
                    distances[next_row][next_column] = distance;
                    if !is_waiting[next_row][next_column] {
                        is_waiting[next_row][next_column] = true;
                        waiting[(first + count) % LENGTH] = (next_column as u8, next_row as u8);
                        count += 1;
                    }
                }
            }
        }
        distances
    }

    pub fn add_to(&self, sum: &mut Checksum) {
        for row in &self.cells {
            for four in row.chunks(4) {
                sum.add(four.iter().fold(0, |bits, cell| bits << 8 | cell.to_bits()));
            }
        }
    }
}
