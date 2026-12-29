//! The traffic light: which ways are free, and the amber and red time between two of them that nobody can skip.

use arcade::STEP;

/// How long amber lasts, and how long all ways are red after it.
pub const AMBER: f32 = 1.4;
pub const ALL_RED: f32 = 0.6;
/// A green lasts at least so long, so that a slip of a key costs less.
const SHORTEST: f32 = 0.8;

/// The ways that are free at the same time. They never cross each other.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Phase {
    /// North and south, straight on.
    #[default]
    NsThrough,
    /// North and south, to the left.
    NsLeft,
    EwThrough,
    EwLeft,
}

impl Phase {
    #[cfg(test)]
    pub const ALL: [Phase; 4] = [Phase::NsThrough, Phase::NsLeft, Phase::EwThrough, Phase::EwLeft];

    pub fn is_ns(self) -> bool {
        matches!(self, Phase::NsThrough | Phase::NsLeft)
    }

    pub fn is_left(self) -> bool {
        matches!(self, Phase::NsLeft | Phase::EwLeft)
    }

    /// The phase that a lane needs.
    pub fn of(is_ns: bool, is_left: bool) -> Phase {
        match (is_ns, is_left) {
            (true, false) => Phase::NsThrough,
            (true, true) => Phase::NsLeft,
            (false, false) => Phase::EwThrough,
            (false, true) => Phase::EwLeft,
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Light {
    #[default]
    Red,
    Amber,
    Green,
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum State {
    Green(Phase),
    Amber(Phase),
    AllRed,
}

#[derive(Clone, Copy, Debug)]
pub struct Signal {
    state: State,
    /// The time since the state began.
    time: f32,
    /// What comes after the red. The last wish counts.
    wanted: Phase,
}

impl Signal {
    pub fn new(phase: Phase) -> Signal {
        Signal { state: State::Green(phase), time: SHORTEST, wanted: phase }
    }

    pub fn wanted(&self) -> Phase {
        self.wanted
    }

    /// The phase that is green now.
    pub fn green(&self) -> Option<Phase> {
        match self.state {
            State::Green(phase) => Some(phase),
            _ => None,
        }
    }

    pub fn light(&self, phase: Phase) -> Light {
        match self.state {
            State::Green(now) if now == phase => Light::Green,
            State::Amber(now) if now == phase => Light::Amber,
            _ => Light::Red,
        }
    }

    pub fn ask(&mut self, phase: Phase) {
        self.wanted = phase;
    }

    /// Goes on in time. After the red it waits until the crossing is empty. It says when a light changes.
    pub fn step(&mut self, is_empty: bool) -> bool {
        self.time += STEP;
        let next = match self.state {
            State::Green(phase) if phase != self.wanted && self.time >= SHORTEST => State::Amber(phase),
            State::Amber(_) if self.time >= AMBER => State::AllRed,
            State::AllRed if self.time >= ALL_RED && is_empty => State::Green(self.wanted),
            _ => return false,
        };
        (self.state, self.time) = (next, 0.0);
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use arcade::Random;

    fn greens(signal: &Signal) -> usize {
        Phase::ALL.iter().filter(|phase| signal.light(**phase) == Light::Green).count()
    }

    #[test]
    fn a_change_goes_through_amber_and_red() {
        let mut signal = Signal::new(Phase::NsThrough);
        signal.ask(Phase::EwThrough);
        signal.step(true);
        assert_eq!(signal.light(Phase::NsThrough), Light::Amber);
        let mut waited = 0.0;
        while signal.green().is_none() {
            assert_eq!(signal.light(Phase::EwThrough), Light::Red);
            signal.step(true);
            waited += STEP;
        }
        assert!((waited - AMBER - ALL_RED).abs() < 0.05, "{waited}");
        assert_eq!(signal.green(), Some(Phase::EwThrough));
    }

    #[test]
    fn no_order_of_keys_skips_the_amber_or_gives_two_greens() {
        let mut random = Random::new(2);
        let mut signal = Signal::new(Phase::EwLeft);
        let mut last = signal.green();
        let mut since_green = 0.0;
        for _ in 0..200_000 {
            if random.chance(4) {
                signal.ask(Phase::ALL[random.below(4) as usize]);
            }
            signal.step(random.chance(50));
            assert!(greens(&signal) <= 1);
            match signal.green() {
                Some(phase) if last.is_none() => {
                    assert!(since_green >= AMBER + ALL_RED - 0.05, "{since_green}");
                    last = Some(phase);
                }
                Some(phase) => assert_eq!(last, Some(phase), "a green never jumps to another way"),
                None => last = None,
            }
            since_green = if last.is_some() { 0.0 } else { since_green + STEP };
        }
    }

    #[test]
    fn a_crossing_that_is_not_empty_keeps_all_ways_red() {
        let mut signal = Signal::new(Phase::NsLeft);
        signal.ask(Phase::EwThrough);
        for _ in 0..600 {
            signal.step(false);
        }
        assert_eq!(greens(&signal), 0);
        signal.step(true);
        assert_eq!(signal.green(), Some(Phase::EwThrough));
    }

    #[test]
    fn a_wish_taken_back_in_time_changes_nothing() {
        let mut signal = Signal::new(Phase::NsThrough);
        signal.time = 0.0;
        signal.ask(Phase::EwThrough);
        signal.step(true);
        signal.ask(Phase::NsThrough);
        (0..100).for_each(|_| assert!(!signal.step(true)));
        assert_eq!(signal.green(), Some(Phase::NsThrough));
    }
}
