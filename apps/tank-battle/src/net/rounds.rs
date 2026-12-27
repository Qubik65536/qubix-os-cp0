//! A game in rounds, for the radio and infrared, which can't carry a battle that runs all the time. Both players plan
//! six orders of half a second each. A device plays them when it has both plans, and knows that the other side has its
//! own. So nobody goes on alone after a lost packet, and a game needs one short packet from each side for three seconds of
//! battle, and none at all while a player thinks.
//!
//! Over the radio every packet is answered by the program that sends it, up to four tries. Over infrared nobody does that,
//! so here a packet goes out again and again until the other side says that it has it. Both stop after a while, and go on
//! when the player asks: nothing is sent for long with nobody there.

use super::packet::{self, ROUND_ORDERS};
use crate::battle::{Battle, Order, Setup, STEPS_PER_SECOND};
use arcade::Random;
use std::collections::VecDeque;

/// How long an order lasts.
pub const ORDER_STEPS: u32 = STEPS_PER_SECOND / 2;
const ROUND_STEPS: u32 = ORDER_STEPS * ROUND_ORDERS as u32;
/// Between two tries over infrared. The rest is chosen at random, so that two devices don't keep meeting.
const REPEAT_MS: i32 = 450;
const REPEAT_SPREAD_MS: i32 = 450;
/// About 20 seconds.
const TRIES: u32 = 30;
/// An answer waits until the light of the packet has ended.
const ANSWER_MS: i32 = 60;
const MAX_ELAPSED_MS: u32 = 250;
/// So long a player may plan when the other one's plan is there. The word that somebody has left may be lost, or may not
/// go out at all, as the radio has to keep its pace, so the game ends on both sides by itself.
pub const PATIENCE_MS: u32 = 2 * 60 * 1000;
/// A plan from the last moment has so much longer to arrive.
const SENDING_MS: u32 = PATIENCE_MS + 20_000;
/// The one who waits stays until no plan can come any more. Its clock may have begun a round before that of the other
/// one. It is shorter than the time after which the relay ends by itself.
const WAITING_MS: u32 = PATIENCE_MS + 30_000;

pub type Orders = [Order; ROUND_ORDERS];

/// What the player waits for, or can do.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Planning,
    /// The plan is on its way, and the other side may not have it.
    Sending,
    /// The other side has the plan, and still thinks.
    Waiting,
    Playing,
    Over,
}

#[derive(Clone, Debug)]
pub struct Rounds {
    battle: Battle,
    player: usize,
    number: u16,
    plan: Vec<Order>,
    mine: Option<Orders>,
    theirs: Option<Orders>,
    /// The other side may be a round ahead.
    theirs_next: Option<packet::Round>,
    check: u16,
    playing: Option<u32>,
    due: u32,
    /// Plans that the other side may not have yet, the oldest first.
    outbox: VecDeque<packet::Round>,
    /// Nobody else repeats them.
    repeats: bool,
    until_repeat_ms: i32,
    tries: u32,
    /// The round whose plan a radio has now.
    on_its_way: Option<u16>,
    has_stopped: bool,
    /// How long one side has had the plan of the other one without playing it.
    waited_ms: u32,
    /// A round whose plan has to be answered, and when.
    answer: Option<(u16, i32)>,
    random: Random,
    has_diverged: bool,
}

impl Rounds {
    /// `repeats` is for a connection that says nothing about lost packets.
    pub fn new(setup: Setup, player: usize, repeats: bool, random: Random) -> Rounds {
        let battle = Battle::new(setup);
        let check = battle.checksum() as u16;
        Rounds {
            battle,
            player,
            number: 0,
            plan: Vec::new(),
            mine: None,
            theirs: None,
            theirs_next: None,
            check,
            playing: None,
            due: 0,
            outbox: VecDeque::new(),
            repeats,
            until_repeat_ms: 0,
            tries: 0,
            on_its_way: None,
            has_stopped: false,
            waited_ms: 0,
            answer: None,
            random,
            has_diverged: false,
        }
    }

    pub fn battle(&self) -> &Battle {
        &self.battle
    }

    /// From 1.
    pub fn number(&self) -> u32 {
        self.number as u32 + 1
    }

    pub fn plan(&self) -> &[Order] {
        &self.plan
    }

    pub fn phase(&self) -> Phase {
        if self.battle.outcome().is_some() {
            Phase::Over
        } else if self.playing.is_some() {
            Phase::Playing
        } else if self.mine.is_none() {
            Phase::Planning
        } else if !self.outbox.is_empty() {
            Phase::Sending
        } else {
            Phase::Waiting
        }
    }

    /// The other side doesn't answer, and nothing is sent until `retry`.
    pub fn has_stopped(&self) -> bool {
        self.has_stopped
    }

    /// The other player has made a plan for this round.
    pub fn is_other_ready(&self) -> bool {
        self.theirs.is_some()
    }

    pub fn waited_ms(&self) -> u32 {
        self.waited_ms
    }

    /// How long the game still waits here before it ends.
    pub fn patience_ms(&self) -> u32 {
        let most = match self.phase() {
            Phase::Sending => SENDING_MS,
            Phase::Waiting => WAITING_MS,
            _ => PATIENCE_MS,
        };
        most.saturating_sub(self.waited_ms)
    }

    pub fn problem(&self) -> Option<&'static str> {
        if self.has_diverged {
            return Some("The two games no longer agree. Please start a new one.");
        }
        match self.phase() {
            _ if self.patience_ms() > 0 => None,
            Phase::Planning => Some("The other player waited for 2 minutes, and no plan came from you."),
            Phase::Sending => Some("Your plan didn't arrive in time. The other player may have left."),
            Phase::Waiting => Some("No plan came in time. The other player may have left."),
            Phase::Playing | Phase::Over => None,
        }
    }

    /// Adds an order to the plan.
    pub fn add(&mut self, order: Order) -> bool {
        let takes = self.phase() == Phase::Planning && self.plan.len() < ROUND_ORDERS;
        if takes {
            self.plan.push(order);
        }
        takes
    }

    pub fn take_back(&mut self) -> bool {
        self.phase() == Phase::Planning && self.plan.pop().is_some()
    }

    /// Fires during the last order, or no longer. Without one the tank stands and fires.
    pub fn toggle_fire(&mut self) -> bool {
        if self.phase() != Phase::Planning {
            return false;
        }
        match self.plan.last_mut() {
            Some(last) => last.fire = !last.fire,
            None => self.plan.push(Order { direction: None, fire: true }),
        }
        true
    }

    /// Where the tank would be after each order, if nobody else moved.
    pub fn preview(&self) -> Vec<(i32, i32)> {
        let mut battle = self.battle.clone();
        let mut places = Vec::with_capacity(ROUND_ORDERS);
        for order in &self.plan {
            for step in 0..ORDER_STEPS {
                let mut orders = [Order::default(); 2];
                orders[self.player] = Order { fire: order.fire && step == 0, ..*order };
                battle.step(orders);
            }
            match &battle.tanks()[self.player] {
                Some(tank) => places.push((tank.x, tank.y)),
                None => break,
            }
        }
        places
    }

    /// The plan is done. What is missing of it, the tank stands still.
    pub fn commit(&mut self) -> bool {
        if self.phase() != Phase::Planning {
            return false;
        }
        let mut orders = Orders::default();
        orders[..self.plan.len()].copy_from_slice(&self.plan);
        self.mine = Some(orders);
        self.outbox.push_back(packet::Round { number: self.number, orders, check: self.check });
        self.retry();
        true
    }

    /// Sends again what the other side doesn't have.
    pub fn retry(&mut self) {
        self.has_stopped = false;
        self.tries = 0;
        self.until_repeat_ms = 0;
    }

    /// The other side has only now begun, and my first plan went by before.
    pub fn repeat_first(&mut self) {
        if let (0, Some(orders), None, true) = (self.number, self.mine, &self.theirs, self.outbox.is_empty()) {
            self.outbox.push_back(packet::Round { number: 0, orders, check: self.check });
            self.waited_ms = 0;
            self.retry();
        }
    }

    fn compare(&mut self, check: u16) {
        self.has_diverged |= check != self.check;
    }

    /// Plays the round once both sides have both plans.
    fn begin(&mut self) {
        if self.playing.is_none() && self.mine.is_some() && self.theirs.is_some() && self.outbox.is_empty() {
            self.playing = Some(0);
            self.due = 0;
        }
    }

    fn confirm(&mut self, number: u16) {
        if self.outbox.front().is_some_and(|front| front.number == number) {
            self.outbox.pop_front();
            // What the radio says about that packet comes later, and is for no other one.
            self.on_its_way = None;
            self.retry();
            self.begin();
        }
    }

    pub fn hear(&mut self, round: &packet::Round) {
        if self.repeats {
            self.answer = Some((round.number, ANSWER_MS));
        }
        // They can only plan a round when they have what I did in the one before.
        self.confirm(round.number.wrapping_sub(1));
        if round.number == self.number && self.theirs.is_none() {
            self.theirs = Some(round.orders);
            self.compare(round.check);
            self.begin();
        } else if round.number == self.number.wrapping_add(1) {
            self.theirs_next = Some(*round);
        }
    }

    pub fn hear_got(&mut self, number: u16) {
        self.confirm(number);
    }

    /// The other side has played this battle to its end, so it has every plan of mine.
    pub fn hear_end(&mut self) {
        self.confirm(self.number);
    }

    /// The other side has the plan of that round. A plan that it has shown to have by its own next one is done already.
    pub fn delivered(&mut self, number: u16) {
        if self.on_its_way == Some(number) {
            self.outbox.pop_front();
            self.on_its_way = None;
            self.begin();
        }
    }

    /// The plan of that round had no answer.
    pub fn lost(&mut self, number: u16) {
        if self.on_its_way == Some(number) {
            self.on_its_way = None;
            self.has_stopped = true;
        }
    }

    /// The connection had no room for the plan of that round. It goes out a little later.
    pub fn refused(&mut self, number: u16) {
        if self.on_its_way == Some(number) {
            self.on_its_way = None;
        }
    }

    /// The round whose plan has to be answered now.
    pub fn next_answer(&mut self) -> Option<u16> {
        let (number, wait) = self.answer?;
        (wait <= 0).then(|| {
            self.answer = None;
            // My own packet waits a little, so that the two don't meet.
            self.until_repeat_ms = self.until_repeat_ms.max(REPEAT_MS / 2);
            number
        })
    }

    /// The plan that has to go out now.
    pub fn next_packet(&mut self) -> Option<packet::Round> {
        let round = *self.outbox.front()?;
        if self.has_stopped || self.on_its_way.is_some() || self.until_repeat_ms > 0 {
            return None;
        }
        if self.repeats {
            self.tries += 1;
            self.has_stopped = self.tries >= TRIES;
            self.until_repeat_ms = REPEAT_MS + self.random.between(0, REPEAT_SPREAD_MS);
        } else {
            self.on_its_way = Some(round.number);
        }
        Some(round)
    }

    fn end_round(&mut self) {
        self.playing = None;
        self.waited_ms = 0;
        self.number = self.number.wrapping_add(1);
        self.plan.clear();
        self.mine = None;
        self.theirs = None;
        self.check = self.battle.checksum() as u16;
        if let Some(next) = self.theirs_next.take_if(|next| next.number == self.number) {
            self.theirs = Some(next.orders);
            self.compare(next.check);
        }
    }

    /// Lets time pass, and shows the battle after each step of a round that plays.
    pub fn tick(&mut self, elapsed_ms: u32, seen: &mut impl FnMut(&Battle)) {
        let elapsed = elapsed_ms.min(MAX_ELAPSED_MS);
        self.until_repeat_ms = (self.until_repeat_ms - elapsed as i32).max(0);
        if let Some((_, wait)) = &mut self.answer {
            *wait -= elapsed as i32;
        }
        match self.phase() {
            Phase::Playing | Phase::Over => {}
            phase => self.waited_ms += if phase == Phase::Waiting || self.is_other_ready() { elapsed } else { 0 },
        }
        let (Some(mine), Some(theirs), Some(_)) = (self.mine, self.theirs, self.playing) else { return };
        self.due += elapsed * STEPS_PER_SECOND;
        while self.due >= 1000 {
            self.due -= 1000;
            let Some(at) = self.playing else { return };
            let of = |orders: &Orders| {
                let order = orders[(at / ORDER_STEPS) as usize];
                // One shot for each order.
                Order { fire: order.fire && at.is_multiple_of(ORDER_STEPS), ..order }
            };
            self.battle.step(if self.player == 0 { [of(&mine), of(&theirs)] } else { [of(&theirs), of(&mine)] });
            seen(&self.battle);
            self.playing = Some(at + 1);
            if at + 1 == ROUND_STEPS {
                self.end_round();
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::battle::Mode;
    use arcade::Direction;

    fn pair(mode: Mode, repeats: bool) -> [Rounds; 2] {
        let setup = Setup { mode, map: 2, seed: 5 };
        [0, 1].map(|player| Rounds::new(setup, player, repeats, Random::new(player as u64 + 1)))
    }

    fn some_plan(random: &mut Random, rounds: &mut Rounds) {
        for _ in 0..random.below(8) {
            rounds.add(Order { direction: Some(Direction::ALL[random.below(4) as usize]), fire: random.chance(60) });
        }
        assert!(rounds.commit());
    }

    /// Plays over a connection that loses packets, as the program of the radio or as infrared would.
    fn play(repeats: bool, loss: u32, ms: u32) -> ([Rounds; 2], usize) {
        let mut random = Random::new(8);
        let mut games = pair(Mode::Coop, repeats);
        let mut thinks = [0i32; 2];
        let mut sent = 0;
        for _ in (0..ms).step_by(20) {
            for side in 0..2 {
                if games[side].phase() == Phase::Planning {
                    thinks[side] -= 20;
                    if thinks[side] <= 0 {
                        thinks[side] = random.between(100, 6000);
                        some_plan(&mut random, &mut games[side]);
                    }
                }
                games[side].tick(20, &mut |_| ());
                if let Some(number) = games[side].next_answer() {
                    if !random.chance(loss) {
                        games[1 - side].hear_got(number);
                    }
                }
                if let Some(round) = games[side].next_packet() {
                    sent += 1;
                    let arrives = !random.chance(loss);
                    if arrives {
                        games[1 - side].hear(&round);
                    }
                    if !repeats {
                        if arrives && !random.chance(loss) {
                            games[side].delivered(round.number)
                        } else {
                            games[side].lost(round.number)
                        }
                    }
                }
                // The player presses Enter.
                if games[side].has_stopped() {
                    games[side].retry();
                }
            }
        }
        (games, sent)
    }

    #[test]
    fn both_play_the_same_rounds_however_many_packets_are_lost() {
        for repeats in [false, true] {
            for loss in [0, 30, 60] {
                let (games, _) = play(repeats, loss, 200_000);
                assert!(games.iter().all(|game| game.problem().is_none()), "{repeats} {loss}");
                assert!(
                    games[0].number() > 10 || games[0].phase() == Phase::Over,
                    "{} rounds with {loss} % lost",
                    games[0].number()
                );
                assert!(games[0].number.abs_diff(games[1].number) <= 1);
                if games[0].number == games[1].number && games.iter().all(|game| game.playing.is_none()) {
                    assert_eq!(games[0].battle.checksum(), games[1].battle.checksum());
                }
            }
        }
    }

    #[test]
    fn over_the_radio_a_round_takes_one_packet_from_each_side() {
        let (games, sent) = play(false, 0, 120_000);
        let rounds = games.iter().map(|game| game.number() as usize).max().unwrap();
        assert!(sent <= 2 * rounds, "{sent} packets for {rounds} rounds");
    }

    #[test]
    fn with_nobody_there_the_sending_stops_until_the_player_asks() {
        for repeats in [false, true] {
            let mut game = pair(Mode::Duel, repeats).into_iter().next().unwrap();
            game.commit();
            let mut sent = 0;
            for _ in 0..6000 {
                game.tick(20, &mut |_| ());
                if game.next_packet().is_some() {
                    sent += 1;
                    if !repeats {
                        game.lost(0);
                    }
                }
            }
            assert!(game.has_stopped());
            assert_eq!(sent, if repeats { TRIES } else { 1 });
            game.retry();
            assert!(game.next_packet().is_some());
        }
    }

    #[test]
    fn a_plan_takes_six_orders_and_shows_where_it_leads() {
        let mut game = pair(Mode::Duel, false).into_iter().next().unwrap();
        let right = Order { direction: Some(Direction::Right), fire: false };
        assert!((0..6).all(|_| game.add(right)) && !game.add(right));
        assert!(game.toggle_fire() && game.plan()[5].fire);
        let places = game.preview();
        assert_eq!(places.len(), 6);
        assert!(places.windows(2).all(|pair| pair[1].0 >= pair[0].0) && places[5].0 > places[0].0);
        assert!(game.take_back() && game.plan().len() == 5);
        assert_eq!(game.battle().steps(), 0);
        assert!(game.commit() && !game.commit() && !game.add(right) && !game.toggle_fire() && !game.take_back());
        assert_eq!(game.phase(), Phase::Sending);
        assert_eq!(game.next_packet().unwrap().orders[5], Order::default());
        game.delivered(0);
        assert_eq!(game.phase(), Phase::Waiting);
    }

    #[test]
    fn nobody_waits_for_a_plan_without_an_end() {
        let [mut host, mut guest] = pair(Mode::Duel, false);
        host.commit();
        guest.hear(&host.next_packet().unwrap());
        host.delivered(0);
        let mut waited = 0;
        while guest.problem().is_none() {
            assert!(host.problem().is_none());
            host.tick(100, &mut |_| ());
            guest.tick(100, &mut |_| ());
            waited += 100;
        }
        assert_eq!(waited, PATIENCE_MS);
        // The one who waits stays a little longer, for a plan from the last moment.
        while host.problem().is_none() {
            host.tick(100, &mut |_| ());
            waited += 100;
        }
        assert_eq!(waited, WAITING_MS);
        // The next round starts anew.
        let [mut host, mut guest] = pair(Mode::Duel, false);
        host.commit();
        host.tick(100, &mut |_| ());
        guest.hear(&host.next_packet().unwrap());
        guest.tick(200, &mut |_| ());
        assert_eq!(guest.patience_ms(), PATIENCE_MS - 200);
        guest.commit();
        guest.next_packet();
        guest.delivered(0);
        (0..40).for_each(|_| guest.tick(100, &mut |_| ()));
        assert_eq!((guest.number(), guest.patience_ms()), (2, PATIENCE_MS));
    }

    #[test]
    fn nobody_plays_a_round_before_the_other_side_has_the_plan() {
        for repeats in [false, true] {
            let [mut host, mut guest] = pair(Mode::Duel, repeats);
            host.commit();
            guest.hear(&host.next_packet().unwrap());
            (0..PATIENCE_MS / 100 - 1).for_each(|_| guest.tick(100, &mut |_| ()));
            // In the last moment, and nobody is there any more. Enter doesn't change that.
            assert!(guest.problem().is_none() && guest.commit());
            let mut waited = PATIENCE_MS - 100;
            while guest.problem().is_none() {
                assert_eq!((guest.phase(), guest.number(), guest.battle().steps()), (Phase::Sending, 1, 0));
                if guest.next_packet().is_some() && !repeats {
                    guest.lost(0);
                }
                guest.retry();
                guest.tick(100, &mut |_| ());
                waited += 100;
            }
            assert!(waited == SENDING_MS && waited < WAITING_MS);
        }
    }

    #[test]
    fn a_game_goes_on_when_the_number_of_a_round_starts_over() {
        let mut games = pair(Mode::Coop, false);
        games.iter_mut().for_each(|game| game.number = u16::MAX);
        for number in [u16::MAX, 0, 1] {
            games.iter_mut().for_each(|game| assert!(game.commit()));
            let plans = games.each_mut().map(|game| game.next_packet().unwrap());
            assert!(plans.iter().all(|plan| plan.number == number));
            games[1].hear(&plans[0]);
            games[0].hear(&plans[1]);
            // The first side hears nothing of its plan, until the next one of the other side says it.
            games[1].delivered(number);
            (0..40).for_each(|_| games[1].tick(100, &mut |_| ()));
            assert!(games[1].commit());
            let next = games[1].outbox[0];
            games[0].hear(&next);
            (0..40).for_each(|_| games[0].tick(100, &mut |_| ()));
            assert_eq!(games[0].battle.checksum(), games[1].battle.checksum());
            // Both plan the next round anew.
            games[0].theirs = None;
            games[1].mine = None;
            games[1].outbox.clear();
        }
    }

    #[test]
    fn games_that_differ_say_so() {
        let mut game = pair(Mode::Duel, false).into_iter().next().unwrap();
        game.hear(&packet::Round { number: 0, orders: Orders::default(), check: game.check ^ 1 });
        assert!(game.problem().is_some());
    }

    #[test]
    fn packets_of_a_stranger_never_break_it() {
        let mut random = Random::new(12);
        let mut game = pair(Mode::Duel, true).into_iter().next().unwrap();
        for _ in 0..20_000 {
            let number =
                if random.chance(70) { game.number.wrapping_add(random.below(3) as u16) } else { random.bits() as u16 };
            game.hear(&packet::Round { number, orders: Orders::default(), check: game.check });
            game.hear_got(random.below(4) as u16);
            game.commit();
            game.tick(100, &mut |_| ());
            game.next_answer();
            game.next_packet();
            assert!(game.outbox.len() <= 2);
        }
    }
}
