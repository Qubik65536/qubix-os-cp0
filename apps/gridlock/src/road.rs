//! The crossing as a map: where the lanes are, and the way of a vehicle through them. Places are pixels from the middle of
//! the crossing, right and down being larger.

/// How wide a lane is. Each road has three: straight on, to the left, and the one that leads away.
pub const LANE: f32 = 13.0;
/// Half the side of the square in which the ways cross.
pub const BOX: f32 = 1.5 * LANE;
/// How long the way to the crossing is. More of it lies outside the picture on the roads from north and south.
pub const APPROACH: f32 = 150.0;
/// Where a vehicle waits.
pub const STOP: f32 = APPROACH - 4.0;
/// So far behind the crossing a vehicle is gone.
const AWAY: f32 = 150.0;

/// Where a vehicle comes from.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Side {
    #[default]
    North,
    East,
    South,
    West,
}

impl Side {
    pub const ALL: [Side; 4] = [Side::North, Side::East, Side::South, Side::West];

    pub fn is_ns(self) -> bool {
        matches!(self, Side::North | Side::South)
    }

    /// Turns a place on the road from the south to the one on this road.
    pub fn turn(self, (x, y): (f32, f32)) -> (f32, f32) {
        match self {
            Side::South => (x, y),
            Side::West => (-y, x),
            Side::North => (-x, -y),
            Side::East => (y, -x),
        }
    }
}

/// A way through the crossing.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Way {
    pub from: Side,
    pub is_left: bool,
}

/// A place on the way to the left, from the entry of the crossing to its exit. The curve stays on its own side, so two
/// vehicles from opposite roads pass each other.
fn left_curve(part: f32) -> (f32, f32) {
    let points = [(0.0, BOX), (-3.0, 3.0), (-6.0, -9.0), (-BOX, -LANE)];
    let rest = 1.0 - part;
    let weights = [rest * rest * rest, 3.0 * rest * rest * part, 3.0 * rest * part * part, part * part * part];
    let sum =
        |axis: fn(&(f32, f32)) -> f32| points.iter().zip(weights).map(|(point, weight)| axis(point) * weight).sum();
    (sum(|point| point.0), sum(|point| point.1))
}

impl Way {
    pub const ALL: [Way; 8] = {
        let mut ways = [Way { from: Side::North, is_left: false }; 8];
        let mut index = 0;
        while index < 8 {
            ways[index] = Way { from: Side::ALL[index / 2], is_left: index % 2 == 1 };
            index += 1;
        }
        ways
    };

    pub fn index(self) -> usize {
        self.from as usize * 2 + self.is_left as usize
    }

    /// The road on which it leaves.
    pub fn exit(self) -> Side {
        let turns = if self.is_left { 1 } else { 2 };
        Side::ALL[(self.from as usize + turns) % 4]
    }

    /// The length of the way through the crossing.
    pub fn inside(self) -> f32 {
        if self.is_left {
            44.0
        } else {
            2.0 * BOX
        }
    }

    /// Where it leaves the crossing, along the way.
    pub fn end_of_box(self) -> f32 {
        APPROACH + self.inside()
    }

    pub fn length(self) -> f32 {
        self.end_of_box() + AWAY
    }

    /// The place of a point along the way.
    pub fn at(self, along: f32) -> (f32, f32) {
        let lane = if self.is_left { 0.0 } else { LANE };
        let past = along - self.end_of_box();
        let place = match along - APPROACH {
            before if before < 0.0 => (lane, BOX - before),
            inside if past < 0.0 && self.is_left => left_curve(inside / self.inside()),
            inside if past < 0.0 => (lane, BOX - inside),
            _ if self.is_left => (-BOX - past, -LANE),
            _ => (lane, -BOX - past),
        };
        self.from.turn(place)
    }
}

#[cfg(test)]
mod tests {
    use super::{Side, Way, BOX, LANE};

    #[test]
    fn every_way_goes_on_without_a_jump_and_leaves_on_the_right_lane() {
        for way in Way::ALL {
            let mut last = way.at(0.0);
            let mut along = 0.0;
            while along < way.length() {
                along += 0.5;
                let place = way.at(along);
                let step = (place.0 - last.0).hypot(place.1 - last.1);
                assert!((0.2..1.2).contains(&step), "{way:?} at {along}: {step}");
                last = place;
            }
            let end = way.at(way.length());
            let wanted = match way.exit() {
                Side::North => (LANE, -1.0),
                Side::South => (-LANE, 1.0),
                Side::East => (1.0, LANE),
                Side::West => (-1.0, -LANE),
            };
            if way.exit().is_ns() {
                assert!((end.0 - wanted.0).abs() < 0.01 && end.1 * wanted.1 > BOX, "{way:?} {end:?}");
            } else {
                assert!((end.1 - wanted.1).abs() < 0.01 && end.0 * wanted.0 > BOX, "{way:?} {end:?}");
            }
        }
    }

    #[test]
    fn opposite_ways_to_the_left_pass_each_other() {
        let (north, south) = (Way { from: Side::North, is_left: true }, Way { from: Side::South, is_left: true });
        let mut nearest = f32::MAX;
        for a in 0..88 {
            for b in 0..88 {
                let (one, other) = (north.at(150.0 + a as f32 / 2.0), south.at(150.0 + b as f32 / 2.0));
                nearest = nearest.min((one.0 - other.0).hypot(one.1 - other.1));
            }
        }
        assert!(nearest > 7.0, "{nearest}");
    }

    #[test]
    fn the_index_and_the_way_belong_together() {
        assert!(Way::ALL.iter().enumerate().all(|(index, way)| way.index() == index));
    }
}
