//! Plays over the radio of a cap or over infrared, through the app that has the driver for it: Messages or Infrared,
//! started with `--relay`. They lie beside this program. The kit's relay.zig has the lines that both sides say.
//!
//! So the radio follows one set of rules, whoever uses it: the region that the user has confirmed, its power and its
//! airtime. This game can ask for a packet, and never for more.

use super::airtime::{Airtime, Gate};
use super::transport::{Loss, News, Pace, Transport};
use std::collections::VecDeque;
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::{channel, Receiver, Sender, TryRecvError};
use std::thread;
use std::time::{Duration, Instant};

/// Everyone who plays has the same name for the channel. The code in it tells the games apart.
const CHANNEL: &str = "tank-battle-game";
/// A code has so many digits. It keeps two games apart, and is no secret.
pub const CODE_LENGTH: usize = 6;
/// The other program ends by itself soon after its input has closed. One that hangs is ended after this long.
const END: Duration = Duration::from_secs(10);
const LETTERS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Radio,
    Infrared,
}

/// Base64 with the letters for addresses, without padding.
fn encode(bytes: &[u8]) -> String {
    let mut text = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let word = chunk.iter().enumerate().fold(0, |word, (index, byte)| word | (*byte as u32) << (16 - 8 * index));
        (0..=chunk.len()).for_each(|index| text.push(LETTERS[(word >> (18 - 6 * index)) as usize & 63] as char));
    }
    text
}

fn decode(text: &str) -> Option<Vec<u8>> {
    let mut bytes = Vec::with_capacity(text.len());
    for chunk in text.as_bytes().chunks(4) {
        let mut word = 0;
        for (index, letter) in chunk.iter().enumerate() {
            word |= (LETTERS.iter().position(|known| known == letter)? as u32) << (18 - 6 * index);
        }
        (1..chunk.len()).for_each(|index| bytes.push((word >> (24 - 8 * index)) as u8));
        if chunk.len() == 1 {
            return None;
        }
    }
    Some(bytes)
}

/// What a line of the other program says.
#[derive(Debug, PartialEq, Eq)]
enum Line {
    Ready(Option<Airtime>),
    Heard(Vec<u8>),
    /// A packet came whose time is too far from this clock.
    Old,
    Delivered,
    Failed(String),
    Problem(String),
}

fn read_line(line: &str, kind: Kind) -> Option<Line> {
    let (first, rest) = line.split_once(' ').unwrap_or((line, ""));
    match first {
        "ready" if kind == Kind::Infrared => Some(Line::Ready(None)),
        "ready" => Some(match Airtime::parse(rest) {
            Some(airtime) => Line::Ready(Some(airtime)),
            None => Line::Problem("Messages is of another version than this game.".into()),
        }),
        "heard" => decode(rest).map(Line::Heard),
        "old" => Some(Line::Old),
        "delivered" => Some(Line::Delivered),
        "failed" => Some(Line::Failed(rest.split(' ').next().unwrap_or("").into())),
        "problem" => Some(Line::Problem(rest.into())),
        _ => None,
    }
}

pub struct Relay {
    kind: Kind,
    child: Option<Child>,
    /// Takes the program in the end.
    ender: Sender<Child>,
    /// None once it is closed, which ends the other program.
    input: Option<ChildStdin>,
    lines: Receiver<String>,
    start: Instant,
    airtime: Option<Airtime>,
    gate: Gate,
    queue: VecDeque<Vec<u8>>,
    /// The first of the queue is with the other program.
    is_sending: bool,
    is_over: bool,
}

/// A thread that waits for the end of a program once it gets it, and ends one that takes longer than this. It is there
/// before the program, so that no program is left alone when the system has no room for another thread later.
fn ender(longest: Duration) -> std::io::Result<Sender<Child>> {
    let (sender, programs) = channel::<Child>();
    thread::Builder::new().spawn(move || {
        let Ok(mut child) = programs.recv() else { return };
        let start = Instant::now();
        while matches!(child.try_wait(), Ok(None)) && start.elapsed() < longest {
            thread::sleep(Duration::from_millis(50));
        }
        // One that has ended already takes no notice.
        let _ = child.kill();
        let _ = child.wait();
    })?;
    Ok(sender)
}

/// The program of an app that comes with the system, beside this one.
fn program(kind: Kind) -> Option<PathBuf> {
    let name = if kind == Kind::Radio { "qubix-messages" } else { "qubix-infrared" };
    let path = std::env::current_exe().ok()?.with_file_name(name);
    path.is_file().then_some(path)
}

impl Relay {
    /// Starts the other program. `code` is the one that both players have typed; infrared needs none.
    pub fn open(kind: Kind, code: &str) -> Result<Relay, String> {
        let app = if kind == Kind::Radio { "Messages" } else { "Infrared" };
        let path = program(kind).ok_or(format!("The app {app} isn't beside this one, and the game needs it."))?;
        Relay::start(kind, Command::new(path).arg("--relay"), code)
            .map_err(|error| format!("The app {app} can't start: {error}."))
    }

    fn start(kind: Kind, command: &mut Command, code: &str) -> std::io::Result<Relay> {
        let ender = ender(END)?;
        let mut child = command.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn()?;
        let input = child.stdin.take();
        let output = child.stdout.take();
        let (sender, lines) = channel();
        if let Some(output) = output {
            // It ends with the other program.
            let listening = thread::Builder::new().spawn(move || {
                BufReader::new(output)
                    .lines()
                    .map_while(Result::ok)
                    .take_while(|line| sender.send(line.clone()).is_ok())
                    .for_each(drop)
            });
            if let Err(error) = listening {
                // It hasn't been told to join, so it hasn't opened the radio.
                let _ = child.kill();
                let _ = child.wait();
                return Err(error);
            }
        }
        let mut relay = Relay {
            kind,
            child: Some(child),
            ender,
            input,
            lines,
            start: Instant::now(),
            airtime: None,
            gate: Gate::default(),
            queue: VecDeque::new(),
            is_sending: false,
            is_over: false,
        };
        if kind == Kind::Radio {
            relay.say(&format!("join {CHANNEL} {code}"));
        }
        Ok(relay)
    }

    fn say(&mut self, line: &str) {
        // One that has ended says so by the end of its output.
        if let Some(input) = &mut self.input {
            let _ = writeln!(input, "{line}").and_then(|()| input.flush());
        }
    }

    fn now_ms(&self) -> u64 {
        self.start.elapsed().as_millis() as u64
    }

    /// Passes the next packet on, once it may go out.
    fn push(&mut self) {
        let now = self.now_ms();
        if self.is_sending || self.queue.is_empty() || !self.gate.pass(now) {
            return;
        }
        let line = format!("send {}", encode(&self.queue[0]));
        self.say(&line);
        // Nobody says what became of light.
        if self.kind == Kind::Infrared {
            self.queue.pop_front();
        } else {
            self.is_sending = true;
        }
    }

    fn close(&mut self, why: String) -> News {
        self.is_over = true;
        self.input = None;
        News::Closed(why)
    }

    fn finish(&mut self, news: News) -> Option<News> {
        self.is_sending = false;
        self.queue.pop_front();
        Some(news)
    }

    fn take(&mut self, line: Line) -> Option<News> {
        match line {
            Line::Ready(airtime) => {
                if let Some(why) = airtime.as_ref().and_then(Airtime::refusal) {
                    return Some(self.close(why));
                }
                self.gate = Gate::new(airtime.as_ref().map_or(0, |airtime| airtime.pace_ms));
                self.airtime = airtime;
                Some(News::Open)
            }
            Line::Heard(bytes) => Some(News::Heard(bytes)),
            Line::Old => Some(News::WrongClock),
            Line::Problem(why) => Some(self.close(why)),
            // The other side was sending. The game repeats its packets over infrared anyway.
            Line::Failed(why) if self.kind == Kind::Infrared && why == "busy" => None,
            Line::Failed(_) if self.kind == Kind::Infrared => {
                Some(self.close("This device can't send infrared light. Try it in the app Infrared.".into()))
            }
            _ if !self.is_sending => None,
            Line::Delivered => self.finish(News::Delivered),
            Line::Failed(why) => match why.as_str() {
                // Its clock may be a little behind. The packet stays, and waits for the gate once more.
                "early" | "busy" => {
                    self.is_sending = false;
                    None
                }
                "airtime" => self.finish(News::Lost(Loss::NoAirtime)),
                "answer" => self.finish(News::Lost(Loss::NoAnswer)),
                "region" => {
                    Some(self.close("Open Messages and confirm your region. Then start the game again.".into()))
                }
                _ => {
                    let cap = self.airtime.as_ref().map_or("cap", Airtime::cap);
                    Some(self.close(format!(
                        "The radio stopped. Turn the device off, push the {cap} on firmly, and start again."
                    )))
                }
            },
        }
    }
}

impl Transport for Relay {
    fn pace(&self) -> Pace {
        if self.kind == Kind::Radio {
            Pace::Answered
        } else {
            Pace::Repeated
        }
    }

    fn send(&mut self, bytes: &[u8]) -> bool {
        // Packets that can't go out must not pile up.
        let has_room = !self.is_over && self.queue.len() < 4;
        if has_room {
            self.queue.push_back(bytes.to_vec());
        }
        self.push();
        has_room
    }

    fn next(&mut self) -> Option<News> {
        self.push();
        while !self.is_over {
            match self.lines.try_recv() {
                Ok(line) => {
                    let Some(news) = read_line(&line, self.kind).and_then(|line| self.take(line)) else { continue };
                    self.push();
                    return Some(news);
                }
                Err(TryRecvError::Empty) => return None,
                Err(TryRecvError::Disconnected) => return Some(self.close("The connection has ended.".into())),
            }
        }
        None
    }

    /// The other program keeps the pace itself, also with this packet. So it gets it at once, in place of all that wait.
    fn leave(&mut self, last: &[u8]) {
        self.queue.clear();
        self.say(&format!("send {}", encode(last)));
        self.input = None;
    }

    fn wait_ms(&self) -> u32 {
        if self.queue.is_empty() || self.is_sending {
            0
        } else {
            self.gate.wait_ms(self.now_ms()) as u32
        }
    }

    fn about(&self) -> String {
        match &self.airtime {
            Some(airtime) => airtime.describe(),
            None => String::new(),
        }
    }
}

impl Drop for Relay {
    /// The other program ends when its input closes, and turns the radio off itself. Waiting for that takes a moment, so
    /// it happens beside the game.
    fn drop(&mut self) {
        self.input = None;
        if let Some(child) = self.child.take() {
            let _ = self.ender.send(child);
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;

    fn wait_for(relay: &mut Relay) -> News {
        for _ in 0..500 {
            if let Some(news) = relay.next() {
                return news;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        panic!("nothing came");
    }

    /// A shell script in the place of the other program.
    fn scripted(kind: Kind, script: &str) -> Relay {
        Relay::start(kind, Command::new("/bin/sh").args(["-c", script]), "271828").unwrap()
    }

    #[test]
    fn packets_become_words_and_come_back() {
        for length in 0..20 {
            let bytes: Vec<u8> = (0..length).map(|index| (index * 37 + 200) as u8).collect();
            assert_eq!(decode(&encode(&bytes)), Some(bytes));
        }
        assert_eq!(encode(&[0, 255, 254, 127]), "AP_-fw");
        assert!(decode("A").is_none() && decode("AP/+").is_none());
    }

    #[test]
    fn the_other_program_is_asked_and_its_answers_become_news() {
        let script = "read join; echo \"${join#join tank-battle-game }\" >&2; echo ready lora europe 22 69 51 10 360000000 50; \
            read packet; echo heard ${packet#send }; echo sent; echo delivered 1; read packet; echo failed answer 1; read packet; echo failed airtime 1";
        let mut relay = scripted(Kind::Radio, script);
        assert_eq!(wait_for(&mut relay), News::Open);
        assert_eq!((relay.pace(), relay.about().as_str()), (Pace::Answered, "LoRa, Europe, 22 dBm"));
        relay.send(&[1, 2, 3]);
        assert_eq!(wait_for(&mut relay), News::Heard(vec![1, 2, 3]));
        relay.send(&[4]);
        relay.send(&[5]);
        assert_eq!(wait_for(&mut relay), News::Delivered);
        assert!(relay.wait_ms() <= 50);
        assert_eq!(wait_for(&mut relay), News::Lost(Loss::NoAnswer));
        assert_eq!(wait_for(&mut relay), News::Lost(Loss::NoAirtime));
        assert!(matches!(wait_for(&mut relay), News::Closed(_)));
        assert_eq!(relay.next(), None);
    }

    #[test]
    fn a_problem_an_old_program_and_a_refused_game_close_it() {
        for (script, words) in [
            ("read join; echo problem Open Messages first.", "Open Messages first."),
            ("read join; echo ready europe", "version"),
            ("read join; echo ready lora europe 22 69760 51840 10 360000000 5; read more", "10 %"),
            ("exit 3", "ended"),
        ] {
            let News::Closed(why) = wait_for(&mut scripted(Kind::Radio, script)) else { panic!("{script}") };
            assert!(why.contains(words), "{why}");
        }
    }

    #[test]
    fn a_radio_that_fails_names_its_cap_and_a_missing_region_does_not() {
        let cases = [
            ("lora", "radio", "the LoRa Cap (Cap-LoRa-1262) on", "CC1101"),
            ("sub-ghz", "radio", "the CC1101 Cap (Cap-CC1101) on", "LoRa"),
            ("lora", "region", "region", "Cap"),
        ];
        for (radio, word, says, never_says) in cases {
            let script = format!("read join; echo ready {radio} europe 22 69 51 10 360000000 50; read packet; echo failed {word} 1; read more");
            let mut relay = scripted(Kind::Radio, &script);
            assert_eq!(wait_for(&mut relay), News::Open);
            relay.send(&[1]);
            let News::Closed(why) = wait_for(&mut relay) else { panic!("It went on.") };
            assert!(why.contains(says) && !why.contains(never_says), "{why}");
        }
    }

    #[test]
    fn light_isnt_answered_and_never_piles_up() {
        let mut relay = scripted(
            Kind::Infrared,
            "echo ready infrared 295650; while read packet; do echo sent; echo failed busy; echo heard AAEC; done",
        );
        assert_eq!(wait_for(&mut relay), News::Open);
        (0..10).for_each(|_| _ = relay.send(&[0, 1, 2]));
        assert_eq!(wait_for(&mut relay), News::Heard(vec![0, 1, 2]));
        assert!(relay.queue.is_empty());
        assert_eq!((relay.pace(), relay.wait_ms()), (Pace::Repeated, 0));
    }

    #[test]
    fn a_broken_transmitter_is_a_problem_of_this_device_and_a_busy_receiver_is_none() {
        let mut relay = scripted(
            Kind::Infrared,
            "echo ready infrared 295650; read packet; echo failed busy; echo heard AAEC; read packet; echo failed light; read more",
        );
        assert_eq!(wait_for(&mut relay), News::Open);
        relay.send(&[1]);
        assert_eq!(wait_for(&mut relay), News::Heard(vec![0, 1, 2]));
        relay.send(&[1]);
        let News::Closed(why) = wait_for(&mut relay) else { panic!("It went on.") };
        assert!(why.contains("This device"), "{why}");
        assert_eq!(relay.next(), None);
    }

    const RUNS: [(Kind, &str, &str); 4] = [
        (Kind::Infrared, "", ""),
        (Kind::Radio, "lora", "north-america"),
        (Kind::Radio, "lora", "europe"),
        (Kind::Radio, "sub-ghz", "australia"),
    ];

    /// Two games with the real programs between them, and the folder that stands for the air.
    fn real_pair(test: &str, kind: Kind, radio: &str, region: &str) -> (PathBuf, [crate::net::duo::Duo; 2]) {
        use crate::battle::{Mode, Setup};
        use crate::net::duo::{Duo, Role};
        let programs = PathBuf::from(std::env::var("QUBIX_PROGRAMS").expect("QUBIX_PROGRAMS names the folder."));
        let app = if kind == Kind::Radio { "messages" } else { "infrared" };
        let name = format!("qubix-tank-relay-{test}-{}-{app}-{radio}-{region}", std::process::id());
        let folder = std::env::temp_dir().join(name);
        std::fs::create_dir_all(&folder).unwrap();
        let setup = Setup { mode: Mode::Duel, map: 1, seed: 0 };
        let duos = [Role::Host(setup), Role::Guest].map(|role| {
            let home = folder.join(if role == Role::Guest { "b" } else { "a" });
            std::fs::create_dir_all(&home).unwrap();
            let mut command = Command::new(programs.join(format!("qubix-{app}")));
            command.arg("--relay").env("QUBIX_HOME", home).env("QUBIX_AUDIO_OUT", "none");
            command.env("QUBIX_LORA_SIM", &folder).env("QUBIX_IR_SIM", &folder);
            command.env("QUBIX_MESSAGES_RADIO", radio).env("QUBIX_LORA_REGION", region);
            let relay = Relay::start(kind, &mut command, "271828").unwrap();
            Duo::new(Box::new(relay), role, arcade::Random::from_clock())
        });
        (folder, duos)
    }

    /// As the next one. Somebody leaves while the pace still holds the host's packets back. Over Sub-GHz the pace is longer
    /// than the program waits after the end, so there the goodbye only goes out when the last packet is a while ago.
    #[test]
    #[ignore = "It needs the programs of Messages and Infrared."]
    fn a_goodbye_goes_through_the_real_programs() {
        use crate::battle::Order;
        use crate::net::duo::{Duo, Status};
        for (kind, radio, region) in RUNS {
            let (folder, [mut host, mut guest]) = real_pair("goodbye", kind, radio, region);
            let start = Instant::now();
            let tick = |duo: &mut Duo| duo.tick(20, Order::default(), &mut |_| ());
            while [&host, &guest].iter().any(|duo| duo.status() != Status::Playing) {
                assert!(start.elapsed().as_secs() < 20, "{kind:?} {radio} {region}: they never met");
                [&mut host, &mut guest].into_iter().for_each(tick);
                std::thread::sleep(Duration::from_millis(20));
            }
            let pause = Duration::from_millis(if radio == "sub-ghz" { 2000 } else { 200 });
            let since = Instant::now();
            while since.elapsed() < pause {
                [&mut host, &mut guest].into_iter().for_each(tick);
                std::thread::sleep(Duration::from_millis(20));
            }
            host.leave();
            drop(host);
            let left = Instant::now();
            while guest.status() == Status::Playing && left.elapsed().as_secs() < 8 {
                tick(&mut guest);
                std::thread::sleep(Duration::from_millis(20));
            }
            println!("{kind:?} {radio} {region}: {:?} after {:?}", guest.status(), left.elapsed());
            assert!(matches!(guest.status(), Status::Closed(why) if why.contains("has left")), "{kind:?} {radio}");
            drop(guest);
            let _ = std::fs::remove_dir_all(folder);
        }
    }

    /// The real programs with their simulated radio and light: QUBIX_PROGRAMS=<folder> cargo test -- --ignored programs.
    #[test]
    #[ignore = "It needs the programs of Messages and Infrared."]
    fn a_game_runs_through_the_real_programs() {
        use crate::battle::Order;
        use crate::net::duo::{Duo, Status};
        use crate::net::rounds::Phase;
        use arcade::Direction;
        for (kind, radio, region) in RUNS {
            let (folder, mut duos) = real_pair("rounds", kind, radio, region);
            let start = Instant::now();
            let steps = |duo: &Duo| duo.game().map_or(0, |game| game.battle().steps());
            while start.elapsed().as_secs() < 90 && duos.iter().any(|duo| steps(duo) < 270) {
                for duo in duos.iter_mut() {
                    if let Some(rounds) = duo.rounds().filter(|rounds| rounds.phase() == Phase::Planning) {
                        rounds.add(Order { direction: Some(Direction::Up), fire: true });
                        rounds.commit();
                    }
                    duo.tick(20, Order::default(), &mut |_| ());
                    if duo.status() == Status::NoAnswer || duo.rounds().is_some_and(|rounds| rounds.has_stopped()) {
                        duo.retry();
                    }
                }
                std::thread::sleep(Duration::from_millis(20));
            }
            println!("{kind:?} {radio} {region}: three rounds in {:?}, {}", start.elapsed(), duos[0].about());
            assert!(
                duos.iter().all(|duo| steps(duo) >= 270),
                "{kind:?} {radio} {region}: {:?}",
                duos.each_ref().map(Duo::status)
            );
            drop(duos);
            let _ = std::fs::remove_dir_all(folder);
        }
    }

    /// A zombie, which ended and that nobody waited for, still counts as there.
    fn is_gone(process: u32) -> bool {
        (0..300).any(|_| {
            thread::sleep(Duration::from_millis(10));
            !Command::new("/bin/kill").args(["-0", &process.to_string()]).output().unwrap().status.success()
        })
    }

    #[test]
    fn nothing_is_left_of_the_other_program_after_a_game() {
        for kind in [Kind::Radio, Kind::Infrared] {
            // It ends when its input does, as Messages and Infrared do.
            let mut relay = scripted(kind, "while read line; do last=$line; done");
            relay.leave(&[1]);
            let process = relay.child.as_ref().unwrap().id();
            let start = Instant::now();
            drop(relay);
            assert!(start.elapsed() < Duration::from_millis(100));
            assert!(is_gone(process), "{kind:?}");
        }
        // One that hangs is ended.
        let ender = ender(Duration::from_millis(100)).unwrap();
        let child = Command::new("/bin/sleep").arg("60").spawn().unwrap();
        let process = child.id();
        ender.send(child).unwrap();
        assert!(is_gone(process));
    }

    #[test]
    fn a_program_that_isnt_there_is_said() {
        assert!(Relay::open(Kind::Radio, "271828").err().unwrap().contains("Messages"));
    }
}
