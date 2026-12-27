//! What is on the road beside the player: cars, trucks, fuel cars, and hazards that lie still.
//!
//! **There is always a way through.** Whatever is side by side, or almost, blocks two lanes at most, and the road has
//! three or more. Nothing moves, changes lanes or appears unless this still holds afterwards (see `is_fair`), so it
//! holds always.

use arcade::Random;

use crate::road::{Road, LANE};
use crate::stage::{Hazard, Stage};

/// Pixels a second for each km/h.
pub const PIXELS: f32 = 0.55;
/// Things that are closer behind one another than this count as side by side. The player's car is 21 long and needs
/// 11 more to cross a lane while it brakes.
const GAP: f32 = 36.0;
/// More things than this are never on the road.
const MOST_THINGS: usize = 40;
/// What a car keeps free before the next one in its lane.
const QUEUE: f32 = 12.0;
const MOST_LANES: u32 = 2;
/// How long the indicator blinks before a car leaves its lane, and how long it takes to change.
pub const SIGNAL: f32 = 0.8;
const CHANGE: f32 = 0.7;
/// How far ahead a driver sees that the lane ends or is blocked.
const SIGHT: f32 = 320.0;
/// How many looks of colour the cars have.
pub const PAINTS: u32 = 5;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Car,
    Small,
    /// Changes lanes of its own accord.
    Weaver,
    Truck,
    Fuel,
    Lying(Hazard),
}

impl Kind {
    pub fn width(self) -> f32 {
        match self {
            Kind::Small => 11.0,
            Kind::Truck => 15.0,
            Kind::Lying(Hazard::Oil) => 16.0,
            Kind::Lying(Hazard::Rock) => 15.0,
            Kind::Lying(Hazard::Works) => 18.0,
            _ => 13.0,
        }
    }

    pub fn length(self) -> f32 {
        match self {
            Kind::Small => 17.0,
            Kind::Truck => 38.0,
            Kind::Lying(Hazard::Oil) => 13.0,
            Kind::Lying(Hazard::Rock) => 13.0,
            Kind::Lying(Hazard::Works) => 32.0,
            _ => 21.0,
        }
    }

    pub fn is_lying(self) -> bool {
        matches!(self, Kind::Lying(_))
    }

    /// Whether a car can't drive through it.
    fn is_solid(self) -> bool {
        self != Kind::Lying(Hazard::Oil)
    }
}

/// How far a change of lanes has come.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Turn {
    None,
    /// The indicator blinks for so long.
    Signal(f32),
    Moving(f32),
}

#[derive(Clone, Copy, Debug)]
pub struct Thing {
    pub kind: Kind,
    /// Its middle along the road.
    pub y: f32,
    pub lane: i32,
    /// The lane it goes to, or else its own.
    pub to: i32,
    pub turn: Turn,
    /// In km/h.
    pub speed: f32,
    pub cruise: f32,
    pub paint: u32,
    /// Seconds until a weaver looks for another lane.
    next_turn: f32,
    /// It wants to go back, and those behind it in its lane do too.
    is_backing: bool,
    /// The smallest space between it and the player when they were side by side.
    pub space: f32,
    /// It has touched the player and does nothing more to them.
    pub is_hit: bool,
    pub is_passed: bool,
}

/// The place of the player's car.
#[derive(Clone, Copy, Debug)]
pub struct Place {
    pub x: f32,
    pub y: f32,
}

fn lane_bit(lane: i32) -> u8 {
    1 << (lane + 3).clamp(0, 7)
}

impl Thing {
    pub fn new(kind: Kind, y: f32, lane: i32, speed: f32) -> Thing {
        Thing {
            kind,
            y,
            lane,
            to: lane,
            turn: Turn::None,
            speed,
            cruise: speed,
            paint: 0,
            next_turn: 1.0,
            is_backing: false,
            space: f32::MAX,
            is_hit: false,
            is_passed: false,
        }
    }

    pub fn bottom(&self) -> f32 {
        self.y - self.kind.length() / 2.0
    }

    pub fn top(&self) -> f32 {
        self.y + self.kind.length() / 2.0
    }

    /// The lanes it takes, as bits. A car that changes lanes takes both from its first signal on.
    fn lanes(&self) -> u8 {
        lane_bit(self.lane) | lane_bit(self.to)
    }

    pub fn x(&self, road: &Road) -> f32 {
        let part = if let Turn::Moving(time) = self.turn { (time / CHANGE).min(1.0) } else { 0.0 };
        let lane = self.lane as f32 + (self.to - self.lane) as f32 * part * part * (3.0 - 2.0 * part);
        road.at(self.y).lane_x(lane)
    }
}

/// Whether the things leave a way through, and no car stands in another. `moved` is one of them with another place
/// and other lanes, to ask before it goes there.
///
/// Things that are closer than GAP behind one another are one group, and a group may take two lanes. So a lane is free
/// beside each group, and between two groups there is room to reach any lane.
fn is_fair(things: &[Thing], moved: Option<(usize, f32, u8)>) -> bool {
    // In the order along the road, the nearest first. They almost are in the opposite order already.
    let mut order = [(0.0, 0.0, 0, false); MOST_THINGS];
    let count = things.len();
    if count > MOST_THINGS {
        return false;
    }
    for (index, thing) in things.iter().enumerate() {
        let (y, lanes) = match moved {
            Some((of, y, lanes)) if of == index => (y, lanes),
            _ => (thing.y, thing.lanes()),
        };
        let half = thing.kind.length() / 2.0;
        let mut at = count - 1 - index;
        order[at] = (y - half, y + half, lanes, thing.kind.is_solid());
        while at + 1 < count && order[at].0 > order[at + 1].0 {
            order.swap(at, at + 1);
            at += 1;
        }
    }
    let order = &order[..count];
    let (mut end, mut blocked) = (f32::MIN, 0u8);
    for (index, (bottom, top, lanes, is_solid)) in order.iter().enumerate() {
        blocked = if *bottom < end + GAP { blocked | lanes } else { *lanes };
        end = end.max(*top);
        let is_crossed = order[index + 1..]
            .iter()
            .take_while(|next| next.0 < top + QUEUE)
            .any(|next| *is_solid && next.3 && lanes & next.2 != 0);
        if is_crossed || blocked.count_ones() > MOST_LANES {
            return false;
        }
    }
    true
}

/// Everything on the road, and when the next thing comes.
#[derive(Clone, Debug)]
pub struct Traffic {
    pub things: Vec<Thing>,
    random: Random,
    /// How far the player has come relative to the traffic, until the next car.
    flow: f32,
    next_hazard: f32,
    next_fuel: f32,
    player_speed: f32,
}

/// Cars are made so far ahead of the player, well outside of the picture.
pub const AHEAD: f32 = 370.0;
/// What is so far ahead has left the player behind for good.
const GONE: f32 = 700.0;
/// How fast the traffic is about, for the space between two cars.
const USUAL: f32 = 170.0;

impl Traffic {
    pub fn new(seed: u64) -> Traffic {
        Traffic {
            things: Vec::with_capacity(32),
            random: Random::new(seed),
            flow: 60.0,
            next_hazard: 1800.0,
            next_fuel: 1300.0,
            player_speed: 0.0,
        }
    }

    #[cfg(test)]
    pub fn is_fair(&self) -> bool {
        is_fair(&self.things, None)
    }

    /// Whether a car can be at a place without breaking a rule or running into the player from behind.
    fn can_be_at(&self, index: usize, y: f32, road: &Road, player: Place) -> bool {
        let thing = &self.things[index];
        let half = thing.kind.length() / 2.0;
        if thing.y < player.y && y + half > player.y - 14.0 && (thing.x(road) - player.x).abs() < 16.0 {
            return false;
        }
        [thing.lane, thing.to].iter().all(|lane| road.is_open(*lane, y - half, y + half + 4.0))
            && is_fair(&self.things, Some((index, y, thing.lanes())))
    }

    /// Whether a lane is free for a change of a car that is there now.
    fn can_change(&self, index: usize, to: i32, road: &Road) -> bool {
        let thing = &self.things[index];
        road.is_open(to, thing.bottom(), thing.y + SIGHT)
            && is_fair(&self.things, Some((index, thing.y, thing.lanes() | lane_bit(to))))
    }

    /// Whether the player is where a car wants to go. In front of a player who stands there needs to be less room, or
    /// the two would wait for each other.
    fn is_in_the_way(&self, thing: &Thing, road: &Road, player: Place) -> bool {
        let x = road.at(thing.y).lane_x(thing.to as f32);
        let space = if self.player_speed < 60.0 { 14.0 } else { 34.0 };
        (x - player.x).abs() < 18.0 && (thing.y - player.y).abs() < thing.kind.length() / 2.0 + space
    }

    /// The indicator, the change itself, and the wish for one.
    fn steer(&mut self, index: usize, seconds: f32, road: &Road, player: Place) {
        let mut thing = self.things[index];
        match thing.turn {
            Turn::Signal(time) if time >= SIGNAL => {
                if !self.is_in_the_way(&thing, road, player) {
                    thing.turn = Turn::Moving(0.0);
                } else if time > 2.5 {
                    thing.to = thing.lane;
                    thing.turn = Turn::None;
                } else {
                    thing.turn = Turn::Signal(time + seconds);
                }
            }
            Turn::Signal(time) => thing.turn = Turn::Signal(time + seconds),
            Turn::Moving(time) if time >= CHANGE => {
                thing.lane = thing.to;
                thing.turn = Turn::None;
            }
            Turn::Moving(time) => thing.turn = Turn::Moving(time + seconds),
            Turn::None => {
                thing.next_turn -= seconds;
                let is_blocked = !road.is_open(thing.lane, thing.y, thing.y + SIGHT)
                    || self.things.iter().any(|other| {
                        other.kind.is_lying()
                            && other.kind.is_solid()
                            && other.lane == thing.lane
                            && other.y > thing.y
                            && other.y < thing.y + SIGHT
                    });
                let is_restless = thing.kind == Kind::Weaver && thing.next_turn <= 0.0;
                if is_blocked || is_restless {
                    let first = [-1, 1][self.random.below(2) as usize];
                    let to = [first, -first].map(|side| thing.lane + side);
                    if let Some(to) = to.into_iter().find(|to| self.can_change(index, *to, road)) {
                        thing.to = to;
                        thing.turn = Turn::Signal(0.0);
                    }
                    if is_restless {
                        thing.next_turn = self.random.range(1.2, 3.0);
                    }
                }
            }
        }
        self.things[index] = thing;
    }

    /// How fast a car goes to fall back behind the one beside it, when both come to something that would close the road
    /// with them. Without this they would both stop and wait for each other.
    fn give_way(&self, index: usize) -> Option<f32> {
        let thing = &self.things[index];
        let front = self.things.iter().enumerate().find(|(other, front)| {
            *other != index
                && !front.kind.is_lying()
                && front.lanes() & thing.lanes() == 0
                && (front.bottom(), *other) > (thing.bottom(), index)
                && front.bottom() < thing.top() + GAP + 24.0
        })?;
        let both = thing.lanes() | front.1.lanes();
        let comes = self.things.iter().any(|next| {
            next.bottom() > front.1.top()
                && next.bottom() < front.1.top() + SIGHT
                && next.speed < thing.cruise - 10.0
                && (next.lanes() | both).count_ones() > MOST_LANES
        });
        comes.then_some(front.1.speed * 0.45)
    }

    /// Two that came to a stop beside each other would wait forever, so the one behind goes back a little, and so do
    /// those that wait behind it.
    fn must_go_back(&self, index: usize) -> bool {
        let thing = &self.things[index];
        let pushes = |front: &Thing| {
            front.is_backing
                && front.lanes() & thing.lanes() != 0
                && front.y > thing.y
                && front.bottom() < thing.top() + QUEUE + 8.0
        };
        self.give_way(index).is_some() || self.things.iter().any(pushes)
    }

    /// Drives a car forward, slower when it comes close to something.
    fn drive(&mut self, index: usize, seconds: f32, road: &Road, player: Place) {
        let thing = self.things[index];
        let clear = [15.0, 30.0, 45.0, 60.0, 80.0]
            .into_iter()
            .find(|further| !self.can_be_at(index, thing.y + further, road, player));
        let wanted = clear.map_or(thing.cruise, |room| {
            let near = thing.y..thing.y + GAP + 120.0;
            let slowest = self
                .things
                .iter()
                .filter(|other| near.contains(&other.y) && other.y > thing.y)
                .map(|other| other.speed)
                .fold(if thing.y < player.y { 0.0 } else { thing.cruise }, f32::min);
            (slowest + (room - 15.0) * 2.0).clamp(0.0, thing.cruise)
        });
        let wanted = self.give_way(index).map_or(wanted, |slow| slow.min(wanted));
        self.things[index].is_backing = wanted < 5.0 && thing.speed < 5.0 && self.must_go_back(index);
        if self.things[index].is_backing {
            let back = thing.y - 14.0 * seconds;
            let is_clear = (thing.x(road) - player.x).abs() > 17.0 || (back - player.y).abs() > 40.0;
            if is_clear && self.can_be_at(index, back, road, player) {
                self.things[index].y = back;
            }
            self.things[index].speed = 0.0;
            return;
        }
        let speed = thing.speed + (wanted - thing.speed).clamp(-420.0 * seconds, 160.0 * seconds);
        let y = thing.y + speed * PIXELS * seconds;
        if self.can_be_at(index, y, road, player) {
            self.things[index].y = y;
            self.things[index].speed = speed;
        } else {
            // It waits where it is, which was fair before.
            self.things[index].speed = speed * 0.7;
        }
    }

    /// Adds a thing unless that would close the road.
    fn add(&mut self, thing: Thing, road: &Road) -> bool {
        if !road.is_open(thing.lane, thing.bottom() - 60.0, thing.top() + 60.0) {
            return false;
        }
        self.things.push(thing);
        let is_fair = is_fair(&self.things, None);
        if !is_fair {
            self.things.pop();
        }
        is_fair
    }

    fn any_lane(&mut self) -> i32 {
        self.random.between(-3, 2)
    }

    /// A car or a truck in any lane, as the stage likes them.
    fn any_car(&mut self, y: f32, stage: &Stage) -> Thing {
        let dice = self.random.below(100);
        let (kind, cruise) = if dice < stage.trucks {
            (Kind::Truck, self.random.range(125.0, 145.0))
        } else if dice < stage.trucks + stage.weavers {
            (Kind::Weaver, self.random.range(165.0, 200.0))
        } else if dice.is_multiple_of(3) {
            (Kind::Small, self.random.range(140.0, 170.0))
        } else {
            (Kind::Car, self.random.range(155.0, 195.0))
        };
        let mut thing = Thing::new(kind, y, self.any_lane(), cruise);
        thing.paint = self.random.below(PAINTS);
        thing.next_turn = self.random.range(0.8, 2.4);
        thing
    }

    /// Puts the first cars on the road, so that it isn't empty after the start.
    pub fn begin(&mut self, road: &Road, stage: &Stage) {
        let mut y = 130.0;
        while y < AHEAD {
            let car = self.any_car(y, stage);
            if self.add(car, road) {
                y += self.random.range(50.0, 100.0);
            }
        }
    }

    /// Lets new things appear far ahead.
    fn appear(&mut self, player: Place, speed: f32, seconds: f32, road: &Road, stage: &Stage, room: f32) {
        let y = player.y + AHEAD;
        if y >= self.next_fuel {
            let lane = self.any_lane();
            if self.add(Thing::new(Kind::Fuel, y, lane, 205.0), road) {
                self.next_fuel = y + stage.fuel_every * self.random.range(5.0 / 6.0, 7.0 / 6.0);
            }
        }
        if y >= self.next_hazard {
            let hazard = stage.hazards[self.random.below(stage.hazards.len() as u32) as usize];
            let lane = self.any_lane();
            if self.add(Thing::new(Kind::Lying(hazard), y, lane, 0.0), road) {
                self.next_hazard = y + stage.hazard_every * room * self.random.range(0.6, 1.4);
            }
        }
        self.flow -= (speed - USUAL).max(0.0) * PIXELS * seconds;
        if self.flow <= 0.0 {
            let thing = self.any_car(y, stage);
            if self.add(thing, road) {
                self.flow = stage.spacing * room * self.random.range(0.3, 1.2);
            }
        }
    }

    /// Moves everything on by a step. `room` makes the spaces between new things longer.
    pub fn step(&mut self, seconds: f32, player: Place, speed: f32, road: &Road, stage: &Stage, room: f32) {
        self.player_speed = speed;
        // The first one goes first, and those behind see where it is now.
        self.things.sort_unstable_by(|a, b| b.y.total_cmp(&a.y));
        for index in 0..self.things.len() {
            if !self.things[index].kind.is_lying() {
                self.steer(index, seconds, road, player);
                self.drive(index, seconds, road, player);
            }
        }
        self.things.retain(|thing| thing.y < player.y + GONE && thing.top() > player.y - 60.0);
        self.appear(player, speed, seconds, road, stage, room);
    }

    /// Counts from a point further on, as the road does.
    pub fn move_back(&mut self, by: f32) {
        for thing in &mut self.things {
            thing.y -= by;
        }
        self.next_hazard -= by;
        self.next_fuel -= by;
    }

    /// How far a lane is free ahead of a place, for a car that comes back after a crash.
    pub fn free_ahead(&self, road: &Road, lane: i32, y: f32) -> f32 {
        if !road.is_open(lane, y - 15.0, y + 60.0) {
            return -1.0;
        }
        let ahead = self
            .things
            .iter()
            .filter(|thing| thing.lanes() & lane_bit(lane) != 0 && thing.kind != Kind::Fuel && thing.top() > y - 20.0)
            .map(|thing| (thing.bottom() - y).max(0.0));
        ahead.fold(300.0, f32::min)
    }
}

/// Whether two boxes with their middles so far apart touch.
pub fn do_touch(across: f32, along: f32, width: f32, length: f32) -> bool {
    across.abs() < width / 2.0 && along.abs() < length / 2.0
}

/// The space between the player's car and a thing beside it.
pub fn space_beside(across: f32, width: f32) -> f32 {
    across.abs() - (width + crate::race::CAR_WIDTH) / 2.0
}

const _: () = assert!(GAP >= crate::race::CAR_LENGTH + LANE / 2.0);

#[cfg(test)]
mod tests {
    use super::{is_fair, lane_bit, Kind, Place, Thing, Traffic, Turn, AHEAD, SIGNAL};
    use crate::road::Road;
    use crate::stage::{Hazard, STAGES};

    fn car(lane: i32, y: f32) -> Thing {
        Thing::new(Kind::Car, y, lane, 170.0)
    }

    #[test]
    fn three_lanes_side_by_side_are_not_fair() {
        assert!(is_fair(&[car(-1, 0.0), car(0, 5.0)], None));
        assert!(!is_fair(&[car(-1, 0.0), car(0, 5.0), car(1, 10.0)], None));
        assert!(!is_fair(&[car(-1, 0.0), car(0, 5.0), car(1, 60.0)], None));
        assert!(is_fair(&[car(-1, 0.0), car(0, 5.0), car(1, 80.0)], None));
        // Two in one lane need a space, but oil under a car is fine.
        assert!(!is_fair(&[car(0, 0.0), car(0, 25.0)], None));
        assert!(is_fair(&[car(0, 0.0), Thing::new(Kind::Lying(Hazard::Oil), 5.0, 0, 0.0)], None));
        // A car that signals takes both lanes.
        let two = [car(-1, 0.0), car(0, 5.0)];
        assert!(!is_fair(&two, Some((1, 5.0, lane_bit(0) | lane_bit(1)))));
    }

    #[test]
    fn a_car_signals_before_it_changes_lanes() {
        let road = Road::new(1);
        let mut traffic = Traffic::new(1);
        let mut weaver = Thing::new(Kind::Weaver, 0.0, 0, 170.0);
        weaver.next_turn = 0.0;
        traffic.things.push(weaver);
        let player = Place { x: 0.0, y: -40.0 };
        let mut signalled = 0.0;
        for _ in 0..300 {
            let before = traffic.things[0].x(&road);
            traffic.steer(0, 0.011, &road, player);
            match traffic.things[0].turn {
                Turn::Signal(_) => {
                    signalled += 0.011;
                    assert_eq!(traffic.things[0].x(&road), before);
                }
                Turn::Moving(_) => assert!(signalled >= SIGNAL - 0.02, "{signalled}"),
                Turn::None => {}
            }
            assert!((traffic.things[0].x(&road) - before).abs() < 1.0, "it jumps");
        }
        assert!(signalled > 0.0 && traffic.things[0].lane != 0);
    }

    #[test]
    fn nobody_drives_into_the_player_from_behind_or_from_the_side() {
        let road = Road::new(1);
        let player = Place { x: road.at(0.0).lane_x(0.0), y: 100.0 };
        let mut traffic = Traffic::new(1);
        traffic.things.push(car(0, 40.0));
        let mut beside = car(1, 100.0);
        (beside.to, beside.turn, beside.speed, beside.cruise) = (0, Turn::Signal(SIGNAL), 0.0, 0.0);
        traffic.things.push(beside);
        for _ in 0..400 {
            traffic.step(0.011, player, 0.0, &road, &STAGES[0], 1.0);
            for thing in &traffic.things {
                let (x, y) = ((thing.x(&road) - player.x).abs(), (thing.y - player.y).abs());
                assert!(x > 13.0 || y > 21.0, "{thing:?}");
            }
        }
    }

    #[test]
    fn cars_merge_before_their_lane_ends_and_go_around_what_lies_there() {
        for seed in 0..30 {
            let mut road = Road::new(seed);
            let mut traffic = Traffic::new(seed);
            let mut player = Place { x: 0.0, y: 0.0 };
            while player.y < 20_000.0 {
                while road.end() < player.y + 1500.0 {
                    road.extend(&STAGES[3]);
                }
                road.forget(player.y - 200.0);
                player.y += 380.0 * 0.55 * 0.011;
                traffic.step(0.011, player, 380.0, &road, &STAGES[3], 0.8);
                for thing in &traffic.things {
                    let shape = road.at(thing.y);
                    let x = thing.x(&road);
                    assert!(x - 6.0 > shape.left_edge() - 1.0 && x + 6.0 < shape.right_edge() + 1.0, "{thing:?}");
                    assert!(thing.y <= player.y + AHEAD + 340.0);
                }
                assert!(traffic.is_fair());
            }
        }
    }
}
