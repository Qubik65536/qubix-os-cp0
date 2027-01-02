//! The traffic: how vehicles come, follow each other, stop and leave, and what the player can do about it. It knows neither a
//! screen nor a key.

use arcade::{Bounded, Random, STEP};

use crate::road::{Way, APPROACH, STOP};
use crate::signal::{Light, Phase, Signal};

/// The most vehicles at once: all eight lanes full, and some that leave.
const MOST: usize = 80;
/// The room between two vehicles that stand.
const GAP: f32 = 3.0;
const GAP_WET: f32 = 5.0;
/// How long a lane may be full up to its edge before it counts as a strike.
pub const SPILL_TIME: f32 = 5.0;
/// How long an ambulance may stand.
pub const AMBULANCE_PATIENCE: f32 = 9.0;
pub const STRIKES: u32 = 3;
pub const SHIFT: f32 = 45.0;
const CHAIN_TIME: f32 = 2.5;
pub const SIREN_COOLDOWN: f32 = 14.0;
pub const TOW_COOLDOWN: f32 = 9.0;
/// Rush needs so much charge to begin, and then uses so much in a second.
pub const RUSH_LEAST: f32 = 30.0;
const RUSH_DRAIN: f32 = 20.0;
const RUSH_SPEED: f32 = 1.6;
/// So much faster drive those in the lane of an ambulance with a siren. In a rush they are faster still.
const SIREN_SPEED: f32 = 1.5;
/// A vehicle that broke down goes on by itself after this time.
const STALL_TIME: f32 = 18.0;
/// Why a game is over.
pub const QUEUE_TOO_LONG: &str = "A queue got too long.";
pub const AMBULANCE_LATE: &str = "An ambulance was late.";
/// The flow is counted in parts of a minute.
const FLOW_PARTS: usize = 12;
const FLOW_PART: f32 = 60.0 / FLOW_PARTS as f32;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Kind {
    #[default]
    Car,
    Truck,
    Bus,
    Ambulance,
}

impl Kind {
    pub fn length(self) -> f32 {
        [11.0, 16.0, 20.0, 13.0][self as usize]
    }

    fn speed(self) -> f32 {
        [48.0, 38.0, 41.0, 58.0][self as usize]
    }

    fn acceleration(self) -> f32 {
        [48.0, 26.0, 30.0, 60.0][self as usize]
    }

    fn points(self) -> u32 {
        [10, 15, 25, 60][self as usize]
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Vehicle {
    pub way: Way,
    pub kind: Kind,
    /// Where its front is, along its way.
    pub along: f32,
    pub speed: f32,
    /// The time until it goes on, if it broke down.
    pub stalled: f32,
    /// How long it has stood.
    pub waited: f32,
    /// It has counted already, for the score or for a strike.
    is_through: bool,
    is_late: bool,
    /// The ambulance that the siren is for.
    has_siren: bool,
    /// It was too fast to stop at the line when its light turned amber, so it goes on.
    is_committed: bool,
    /// Picks its look.
    pub look: u8,
}

impl Vehicle {
    fn rear(&self) -> f32 {
        self.along - self.kind.length()
    }

    fn is_in_box(&self) -> bool {
        self.along > STOP + 0.5 && self.rear() < self.way.end_of_box()
    }

    fn is_waiting(&self) -> bool {
        self.along <= STOP + 0.5
    }

    /// An ambulance that still has the crossing before it.
    pub fn is_calling(&self) -> bool {
        self.kind == Kind::Ambulance && self.is_waiting()
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Event {
    #[default]
    Nothing,
    Light,
    Passed,
    Ambulance,
    /// An ambulance is through, for so many points.
    Rescued(u32),
    Chain(u32),
    Spill,
    Late,
    Stall,
    Siren,
    Tow,
    Rush,
    Shift(u32),
    Over,
}

pub struct Rules {
    pub signal: Signal,
    pub vehicles: Bounded<Vehicle, MOST>,
    /// How long each lane has been full.
    pub spill: [f32; 8],
    pub strikes: u32,
    pub score: u32,
    pub passed: u32,
    pub chain: u32,
    pub shift: u32,
    /// The time in this shift.
    pub time: f32,
    pub charge: f32,
    pub is_rush: bool,
    pub siren_wait: f32,
    pub tow_wait: f32,
    /// A siren holds the light for this way until its ambulance is through.
    pub siren: Option<Way>,
    /// Why it is over.
    pub end: Option<&'static str>,
    pub events: Bounded<Event, 16>,
    chain_time: f32,
    flow: [u32; FLOW_PARTS],
    flow_part: usize,
    flow_time: f32,
    /// How long the game goes on already, up to a minute.
    counted: f32,
    until_vehicle: f32,
    until_ambulance: f32,
    until_stall: f32,
    /// The axis with more traffic in this shift.
    is_ns_busy: bool,
    random: Random,
}

impl Rules {
    pub fn new(seed: u64, first_shift: u32) -> Rules {
        let mut random = Random::new(seed);
        let mut rules = Rules {
            signal: Signal::new(Phase::NsThrough),
            vehicles: Bounded::default(),
            spill: [0.0; 8],
            strikes: 0,
            score: 0,
            passed: 0,
            chain: 0,
            shift: first_shift,
            time: 0.0,
            charge: 0.0,
            is_rush: false,
            siren_wait: 0.0,
            tow_wait: 0.0,
            siren: None,
            end: None,
            events: Bounded::default(),
            chain_time: 0.0,
            flow: [0; FLOW_PARTS],
            flow_part: 0,
            flow_time: 0.0,
            counted: 0.0,
            until_vehicle: 0.4,
            until_ambulance: random.range(14.0, 20.0),
            until_stall: random.range(24.0, 34.0),
            is_ns_busy: random.chance(50),
            random,
        };
        // The first vehicles are on their way already.
        for _ in 0..5 {
            rules.arrive();
            rules.vehicles.iter_mut().for_each(|vehicle| vehicle.along += 24.0);
        }
        rules
    }

    /// Puts an ambulance, or a car that has broken down, before a red light, for a lesson of the guide.
    pub fn prepare(&mut self, kind: Kind) {
        self.vehicles.clear();
        self.signal = Signal::new(Phase::NsThrough);
        (self.siren, self.siren_wait, self.tow_wait) = (None, 0.0, 0.0);
        let way = Way::ALL.into_iter().find(|way| !way.from.is_ns() && !way.is_left).unwrap_or(Way::ALL[0]);
        let stalled = if kind == Kind::Car { STALL_TIME } else { 0.0 };
        self.vehicles.push(Vehicle { way, kind, along: STOP - 20.0, stalled, ..Vehicle::default() });
    }

    /// Every third shift is wet: braking takes longer, so vehicles keep further apart.
    pub fn is_wet(&self) -> bool {
        self.shift.is_multiple_of(3)
    }

    /// How hard the shift is, from 0 to nearly 1.
    fn pressure(&self) -> f32 {
        1.0 - 0.86f32.powi(self.shift.saturating_sub(1).min(60) as i32)
    }

    pub fn multiplier(&self) -> u32 {
        1 + (self.chain / 8).min(4)
    }

    /// Vehicles in a minute, from the last one.
    pub fn flow(&self) -> u32 {
        let count: u32 = self.flow.iter().sum();
        (count as f32 * 60.0 / self.counted.max(FLOW_PART)).round() as u32
    }

    fn gap(&self) -> f32 {
        if self.is_wet() {
            GAP_WET
        } else {
            GAP
        }
    }

    /// Which part of a lane before the crossing is taken by vehicles that wait or come.
    pub fn fill(&self, way: Way) -> f32 {
        let last = self.vehicles.iter().filter(|vehicle| vehicle.way == way && vehicle.is_waiting());
        let taken: f32 = last.map(|vehicle| vehicle.kind.length() + self.gap()).sum();
        (taken / STOP).min(1.0)
    }

    /// Whether an ambulance waits or comes in a lane before the crossing, and whether a vehicle has broken down there. Much of
    /// the way from north and south is outside the picture, so nobody can see it there.
    pub fn needs_help(&self, way: Way) -> (bool, bool) {
        let has =
            |is_so: fn(&Vehicle) -> bool| self.vehicles.iter().any(|vehicle| vehicle.way == way && is_so(vehicle));
        (has(Vehicle::is_calling), has(|vehicle| vehicle.is_waiting() && vehicle.stalled > 0.0))
    }

    /// Whether a vehicle of a kind has room at the start of a lane.
    fn has_room(&self, way: Way, kind: Kind) -> bool {
        let needed = kind.length() + self.gap();
        !self.vehicles.is_full() && self.vehicles.iter().all(|other| other.way != way || other.rear() >= needed)
    }

    fn enter(&mut self, way: Way, kind: Kind) -> bool {
        if !self.has_room(way, kind) {
            return false;
        }
        let look = self.random.below(256) as u8;
        // It begins with its front at the edge, and only as fast as the one ahead allows.
        self.vehicles.push(Vehicle { way, kind, along: kind.length(), speed: 24.0, look, ..Vehicle::default() })
    }

    fn arrive(&mut self) {
        let is_ns = self.random.chance(if self.is_ns_busy { 62 } else { 38 });
        let from = Way::ALL[self.random.below(2) as usize * 4 + if is_ns { 0 } else { 2 }].from;
        let way = Way { from, is_left: self.random.chance(32) };
        let heavy = 14 + (self.pressure() * 30.0) as u32;
        let kind = match self.random.below(100) {
            roll if roll < heavy / 2 => Kind::Bus,
            roll if roll < heavy => Kind::Truck,
            _ => Kind::Car,
        };
        if !self.enter(way, kind) {
            // It finds the road full. The time that this lasts is counted elsewhere.
            self.spill[way.index()] = self.spill[way.index()].max(0.01);
        }
    }

    fn arrivals(&mut self) {
        self.until_vehicle -= STEP;
        if self.until_vehicle <= 0.0 {
            self.until_vehicle = self.random.range(0.6, 1.4) * (1.1 - 0.68 * self.pressure());
            self.arrive();
        }
        self.until_ambulance -= STEP;
        if self.until_ambulance <= 0.0 {
            // From the fourth shift on they come in small groups.
            let count = 1 + (self.shift >= 4) as u32 + (self.shift >= 9) as u32;
            self.until_ambulance = self.random.range(20.0, 30.0) - 6.0 * self.pressure();
            let mut has_come = false;
            for _ in 0..count {
                let way = Way::ALL[self.random.below(8) as usize];
                has_come |= self.enter(way, Kind::Ambulance);
            }
            if has_come {
                self.events.push(Event::Ambulance);
            }
        }
        self.until_stall -= STEP;
        if self.until_stall <= 0.0 {
            self.until_stall = self.random.range(22.0, 34.0) - 8.0 * self.pressure();
            let start = self.random.below(MOST as u32) as usize;
            let count = self.vehicles.len();
            let is_right = |vehicle: &Vehicle| {
                vehicle.kind == Kind::Car && vehicle.stalled <= 0.0 && (60.0..STOP).contains(&vehicle.along)
            };
            let chosen = (0..count).map(|index| (index + start) % count).find(|index| is_right(&self.vehicles[*index]));
            if let Some(index) = chosen {
                self.vehicles[index].stalled = STALL_TIME;
                self.events.push(Event::Stall);
            }
        }
    }

    /// The room in front of a vehicle, up to the one that it follows. After the crossing it also follows those that came
    /// from another road.
    fn room(&self, index: usize) -> f32 {
        let vehicle = &self.vehicles[index];
        let past = vehicle.along - vehicle.way.end_of_box();
        let mut room = f32::MAX;
        for (other_index, other) in self.vehicles.iter().enumerate() {
            if other_index == index {
                continue;
            }
            let ahead = if other.way == vehicle.way {
                other.along > vehicle.along
            } else {
                other.way.exit() == vehicle.way.exit()
                    && !vehicle.is_waiting()
                    && !other.is_waiting()
                    && other.along - other.way.end_of_box() > past
            };
            if ahead {
                room = room.min(other.rear() - other.way.end_of_box() - past);
            }
        }
        room
    }

    fn brake(&self) -> f32 {
        if self.is_wet() {
            55.0
        } else {
            90.0
        }
    }

    fn light(&self, way: Way) -> Light {
        self.signal.light(Phase::of(way.from.is_ns(), way.is_left))
    }

    /// Decides once, when a light changes, which vehicles are too fast to stop at amber. A decision in each step would let
    /// one go that brakes as late as it can.
    fn commit(&mut self) {
        let brake = self.brake();
        for index in 0..self.vehicles.len() {
            let vehicle = self.vehicles[index];
            let needed = vehicle.speed * vehicle.speed / (2.0 * brake);
            let is_too_fast = needed > (STOP - vehicle.along).max(0.0);
            self.vehicles[index].is_committed = self.light(vehicle.way) == Light::Amber && is_too_fast;
        }
    }

    /// Whether a vehicle has to stop at the line.
    fn has_to_stop(&self, vehicle: &Vehicle) -> bool {
        vehicle.is_waiting()
            && match self.light(vehicle.way) {
                Light::Green => false,
                Light::Amber => !vehicle.is_committed,
                Light::Red => true,
            }
    }

    fn drive(&mut self) {
        let factor = if self.is_rush { RUSH_SPEED } else { 1.0 };
        let brake = self.brake();
        let gap = self.gap();
        for index in 0..self.vehicles.len() {
            let vehicle = self.vehicles[index];
            let mut room = self.room(index) - gap;
            if self.has_to_stop(&vehicle) {
                room = room.min(STOP - vehicle.along);
            }
            let room = room.max(0.0);
            let hurry = if self.siren == Some(vehicle.way) { factor.max(SIREN_SPEED) } else { factor };
            let safe = (2.0 * brake * room).sqrt();
            let speed = if vehicle.stalled > 0.0 {
                0.0
            } else {
                let faster = vehicle.speed + vehicle.kind.acceleration() * hurry * STEP;
                faster.min(vehicle.kind.speed() * hurry).min(safe)
            };
            let vehicle = &mut self.vehicles[index];
            vehicle.speed = speed;
            vehicle.along += (speed * STEP).min(room);
            vehicle.stalled = (vehicle.stalled - STEP).max(0.0);
            if speed < 4.0 {
                vehicle.waited += STEP;
            }
        }
    }

    fn strike(&mut self, event: Event, reason: &'static str) {
        self.strikes += 1;
        (self.chain, self.chain_time) = (0, 0.0);
        self.events.push(event);
        if self.strikes >= STRIKES {
            self.end = Some(reason);
            self.events.push(Event::Over);
        }
    }

    /// Counts what has left the crossing, and forgets what is out of sight.
    fn count(&mut self) {
        for index in 0..self.vehicles.len() {
            let vehicle = self.vehicles[index];
            if vehicle.is_through || vehicle.rear() < vehicle.way.end_of_box() {
                continue;
            }
            self.vehicles[index].is_through = true;
            let before = self.multiplier();
            self.chain += 1;
            self.chain_time = CHAIN_TIME;
            self.passed += 1;
            self.flow[self.flow_part] += 1;
            self.charge = (self.charge + 2.5).min(100.0);
            let points = vehicle.kind.points() * self.multiplier();
            self.score = self.score.saturating_add(points);
            let is_ambulance = vehicle.kind == Kind::Ambulance;
            self.events.push(if is_ambulance { Event::Rescued(points) } else { Event::Passed });
            if self.multiplier() > before {
                self.events.push(Event::Chain(self.multiplier()));
            }
        }
        self.vehicles.retain(|vehicle| vehicle.along < vehicle.way.length());
    }

    /// Ends a siren when its own ambulance is through or gone. Another one in the same lane has to call again.
    fn release_siren(&mut self) {
        if !self.vehicles.iter().any(|vehicle| vehicle.has_siren && !vehicle.is_through) {
            self.siren = None;
        }
    }

    fn watch(&mut self) {
        for way in Way::ALL {
            let index = way.index();
            // A lane is full when not even a car finds room at its start.
            if self.has_room(way, Kind::Car) {
                self.spill[index] = 0.0;
                continue;
            }
            // A vehicle that has only just come also stands there. Only a queue counts.
            let is_queue = self.fill(way) > 0.8;
            self.spill[index] = if is_queue { self.spill[index] + STEP } else { 0.0 };
            if self.spill[index] >= SPILL_TIME {
                self.spill[index] = 0.0;
                // The police send the last ones another way, so that there is a chance to go on.
                self.vehicles.retain(|vehicle| vehicle.way != way || vehicle.along > APPROACH * 0.45);
                self.strike(Event::Spill, QUEUE_TOO_LONG);
                // The third strike is the last one, and it says why the game is over.
                if self.end.is_some() {
                    return;
                }
            }
        }
        for index in 0..self.vehicles.len() {
            let vehicle = &mut self.vehicles[index];
            if vehicle.kind == Kind::Ambulance && !vehicle.is_late && vehicle.waited >= AMBULANCE_PATIENCE {
                vehicle.is_late = true;
                self.strike(Event::Late, AMBULANCE_LATE);
                if self.end.is_some() {
                    return;
                }
            }
        }
    }

    pub fn ask(&mut self, phase: Phase) {
        // A siren holds the light until the ambulance is through.
        if self.siren.is_none() {
            self.signal.ask(phase);
        } else {
            self.events.push(Event::Nothing);
        }
    }

    pub fn flip(&mut self) {
        self.ask(Phase::of(!self.signal.wanted().is_ns(), false));
    }

    /// Clears the crossing and gives the way to the ambulance that has waited longest. Those before it hurry. Until it is
    /// through, no other one can call.
    pub fn call_siren(&mut self) {
        let is_free = self.siren.is_none() && self.siren_wait <= 0.0;
        let waiting = self.vehicles.iter_mut().filter(|vehicle| vehicle.is_calling());
        // Of two that have waited equally long, it takes the one nearer to the crossing.
        let first = waiting.max_by(|a, b| a.waited.total_cmp(&b.waited).then(a.along.total_cmp(&b.along)));
        let Some(ambulance) = first.filter(|_| is_free) else {
            self.events.push(Event::Nothing);
            return;
        };
        ambulance.has_siren = true;
        let way = ambulance.way;
        self.siren = Some(way);
        self.siren_wait = SIREN_COOLDOWN;
        self.signal.ask(Phase::of(way.from.is_ns(), way.is_left));
        self.events.push(Event::Siren);
    }

    /// Takes a vehicle away that broke down.
    pub fn tow(&mut self) {
        let nearest = (0..self.vehicles.len())
            .filter(|index| self.vehicles[*index].stalled > 0.0)
            .max_by(|a, b| self.vehicles[*a].along.total_cmp(&self.vehicles[*b].along));
        let Some(index) = nearest.filter(|_| self.tow_wait <= 0.0) else {
            self.events.push(Event::Nothing);
            return;
        };
        self.vehicles.remove(index);
        self.tow_wait = TOW_COOLDOWN;
        self.events.push(Event::Tow);
    }

    /// Whether a key has something to do now: Rush, Tow or Siren.
    pub fn can_rush(&self) -> bool {
        !self.is_rush && self.charge >= RUSH_LEAST
    }

    pub fn can_tow(&self) -> bool {
        self.tow_wait <= 0.0 && self.vehicles.iter().any(|vehicle| vehicle.stalled > 0.0)
    }

    pub fn can_call_siren(&self) -> bool {
        self.siren.is_none() && self.siren_wait <= 0.0 && self.vehicles.iter().any(Vehicle::is_calling)
    }

    /// Everybody drives faster as long as there is charge. The key ends it too.
    pub fn rush(&mut self) {
        if !self.is_rush && self.charge < RUSH_LEAST {
            self.events.push(Event::Nothing);
            return;
        }
        self.is_rush = !self.is_rush;
        self.events.push(Event::Rush);
    }

    fn pass_time(&mut self) {
        self.siren_wait = (self.siren_wait - STEP).max(0.0);
        self.tow_wait = (self.tow_wait - STEP).max(0.0);
        if self.is_rush {
            self.charge = (self.charge - RUSH_DRAIN * STEP).max(0.0);
            self.is_rush = self.charge > 0.0;
        }
        self.chain_time = (self.chain_time - STEP).max(0.0);
        if self.chain_time <= 0.0 {
            self.chain = 0;
        }
        self.counted = (self.counted + STEP).min(60.0);
        self.flow_time += STEP;
        if self.flow_time >= FLOW_PART {
            self.flow_time -= FLOW_PART;
            self.flow_part = (self.flow_part + 1) % FLOW_PARTS;
            self.flow[self.flow_part] = 0;
        }
        self.time += STEP;
        if self.time >= SHIFT {
            self.time = 0.0;
            self.shift += 1;
            self.is_ns_busy = self.random.chance(50);
            self.events.push(Event::Shift(self.shift));
        }
    }

    pub fn step(&mut self) {
        if self.end.is_some() {
            return;
        }
        self.pass_time();
        let is_empty = !self.vehicles.iter().any(Vehicle::is_in_box);
        if self.signal.step(is_empty) {
            self.events.push(Event::Light);
            self.commit();
        }
        self.arrivals();
        self.drive();
        self.count();
        self.watch();
        self.release_siren();
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::road::Side;

    const SOUTH: Way = Way { from: Side::South, is_left: false };
    const EAST: Way = Way { from: Side::East, is_left: false };

    /// A crossing without traffic, to which none comes.
    fn empty() -> Rules {
        let mut rules = Rules::new(1, 1);
        rules.vehicles.clear();
        (rules.until_vehicle, rules.until_ambulance, rules.until_stall) = (1e9, 1e9, 1e9);
        rules
    }

    fn run(rules: &mut Rules, seconds: f32) {
        (0..(seconds / STEP).round() as u32).for_each(|_| rules.step());
    }

    fn queue(rules: &mut Rules, way: Way, count: usize) {
        for index in 0..count {
            let along = STOP - index as f32 * (Kind::Car.length() + GAP);
            assert!(rules.vehicles.push(Vehicle { way, along, ..Vehicle::default() }));
        }
    }

    /// No two vehicles of one lane may touch, before the crossing and after it.
    fn assert_apart(rules: &Rules) {
        for (index, one) in rules.vehicles.iter().enumerate() {
            for other in &rules.vehicles[index + 1..] {
                let (a, b) = (one.along - one.way.end_of_box(), other.along - other.way.end_of_box());
                let is_after = one.rear() > one.way.end_of_box() && other.rear() > other.way.end_of_box();
                if one.way == other.way || (is_after && one.way.exit() == other.way.exit()) {
                    let front = if a > b { a - one.kind.length() - b } else { b - other.kind.length() - a };
                    assert!(front > 0.5, "{one:?} {other:?}");
                }
            }
        }
    }

    /// Gives the green to the longest queue, and uses what helps.
    pub fn direct(rules: &mut Rules) {
        let fill = |phase: Phase| -> f32 {
            let ways = Way::ALL.iter().filter(|way| Phase::of(way.from.is_ns(), way.is_left) == phase);
            ways.map(|way| rules.fill(*way) + if rules.fill(*way) > 0.6 { 0.5 } else { 0.0 }).sum()
        };
        let best = Phase::ALL.into_iter().max_by(|a, b| fill(*a).total_cmp(&fill(*b))).unwrap();
        let now = rules.signal.green();
        if now.is_some_and(|now| fill(now) < 0.15 || fill(best) > fill(now) + 0.7) && rules.siren.is_none() {
            rules.ask(best);
        }
        if rules.vehicles.iter().any(|vehicle| vehicle.stalled > 0.0) && rules.tow_wait <= 0.0 {
            rules.tow();
        }
        if rules.vehicles.iter().any(|vehicle| vehicle.kind == Kind::Ambulance && vehicle.waited > 2.0) {
            rules.call_siren();
        }
        if rules.charge > 90.0 && !rules.is_rush {
            rules.rush();
        }
    }

    #[test]
    fn vehicles_stop_at_the_line_and_go_when_it_is_green() {
        let mut rules = empty();
        queue(&mut rules, EAST, 3);
        run(&mut rules, 6.0);
        assert!(rules.vehicles.iter().all(|vehicle| vehicle.along <= STOP + 0.01 && vehicle.waited > 5.0));
        rules.flip();
        run(&mut rules, 10.0);
        assert_eq!((rules.passed, rules.vehicles.len()), (3, 0));
    }

    #[test]
    fn at_amber_a_vehicle_stops_if_it_can_and_goes_on_if_it_can_not() {
        // At this speed it needs 12.8 pixels to stop.
        for (away, passed) in [(46.0, 0), (30.0, 0), (13.5, 0), (12.0, 1), (4.0, 1)] {
            let mut rules = empty();
            rules.vehicles.push(Vehicle { way: SOUTH, along: STOP - away, speed: 48.0, ..Vehicle::default() });
            rules.flip();
            run(&mut rules, 6.0);
            assert_eq!(rules.passed, passed, "{away}");
            assert!(passed == 1 || (rules.vehicles[0].along - STOP).abs() < 0.1, "{away}");
        }
    }

    #[test]
    fn nobody_drives_into_the_one_ahead_not_even_in_the_rain_or_in_a_rush() {
        for (shift, is_rush) in [(1, false), (3, false), (3, true)] {
            let mut rules = empty();
            rules.shift = shift;
            (rules.is_rush, rules.charge) = (is_rush, 1e6);
            rules.vehicles.push(Vehicle { way: SOUTH, along: 90.0, stalled: 4.0, ..Vehicle::default() });
            let kind = Kind::Ambulance;
            rules.vehicles.push(Vehicle { way: SOUTH, kind, along: 20.0, speed: 58.0, ..Vehicle::default() });
            for _ in 0..600 {
                rules.step();
                assert_apart(&rules);
            }
            assert_eq!(rules.passed, 2);
        }
    }

    #[test]
    fn vehicles_of_two_roads_never_meet_in_the_crossing() {
        for seed in 0..12 {
            let mut rules = Rules::new(seed, 1 + seed as u32);
            for step in 0..12_000 {
                if step % 20 == 0 {
                    direct(&mut rules);
                }
                rules.step();
                rules.events.clear();
                (rules.strikes, rules.end) = (0, None);
                assert_apart(&rules);
                let mut inside = rules.vehicles.iter().filter(|vehicle| vehicle.is_in_box());
                if let Some(first) = inside.next() {
                    let phase = |way: Way| Phase::of(way.from.is_ns(), way.is_left);
                    assert!(inside.all(|other| phase(other.way) == phase(first.way)));
                }
            }
            assert!(rules.passed > 100, "{}", rules.passed);
        }
    }

    #[test]
    fn a_queue_up_to_the_edge_is_a_strike_and_three_end_the_game() {
        let mut rules = empty();
        for strikes in 1..=STRIKES {
            rules.vehicles.clear();
            queue(&mut rules, EAST, 10);
            assert!(rules.fill(EAST) > 0.8 && rules.fill(SOUTH) == 0.0);
            run(&mut rules, SPILL_TIME * 0.8);
            assert_eq!(rules.strikes, strikes - 1);
            run(&mut rules, SPILL_TIME * 0.3);
            assert_eq!(rules.strikes, strikes);
            assert!(rules.fill(EAST) < 0.7, "some are gone");
        }
        assert_eq!(rules.end, Some(QUEUE_TOO_LONG));
        let time = rules.time;
        rules.step();
        assert_eq!(rules.time, time);
    }

    #[test]
    fn the_third_strike_is_the_last_one_also_when_more_goes_wrong_in_the_same_step() {
        let late = Vehicle { kind: Kind::Ambulance, along: STOP, waited: AMBULANCE_PATIENCE, ..Vehicle::default() };
        for strikes in 0..STRIKES {
            let mut rules = empty();
            rules.strikes = strikes;
            // Two lanes are full for long enough, and two ambulances are late.
            for from in [Side::East, Side::West] {
                queue(&mut rules, Way { from, is_left: false }, 10);
                rules.spill[Way { from, is_left: false }.index()] = SPILL_TIME;
                rules.vehicles.push(Vehicle { way: Way { from, is_left: true }, ..late });
            }
            rules.step();
            let all = [Event::Spill, Event::Spill, Event::Late, Event::Late];
            let mut wanted = all[..(STRIKES - strikes) as usize].to_vec();
            wanted.push(Event::Over);
            assert_eq!((rules.strikes, &rules.events[..]), (STRIKES, &wanted[..]));
            let reason = if wanted.contains(&Event::Late) { AMBULANCE_LATE } else { QUEUE_TOO_LONG };
            assert_eq!(rules.end, Some(reason));
        }
    }

    #[test]
    fn a_lane_that_had_room_again_gets_the_whole_time_anew() {
        let mut rules = empty();
        queue(&mut rules, EAST, 10);
        run(&mut rules, SPILL_TIME * 0.8);
        let last = rules.vehicles.len() - 1;
        let vehicle = rules.vehicles.remove(last);
        run(&mut rules, 2.0 * STEP);
        assert_eq!(rules.spill[EAST.index()], 0.0);
        rules.vehicles.push(vehicle);
        run(&mut rules, SPILL_TIME * 0.8);
        assert_eq!(rules.strikes, 0);
        run(&mut rules, SPILL_TIME * 0.3);
        assert_eq!(rules.strikes, 1);
    }

    #[test]
    fn an_ambulance_that_stands_too_long_is_a_strike_but_only_once() {
        let mut rules = empty();
        rules.vehicles.push(Vehicle { way: EAST, kind: Kind::Ambulance, along: STOP, ..Vehicle::default() });
        run(&mut rules, AMBULANCE_PATIENCE + 0.2);
        assert!(rules.strikes == 1 && rules.events.contains(&Event::Late));
        run(&mut rules, AMBULANCE_PATIENCE * 2.0);
        assert_eq!(rules.strikes, 1);
    }

    #[test]
    fn a_siren_clears_the_crossing_and_then_needs_time() {
        let mut rules = empty();
        rules.call_siren();
        assert_eq!((rules.siren_wait, rules.events[0]), (0.0, Event::Nothing), "without an ambulance it isn't used up");
        queue(&mut rules, SOUTH, 2);
        let way = Way { from: Side::West, is_left: true };
        rules.vehicles.push(Vehicle { way, kind: Kind::Ambulance, along: STOP, ..Vehicle::default() });
        rules.call_siren();
        assert_eq!((rules.siren, rules.siren_wait), (Some(way), SIREN_COOLDOWN));
        rules.ask(Phase::NsThrough);
        assert_eq!(rules.signal.wanted(), Phase::EwLeft, "it holds the light");
        let mut was_all_red = false;
        while rules.siren.is_some() {
            rules.step();
            was_all_red |= Phase::ALL.iter().all(|phase| rules.signal.light(*phase) == Light::Red);
            assert!(rules.siren_wait > 0.0, "it takes too long");
        }
        assert!(was_all_red && rules.events.contains(&Event::Rescued(60)) && rules.strikes == 0);
        rules.vehicles.push(Vehicle { way: EAST, kind: Kind::Ambulance, along: STOP, ..Vehicle::default() });
        rules.call_siren();
        assert_eq!(rules.siren, None);
        rules.vehicles.clear();
        run(&mut rules, SIREN_COOLDOWN);
        assert_eq!(rules.siren_wait, 0.0);
    }

    #[test]
    fn a_siren_takes_the_ambulance_that_has_waited_longest_and_then_the_nearest_one() {
        for (waited, along, first) in [(0.4, 40.0, EAST), (0.384, 40.0, SOUTH), (0.384, STOP, EAST)] {
            let mut rules = empty();
            let kind = Kind::Ambulance;
            let near = if along == STOP { 100.0 } else { STOP };
            rules.vehicles.push(Vehicle { way: SOUTH, kind, along: near, waited: 0.384, ..Vehicle::default() });
            rules.vehicles.push(Vehicle { way: EAST, kind, along, waited, ..Vehicle::default() });
            rules.call_siren();
            assert_eq!(rules.siren, Some(first), "{waited} {along}");
        }
    }

    #[test]
    fn a_siren_ends_with_its_own_ambulance_and_not_with_one_behind_it() {
        let ambulance = |along| Vehicle { way: EAST, kind: Kind::Ambulance, along, ..Vehicle::default() };
        let mut rules = empty();
        rules.vehicles.push(ambulance(STOP));
        rules.call_siren();
        rules.vehicles.push(ambulance(20.0));
        while !rules.vehicles[0].is_through {
            assert_eq!(rules.siren, Some(EAST));
            rules.step();
        }
        assert!(rules.siren.is_none() && rules.vehicles.len() == 2, "the second one is still there");
        rules.ask(Phase::NsThrough);
        assert_eq!(rules.signal.wanted(), Phase::NsThrough);
        // One that is taken off the road ends it too.
        let mut rules = empty();
        rules.vehicles.push(ambulance(STOP));
        rules.vehicles.push(ambulance(20.0));
        rules.call_siren();
        rules.vehicles.remove(0);
        rules.step();
        assert_eq!(rules.siren, None);
    }

    #[test]
    fn no_other_ambulance_takes_a_siren_that_goes_on() {
        let mut rules = empty();
        // A car that broke down keeps the first one from going.
        rules.vehicles.push(Vehicle { way: EAST, along: STOP, stalled: 60.0, ..Vehicle::default() });
        rules.vehicles.push(Vehicle { way: EAST, kind: Kind::Ambulance, along: 60.0, ..Vehicle::default() });
        rules.call_siren();
        rules.vehicles.push(Vehicle {
            way: SOUTH,
            kind: Kind::Ambulance,
            along: STOP,
            waited: 5.0,
            ..Vehicle::default()
        });
        run(&mut rules, SIREN_COOLDOWN + 0.1);
        assert!(rules.siren_wait == 0.0 && !rules.can_call_siren());
        rules.events.clear();
        rules.call_siren();
        assert_eq!((rules.siren, rules.siren_wait, rules.events[0]), (Some(EAST), 0.0, Event::Nothing));
        rules.tow();
        while rules.siren.is_some() {
            rules.step();
        }
        assert!(rules.can_call_siren());
        rules.call_siren();
        assert_eq!(rules.siren, Some(SOUTH));
    }

    #[test]
    fn a_tow_takes_what_broke_down_and_then_needs_time() {
        let mut rules = empty();
        queue(&mut rules, SOUTH, 3);
        rules.tow();
        assert_eq!((rules.vehicles.len(), rules.tow_wait), (3, 0.0), "there is nothing to take");
        rules.vehicles[0].stalled = STALL_TIME;
        run(&mut rules, 3.0);
        assert_eq!(rules.passed, 0, "the others wait behind it");
        rules.tow();
        assert_eq!((rules.vehicles.len(), rules.tow_wait), (2, TOW_COOLDOWN));
        rules.vehicles[0].stalled = 60.0;
        rules.tow();
        assert_eq!(rules.vehicles.len(), 2);
        run(&mut rules, TOW_COOLDOWN + 0.1);
        rules.tow();
        run(&mut rules, 6.0);
        assert_eq!(rules.passed, 1);
    }

    #[test]
    fn a_rush_needs_charge_uses_it_up_and_stays_within_its_bounds() {
        let mut rules = empty();
        rules.charge = RUSH_LEAST - 1.0;
        rules.rush();
        assert!(!rules.is_rush);
        rules.charge = 99.0;
        queue(&mut rules, SOUTH, 4);
        run(&mut rules, 5.0);
        assert_eq!((rules.passed, rules.charge), (4, 100.0));
        rules.rush();
        run(&mut rules, 2.0);
        assert!(rules.is_rush && (rules.charge - 100.0 + 2.0 * RUSH_DRAIN).abs() < 1.0);
        rules.rush();
        assert!(!rules.is_rush, "the key ends it");
        rules.rush();
        run(&mut rules, 5.0);
        assert!(!rules.is_rush && rules.charge == 0.0);
    }

    #[test]
    fn vehicles_in_quick_order_are_worth_more() {
        let mut rules = empty();
        queue(&mut rules, SOUTH, 9);
        run(&mut rules, 12.0);
        assert!(rules.passed == 9 && rules.score == 7 * 10 + 2 * 20, "{}", rules.score);
        assert!(rules.events.contains(&Event::Chain(2)));
        assert_eq!((rules.chain, rules.multiplier()), (0, 1), "a gap ends it");
        assert!((40..=50).contains(&rules.flow()), "{}", rules.flow());
        run(&mut rules, 66.0);
        assert_eq!(rules.flow(), 0);
    }

    #[test]
    fn a_crossing_without_a_player_jams_and_one_with_a_good_one_lasts_longer() {
        let time = |direct: fn(&mut Rules)| {
            (0..10)
                .map(|seed| {
                    let mut rules = Rules::new(seed, 1);
                    let mut steps = 0;
                    while rules.end.is_none() && steps < 60 * 3000 {
                        if steps % 25 == 0 {
                            direct(&mut rules);
                        }
                        rules.step();
                        rules.events.clear();
                        steps += 1;
                    }
                    assert!(rules.end.is_some(), "it goes on forever");
                    steps as f32 * STEP
                })
                .sum::<f32>()
                / 10.0
        };
        let (alone, directed) = (time(|_| ()), time(direct));
        assert!((30.0..120.0).contains(&alone), "{alone}");
        assert!((180.0..1500.0).contains(&directed), "{directed}");
    }

    #[test]
    fn a_new_game_has_nothing_of_the_last_one() {
        let mut rules = Rules::new(4, 1);
        for step in 0..6000 {
            if step % 20 == 0 {
                direct(&mut rules);
            }
            rules.step();
        }
        assert!(rules.score > 0);
        rules = Rules::new(4, 4);
        assert_eq!((rules.score, rules.passed, rules.strikes, rules.chain, rules.shift), (0, 0, 0, 0, 4));
        assert_eq!((rules.charge, rules.siren_wait, rules.tow_wait, rules.flow()), (0.0, 0.0, 0.0, 0));
        assert!(!rules.is_rush && rules.siren.is_none() && rules.spill == [0.0; 8] && rules.end.is_none());
    }
}
