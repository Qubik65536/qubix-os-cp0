//! A battle of two devices, from the first word to the end, over any connection. The guest asks to join, the host answers
//! with the map and the seed, and then both play: all the time over a fast connection, in rounds over a slow one.
//!
//! The host sends nothing before a guest asks. Over the radio it is the guest's key that sends.

use super::live::Live;
use super::packet::Packet;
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
/// The radio has brought the question, and the answer should be here by then, even if the host has just sent something.
const START_MS: i32 = 15_000;
const NO_AIRTIME: &str = "No airtime is left in this hour.";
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
    Round,
    Other,
}

pub struct Duo {
    transport: Box<dyn Transport>,
    role: Role,
    random: Random,
    is_open: bool,
    token: u16,
    session: u16,
    game: Option<Game>,
    /// The guest asks, in this many milliseconds again.
    joining: Option<i32>,
    tries: u32,
    sent: VecDeque<Sent>,
    closed: Option<String>,
    notice: Option<&'static str>,
}

impl Duo {
    pub fn new(transport: Box<dyn Transport>, role: Role, mut random: Random) -> Duo {
        let token = random.bits() as u16;
        let session = random.bits() as u16;
        Duo {
            transport,
            role,
            random,
            is_open: false,
            token,
            session,
            game: None,
            joining: (role == Role::Guest).then_some(0),
            tries: 0,
            sent: VecDeque::new(),
            closed: None,
            notice: None,
        }
    }

    pub fn player(&self) -> usize {
        (self.role == Role::Guest) as usize
    }

    pub fn about(&self) -> String {
        self.transport.about()
    }

    /// How long the radio holds the next packet back.
    pub fn wait_ms(&self) -> u32 {
        self.transport.wait_ms()
    }

    /// Something that the player should know, though the game goes on.
    pub fn notice(&self) -> Option<&'static str> {
        self.notice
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

    fn send(&mut self, packet: &Packet, what: Sent) {
        if self.transport.pace() == Pace::Answered {
            self.sent.push_back(what);
        }
        self.transport.send(&packet.encode());
    }

    fn begin(&mut self, setup: Setup) {
        let player = self.player();
        self.game = Some(match self.transport.pace() {
            Pace::Live => Game::Live(Box::new(Live::new(setup, player))),
            pace => Game::Rounds(Box::new(Rounds::new(
                setup,
                player,
                pace == Pace::Repeated,
                Random::new(self.random.bits() as u64),
            ))),
        });
        self.joining = None;
        self.notice = None;
    }

    /// The host starts a game, with a new number and new random things in it.
    fn start(&mut self) {
        if let Role::Host(setup) = &mut self.role {
            setup.seed = self.random.bits();
            self.session = self.session.wrapping_add(1);
            let setup = *setup;
            self.begin(setup);
            self.answer();
        }
    }

    /// Tells the guest which game goes on.
    fn answer(&mut self) {
        if let Role::Host(setup) = self.role {
            self.send(&Packet::Start { token: self.token, session: self.session, setup }, Sent::Other);
        }
    }

    fn ask(&mut self) {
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
                if let Some(rounds) = self.rounds() {
                    rounds.retry();
                }
            }
            _ => {}
        }
    }

    fn hear(&mut self, packet: Packet) {
        let from_guest = self.role != Role::Guest;
        match packet {
            Packet::Join { token } if from_guest => {
                if self.game.is_none() || self.is_finished() && token == self.token {
                    self.token = token;
                    self.start();
                } else if token == self.token {
                    // The answer was lost.
                    self.answer();
                    if let Some(rounds) = self.rounds() {
                        rounds.repeat_first();
                    }
                }
            }
            Packet::Start { token, session, setup } if !from_guest && token == self.token => {
                // The same answer may come twice.
                if self.game.is_none() || session != self.session {
                    self.session = session;
                    self.begin(setup);
                }
            }
            Packet::Live { session, by_guest, live: heard } if by_guest == from_guest => {
                if session != self.session {
                    // The host has begun another game, and its word about that was lost.
                    if !from_guest && self.joining.is_none() && self.is_finished() {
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
                if let Some(rounds) = self.rounds() {
                    rounds.hear_got(number);
                }
            }
            Packet::Leave { session } if self.game.is_some() && session == self.session => {
                self.closed = Some("The other player has left the game.".into());
            }
            _ => {}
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
            (Some(Sent::Round), loss) => {
                if let Some(rounds) = self.rounds() {
                    if loss.is_none() {
                        rounds.delivered()
                    } else {
                        rounds.lost()
                    }
                }
            }
            _ => {}
        }
    }

    fn listen(&mut self) {
        for _ in 0..MOST_NEWS {
            match self.transport.next() {
                Some(News::Open) => self.is_open = true,
                Some(News::Heard(bytes)) => {
                    if let Some(packet) = Packet::decode(&bytes) {
                        self.hear(packet);
                    }
                }
                Some(News::Delivered) => self.settle(None),
                Some(News::Lost(loss)) => self.settle(Some(loss)),
                Some(News::Closed(why)) => self.closed = self.closed.take().or(Some(why)),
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
        if self.transport.pace() == Pace::Answered {
            // The first time it goes out. After that the answer hasn't come in time.
            if self.tries > 0 {
                self.tries = JOIN_TRIES + 1;
                return;
            }
            self.tries = 1;
            // Until the radio says what became of it.
            self.joining = Some(i32::MAX);
        } else {
            self.tries += 1;
            self.joining = Some(JOIN_MS + self.random.between(0, JOIN_SPREAD_MS));
        }
        if self.tries <= JOIN_TRIES {
            self.send(&Packet::Join { token: self.token }, Sent::Join);
        }
    }

    fn play(&mut self, elapsed_ms: u32, order: Order, seen: &mut impl FnMut(&Battle)) {
        let (session, by_guest) = (self.session, self.role == Role::Guest);
        let mut out = Vec::new();
        match &mut self.game {
            Some(Game::Live(live)) => {
                if live.tick(elapsed_ms, order, seen) {
                    out.push((Packet::Live { session, by_guest, live: live.packet() }, Sent::Other));
                }
            }
            Some(Game::Rounds(rounds)) => {
                rounds.tick(elapsed_ms, seen);
                let answer =
                    rounds.next_answer().map(|number| (Packet::Got { session, by_guest, number }, Sent::Other));
                // One at a time: the light of the first has to end before the next.
                let plan = if answer.is_none() { rounds.next_packet() } else { None };
                out.extend(answer);
                out.extend(plan.map(|round| (Packet::Round { session, by_guest, round }, Sent::Round)));
            }
            None => {}
        }
        out.iter().for_each(|(packet, what)| self.send(packet, *what));
        if let Some(problem) = self.game.as_ref().and_then(Game::problem) {
            self.closed = Some(problem.into());
        }
    }

    /// Lets time pass. `order` is what the player's keys say now, and `seen` gets the battle after each step.
    pub fn tick(&mut self, elapsed_ms: u32, order: Order, seen: &mut impl FnMut(&Battle)) {
        if self.closed.is_some() {
            return;
        }
        self.listen();
        self.join(elapsed_ms);
        self.play(elapsed_ms, order, seen);
    }

    /// Tells the other side that this one goes.
    pub fn leave(&mut self) {
        if self.closed.is_none() && self.game.is_some() {
            self.send(&Packet::Leave { session: self.session }, Sent::Other);
        }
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
    }

    /// A connection where nobody comes.
    struct Nobody;

    impl Transport for Nobody {
        fn pace(&self) -> Pace {
            Pace::Live
        }

        fn send(&mut self, _: &[u8]) {}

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

        fn send(&mut self, bytes: &[u8]) {
            let mut air = self.air.borrow_mut();
            air.sent += 1;
            let loss = air.loss;
            let is_lost = air.random.get_or_insert(Random::new(2)).chance(loss);
            if !is_lost {
                air.to[1 - self.side].push_back(News::Heard(bytes.to_vec()));
            }
            if self.pace == Pace::Answered {
                air.to[self.side].push_back(if is_lost { News::Lost(Loss::NoAnswer) } else { News::Delivered });
            }
        }

        fn next(&mut self) -> Option<News> {
            self.air.borrow_mut().to[self.side].pop_front()
        }
    }

    /// Two devices with a wire between them, for the screens' tests too.
    pub fn wired(pace: Pace, loss: u32) -> [Duo; 2] {
        let air = Rc::new(RefCell::new(Air { loss, ..Air::default() }));
        air.borrow_mut().to.iter_mut().for_each(|news| news.push_back(News::Open));
        [Role::Host(SETUP), Role::Guest].map(|role| {
            let side = (role == Role::Guest) as usize;
            Duo::new(Box::new(Wire { air: air.clone(), side, pace }), role, Random::new(side as u64 + 5))
        })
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
    fn who_leaves_says_so() {
        let mut duos = wired(Pace::Live, 0);
        run(&mut duos, 1000, &mut Random::new(1));
        duos[0].leave();
        run(&mut duos, 100, &mut Random::new(1));
        assert_eq!(duos[1].status(), Status::Closed("The other player has left the game.".into()));
        assert_eq!(duos[1].tick_interval(), None);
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
