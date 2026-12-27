//! A battle of two devices, from the first word to the end, over any connection. The guest asks to join, the host answers
//! with the map and the seed, and then both play: all the time over a fast connection, in rounds over a slow one.
//!
//! The host sends nothing before a guest asks. Over the radio it is the guest's key that sends.
//!
//! Each game of the two has a number, and the next one has the next number. A packet can only lead from a game to the one
//! after it, so one that comes late or twice never brings an earlier game back. In a game in rounds the host holds back
//! everything else until the guest has shown that it knows of the new game.

use super::live::Live;
use super::packet::{self, Foreign, Packet};
use super::rounds::{Phase, Rounds};
use super::transport::{Loss, News, Pace, Transport};
use crate::battle::{Battle, Order, Setup};
use arcade::Random;
use std::collections::VecDeque;

/// Between two tries to join, where nobody says that one was lost. The rest is random.
const JOIN_MS: i32 = 500;
const JOIN_SPREAD_MS: i32 = 300;
/// About 20 seconds.
const JOIN_TRIES: u32 = 30;
/// The guest's answer to a new game over infrared waits until the light of the packet has ended.
const GREETING_MS: i32 = 60;
/// The radio has brought the question, and the answer should be here by then, even if the host has just sent something.
const START_MS: i32 = 15_000;
const NO_AIRTIME: &str = "No airtime is left in this hour.";
const WRONG_CLOCK: &str = "The clocks differ by more than 10 minutes. Set both in Settings.";
const HEARD_ONLY: &str = "The host heard you, but no game began. Look at its screen.";
const OTHER_VERSION: &str = "The other device has another version of the game. Update Qubix OS on both.";
/// More news than this in one tick wait for the next one.
const MOST_NEWS: usize = 64;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Role {
    Host(Setup),
    Guest,
}

/// What the screen shows.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Status {
    /// The guest's connection isn't ready. That of a host over Bluetooth is only there with a guest, so a host waits at once.
    Opening,
    /// The host waits for a guest.
    Waiting,
    /// The guest asks to join.
    Asking,
    /// Nobody has answered, until `retry`.
    NoAnswer,
    Playing,
    /// Someone has won, and both can play again.
    Finished,
    Closed(String),
}

pub enum Game {
    Live(Box<Live>),
    Rounds(Box<Rounds>),
}

impl Game {
    pub fn battle(&self) -> &Battle {
        match self {
            Game::Live(live) => live.battle(),
            Game::Rounds(rounds) => rounds.battle(),
        }
    }

    fn problem(&self) -> Option<&'static str> {
        match self {
            Game::Live(live) => live.problem(),
            Game::Rounds(rounds) => rounds.problem(),
        }
    }
}

/// What a packet was that a connection answers for.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Sent {
    Join,
    /// The word that the game with that number begins.
    Start {
        session: u16,
    },
    /// The plan of a round, in the game with that number.
    Round {
        session: u16,
        number: u16,
    },
    Other,
}

/// The host's word that a new game begins, until the guest has it.
#[derive(Default)]
struct Announcement {
    /// Until it goes out the next time.
    wait_ms: i32,
    tries: u32,
    /// A radio has it now.
    is_on_its_way: bool,
    /// Nobody answered, and it stays here until the player asks.
    has_stopped: bool,
}

pub struct Duo {
    /// None as soon as the game is over, so that no socket and no radio is held behind the last screen.
    transport: Option<Box<dyn Transport>>,
    pace: Pace,
    role: Role,
    random: Random,
    is_open: bool,
    token: u16,
    session: u16,
    game: Option<Game>,
    /// The guest asks, in this many milliseconds again.
    joining: Option<i32>,
    tries: u32,
    announcement: Option<Announcement>,
    /// The guest answers a new game in this many milliseconds, where nobody else does.
    greeting: Option<i32>,
    /// The guest already asks for the next game, and this side still has to see the end of this one.
    is_asked_again: bool,
    sent: VecDeque<Sent>,
    closed: Option<String>,
    notice: Option<&'static str>,
}

impl Duo {
    pub fn new(transport: Box<dyn Transport>, role: Role, mut random: Random) -> Duo {
        let token = random.bits() as u16;
        let session = random.bits() as u16;
        Duo {
            pace: transport.pace(),
            transport: Some(transport),
            role,
            random,
            is_open: false,
            token,
            session,
            game: None,
            joining: (role == Role::Guest).then_some(0),
            tries: 0,
            announcement: None,
            greeting: None,
            is_asked_again: false,
            sent: VecDeque::new(),
            closed: None,
            notice: None,
        }
    }

    pub fn player(&self) -> usize {
        (self.role == Role::Guest) as usize
    }

    pub fn about(&self) -> String {
        self.transport.as_ref().map_or(String::new(), |transport| transport.about())
    }

    /// How long the radio holds the next packet back.
    pub fn wait_ms(&self) -> u32 {
        self.transport.as_ref().map_or(0, |transport| transport.wait_ms())
    }

    /// Whether a radio of a cap carries the game. Only that one answers for each packet.
    pub fn has_radio(&self) -> bool {
        self.pace == Pace::Answered
    }

    /// Something that the player should know, though the game goes on.
    pub fn notice(&self) -> Option<&'static str> {
        self.notice
    }

    /// The guest hasn't answered the word that a new game begins, until `retry`.
    pub fn is_unheard(&self) -> bool {
        self.announcement.as_ref().is_some_and(|word| word.has_stopped)
    }

    /// Changes what a host answers to those who look for one.
    pub fn relist(&mut self, here: &Packet) {
        if let Some(transport) = &mut self.transport {
            transport.relist(&here.encode());
        }
    }

    pub fn game(&self) -> Option<&Game> {
        self.game.as_ref()
    }

    pub fn rounds(&mut self) -> Option<&mut Rounds> {
        match &mut self.game {
            Some(Game::Rounds(rounds)) => Some(rounds),
            _ => None,
        }
    }

    fn is_finished(&self) -> bool {
        self.game.as_ref().is_some_and(|game| game.battle().outcome().is_some())
    }

    pub fn status(&self) -> Status {
        if let Some(why) = &self.closed {
            Status::Closed(why.clone())
        } else if !self.is_open && self.role == Role::Guest {
            Status::Opening
        } else if self.joining.is_some() {
            if self.tries > JOIN_TRIES {
                Status::NoAnswer
            } else {
                Status::Asking
            }
        } else if self.game.is_none() {
            Status::Waiting
        } else if self.is_finished() {
            Status::Finished
        } else {
            Status::Playing
        }
    }

    /// How often `tick` should run, in milliseconds.
    pub fn tick_interval(&self) -> Option<u32> {
        if self.closed.is_some() {
            return None;
        }
        match &self.game {
            Some(Game::Live(_)) => Some(33),
            Some(Game::Rounds(rounds)) if rounds.phase() == Phase::Playing => Some(33),
            // Something may arrive at any time.
            _ => Some(80),
        }
    }

    /// False when the connection didn't take it.
    fn send(&mut self, packet: &Packet, what: Sent) -> bool {
        let is_taken = self.transport.as_mut().is_some_and(|transport| transport.send(&packet.encode()));
        // News comes only about what was taken.
        if is_taken && self.pace == Pace::Answered {
            self.sent.push_back(what);
        }
        is_taken
    }

    /// The game is over, and the connection ends with it.
    fn close(&mut self, why: String) {
        self.closed.get_or_insert(why);
        self.transport = None;
    }

    /// Tells the other side that this one goes, and lets go of the connection.
    pub fn leave(&mut self) {
        if let Some(mut transport) = self.transport.take().filter(|_| self.game.is_some()) {
            transport.leave(&Packet::Leave { session: self.session }.encode());
        }
    }

    /// This side ends the game, so the other one should hear it.
    fn give_up(&mut self, why: &str) {
        self.leave();
        self.close(why.into());
    }

    /// Whether that is the number of this game, or of the one before or after it.
    fn is_beside(&self, session: u16) -> bool {
        session.wrapping_sub(self.session).wrapping_add(1) <= 2
    }

    fn begin(&mut self, setup: Setup) {
        let player = self.player();
        self.game = Some(match self.pace {
            Pace::Live => Game::Live(Box::new(Live::new(setup, player))),
            pace => Game::Rounds(Box::new(Rounds::new(
                setup,
                player,
                pace == Pace::Repeated,
                Random::new(self.random.bits() as u64),
            ))),
        });
        self.joining = None;
        self.greeting = None;
        self.is_asked_again = false;
        self.notice = None;
    }

    /// Whether that is the number of the game right after this one, also from 65535 to 0.
    fn is_next(&self, session: u16) -> bool {
        session == self.session.wrapping_add(1)
    }

    /// The host starts a game, with a new number and new random things in it.
    fn start(&mut self) {
        if let Role::Host(setup) = &mut self.role {
            setup.seed = self.random.bits();
            self.session = self.session.wrapping_add(1);
            let setup = *setup;
            self.begin(setup);
            self.announcement = None;
            self.answer();
        }
    }

    /// False when the connection didn't take it.
    fn send_start(&mut self) -> bool {
        let Role::Host(setup) = self.role else { return false };
        let session = self.session;
        self.send(&Packet::Start { token: self.token, session, setup }, Sent::Start { session })
    }

    /// Tells the guest which game goes on.
    fn answer(&mut self) {
        match self.pace {
            // The battle sends all the time, and a guest that doesn't know its number asks again.
            Pace::Live => _ = self.send_start(),
            _ if self.announcement.as_ref().is_some_and(|word| word.is_on_its_way) => {}
            _ => self.announcement = Some(Announcement::default()),
        }
    }

    /// Sends the word about a new game when it is due.
    fn announce(&mut self, elapsed_ms: u32) {
        let Some(word) = &mut self.announcement else { return };
        word.wait_ms = (word.wait_ms - elapsed_ms as i32).max(0);
        if word.wait_ms > 0 || word.is_on_its_way || word.has_stopped {
            return;
        }
        let is_taken = self.send_start();
        let wait_ms = JOIN_MS + self.random.between(0, JOIN_SPREAD_MS);
        let is_answered = self.pace == Pace::Answered;
        let Some(word) = &mut self.announcement else { return };
        if is_answered {
            word.is_on_its_way = is_taken;
        } else {
            word.tries += 1;
            word.wait_ms = wait_ms;
            word.has_stopped = word.tries >= JOIN_TRIES;
        }
    }

    fn ask(&mut self) {
        self.notice = None;
        self.joining = Some(0);
        self.tries = 0;
    }

    /// Enter, where the game waits for it: asks again, sends the plan again, or starts another game.
    pub fn retry(&mut self) {
        match self.status() {
            Status::NoAnswer => self.ask(),
            Status::Finished if self.role == Role::Guest => self.ask(),
            Status::Finished => self.start(),
            Status::Playing => {
                self.notice = None;
                if self.is_unheard() {
                    self.announcement = Some(Announcement::default());
                } else if let Some(rounds) = self.rounds() {
                    rounds.retry();
                }
            }
            _ => {}
        }
    }

    /// What the guest asks for. `after` is the last game that it knows.
    fn hear_join(&mut self, token: u16, after: Option<u16>) {
        if self.game.is_none() {
            self.token = token;
            // It may have played with this device before, and only takes the game after that one.
            self.session = after.unwrap_or(self.session);
            return self.start();
        }
        if token != self.token {
            return;
        }
        if after == Some(self.session) {
            if self.is_finished() {
                self.start();
            } else {
                self.is_asked_again = true;
                if let Some(rounds) = self.rounds() {
                    rounds.hear_end();
                }
            }
        } else if after.is_none_or(|after| after.wrapping_add(1) == self.session) {
            // The answer was lost.
            self.answer();
            if let Some(rounds) = self.rounds() {
                rounds.repeat_first();
            }
        }
    }

    fn hear_start(&mut self, session: u16, setup: Setup) {
        if self.game.is_none() || self.is_next(session) {
            self.session = session;
            self.begin(setup);
        }
        // The same word may come twice, as this answer may be lost.
        if self.pace == Pace::Repeated && session == self.session {
            self.greeting = Some(GREETING_MS);
        }
    }

    fn hear(&mut self, packet: Packet) {
        let from_guest = self.role != Role::Guest;
        let is_answer = match &packet {
            Packet::Live { session, by_guest, .. }
            | Packet::Round { session, by_guest, .. }
            | Packet::Got { session, by_guest, .. } => *by_guest == from_guest && *session == self.session,
            _ => false,
        };
        if is_answer {
            self.announcement = None;
        }
        match packet {
            Packet::Join { token, after } if from_guest => self.hear_join(token, after),
            Packet::Start { token, session, setup } if !from_guest && token == self.token => {
                self.hear_start(session, setup)
            }
            Packet::Live { session, by_guest, live: heard } if by_guest == from_guest => {
                if session != self.session {
                    // The host has begun the next game, and its word about that was lost.
                    if !from_guest && self.joining.is_none() && self.is_next(session) {
                        self.ask();
                    }
                } else if let Some(Game::Live(live)) = &mut self.game {
                    live.hear(&heard);
                }
            }
            Packet::Round { session, by_guest, round } if by_guest == from_guest && session == self.session => {
                if let Some(rounds) = self.rounds() {
                    rounds.hear(&round);
                }
            }
            Packet::Got { session, by_guest, number } if by_guest == from_guest && session == self.session => {
                if let (Some(number), Some(rounds)) = (number, self.rounds()) {
                    rounds.hear_got(number);
                }
            }
            // One side may have begun the next game already when the other one leaves.
            Packet::Leave { session } if self.game.is_some() && self.is_beside(session) => {
                self.close("The other player has left the game.".into());
            }
            _ => {}
        }
    }

    /// Says on both devices that they can't play together. A game that runs isn't disturbed.
    fn refuse(&mut self, foreign: Foreign) {
        match self.role {
            _ if self.game.is_some() => {}
            Role::Guest => self.close(OTHER_VERSION.into()),
            // Only a question is answered, so two hosts never go on answering each other.
            Role::Host(_) if foreign == Foreign::Join => {
                self.notice = Some(OTHER_VERSION);
                self.send(&Packet::Leave { session: self.session }, Sent::Other);
            }
            Role::Host(_) => {}
        }
    }

    fn settle(&mut self, loss: Option<Loss>) {
        let sent = self.sent.pop_front();
        if loss == Some(Loss::NoAirtime) {
            self.notice = Some(NO_AIRTIME);
        }
        match (sent, loss) {
            (Some(Sent::Join), None) => self.joining = self.joining.map(|_| START_MS),
            (Some(Sent::Join), Some(_)) => self.tries = JOIN_TRIES + 1,
            (Some(Sent::Start { session }), loss) if session == self.session => {
                if loss.is_none() {
                    self.announcement = None;
                } else if let Some(word) = &mut self.announcement {
                    (word.is_on_its_way, word.has_stopped) = (false, true);
                }
            }
            // Not that of a game before this one.
            (Some(Sent::Round { session, number }), loss) if session == self.session => {
                if let Some(rounds) = self.rounds() {
                    if loss.is_none() {
                        rounds.delivered(number)
                    } else {
                        rounds.lost(number)
                    }
                }
            }
            _ => {}
        }
    }

    fn listen(&mut self) {
        for _ in 0..MOST_NEWS {
            // It may end in the middle of the news.
            match self.transport.as_mut().and_then(|transport| transport.next()) {
                Some(News::Open) => self.is_open = true,
                Some(News::Heard(bytes)) => {
                    if let Some(packet) = Packet::decode(&bytes) {
                        self.hear(packet);
                    } else if let Some(foreign) = packet::foreign(&bytes) {
                        self.refuse(foreign);
                    }
                }
                Some(News::Delivered) => self.settle(None),
                Some(News::Lost(loss)) => self.settle(Some(loss)),
                // What was in that packet is lost for good, as the other side takes it for delivered.
                Some(News::WrongClock) if self.game.is_some() => self.give_up(WRONG_CLOCK),
                Some(News::WrongClock) => self.notice = Some(WRONG_CLOCK),
                // The other device goes as soon as it knows that they can't play, and that is no reason.
                Some(News::Closed(_)) if self.notice == Some(OTHER_VERSION) => self.close(OTHER_VERSION.into()),
                Some(News::Closed(why)) => self.close(why),
                None => return,
            }
        }
    }

    fn join(&mut self, elapsed_ms: u32) {
        let Some(wait) = self.joining.filter(|_| self.is_open && self.tries <= JOIN_TRIES) else { return };
        let wait = wait - elapsed_ms as i32;
        self.joining = Some(wait);
        if wait > 0 {
            return;
        }
        if self.pace == Pace::Answered {
            // The first time it goes out. After that the answer hasn't come in time.
            if self.tries > 0 {
                self.tries = JOIN_TRIES + 1;
                self.notice = self.notice.or(Some(HEARD_ONLY));
                return;
            }
            self.tries = 1;
            // Until the radio says what became of it.
            self.joining = Some(i32::MAX);
        } else {
            self.tries += 1;
            self.joining = Some(JOIN_MS + self.random.between(0, JOIN_SPREAD_MS));
        }
        let is_due = self.tries <= JOIN_TRIES;
        let after = self.game.is_some().then_some(self.session);
        if is_due && !self.send(&Packet::Join { token: self.token, after }, Sent::Join) && self.pace == Pace::Answered {
            self.ask();
        }
    }

    fn play(&mut self, elapsed_ms: u32, order: Order, seen: &mut impl FnMut(&Battle)) {
        self.announce(elapsed_ms);
        let (session, by_guest) = (self.session, self.role == Role::Guest);
        let is_known = self.announcement.is_none();
        let greets = self.greeting.take().and_then(|wait| {
            self.greeting = Some(wait - elapsed_ms as i32).filter(|wait| *wait > 0);
            self.greeting.is_none().then_some((Packet::Got { session, by_guest, number: None }, Sent::Other))
        });
        let mut out = Vec::new();
        match &mut self.game {
            Some(Game::Live(live)) => {
                if live.tick(elapsed_ms, order, seen) {
                    out.push((Packet::Live { session, by_guest, live: live.packet() }, Sent::Other));
                }
            }
            Some(Game::Rounds(rounds)) => {
                rounds.tick(elapsed_ms, seen);
                let answer = greets.or_else(|| {
                    let number = rounds.next_answer()?;
                    Some((Packet::Got { session, by_guest, number: Some(number) }, Sent::Other))
                });
                // One at a time: the light of the first has to end before the next.
                let plan = if answer.is_none() && is_known { rounds.next_packet() } else { None };
                out.extend(answer);
                out.extend(plan.map(|round| {
                    let what = Sent::Round { session, number: round.number };
                    (Packet::Round { session, by_guest, round }, what)
                }));
            }
            None => {}
        }
        for (packet, what) in &out {
            let is_taken = self.send(packet, *what);
            if let (false, Sent::Round { number, .. }, Some(rounds)) = (is_taken, what, self.rounds()) {
                rounds.refused(*number);
            }
        }
        if let Some(problem) = self.game.as_ref().and_then(Game::problem) {
            self.give_up(problem);
        } else if self.is_asked_again && self.is_finished() {
            self.start();
        }
    }

    /// Lets time pass. `order` is what the player's keys say now, and `seen` gets the battle after each step.
    pub fn tick(&mut self, elapsed_ms: u32, order: Order, seen: &mut impl FnMut(&Battle)) {
        if self.closed.is_some() {
            return;
        }
        self.listen();
        if self.closed.is_some() {
            return;
        }
        self.join(elapsed_ms);
        self.play(elapsed_ms, order, seen);
    }
}

#[cfg(test)]
pub mod tests {
    use super::super::ip::tests::local_host;
    use super::super::ip::Ip;
    use super::*;
    use crate::battle::tests::simple_player;
    use crate::battle::Mode;
    use arcade::Direction;
    use std::cell::RefCell;
    use std::rc::Rc;

    const SETUP: Setup = Setup { mode: Mode::Duel, map: 3, seed: 0 };

    /// What is on its way to each side, and the news about what each has sent.
    #[derive(Default)]
    struct Air {
        to: [VecDeque<News>; 2],
        sent: usize,
        loss: u32,
        random: Option<Random>,
        /// What gets lost for sure.
        swallows: Option<fn(&Packet) -> bool>,
        /// Everything that was sent, with the side that did.
        log: Vec<(usize, Packet)>,
    }

    /// A connection where nobody comes.
    struct Nobody;

    impl Transport for Nobody {
        fn pace(&self) -> Pace {
            Pace::Live
        }

        fn send(&mut self, _: &[u8]) -> bool {
            true
        }

        fn next(&mut self) -> Option<News> {
            None
        }
    }

    #[test]
    fn a_host_says_that_it_waits_and_a_guest_that_it_connects() {
        for (role, status) in [(Role::Host(SETUP), Status::Waiting), (Role::Guest, Status::Opening)] {
            let mut duo = Duo::new(Box::new(Nobody), role, Random::new(1));
            duo.tick(80, Order::default(), &mut |_| {});
            assert_eq!(duo.status(), status);
        }
    }

    struct Wire {
        air: Rc<RefCell<Air>>,
        side: usize,
        pace: Pace,
    }

    impl Transport for Wire {
        fn pace(&self) -> Pace {
            self.pace
        }

        fn send(&mut self, bytes: &[u8]) -> bool {
            let mut air = self.air.borrow_mut();
            air.sent += 1;
            let loss = air.loss;
            let packet = Packet::decode(bytes);
            let is_swallowed = air.swallows.zip(packet.as_ref()).is_some_and(|(swallows, packet)| swallows(packet));
            air.log.extend(packet.map(|packet| (self.side, packet)));
            let is_lost = air.random.get_or_insert(Random::new(2)).chance(loss) || is_swallowed;
            if !is_lost {
                air.to[1 - self.side].push_back(News::Heard(bytes.to_vec()));
            }
            if self.pace == Pace::Answered {
                air.to[self.side].push_back(if is_lost { News::Lost(Loss::NoAnswer) } else { News::Delivered });
            }
            true
        }

        fn next(&mut self) -> Option<News> {
            self.air.borrow_mut().to[self.side].pop_front()
        }
    }

    fn wired_through(air: &Rc<RefCell<Air>>, pace: Pace) -> [Duo; 2] {
        air.borrow_mut().to.iter_mut().for_each(|news| news.push_back(News::Open));
        [Role::Host(SETUP), Role::Guest].map(|role| {
            let side = (role == Role::Guest) as usize;
            Duo::new(Box::new(Wire { air: air.clone(), side, pace }), role, Random::new(side as u64 + 5))
        })
    }

    /// Two devices with a wire between them, for the screens' tests too.
    pub fn wired(pace: Pace, loss: u32) -> [Duo; 2] {
        wired_through(&Rc::new(RefCell::new(Air { loss, ..Air::default() })), pace)
    }

    fn run(duos: &mut [Duo; 2], ms: u32, random: &mut Random) {
        for _ in (0..ms).step_by(20) {
            for duo in duos.iter_mut() {
                let player = duo.player();
                let mut order = duo.game().map_or(Order::default(), |game| simple_player(game.battle(), player));
                // Two equal players on a mirrored map would never have a winner.
                if random.chance(10) {
                    order.direction = Some(Direction::ALL[random.below(4) as usize]);
                }
                if let Some(rounds) = duo.rounds() {
                    if rounds.phase() == Phase::Planning && random.chance(5) {
                        rounds.add(order);
                        rounds.add(order);
                        rounds.commit();
                    }
                }
                duo.tick(20, order, &mut |_| ());
                if duo.status() == Status::NoAnswer || duo.rounds().is_some_and(|rounds| rounds.has_stopped()) {
                    duo.retry();
                }
            }
        }
    }

    #[test]
    fn two_devices_meet_and_play_over_every_kind_of_connection() {
        for pace in [Pace::Live, Pace::Answered, Pace::Repeated] {
            for loss in [0, 25] {
                let mut duos = wired(pace, loss);
                let mut random = Random::new(1);
                run(&mut duos, 90_000, &mut random);
                for duo in &duos {
                    assert!(
                        matches!(duo.status(), Status::Playing | Status::Finished),
                        "{pace:?} {loss}: {:?}",
                        duo.status()
                    );
                    let battle = duo.game().unwrap().battle();
                    assert_eq!((battle.setup().map, battle.setup().mode), (3, Mode::Duel));
                    assert!(battle.steps() > 90, "{pace:?} {loss}: {}", battle.steps());
                }
                assert_eq!(duos[0].game().unwrap().battle().setup(), duos[1].game().unwrap().battle().setup());
            }
        }
    }

    #[test]
    fn a_host_alone_sends_nothing_and_a_guest_alone_stops() {
        for pace in [Pace::Live, Pace::Answered, Pace::Repeated] {
            let [mut host, mut guest] = wired(pace, 100);
            for _ in 0..3000 {
                host.tick(20, Order::default(), &mut |_| ());
                guest.tick(20, Order::default(), &mut |_| ());
            }
            assert_eq!((host.status(), guest.status()), (Status::Waiting, Status::NoAnswer));
            assert!(host.sent.is_empty() && host.tick_interval().is_some());
            guest.retry();
            assert_eq!(guest.status(), Status::Asking);
        }
    }

    #[test]
    fn a_receipt_that_comes_late_counts_for_its_own_plan_only() {
        let air = Rc::new(RefCell::new(Air::default()));
        let mut duos = wired_through(&air, Pace::Answered);
        let tick = |duos: &mut [Duo; 2], ms: u32| {
            for _ in (0..ms).step_by(20) {
                duos.iter_mut().for_each(|duo| duo.tick(20, Order::default(), &mut |_| ()));
            }
        };
        // What the radio of the host says about its own packets is taken away here, and comes later.
        let take_receipts = || air.borrow_mut().to[0].retain(|news| matches!(news, News::Heard(_)));
        tick(&mut duos, 200);
        assert!(duos[0].rounds().unwrap().commit());
        duos[0].tick(20, Order::default(), &mut |_| ());
        take_receipts();
        assert!(duos[1].rounds().unwrap().commit());
        tick(&mut duos, 4000);
        // The host can't know yet that the guest has its plan.
        assert_eq!((duos[0].rounds().unwrap().number(), duos[1].rounds().unwrap().number()), (1, 2));
        // The second plan of the guest says it.
        assert!(duos[1].rounds().unwrap().commit());
        tick(&mut duos, 4000);
        assert_eq!((duos[0].rounds().unwrap().number(), duos[1].rounds().unwrap().number()), (2, 2));
        air.borrow_mut().loss = 100;
        assert!(duos[0].rounds().unwrap().commit());
        duos[0].tick(20, Order::default(), &mut |_| ());
        take_receipts();
        air.borrow_mut().loss = 0;
        air.borrow_mut().to[0].extend([News::Delivered, News::Lost(Loss::NoAnswer)]);
        tick(&mut duos, 4000);
        assert!(duos[0].rounds().unwrap().has_stopped());
        duos[0].retry();
        tick(&mut duos, 4000);
        assert_eq!((duos[0].rounds().unwrap().number(), duos[1].rounds().unwrap().number()), (3, 3));
    }

    #[test]
    fn who_leaves_says_so() {
        let mut duos = wired(Pace::Live, 0);
        run(&mut duos, 1000, &mut Random::new(1));
        duos[0].leave();
        run(&mut duos, 100, &mut Random::new(1));
        assert_eq!(duos[1].status(), Status::Closed("The other player has left the game.".into()));
        assert_eq!(duos[1].tick_interval(), None);
    }

    #[test]
    fn a_game_that_is_over_holds_no_connection() {
        let ends: [fn(&mut Air); 3] = [
            |air| air.to[1].push_back(News::Closed("It broke.".into())),
            |air| air.to[1].push_back(News::WrongClock),
            |air| air.to[1].push_back(News::Heard(Packet::Leave { session: 0 }.encode())),
        ];
        for pace in [Pace::Live, Pace::Answered] {
            for end in ends {
                let air = Rc::new(RefCell::new(Air::default()));
                let mut duos = wired_through(&air, pace);
                duos.iter_mut().for_each(|duo| duo.session = u16::MAX);
                run(&mut duos, 1000, &mut Random::new(1));
                assert_eq!((duos[1].status(), Rc::strong_count(&air)), (Status::Playing, 3));
                end(&mut air.borrow_mut());
                duos[1].tick(20, Order::default(), &mut |_| ());
                // The last screen is still open.
                assert!(matches!(duos[1].status(), Status::Closed(_)));
                assert_eq!((Rc::strong_count(&air), duos[1].about()), (2, String::new()));
                duos[0].leave();
                assert_eq!(Rc::strong_count(&air), 1);
            }
        }
    }

    #[test]
    fn a_clock_that_is_wrong_is_said_where_the_packets_arrive() {
        let air = Rc::new(RefCell::new(Air { loss: 100, ..Air::default() }));
        let mut duos = wired_through(&air, Pace::Answered);
        duos.iter_mut().for_each(|duo| duo.tick(20, Order::default(), &mut |_| ()));
        // The program of the radio answers the question of the guest, and passes on that its time is wrong.
        air.borrow_mut().to = [[News::WrongClock].into(), [News::Delivered].into()];
        for _ in 0..START_MS / 20 + 2 {
            duos.iter_mut().for_each(|duo| duo.tick(20, Order::default(), &mut |_| ()));
        }
        assert_eq!((duos[0].status(), duos[0].notice()), (Status::Waiting, Some(WRONG_CLOCK)));
        assert_eq!((duos[1].status(), duos[1].notice()), (Status::NoAnswer, Some(HEARD_ONLY)));
        // With the clocks set, the same two screens go on.
        air.borrow_mut().loss = 0;
        duos[1].retry();
        run(&mut duos, 200, &mut Random::new(1));
        assert!(duos.iter().all(|duo| duo.status() == Status::Playing && duo.notice().is_none()));
        air.borrow_mut().to[1].push_back(News::WrongClock);
        run(&mut duos, 100, &mut Random::new(1));
        assert_eq!(duos[1].status(), Status::Closed(WRONG_CLOCK.into()));
        assert!(matches!(duos[0].status(), Status::Closed(_)));
    }

    #[test]
    fn both_can_ask_for_another_game() {
        for (pace, asks) in
            [(Pace::Live, 0), (Pace::Live, 1), (Pace::Answered, 0), (Pace::Answered, 1), (Pace::Repeated, 1)]
        {
            let mut duos = wired(pace, 0);
            let mut random = Random::new(9);
            for _ in 0..400 {
                run(&mut duos, 5_000, &mut random);
                if duos.iter().all(|duo| duo.status() == Status::Finished) {
                    break;
                }
            }
            let states = duos.each_ref().map(Duo::status);
            assert_eq!(
                states,
                [Status::Finished, Status::Finished],
                "{pace:?} {}",
                duos[0].game().unwrap().battle().steps()
            );
            let before = duos[0].session;
            duos[asks].retry();
            run(&mut duos, 2_000, &mut random);
            assert!(
                duos.iter().all(|duo| duo.status() == Status::Playing),
                "{pace:?} {:?} {:?}",
                duos[0].status(),
                duos[1].status()
            );
            assert!(duos[0].session == duos[1].session && duos[0].session != before);
        }
    }

    const PACES: [Pace; 3] = [Pace::Live, Pace::Answered, Pace::Repeated];

    /// Lets time pass with nobody at the keys.
    fn idle(duos: &mut [Duo; 2], ms: u32) {
        for _ in (0..ms).step_by(20) {
            duos.iter_mut().for_each(|duo| duo.tick(20, Order::default(), &mut |_| ()));
        }
    }

    fn steps(duo: &Duo) -> u32 {
        duo.game().map_or(0, |game| game.battle().steps())
    }

    /// Two who have just finished a game with that number.
    fn finished(air: &Rc<RefCell<Air>>, pace: Pace, session: u16) -> [Duo; 2] {
        let mut duos = wired_through(air, pace);
        duos[0].session = session.wrapping_sub(1);
        let mut random = Random::new(9);
        for _ in 0..400 {
            run(&mut duos, 5_000, &mut random);
            if duos.iter().all(|duo| duo.status() == Status::Finished) {
                break;
            }
        }
        assert!(duos.iter().all(|duo| duo.status() == Status::Finished && duo.session == session), "{pace:?}");
        duos
    }

    #[test]
    fn a_plan_that_comes_too_late_moves_neither_side() {
        for pace in [Pace::Answered, Pace::Repeated] {
            for editor in [0, 1] {
                for is_goodbye_lost in [false, true] {
                    // The seconds after the other plan at which the editor presses Enter. Contact is lost before.
                    for enter_s in [60, 119, 121] {
                        let air = Rc::new(RefCell::new(Air::default()));
                        let mut duos = wired_through(&air, pace);
                        idle(&mut duos, 1_000);
                        assert!(duos[1 - editor].rounds().unwrap().commit());
                        idle(&mut duos, 1_000);
                        air.borrow_mut().swallows = Some(if is_goodbye_lost {
                            |_| true
                        } else {
                            |packet| !matches!(packet, Packet::Leave { .. })
                        });
                        idle(&mut duos, (enter_s - 1) * 1_000);
                        let is_in_time = duos[editor].rounds().is_some_and(|rounds| rounds.commit())
                            && duos[editor].status() == Status::Playing;
                        assert_eq!(is_in_time, enter_s < 120, "{pace:?} {editor} {is_goodbye_lost} {enter_s}");
                        for _ in 0..100 {
                            duos[editor].retry();
                            idle(&mut duos, 1_000);
                        }
                        for duo in &duos {
                            assert!(matches!(duo.status(), Status::Closed(_)), "{pace:?} {editor} {:?}", duo.status());
                            assert_eq!(steps(duo), 0);
                        }
                    }
                }
            }
        }
    }

    #[test]
    fn a_plan_of_the_last_moment_still_arrives() {
        for pace in [Pace::Answered, Pace::Repeated] {
            let air = Rc::new(RefCell::new(Air::default()));
            let mut duos = wired_through(&air, pace);
            idle(&mut duos, 1_000);
            assert!(duos[0].rounds().unwrap().commit());
            idle(&mut duos, 119_000);
            assert!(duos[1].rounds().unwrap().commit());
            // It is lost for some time, and the player presses Enter.
            air.borrow_mut().swallows = Some(|_| true);
            idle(&mut duos, 15_000);
            air.borrow_mut().swallows = None;
            duos[1].retry();
            idle(&mut duos, 5_000);
            assert_eq!(duos.each_ref().map(steps), [90, 90], "{pace:?}");
            assert_eq!(duos[0].game().unwrap().battle().checksum(), duos[1].game().unwrap().battle().checksum());
        }
    }

    #[test]
    fn another_game_starts_on_both_sides_even_if_the_word_about_it_is_lost() {
        for pace in PACES {
            // The number starts over at 0.
            for session in [7, u16::MAX - 1, u16::MAX] {
                let air = Rc::new(RefCell::new(Air::default()));
                let mut duos = finished(&air, pace, session);
                // No word about the game of the host gets through, however long it tries.
                air.borrow_mut().swallows = Some(|packet| matches!(packet, Packet::Start { .. }));
                duos[0].retry();
                idle(&mut duos, 3_000);
                assert!(duos[1].status() != Status::Playing);
                if let Some(rounds) = duos[0].rounds() {
                    assert!(rounds.commit());
                }
                if pace != Pace::Live {
                    idle(&mut duos, 25_000);
                    assert!(duos[0].is_unheard() && duos[1].status() == Status::Finished);
                    // The plan of the host waits, and the word went out as often as the connection allows.
                    let next = duos[0].session;
                    let log = &air.borrow().log;
                    assert!(!log
                        .iter()
                        .any(|(_, packet)| matches!(packet, Packet::Round { session, .. } if *session == next)));
                    let words = log
                        .iter()
                        .filter(|(_, packet)| matches!(packet, Packet::Start { session, .. } if *session == next));
                    assert_eq!(words.count(), if pace == Pace::Answered { 1 } else { JOIN_TRIES as usize });
                }
                air.borrow_mut().swallows = None;
                duos[0].retry();
                run(&mut duos, 20_000, &mut Random::new(4));
                assert!(duos.iter().all(|duo| matches!(duo.status(), Status::Playing | Status::Finished)), "{pace:?}");
                assert_eq!(duos.each_ref().map(|duo| duo.session), [session.wrapping_add(1); 2]);
                assert!(duos.iter().all(|duo| steps(duo) > 0), "{pace:?}");
            }
        }
    }

    #[test]
    fn no_packet_of_an_earlier_game_brings_it_back_or_starts_another_one() {
        for pace in PACES {
            for session in [7, u16::MAX - 1, u16::MAX] {
                let air = Rc::new(RefCell::new(Air::default()));
                let mut duos = finished(&air, pace, session);
                let old = air.borrow().log.clone();
                let replay = |duos: &mut [Duo; 2], after: &str| {
                    let before = duos.each_ref().map(|duo| (duo.session, duo.status()));
                    // The words between the games, and some of those within one.
                    let words = old.iter().filter(|(_, packet)| {
                        matches!(packet, Packet::Join { .. } | Packet::Start { .. } | Packet::Got { number: None, .. })
                    });
                    for (side, packet) in words.chain(old.iter().rev().take(30)) {
                        air.borrow_mut().to[1 - side].push_back(News::Heard(packet.encode()));
                        idle(duos, 20);
                    }
                    idle(duos, 1_000);
                    assert_eq!(duos.each_ref().map(|duo| (duo.session, duo.status())), before, "{pace:?} {after}");
                };
                replay(&mut duos, "the end");
                duos[1].retry();
                idle(&mut duos, 2_000);
                assert!(duos.iter().all(|duo| duo.status() == Status::Playing), "{pace:?} {session}");
                assert_eq!(duos.each_ref().map(|duo| duo.session), [session.wrapping_add(1); 2]);
                replay(&mut duos, "the next start");
                // The game goes on after all that.
                let before = steps(&duos[0]);
                run(&mut duos, 20_000, &mut Random::new(3));
                assert!(duos.iter().all(|duo| steps(duo) > before), "{pace:?}");
            }
        }
    }

    #[test]
    fn who_leaves_while_the_other_one_starts_again_is_gone_there_too() {
        for pace in PACES {
            let air = Rc::new(RefCell::new(Air::default()));
            let mut duos = finished(&air, pace, u16::MAX);
            duos[0].retry();
            duos[1].leave();
            duos[0].tick(20, Order::default(), &mut |_| ());
            assert_eq!(duos[0].status(), Status::Closed("The other player has left the game.".into()), "{pace:?}");
        }
    }

    #[test]
    fn the_goodbye_of_any_other_game_ends_nothing() {
        let air = Rc::new(RefCell::new(Air::default()));
        let mut duos = wired_through(&air, Pace::Answered);
        idle(&mut duos, 200);
        let session = duos[1].session;
        for away in (2..=u16::MAX - 1).step_by(97).chain([2, 1 << 15, u16::MAX - 1]) {
            let other = session.wrapping_add(away);
            air.borrow_mut().to[1].push_back(News::Heard(Packet::Leave { session: other }.encode()));
            duos[1].tick(20, Order::default(), &mut |_| ());
        }
        assert_eq!(duos[1].status(), Status::Playing);
    }

    #[test]
    fn a_guest_who_has_seen_the_end_first_gets_the_next_game() {
        let air = Rc::new(RefCell::new(Air::default()));
        let mut duos = finished(&air, Pace::Answered, 3);
        // The host still has its last plan, as if the word that it arrived had been lost.
        let setup = duos[0].game().unwrap().battle().setup();
        duos[0].begin(setup);
        duos[0].rounds().unwrap().commit();
        air.borrow_mut().swallows = Some(|packet| matches!(packet, Packet::Round { .. }));
        idle(&mut duos, 200);
        duos[1].retry();
        idle(&mut duos, 200);
        assert!(duos[0].is_asked_again && duos[0].rounds().unwrap().phase() != Phase::Sending);
        assert_eq!(duos[1].status(), Status::Asking);
    }

    #[test]
    fn another_version_is_refused_on_both_sides_with_a_sentence() {
        use super::super::packet::tests::as_version;
        for pace in PACES {
            let air = Rc::new(RefCell::new(Air::default()));
            let mut duos = wired_through(&air, pace);
            // The host hears a question of the version after this one, and the guest hears the refusal of such a host.
            air.borrow_mut().to[0].push_back(News::Heard(as_version(3, &Packet::Join { token: 1, after: None })));
            duos[0].tick(20, Order::default(), &mut |_| ());
            assert_eq!((duos[0].status(), duos[0].notice()), (Status::Waiting, Some(OTHER_VERSION)));
            assert!(matches!(air.borrow().log[..], [(0, Packet::Leave { .. })]));
            // It answers nothing else, or two hosts would never end.
            air.borrow_mut().to[0].push_back(News::Heard(as_version(3, &Packet::Leave { session: 1 })));
            duos[0].tick(20, Order::default(), &mut |_| ());
            assert_eq!(air.borrow().log.len(), 1);
            air.borrow_mut().to[1] = [News::Open, News::Heard(as_version(3, &Packet::Leave { session: 1 }))].into();
            duos[1].tick(20, Order::default(), &mut |_| ());
            assert_eq!(duos[1].status(), Status::Closed(OTHER_VERSION.into()));
        }
        // Over the network the refusal goes to whoever has asked, and the host goes on waiting.
        let (host, address) = local_host();
        let mut host = Duo::new(Box::new(host), Role::Host(SETUP), Random::new(1));
        let guest = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        guest.set_read_timeout(Some(std::time::Duration::from_secs(5))).unwrap();
        guest.send_to(&as_version(3, &Packet::Join { token: 1, after: None }), address).unwrap();
        for _ in 0..200 {
            host.tick(20, Order::default(), &mut |_| ());
            if host.notice().is_some() {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        let mut buffer = [0; 64];
        let (length, _) = guest.recv_from(&mut buffer).unwrap();
        assert!(matches!(Packet::decode(&buffer[..length]), Some(Packet::Leave { .. })));
        assert_eq!((host.status(), host.notice()), (Status::Waiting, Some(OTHER_VERSION)));
    }

    #[test]
    fn a_game_runs_over_the_real_network_of_this_computer() {
        let (host, address) = local_host();
        let mut duos = [
            Duo::new(Box::new(host), Role::Host(SETUP), Random::new(1)),
            Duo::new(Box::new(Ip::join(address).unwrap()), Role::Guest, Random::new(2)),
        ];
        for _ in 0..150 {
            duos.iter_mut()
                .for_each(|duo| duo.tick(10, Order { direction: Some(Direction::Up), fire: true }, &mut |_| ()));
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        for duo in &duos {
            assert_eq!(duo.status(), Status::Playing);
            assert!(duo.game().unwrap().battle().steps() > 20);
        }
    }
}
