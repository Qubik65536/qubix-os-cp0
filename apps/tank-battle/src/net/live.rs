//! A game that runs all the time on both devices, over the network or Bluetooth. Only the orders go between them, and
//! each device works out the same battle from the orders of both. A step waits until both orders for it are there.
//!
//! An order counts some steps after its key, so that it can arrive in time. How many adapts to the connection. Every
//! packet has all orders that the other side may not have yet, so a lost packet costs nothing by itself.

use super::packet;
use crate::battle::{Battle, Order, Setup, STEPS_PER_SECOND};

/// The steps from a key until it counts: at first, and at least and at most.
const FIRST_DELAY: usize = 4;
const MIN_DELAY: usize = 3;
const MAX_DELAY: usize = 12;
/// A packet goes out with every second step.
const SEND_EVERY: u32 = 2;
/// How often both compare their battles.
const CHECK_EVERY: u32 = STEPS_PER_SECOND;
/// So many steps without a wait, and the delay becomes shorter again.
const CALM: u32 = 15 * STEPS_PER_SECOND;
/// Nothing for so long, and the other side is gone.
const GONE_MS: u32 = 10_000;
/// What a longer break of this device counts at most.
const MAX_ELAPSED_MS: u32 = 250;

#[derive(Clone, Debug)]
pub struct Live {
    battle: Battle,
    /// 0 for the host and 1 for the guest.
    player: usize,
    /// All orders from the first step on, mine and theirs.
    mine: Vec<Order>,
    theirs: Vec<Order>,
    /// The first of my orders that the other side doesn't have.
    confirmed: usize,
    delay: usize,
    calm: u32,
    /// The other side had no order of mine for its next step when it last wrote.
    is_awaited: bool,
    /// What the keys have said since the last order. A short press counts, even when no order is due at that moment.
    wanted: Order,
    /// In thousandths of a step.
    due: u32,
    beats: u32,
    their_lead: i8,
    my_lead: i8,
    /// The last compared step here and there.
    my_check: (u32, u32),
    their_check: (u32, u32),
    silent_ms: u32,
    waiting_ms: u32,
    has_diverged: bool,
}

impl Live {
    pub fn new(setup: Setup, player: usize) -> Live {
        Live {
            battle: Battle::new(setup),
            player,
            mine: Vec::new(),
            theirs: Vec::new(),
            confirmed: 0,
            delay: FIRST_DELAY,
            calm: 0,
            is_awaited: false,
            wanted: Order::default(),
            due: 0,
            beats: 0,
            their_lead: 0,
            my_lead: 0,
            my_check: (0, 0),
            their_check: (0, 0),
            silent_ms: 0,
            waiting_ms: 0,
            has_diverged: false,
        }
    }

    pub fn battle(&self) -> &Battle {
        &self.battle
    }

    /// How long the next step has been waiting for the other side.
    pub fn waiting_ms(&self) -> u32 {
        self.waiting_ms
    }

    /// Why the game can't go on.
    pub fn problem(&self) -> Option<&'static str> {
        if self.has_diverged {
            Some("The two games no longer agree. Please start a new one.")
        } else if self.silent_ms >= GONE_MS && self.battle.outcome().is_none() {
            Some("The other player is gone.")
        } else {
            None
        }
    }

    fn compare(&mut self) {
        let ((mine, sum), (theirs, their_sum)) = (self.my_check, self.their_check);
        self.has_diverged |= mine == theirs && sum != their_sum;
    }

    /// Whether the battle went one step on.
    fn step(&mut self, seen: &mut impl FnMut(&Battle)) -> bool {
        let at = self.battle.steps() as usize;
        let (Some(mine), Some(theirs)) = (self.mine.get(at), self.theirs.get(at)) else { return false };
        self.battle.step(if self.player == 0 { [*mine, *theirs] } else { [*theirs, *mine] });
        seen(&self.battle);
        // After the end the battle stands still, and nothing is left to compare.
        if self.battle.steps() as usize > at && self.battle.steps().is_multiple_of(CHECK_EVERY) {
            self.my_check = (self.battle.steps(), self.battle.checksum());
            self.compare();
        }
        true
    }

    fn beat(&mut self, now: Order, seen: &mut impl FnMut(&Battle)) {
        self.beats += 1;
        // The device that is ahead waits a little now and then, so that both wait for each other equally little.
        let ahead = (self.my_lead as i32 - self.their_lead as i32) / 2;
        if ahead >= 1 && self.beats.is_multiple_of(8) {
            return;
        }
        // One order for each step, and one more or less when the delay has changed.
        while self.mine.len() < self.battle.steps() as usize + self.delay {
            self.mine.push(std::mem::replace(&mut self.wanted, now));
        }
        if self.step(seen) {
            self.waiting_ms = 0;
            self.calm += 1;
            if self.calm >= CALM && self.delay > MIN_DELAY {
                self.delay -= 1;
                self.calm = 0;
            }
        } else {
            self.waiting_ms += 1000 / STEPS_PER_SECOND;
        }
    }

    /// Lets time pass with the keys that are down now, and shows the battle after each step. True when a packet should go out.
    pub fn tick(&mut self, elapsed_ms: u32, order: Order, seen: &mut impl FnMut(&Battle)) -> bool {
        // After the end it goes on for a while, as the other side may still need the last orders, or hear that it has all.
        if self.problem().is_some() || self.battle.outcome().is_some() && self.silent_ms >= GONE_MS {
            return false;
        }
        self.wanted =
            Order { direction: order.direction.or(self.wanted.direction), fire: order.fire || self.wanted.fire };
        self.silent_ms += elapsed_ms.min(MAX_ELAPSED_MS);
        self.due += elapsed_ms.min(MAX_ELAPSED_MS) * STEPS_PER_SECOND;
        let mut sends = false;
        while self.due >= 1000 {
            self.due -= 1000;
            self.beat(order, seen);
            sends |= self.beats.is_multiple_of(SEND_EVERY);
        }
        sends
    }

    pub fn packet(&self) -> packet::Live {
        let first = self.confirmed.min(self.mine.len());
        let end = self.mine.len().min(first + packet::MAX_ORDERS);
        packet::Live {
            at: self.battle.steps(),
            needs: self.theirs.len() as u32,
            lead: self.my_lead,
            first: first as u32,
            orders: self.mine[first..end].to_vec(),
            check: self.my_check,
        }
    }

    pub fn hear(&mut self, heard: &packet::Live) {
        self.silent_ms = 0;
        // A packet may be late, so nothing in it goes back.
        self.confirmed = self.confirmed.max((heard.needs as usize).min(self.mine.len()));
        let known = self.theirs.len();
        // Nobody is further ahead than the longest delay on both sides.
        let end =
            (heard.first as usize).saturating_add(heard.orders.len()).min(self.battle.steps() as usize + 4 * MAX_DELAY);
        if heard.first as usize <= known && end > known {
            self.theirs.extend(&heard.orders[known - heard.first as usize..end - heard.first as usize]);
        }
        // The other side waits, or soon will: from now on my orders have more time to arrive.
        let is_awaited = heard.at > 0 && heard.needs <= heard.at;
        if is_awaited {
            if !self.is_awaited && self.delay < MAX_DELAY {
                self.delay += 1;
            }
            self.calm = 0;
        }
        self.is_awaited = is_awaited;
        self.my_lead = (self.battle.steps() as i64 - heard.at as i64).clamp(-100, 100) as i8;
        self.their_lead = heard.lead;
        if heard.check.0 > self.their_check.0 {
            self.their_check = heard.check;
            self.compare();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::Mode;
    use arcade::{Direction, Random};

    fn setup(mode: Mode) -> Setup {
        Setup { mode, map: 1, seed: 99 }
    }

    /// Two devices with a connection that loses and delays packets, and clocks that differ. Returns both games and how
    /// many steps they waited.
    fn play(mode: Mode, seconds: u32, loss: u32, delay_ms: (i32, i32), slower: u32) -> ([Live; 2], u32) {
        let mut games = [Live::new(setup(mode), 0), Live::new(setup(mode), 1)];
        let mut random = Random::new(17);
        let mut on_the_way: Vec<(u32, usize, packet::Live)> = Vec::new();
        let mut orders = [Order::default(); 2];
        let mut waited = 0;
        for now in (0..seconds * 1000).step_by(10) {
            for side in 0..2 {
                if random.chance(3) {
                    orders[side] =
                        Order { direction: Some(Direction::ALL[random.below(4) as usize]), fire: random.chance(50) };
                }
                // One of them may miss some ticks.
                if side == 1 && slower > 0 && now / 10 % slower == 0 {
                    continue;
                }
                if games[side].tick(10, orders[side], &mut |_| ()) && !random.chance(loss) {
                    on_the_way.push((
                        now + random.between(delay_ms.0, delay_ms.1) as u32,
                        1 - side,
                        games[side].packet(),
                    ));
                }
                waited += (games[side].waiting_ms() > 0) as u32;
            }
            on_the_way.retain(|(at, to, packet)| {
                let is_there = *at <= now;
                if is_there {
                    games[*to].hear(packet);
                }
                !is_there
            });
        }
        (games, waited)
    }

    fn check_at(game: &Live, step: u32) -> u32 {
        // Played again from the orders alone.
        let mut battle = Battle::new(game.battle.setup());
        for at in 0..step as usize {
            let (mine, theirs) = (game.mine[at], game.theirs[at]);
            battle.step(if game.player == 0 { [mine, theirs] } else { [theirs, mine] });
        }
        battle.checksum()
    }

    #[test]
    fn both_see_the_same_battle_over_a_bad_connection() {
        for (mode, loss, delay, slower) in [
            (Mode::Duel, 0, (0, 2), 0),
            (Mode::Coop, 10, (5, 60), 0),
            (Mode::Duel, 30, (20, 250), 0),
            (Mode::Coop, 5, (10, 30), 40),
        ] {
            let (games, _) = play(mode, 60, loss, delay, slower);
            let steps = games[0].battle.steps().min(games[1].battle.steps());
            assert!(games.iter().all(|game| game.problem().is_none()));
            assert!(steps > 600 || games[0].battle.outcome().is_some(), "only {steps} steps with {loss} % lost");
            assert_eq!(check_at(&games[0], steps), check_at(&games[1], steps));
        }
    }

    #[test]
    fn a_good_network_waits_almost_never_and_a_key_counts_soon() {
        let (games, waited) = play(Mode::Coop, 30, 0, (1, 8), 0);
        assert!(waited < 60, "{waited}");
        assert!(games.iter().all(|game| game.delay <= 5));
    }

    #[test]
    fn a_short_press_between_two_steps_counts_once() {
        let mut game = Live::new(setup(Mode::Duel), 0);
        game.tick(5, Order { direction: None, fire: true }, &mut |_| ());
        assert!(game.mine.is_empty());
        (0..20).for_each(|_| _ = game.tick(5, Order::default(), &mut |_| ()));
        assert_eq!(game.mine.iter().filter(|order| order.fire).count(), 1);
    }

    #[test]
    fn a_device_with_a_slower_clock_doesnt_make_the_game_stutter() {
        let (games, waited) = play(Mode::Coop, 60, 0, (1, 8), 40);
        assert!(waited < 300, "{waited}");
        assert!(games.iter().all(|game| game.delay <= 6), "{} {}", games[0].delay, games[1].delay);
    }

    #[test]
    fn a_game_that_differs_ends_and_so_does_one_without_the_other_side() {
        let mut games = [Live::new(setup(Mode::Duel), 0), Live::new(Setup { seed: 1, ..setup(Mode::Duel) }, 1)];
        for _ in 0..600 {
            for side in 0..2 {
                games[side].tick(10, Order::default(), &mut |_| ());
                let packet = games[side].packet();
                games[1 - side].hear(&packet);
            }
        }
        assert!(games.iter().all(|game| game.problem().is_some_and(|text| text.contains("agree"))));
        let mut alone = Live::new(setup(Mode::Duel), 0);
        (0..1200).for_each(|_| _ = alone.tick(10, Order::default(), &mut |_| ()));
        assert_eq!(alone.problem(), Some("The other player is gone."));
        assert_eq!(alone.battle.steps(), 0);
        assert!(!alone.tick(10, Order::default(), &mut |_| ()));
    }

    #[test]
    fn no_packet_of_a_stranger_breaks_the_game() {
        let mut random = Random::new(4);
        let mut game = Live::new(setup(Mode::Duel), 0);
        for _ in 0..20_000 {
            let number = |random: &mut Random| if random.chance(50) { random.below(60) } else { random.bits() };
            let heard = packet::Live {
                at: number(&mut random),
                needs: number(&mut random),
                lead: random.bits() as i8,
                first: number(&mut random),
                orders: vec![Order::default(); random.below(packet::MAX_ORDERS as u32 + 1) as usize],
                check: (0, 0),
            };
            game.hear(&heard);
            game.tick(10, Order::default(), &mut |_| ());
            assert!(game.packet().orders.len() <= packet::MAX_ORDERS);
            assert!(game.theirs.len() <= game.battle.steps() as usize + 4 * MAX_DELAY);
        }
    }
}
