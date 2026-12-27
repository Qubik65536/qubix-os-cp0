//! What shows for a moment: smoke, sparks, tyre marks, points that rise from the car, and the message below it. It
//! changes nothing in the race.

use arcade::Random;

use crate::race::{Event, Motion, Race, LAP, STEP};

const MOST_PUFFS: usize = 60;
const MOST_MARKS: usize = 220;
const MOST_POINTS: usize = 3;
/// How long points and messages show.
const POINTS: f32 = 0.9;
const MESSAGE: f32 = 2.2;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Look {
    Smoke,
    Spark,
    Dust,
}

/// A bit of smoke or a spark. Its place is one along the road, so the car leaves it behind.
#[derive(Clone, Copy, Debug)]
pub struct Puff {
    pub look: Look,
    pub x: f32,
    pub y: f32,
    across: f32,
    along: f32,
    pub age: f32,
    pub life: f32,
}

/// Points for something, and how long they show already.
#[derive(Clone, Copy, Debug)]
pub struct Points {
    pub value: u32,
    pub age: f32,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Message {
    None,
    Text(&'static str),
    /// The number of the stage that begins, and its name.
    Stage(usize, &'static str),
}

/// The number of a stage as the player reads it. There is no room for a higher one.
pub fn shown_stage(stage: usize) -> usize {
    stage.min(9998) + 1
}

pub struct Effects {
    random: Random,
    pub puffs: Vec<Puff>,
    /// Places of black rubber on the road, the oldest first once it is full.
    pub marks: Vec<(f32, f32)>,
    next_mark: usize,
    pub points: Vec<Points>,
    message: Message,
    message_left: f32,
}

impl Effects {
    pub fn new(seed: u64) -> Effects {
        Effects {
            random: Random::new(seed),
            puffs: Vec::with_capacity(MOST_PUFFS),
            marks: Vec::with_capacity(MOST_MARKS),
            next_mark: 0,
            points: Vec::with_capacity(MOST_POINTS),
            message: Message::None,
            message_left: 0.0,
        }
    }

    pub fn say(&mut self, message: Message) {
        self.message = message;
        self.message_left = MESSAGE;
    }

    pub fn message(&self) -> &Message {
        if self.message_left > 0.0 {
            &self.message
        } else {
            &Message::None
        }
    }

    /// The text of the message, or none.
    pub fn text(&self) -> Option<String> {
        match self.message() {
            Message::None => None,
            Message::Text(text) => Some(text.to_string()),
            Message::Stage(stage, name) => Some(format!("Stage {}: {name}", shown_stage(*stage))),
        }
    }

    fn puff(&mut self, look: Look, x: f32, y: f32, speed: f32) {
        if self.puffs.len() == MOST_PUFFS {
            return;
        }
        let angle = self.random.range(0.0, std::f32::consts::TAU);
        let force = self.random.range(0.3, 1.0) * speed;
        let life = self.random.range(0.35, 0.8);
        let puff = Puff { look, x, y, across: angle.cos() * force, along: angle.sin() * force, age: 0.0, life };
        self.puffs.push(puff);
    }

    fn mark(&mut self, x: f32, y: f32) {
        if self.marks.len() < MOST_MARKS {
            self.marks.push((x, y));
        } else {
            self.marks[self.next_mark] = (x, y);
            self.next_mark = (self.next_mark + 1) % MOST_MARKS;
        }
    }

    fn earn(&mut self, value: u32) {
        if self.points.len() == MOST_POINTS {
            self.points.remove(0);
        }
        // Those from before move up at once, so that no two lie over each other.
        for points in &mut self.points {
            points.age += 0.3;
        }
        self.points.push(Points { value, age: 0.0 });
    }

    fn take(&mut self, event: Event, race: &Race) {
        let (x, y) = (race.place.x, race.place.y);
        match event {
            Event::Passed(points, true) | Event::Caught(points) => self.earn(points),
            Event::Fuel(points) => {
                self.earn(points);
                (0..10).for_each(|_| self.puff(Look::Spark, x, y, 60.0));
            }
            Event::Crash => {
                (0..26).for_each(|_| self.puff(Look::Smoke, x, y, 34.0));
                (0..18).for_each(|_| self.puff(Look::Spark, x, y, 100.0));
            }
            Event::Skid => (0..5).for_each(|_| self.puff(Look::Spark, x, y, 70.0)),
            Event::Checkpoint(points) => {
                self.earn(points);
                self.say(Message::Stage(race.stage, race.here().name));
            }
            Event::Go => self.say(Message::Stage(race.stage, race.here().name)),
            Event::LowFuel => self.say(Message::Text("Low Fuel")),
            Event::Empty => self.say(Message::Text("Out of Fuel")),
            Event::Lap => {
                let by = LAP as f32;
                self.puffs.iter_mut().for_each(|puff| puff.y -= by);
                self.marks.iter_mut().for_each(|mark| mark.1 -= by);
            }
            _ => {}
        }
    }

    /// Goes on by one step of the race, with what happened in it.
    pub fn step(&mut self, race: &Race, is_braking: bool) {
        for event in &race.events {
            self.take(*event, race);
        }
        self.message_left = (self.message_left - STEP).max(0.0);
        for points in &mut self.points {
            points.age += STEP;
        }
        self.points.retain(|points| points.age < POINTS);
        for puff in &mut self.puffs {
            puff.age += STEP;
            puff.x += puff.across * STEP;
            puff.y += puff.along * STEP;
        }
        self.puffs.retain(|puff| puff.age < puff.life);
        let (x, y) = (race.place.x, race.place.y);
        let is_sliding = matches!(race.motion, Motion::Skid { .. } | Motion::Spin { .. });
        if race.speed > 60.0 && (is_sliding || is_braking) {
            self.mark(x - 5.0, y - 8.0);
            self.mark(x + 5.0, y - 8.0);
            if is_sliding && self.random.chance(30) {
                self.puff(Look::Smoke, x, y - 9.0, 14.0);
            }
        }
        if race.speed > 60.0 && race.is_on_grass() && self.random.chance(35) {
            self.puff(Look::Dust, x, y - 10.0, 20.0);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Effects, Look, Message, MOST_MARKS, MOST_POINTS, MOST_PUFFS};
    use crate::race::{tests::started, Event, Motion};

    #[test]
    fn effects_end_and_never_pile_up() {
        let mut effects = Effects::new(1);
        let mut race = started(1);
        race.speed = 300.0;
        race.motion = Motion::Skid { side: 1, time: 0.0, against: 0.0 };
        race.events = vec![Event::Crash, Event::Fuel(500), Event::Caught(100), Event::Passed(200, true)];
        for _ in 0..300 {
            effects.step(&race, true);
            assert!(effects.puffs.len() <= MOST_PUFFS && effects.marks.len() <= MOST_MARKS);
            assert!(effects.points.len() <= MOST_POINTS);
        }
        race.events.clear();
        race.motion = Motion::Drive;
        for _ in 0..200 {
            effects.step(&race, false);
        }
        assert!(effects.puffs.is_empty() && effects.points.is_empty());
        assert_eq!(effects.message(), &Message::None);
    }

    #[test]
    fn the_message_names_the_stage() {
        let mut effects = Effects::new(1);
        let mut race = started(1);
        race.stage = 7;
        race.events = vec![Event::Checkpoint(100)];
        effects.step(&race, false);
        assert_eq!(effects.text(), Some(format!("Stage 8: {}", race.here().name)));
        race.events = vec![Event::Passed(50, false)];
        effects.step(&race, false);
        assert!(effects.points.iter().all(|points| points.value == 100), "only what is close shows its points");
        assert!(effects.puffs.iter().all(|puff| puff.look != Look::Dust));
    }
}
