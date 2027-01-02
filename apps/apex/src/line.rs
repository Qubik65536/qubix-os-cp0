//! The racing line: the way through the bends with the largest radius, and how fast a car can be on it. The rivals follow it,
//! and the road shows it to a player who learns.

use crate::car::Spec;
use crate::track::Track;

/// The line keeps so many metres from the edge of the road.
const MARGIN: f32 = 1.25;
/// First a rough line in large steps, and then a finer one. Each has its number of nodes in a step, and of rounds.
const ROUNDS: [(usize, usize); 4] = [(8, 70), (4, 60), (2, 50), (1, 40)];
/// A driver keeps a little in hand when they brake.
const BRAKING: f32 = 0.82;

pub struct Line {
    /// In metres from the middle of the road, for each node.
    pub offsets: Vec<f32>,
    /// The speed there, in m/s, with the braking for what comes.
    pub pace: Vec<f32>,
}

/// The node so many steps away. A stage has no nodes before its start and after its end.
fn away(index: usize, by: isize, count: usize, is_ring: bool) -> usize {
    let index = index as isize + by;
    match is_ring {
        true => index.rem_euclid(count as isize) as usize,
        false => index.clamp(0, count as isize - 1) as usize,
    }
}

/// Makes the bend of the way as even and as small as the road allows. A way that leaves the middle of the road has the bend of the
/// road, and with it how its distance from the middle changes.
fn straighten(track: &Track) -> Vec<f32> {
    let count = track.nodes.len();
    let room = track.layout.half - MARGIN;
    let mut offsets = vec![0.0f32; count];
    let mut bends = vec![0.0f32; count];
    for (stride, rounds) in ROUNDS {
        let step = stride as isize;
        let gap = track.gap * stride as f32;
        for (index, bend) in bends.iter_mut().enumerate() {
            let sum: f32 = (0..step).map(|by| track.nodes[away(index, by - step / 2, count, track.is_ring)].bend).sum();
            *bend = sum / stride as f32;
        }
        let at = |index: usize, by: isize| away(index, by * step, count, track.is_ring);
        for _ in 0..rounds {
            for index in (0..count).step_by(stride) {
                let (before, after) = (at(index, -1), at(index, 1));
                // How much the bend of the way at the nodes beside this one differs from the one here.
                let road = bends[before] - 2.0 * bends[index] + bends[after];
                let way = offsets[at(index, -2)] - 4.0 * offsets[before] + 6.0 * offsets[index] - 4.0 * offsets[after]
                    + offsets[at(index, 2)];
                let uneven = road * gap * gap + way;
                offsets[index] = (offsets[index] - uneven / 6.0 * 1.2).clamp(-room, room);
            }
        }
        // The nodes between the ones of this step.
        for index in 0..count {
            let (from, part) = (index - index % stride, (index % stride) as f32 / stride as f32);
            let to = away(from, step, count, track.is_ring);
            let to = to - to % stride;
            offsets[index] = offsets[from] + (offsets[to] - offsets[from]) * part;
        }
    }
    offsets
}

impl Line {
    pub fn new(track: &Track, spec: &Spec) -> Line {
        let offsets = straighten(track);
        let mut line = Line { pace: vec![spec.top; offsets.len()], offsets };
        line.set_pace(track, spec);
        line
    }

    fn set_pace(&mut self, track: &Track, spec: &Spec) {
        let count = self.offsets.len();
        let surface = track.layout.surface.grip();
        for index in 0..count {
            // Over three nodes, as a car doesn't feel a single one.
            let offset = |by: isize| self.offsets[away(index, by, count, track.is_ring)];
            let bend: f32 =
                (-1..=1).map(|by| track.nodes[away(index, by, count, track.is_ring)].bend).sum::<f32>() / 3.0;
            let way = bend + (offset(-2) - 2.0 * offset(0) + offset(2)) / (4.0 * track.gap * track.gap);
            // On the inside of a bend the way is tighter than the middle of the road.
            self.pace[index] = spec.corner_speed(way.abs().max(bend.abs() * 0.35), surface);
        }
        // Who wants to be slow in a corner has to brake before it. Twice, for a ring that brakes over its start.
        for _ in 0..if track.is_ring { 2 } else { 1 } {
            for index in (0..count).rev() {
                let next = self.pace[away(index, 1, count, track.is_ring)];
                let brake = spec.brake_at(next, surface) * BRAKING;
                self.pace[index] = self.pace[index].min((next * next + 2.0 * brake * track.gap).sqrt());
            }
        }
    }

    /// The seconds from the start of the road to a place, for a car that accelerates as well as it can after each corner.
    pub fn time(&self, track: &Track, spec: &Spec, end: f32) -> f32 {
        let surface = track.layout.surface.grip();
        let (mut speed, mut seconds) = (self.pace[self.pace.len() - 1].min(spec.top * 0.8), 0.0);
        for pace in self.pace.iter().take((end / track.gap) as usize) {
            speed = (speed * speed + 2.0 * spec.push_at(speed, surface, 0.0, 1.0) * track.gap).sqrt().min(*pace);
            seconds += track.gap / speed;
        }
        seconds
    }

    pub fn offset(&self, track: &Track, place: f32) -> f32 {
        track.between(place, |index| self.offsets[index])
    }

    pub fn pace(&self, track: &Track, place: f32) -> f32 {
        track.between(place, |index| self.pace[index])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::car::Class;
    use crate::track::{CIRCUITS, STAGES};

    #[test]
    fn the_line_stays_on_the_road_and_is_faster_than_the_middle() {
        for layout in CIRCUITS.iter().chain(&STAGES) {
            let track = Track::new(layout);
            let spec = if track.is_ring { Class::F1 } else { Class::Rally }.spec();
            let line = Line::new(&track, spec);
            let mut middle = Line { offsets: vec![0.0; track.nodes.len()], pace: vec![0.0; track.nodes.len()] };
            middle.set_pace(&track, spec);
            assert!(line.offsets.iter().all(|offset| offset.abs() <= layout.half - MARGIN + 0.01));
            let time = |line: &Line| line.pace.iter().map(|pace| track.gap / pace).sum::<f32>();
            assert!(time(&line) < 0.97 * time(&middle), "{}: {} and {}", layout.name, time(&line), time(&middle));
        }
    }
}
