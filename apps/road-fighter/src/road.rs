//! The road: where it is and how many lanes it has at each point of its length. It is made as the car
//! drives, out of random sections, and is always within the picture.
//!
//! A place along the road is in pixels from the start, and grows forward. A place across it is an x of the screen.

use std::collections::VecDeque;

use arcade::Random;

use crate::stage::Stage;

/// The part of the screen between the instruments.
pub const WORLD_LEFT: i32 = 68;
pub const WORLD_RIGHT: i32 = 252;
pub const LANE: f32 = 22.0;
/// Beside the road: a rumble strip, a verge that slows the car, and the rail.
pub const RUMBLE: f32 = 4.0;
pub const SHOULDER: f32 = 13.0;
pub const RAIL: f32 = 3.0;
/// What stays free between the rail and the instruments at least.
const SIDE: f32 = SHOULDER + RAIL + 2.0;
/// The first section is straight, so that the first seconds are easy.
const FIRST: f32 = 500.0;

/// The road at one point.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Shape {
    /// The line that the lanes count from: lane 0 is right of it, and lane -1 left of it.
    pub axis: f32,
    /// How many lanes are on each side of it. Part of a lane where one begins or ends.
    pub left: f32,
    pub right: f32,
}

impl Shape {
    pub fn left_edge(&self) -> f32 {
        self.axis - self.left * LANE
    }

    pub fn right_edge(&self) -> f32 {
        self.axis + self.right * LANE
    }

    pub fn has(&self, lane: i32) -> bool {
        // A little less than the whole lane is enough, or rounding would close it.
        lane as f32 >= -self.left - 0.01 && (lane + 1) as f32 <= self.right + 0.01
    }

    /// The middle of a lane.
    pub fn lane_x(&self, lane: f32) -> f32 {
        self.axis + (lane + 0.5) * LANE
    }

    fn between(from: Shape, to: Shape, part: f32) -> Shape {
        let ease = part * part * (3.0 - 2.0 * part);
        let value = |a: f32, b: f32| a + (b - a) * ease;
        Shape { axis: value(from.axis, to.axis), left: value(from.left, to.left), right: value(from.right, to.right) }
    }
}

#[derive(Clone, Copy, Debug)]
struct Section {
    start: f32,
    length: f32,
    from: Shape,
    to: Shape,
}

#[derive(Clone, Debug)]
pub struct Road {
    sections: VecDeque<Section>,
    random: Random,
}

/// Where the axis may be for so many lanes.
fn room(left: i32, right: i32) -> (f32, f32) {
    (WORLD_LEFT as f32 + SIDE + left as f32 * LANE, WORLD_RIGHT as f32 - SIDE - right as f32 * LANE)
}

impl Road {
    pub fn new(seed: u64) -> Road {
        let start = Shape { axis: (WORLD_LEFT + WORLD_RIGHT) as f32 / 2.0, left: 2.0, right: 2.0 };
        // The road also goes back a little, below the car at the start.
        let first = Section { start: -200.0, length: 200.0 + FIRST, from: start, to: start };
        Road { sections: VecDeque::from([first]), random: Random::new(seed) }
    }

    /// How far the road is made.
    pub fn end(&self) -> f32 {
        self.sections.back().map_or(0.0, |last| last.start + last.length)
    }

    /// Makes the next section, with the bends and lanes of a stage.
    pub fn extend(&mut self, stage: &Stage) {
        let start = self.end();
        let from = self.sections.back().map_or(Shape { axis: 160.0, left: 2.0, right: 2.0 }, |last| last.to);
        let (mut left, mut right) = (from.left.round() as i32, from.right.round() as i32);
        let lanes = left + right;
        let (fewest, most) = stage.lanes;
        // One lane at most begins or ends in a section, so that a car in it has a lane beside it to go to.
        let change = if lanes < fewest {
            1
        } else if lanes > most {
            -1
        } else if self.random.chance(45) {
            [-1, 1][self.random.below(2) as usize]
        } else {
            0
        };
        if (fewest.min(lanes)..=most.max(lanes)).contains(&(lanes + change)) {
            let is_left = self.random.chance(50);
            let side = if is_left { &mut left } else { &mut right };
            if (1..=3).contains(&(*side + change)) {
                *side += change;
            } else {
                *(if is_left { &mut right } else { &mut left }) += change;
            }
        }
        let (low, high) = room(left, right);
        // About every third section is straight. The others swing to anywhere in the room.
        let axis =
            if self.random.chance(30) { from.axis.clamp(low, high) } else { self.random.range(low, high + 0.01) };
        let to = Shape { axis: axis.clamp(low, high), left: left as f32, right: right as f32 };
        let aside = (to.left_edge() - from.left_edge()).abs().max((to.right_edge() - from.right_edge()).abs());
        // The easing is one and a half times as steep in its middle as a straight line.
        let length = (1.5 * aside / stage.bend).max(self.random.range(140.0, 320.0));
        self.sections.push_back(Section { start, length, from, to });
    }

    /// Forgets what lies behind a point.
    pub fn forget(&mut self, before: f32) {
        while self.sections.len() > 1 && self.sections[1].start < before {
            self.sections.pop_front();
        }
    }

    /// Counts from a point further on, so that the numbers stay small.
    pub fn move_back(&mut self, by: f32) {
        for section in &mut self.sections {
            section.start -= by;
        }
    }

    pub fn at(&self, y: f32) -> Shape {
        let section = self.sections.iter().rev().find(|section| section.start <= y).unwrap_or(&self.sections[0]);
        Shape::between(section.from, section.to, ((y - section.start) / section.length).clamp(0.0, 1.0))
    }

    /// Whether a lane is whole from one point to another.
    pub fn is_open(&self, lane: i32, from: f32, to: f32) -> bool {
        // Within a section a lane only grows or only shrinks, so its ends say it all.
        self.at(from).has(lane)
            && self.at(to).has(lane)
            && self
                .sections
                .iter()
                .filter(|section| section.start > from && section.start < to)
                .all(|section| section.from.has(lane))
    }
}

#[cfg(test)]
mod tests {
    use super::{Road, LANE, RAIL, SHOULDER, WORLD_LEFT, WORLD_RIGHT};
    use crate::stage::STAGES;

    #[test]
    fn the_road_is_wide_enough_and_within_the_picture_everywhere() {
        for seed in 0..40 {
            for stage in &STAGES {
                let mut road = Road::new(seed);
                let mut before = road.at(0.0);
                let mut lanes = [0; 7];
                for y in 1..20_000 {
                    while road.end() < y as f32 + 10.0 {
                        road.extend(stage);
                    }
                    road.forget(y as f32 - 10.0);
                    let shape = road.at(y as f32);
                    let (left, right) = (shape.left_edge(), shape.right_edge());
                    assert!(left - SHOULDER - RAIL >= WORLD_LEFT as f32, "seed {seed}, {}", stage.name);
                    assert!(right + SHOULDER + RAIL <= WORLD_RIGHT as f32, "seed {seed}, {}", stage.name);
                    assert!(right - left >= 3.0 * LANE - 0.1 && right - left <= 5.0 * LANE + 0.1);
                    // It never moves aside faster than the stage says, and never jumps.
                    assert!((left - before.left_edge()).abs() <= stage.bend + 0.01, "{y}: {before:?} {shape:?}");
                    assert!((right - before.right_edge()).abs() <= stage.bend + 0.01);
                    lanes[(-3..3).filter(|lane| shape.has(*lane)).count()] += 1;
                    before = shape;
                }
                assert!(lanes[0] + lanes[1] + lanes[2] == 0, "{lanes:?}");
                assert!((stage.lanes.0..=stage.lanes.1).all(|count| lanes[count as usize] > 0), "{lanes:?}");
            }
        }
    }

    #[test]
    fn a_lane_is_open_only_when_it_is_whole_all_the_way() {
        let mut road = Road::new(3);
        for _ in 0..200 {
            road.extend(&STAGES[3]);
        }
        for start in (0..30_000).step_by(37) {
            let (from, to) = (start as f32, start as f32 + 150.0);
            for lane in -3..3 {
                let whole = (0..=150).all(|step| road.at(from + step as f32).has(lane));
                // Rounding may only make it more careful.
                assert!(whole || !road.is_open(lane, from, to), "lane {lane} at {from}");
            }
        }
    }

    #[test]
    fn a_seed_gives_the_same_road() {
        let make = |seed| {
            let mut road = Road::new(seed);
            (0..50).for_each(|_| road.extend(&STAGES[2]));
            (0..80).map(|step| road.at(step as f32 * 100.0).axis).collect::<Vec<f32>>()
        };
        assert_eq!(make(5), make(5));
        assert_ne!(make(5), make(6));
    }
}
