//! The show: the rockets, and the rhythm in which they rise by themselves, with a finale now and then. It knows no
//! screen and no keys, so a test can watch hours of it in a moment.

use arcade::Random;

use crate::particles::{Look, Particle, Pool, STEP};
use crate::patterns::{self, Colours, Effects, Pattern};
use crate::patterns::{BLUE, LIGHT_BLUE, ORANGE, SHELL_TONES};

/// How lively the show is, from calm to wild.
pub const PACES: [&str; 5] = ["Calm", "Gentle", "Lively", "Festive", "Wild"];
/// One beat of the show at each pace, in seconds.
const BEATS: [f32; PACES.len()] = [3.4, 2.3, 1.6, 1.1, 0.75];

/// More rockets in the air than these are left out.
pub const MAX_ROCKETS: usize = 28;
/// The longest list of rockets that wait for their moment. A grand finale has the most.
const MAX_CUES: usize = 96;
/// Where rockets may start, and how far their place moves with a key press.
pub const PLACES: (f32, f32) = (16.0, 304.0);
pub const PLACE_STEP: f32 = 8.0;
/// The line on which the boat of the user and the shore are.
const BOAT_LINE: f32 = 135.0;
const SHORE_LINE: f32 = 131.0;
/// In pixels a second, for each second.
const ROCKET_GRAVITY: f32 = 88.0;
/// A rocket bursts when it is nearly as slow as this, in pixels a second.
const BURST_SPEED: f32 = 14.0;
/// The highest and the lowest burst. The greeting is above.
const HEIGHTS: (f32, f32) = (52.0, 84.0);
/// The time from one finale to the next, in seconds of the show, and the quiet after one.
const FINALE_GAP: (f32, f32) = (60.0, 85.0);
const AFTER_FINALE: f32 = 5.0;
/// Of 100 shells, how many have the preferred colours: three for each other one, so that they are the most in every few
/// minutes, though a sweep has five of one kind.
const PREFERRED_SHELLS: u32 = 75;

/// The two colours that most shells of a palette have, so that it shows what its name says.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Preferred {
    /// All six colours have the same chance, as they are near the two in the name.
    None,
    /// The slate blue and the orange of Qubix, which aren't among the six.
    Qubix,
    /// The first two of the six, and the first one most.
    FirstTwo,
}

#[derive(Clone, Copy, Debug)]
pub struct Rocket {
    pub x: f32,
    pub y: f32,
    vx: f32,
    vy: f32,
    pub drawn_x: f32,
    pub drawn_y: f32,
    pub pattern: Pattern,
    pub colours: Colours,
}

/// A rocket that waits for its moment.
#[derive(Clone, Copy, Debug)]
struct Cue {
    /// In seconds from now.
    wait: f32,
    /// Where it starts, and how far to the side it bursts.
    x: f32,
    lean: f32,
    height: f32,
    from_boat: bool,
    pattern: Pattern,
    colours: Colours,
}

/// What the automatic show does in one go.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Figure {
    Single,
    /// Two of a kind, left and right.
    Pair,
    /// Several from one place, spread like a hand.
    Fan,
    /// One after the other, along the shore.
    Sweep,
    /// Two different ones, the second higher.
    Answer,
}

pub struct Show {
    pub pool: Pool,
    pub rockets: Vec<Rocket>,
    pub effects: Effects,
    cues: Vec<Cue>,
    random: Random,
    /// Seconds until the next figure, and until the next finale.
    next: f32,
    finale: f32,
    /// Where the rockets of the user start.
    pub place: f32,
    /// The colours that most shells have.
    pub preferred: Preferred,
    last_pattern: Pattern,
}

impl Show {
    pub fn new(random: Random) -> Show {
        let mut show = Show {
            pool: Pool::new(),
            rockets: Vec::with_capacity(MAX_ROCKETS),
            effects: Effects::new(),
            cues: Vec::with_capacity(MAX_CUES),
            random,
            next: 0.3,
            finale: 0.0,
            place: 160.0,
            preferred: Preferred::None,
            last_pattern: Pattern::Willow,
        };
        show.finale = show.random.range(FINALE_GAP.0, FINALE_GAP.1);
        show
    }

    /// Nothing is in the air or on its way there.
    pub fn is_quiet(&self) -> bool {
        self.pool.is_empty() && self.rockets.is_empty() && self.cues.is_empty() && self.effects.flashes.is_empty()
    }

    /// One of the ways to use the two colours of Qubix: one of them, both in one shell, or stars of one with trails of the
    /// other.
    fn qubix_colours(&mut self) -> Colours {
        let (first, second, trail) = match self.random.below(6) {
            0 => (LIGHT_BLUE, LIGHT_BLUE, None),
            1 => (ORANGE, ORANGE, None),
            2 => (LIGHT_BLUE, ORANGE, None),
            3 => (ORANGE, LIGHT_BLUE, None),
            4 => (LIGHT_BLUE, LIGHT_BLUE, Some(ORANGE)),
            _ => (ORANGE, ORANGE, Some(BLUE)),
        };
        Colours { first, second, trail }
    }

    /// The first colour of the palette alone, or in one of three shells with the second one. That one has no shells of its
    /// own, as in Red-Gold many patterns have gold stars anyway, and the sky would be more gold than red.
    fn first_two(&mut self) -> Colours {
        Colours { first: 0, second: u8::from(self.random.below(3) == 0), trail: None }
    }

    /// The colours of a shell: the preferred ones, or two different ones of the palette.
    fn colours(&mut self) -> Colours {
        if self.preferred != Preferred::None && self.random.chance(PREFERRED_SHELLS) {
            return if self.preferred == Preferred::Qubix { self.qubix_colours() } else { self.first_two() };
        }
        let first = self.random.below(SHELL_TONES as u32) as u8;
        let second = (first + 1 + self.random.below(SHELL_TONES as u32 - 1) as u8) % SHELL_TONES;
        Colours { first, second, trail: None }
    }

    /// Any pattern but the last one, so that two in a row differ.
    fn pattern(&mut self) -> Pattern {
        let mut pattern = Pattern::ALL[self.random.below(Pattern::ALL.len() as u32) as usize];
        if pattern == self.last_pattern {
            let next = Pattern::ALL.iter().position(|other| *other == pattern).map_or(0, |at| at + 1);
            pattern = Pattern::ALL[next % Pattern::ALL.len()];
        }
        self.last_pattern = pattern;
        pattern
    }

    fn cue(&mut self, wait: f32, x: f32, lean: f32, height: f32, pattern: Pattern, colours: Colours) {
        if self.cues.len() < MAX_CUES {
            let x = x.clamp(PLACES.0, PLACES.1);
            self.cues.push(Cue { wait, x, lean, height, from_boat: false, pattern, colours });
        }
    }

    fn rise(&mut self, cue: Cue) {
        if self.rockets.len() >= MAX_ROCKETS {
            return;
        }
        let y = if cue.from_boat { BOAT_LINE } else { SHORE_LINE };
        // As fast as it takes to be nearly out of speed at the height of the burst.
        let speed = (2.0 * ROCKET_GRAVITY * (y - cue.height) + BURST_SPEED * BURST_SPEED).sqrt();
        let seconds = (speed - BURST_SPEED) / ROCKET_GRAVITY;
        self.rockets.push(Rocket {
            x: cue.x,
            y,
            vx: cue.lean / seconds,
            vy: -speed,
            drawn_x: cue.x,
            drawn_y: y,
            pattern: cue.pattern,
            colours: cue.colours,
        });
        self.effects.launches += 1;
    }

    /// The user launches a rocket from the boat: a pattern, or any one. Returns the pattern, or None when the sky has
    /// all the rockets that it may have.
    pub fn launch(&mut self, pattern: Option<Pattern>) -> Option<Pattern> {
        if self.rockets.len() >= MAX_ROCKETS {
            return None;
        }
        let pattern = pattern.unwrap_or_else(|| self.pattern());
        let colours = self.colours();
        let height = self.random.range(HEIGHTS.0, HEIGHTS.1 - 12.0);
        // It leans to the middle at the edges, so that the burst is all on the screen.
        let lean = (self.place.clamp(48.0, 272.0) - self.place) * 0.7 + self.random.range(-8.0, 8.0);
        self.rise(Cue { wait: 0.0, x: self.place, lean, height, from_boat: true, pattern, colours });
        Some(pattern)
    }

    fn figure(&mut self, figure: Figure, wait: f32) {
        let pattern = self.pattern();
        let colours = self.colours();
        let height = self.random.range(HEIGHTS.0, HEIGHTS.1);
        match figure {
            Figure::Single => {
                let (x, lean) = (self.random.range(50.0, 270.0), self.random.range(-14.0, 14.0));
                self.cue(wait, x, lean, height, pattern, colours);
            }
            Figure::Pair => {
                let side = self.random.range(52.0, 100.0);
                self.cue(wait, 160.0 - side, -6.0, height, pattern, colours);
                self.cue(wait, 160.0 + side, 6.0, height, pattern, colours);
            }
            Figure::Fan => {
                let x = self.random.range(110.0, 210.0);
                for number in 0..5 {
                    let from_middle = number as f32 - 2.0;
                    let height = height.min(62.0) + 5.0 * from_middle * from_middle;
                    let colours = if number % 2 == 0 { colours } else { colours.swapped() };
                    // Small ones, or five bursts would be one.
                    let pattern = [Pattern::Crossette, Pattern::Ring][(number % 2) as usize];
                    self.cue(wait, x, from_middle * 44.0, height, pattern, colours);
                }
            }
            Figure::Sweep => {
                let to_right = self.random.chance(50);
                for number in 0..5 {
                    let along = if to_right { number } else { 4 - number } as f32;
                    self.cue(wait + 0.22 * number as f32, 40.0 + 60.0 * along, 0.0, height, pattern, colours);
                }
            }
            Figure::Answer => {
                let x = self.random.range(80.0, 240.0);
                let other = self.pattern();
                self.cue(wait, x - 30.0, -14.0, 80.0, pattern, colours);
                self.cue(wait + 0.45, x + 30.0, 14.0, 54.0, other, colours.swapped());
            }
        }
    }

    /// Lines up a finale of about ten seconds, and returns when its last rocket rises.
    fn line_up_finale(&mut self, start: f32) -> f32 {
        self.figure(Figure::Sweep, start);
        for beat in 0..5 {
            let wait = start + 1.7 + beat as f32 * 0.62;
            self.figure(if beat % 2 == 0 { Figure::Pair } else { Figure::Single }, wait);
        }
        self.figure(Figure::Fan, start + 5.1);
        for number in 0..10 {
            self.figure(Figure::Single, start + 6.0 + number as f32 * 0.2);
        }
        // It ends with gold that hangs over the whole sky.
        let end = start + 8.6;
        for (x, height) in [(70.0, 56.0), (160.0, 44.0), (250.0, 56.0)] {
            let colours = self.colours();
            self.cue(end, x, 0.0, height, Pattern::Willow, colours);
        }
        end
    }

    /// The finale of the show.
    pub fn finale(&mut self) {
        self.cues.clear();
        let end = self.line_up_finale(0.0);
        self.next = end + AFTER_FINALE;
        self.finale = end + self.random.range(FINALE_GAP.0, FINALE_GAP.1);
    }

    /// The finale of midnight, three times as long. It begins and ends with the new year in the sky.
    pub fn grand_finale(&mut self, year: Option<u16>) {
        self.cues.clear();
        let opening = year.map_or(Pattern::Chrysanthemum, Pattern::Year);
        let colours = self.colours();
        self.cue(0.0, 160.0, 0.0, 62.0, opening, colours);
        self.cue(0.0, 40.0, 0.0, 58.0, Pattern::Willow, colours);
        self.cue(0.0, 280.0, 0.0, 58.0, Pattern::Willow, colours);
        let second = self.line_up_finale(3.8);
        let third = self.line_up_finale(second + 1.6);
        // The year stands alone, after the gold has gone.
        let end = third + 4.6;
        self.cue(end, 160.0, 0.0, 62.0, opening, colours.swapped());
        self.next = end + AFTER_FINALE;
        self.finale = end + self.random.range(FINALE_GAP.0, FINALE_GAP.1);
    }

    /// Drops what the automatic show had lined up.
    pub fn stop(&mut self) {
        self.cues.clear();
        self.next = 0.4;
    }

    fn direct(&mut self, pace: usize) {
        self.finale -= STEP;
        self.next -= STEP;
        if self.next > 0.0 {
            return;
        }
        if self.finale <= 0.0 {
            return self.finale();
        }
        let figure = match self.random.below(100) {
            0..46 => Figure::Single,
            46..64 => Figure::Pair,
            64..82 => Figure::Answer,
            82..92 => Figure::Sweep,
            _ => Figure::Fan,
        };
        self.figure(figure, 0.0);
        // A figure of several gets a longer rest, and now and then the sky stays dark for a beat.
        let beats = match figure {
            Figure::Single => 1.0,
            Figure::Pair | Figure::Answer => 1.5,
            Figure::Sweep | Figure::Fan => 2.0,
        } + if self.random.chance(15) { 1.0 } else { 0.0 };
        self.next = beats * BEATS[pace.min(BEATS.len() - 1)];
    }

    fn step_rockets(&mut self) {
        let mut at = 0;
        while at < self.rockets.len() {
            let rocket = &mut self.rockets[at];
            rocket.vy += ROCKET_GRAVITY * STEP;
            rocket.x += rocket.vx * STEP;
            rocket.y += rocket.vy * STEP;
            let rocket = *rocket;
            if rocket.vy > -BURST_SPEED {
                self.rockets.swap_remove(at);
                let place = (rocket.x, rocket.y);
                let (pool, random, effects) = (&mut self.pool, &mut self.random, &mut self.effects);
                patterns::burst(pool, random, effects, rocket.pattern, place, rocket.colours);
                continue;
            }
            if self.random.chance(55) {
                let (vx, life) = (self.random.range(-9.0, 9.0), self.random.range(0.25, 0.7));
                let spark =
                    Particle::new(rocket.x, rocket.y + 2.0, vx, rocket.vy * -0.06, life, rocket.colours.rocket());
                let (gravity, phase) = (34.0, self.random.unit());
                self.pool.add(Particle { gravity, phase, bright: 0.6, look: Look::Glitter, ..spark });
            }
            at += 1;
        }
    }

    /// Moves everything by one step. Without the automatic show only what is lined up goes on.
    pub fn step(&mut self, automatic: bool, pace: usize) {
        if automatic {
            self.direct(pace);
        }
        let mut at = 0;
        while at < self.cues.len() {
            self.cues[at].wait -= STEP;
            if self.cues[at].wait <= 0.0 {
                let cue = self.cues.swap_remove(at);
                self.rise(cue);
            } else {
                at += 1;
            }
        }
        self.step_rockets();
        patterns::step(&mut self.pool, &mut self.random, &mut self.effects);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::particles::MAX_PARTICLES;
    use crate::patterns::EMBER;

    fn show(seed: u64) -> Show {
        Show::new(Random::new(seed))
    }

    fn steps(seconds: f32) -> usize {
        (seconds / STEP) as usize
    }

    #[test]
    fn the_show_goes_on_by_itself_at_every_pace_and_livelier_ones_have_more() {
        let mut before = 0;
        for (pace, name) in PACES.into_iter().enumerate() {
            let mut show = show(3);
            let mut dark = 0;
            let mut darkest = 0;
            for _ in 0..steps(600.0) {
                show.step(true, pace);
                dark = if show.is_quiet() { dark + 1 } else { 0 };
                darkest = darkest.max(dark);
            }
            assert!(show.effects.launches > before, "{name}: {}", show.effects.launches);
            assert!(darkest as f32 * STEP < 9.0, "{name}: dark for {} s", darkest as f32 * STEP);
            assert!(show.effects.bursts >= show.effects.launches - MAX_ROCKETS as u32);
            before = show.effects.launches;
        }
    }

    #[test]
    fn nothing_overflows_and_no_memory_is_taken_in_a_long_wild_show() {
        let mut show = show(9);
        let room = |show: &Show| {
            (show.pool.capacity(), show.rockets.capacity(), show.cues.capacity(), show.effects.flashes.capacity())
        };
        let before = room(&show);
        let mut most = 0;
        for step in 0..steps(900.0) {
            if step % 5 == 0 {
                show.launch(None);
            }
            if step % steps(120.0) == 0 {
                show.grand_finale(Some(2027));
            }
            show.step(true, PACES.len() - 1);
            assert!(show.pool.len() <= MAX_PARTICLES);
            assert!(show.rockets.len() <= MAX_ROCKETS && show.cues.len() <= MAX_CUES);
            most = most.max(show.pool.len());
        }
        assert_eq!(room(&show), before);
        assert!(most > MAX_PARTICLES / 2, "only {most} particles");
    }

    #[test]
    fn rockets_burst_at_their_height_on_the_screen() {
        let mut show = show(4);
        for place in [PLACES.0, 160.0, PLACES.1] {
            show.place = place;
            assert_eq!(show.launch(Some(Pattern::Peony)), Some(Pattern::Peony));
            let mut last = show.rockets[0];
            while let Some(rocket) = show.rockets.first() {
                last = *rocket;
                show.step(false, 0);
            }
            assert!(last.y > HEIGHTS.0 - 3.0 && last.y < HEIGHTS.1 + 3.0, "{}", last.y);
            assert!(last.x > 25.0 && last.x < 295.0, "{}", last.x);
        }
    }

    #[test]
    fn without_the_automatic_show_only_the_user_launches() {
        let mut show = show(5);
        for _ in 0..steps(60.0) {
            show.step(false, 4);
        }
        assert!(show.is_quiet() && show.effects.launches == 0);
        show.launch(None);
        for _ in 0..steps(10.0) {
            show.step(false, 4);
        }
        assert!(show.is_quiet() && show.effects.launches == 1 && show.effects.bursts >= 1);
    }

    #[test]
    fn a_finale_comes_now_and_then_and_a_grand_one_has_all_its_rockets() {
        let mut calm = show(6);
        let mut most = 0;
        for _ in 0..steps(100.0) {
            calm.step(true, 0);
            most = most.max(calm.cues.len());
        }
        assert!(most > 15, "no finale: {most} in line at most");
        let mut midnight = show(7);
        midnight.grand_finale(Some(2027));
        let lined_up = midnight.cues.len();
        assert!(lined_up > 40 && lined_up < MAX_CUES, "{lined_up}");
        let mut seconds = 0.0;
        while !midnight.is_quiet() {
            midnight.step(false, 0);
            seconds += STEP;
        }
        assert_eq!(midnight.effects.launches as usize, lined_up);
        assert!((20.0..45.0).contains(&seconds), "{seconds} s");
    }

    #[test]
    fn most_shells_of_the_qubix_palette_have_its_two_colours_and_the_rest_is_varied() {
        for (pace, seed) in [(0, 1), (1, 2), (2, 3), (4, 4), (1, 5), (1, 6)] {
            let mut show = show(seed);
            show.preferred = Preferred::Qubix;
            let mut before = 0;
            let mut seen: Vec<crate::patterns::Colours> = Vec::new();
            for _ in 0..steps(600.0) {
                show.step(true, pace);
                let risen = (show.effects.launches - before) as usize;
                before = show.effects.launches;
                let from = show.rockets.len().saturating_sub(risen);
                seen.extend(show.rockets[from..].iter().map(|rocket| rocket.colours));
            }
            let own: Vec<_> = seen.iter().filter(|colours| colours.is_qubix()).collect();
            assert!(own.len() * 10 >= seen.len() * 6, "pace {pace}: {} of {}", own.len(), seen.len());
            // Its rockets rise in the colour that they burst in, and the others with an ember.
            assert!(seen.iter().all(|shell| shell.rocket() == if shell.is_qubix() { shell.first } else { EMBER }));
            let tones = |colour: u8| own.iter().filter(|shell| shell.trail.is_none() && shell.first == colour).count();
            assert!(tones(LIGHT_BLUE) > 5 && tones(ORANGE) > 5, "one colour, or both");
            assert!(own.iter().any(|shell| shell.first == shell.second && shell.trail.is_none()));
            assert!(own.iter().any(|shell| shell.first != shell.second));
            assert!([BLUE, ORANGE].iter().all(|trail| own.iter().any(|shell| shell.trail == Some(*trail))));
            for tone in 0..SHELL_TONES {
                assert!(seen.iter().any(|shell| shell.first == tone), "no shell of colour {tone}");
            }
        }
        // The other palettes keep to their own colours.
        let mut other = show(1);
        assert!((0..500).all(|_| !other.colours().is_qubix()));
    }

    #[test]
    fn most_shells_have_the_first_two_colours_where_the_palette_prefers_them() {
        for seed in 1..5 {
            let mut show = show(seed);
            show.preferred = Preferred::FirstTwo;
            let shells: Vec<_> = (0..20_000).map(|_| show.colours()).collect();
            let count = |wanted: &dyn Fn(&Colours) -> bool| shells.iter().filter(|shell| wanted(shell)).count();
            let own = count(&|shell| shell.first < 2 && shell.second < 2);
            assert!((15_000..16_000).contains(&own), "{seed}: {own}");
            // Few have neither of the two, and each of the others still comes.
            let neither = count(&|shell| shell.first >= 2 && shell.second >= 2);
            assert!((1..2_500).contains(&neither), "{seed}: {neither}");
            let (alone, both) =
                (count(&|shell| shell.second == 0), count(&|shell| (shell.first, shell.second) == (0, 1)));
            assert!(alone > 9_000 && both > 4_500, "{seed}: {alone} and {both}");
            assert!((2..SHELL_TONES).all(|tone| count(&|shell| shell.first == tone) > 500));
        }
    }

    #[test]
    fn two_in_a_row_differ() {
        let mut show = show(8);
        let mut last = show.launch(None);
        for _ in 0..200 {
            show.rockets.clear();
            let next = show.launch(None);
            assert_ne!(next, last);
            last = next;
        }
    }

    #[test]
    fn a_full_sky_takes_no_more_rockets() {
        let mut show = show(2);
        assert_eq!((0..MAX_ROCKETS + 5).filter(|_| show.launch(None).is_some()).count(), MAX_ROCKETS);
    }
}
