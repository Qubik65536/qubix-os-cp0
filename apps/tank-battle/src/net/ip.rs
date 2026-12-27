//! Plays over the network: Wi-Fi, a cable, or Tailscale. All of them carry the same packets of UDP. A host answers whoever
//! looks for one in the same network. Tailscale passes no such call on, so there the guest chooses a device by its name
//! or types an address.
//!
//! The packets aren't encrypted by the game. Tailscale encrypts them, a plain network doesn't. They hold nothing but tanks.

use super::packet::{self, Foreign, Packet};
use super::transport::{News, Pace, Transport};
use std::io::{ErrorKind, Read};
use std::net::{Ipv4Addr, SocketAddr, ToSocketAddrs, UdpSocket};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{channel, Receiver};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread;
use std::time::{Duration, Instant};

/// Where a host waits.
pub const PORT: u16 = 47655;
/// A host answers so often at most, however many ask.
const ANSWER_EVERY: Duration = Duration::from_millis(50);
/// Packets taken in one go, so that a flood can't stop the game.
const MOST_AT_ONCE: usize = 64;
const MAX_FOUND: usize = 8;
/// A host that hasn't answered so many questions in a row leaves the list. There is one a second, and Wi-Fi loses some.
const MOST_MISSED: u32 = 6;
/// Nothing could be sent for so long, and it isn't a moment without Wi-Fi any more. It is shorter than the time after
/// which the other player counts as gone, so that the reason is the right one.
const BLOCKED: Duration = Duration::from_secs(5);
/// So long a program may take, and so much it may say.
const PROGRAM_TIME: Duration = Duration::from_secs(5);
const MOST_OUTPUT: u64 = 1 << 18;

#[derive(Default)]
struct Running {
    is_stopped: bool,
    child: Option<Child>,
}

/// The programs that a lookup starts, one after the other. Whoever no longer wants the result ends them.
#[derive(Clone, Default)]
pub struct Work(Arc<Mutex<Running>>);

impl Work {
    fn lock(&self) -> MutexGuard<'_, Running> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Ends the program at once, and lets no other one start. The thread of the lookup waits for its end.
    fn stop(&self) {
        let mut running = self.lock();
        running.is_stopped = true;
        if let Some(child) = &mut running.child {
            let _ = child.kill();
        }
    }

    /// What a program says, or nothing when it isn't there or takes too long.
    pub fn output_of(&self, program: &str, arguments: &[&str]) -> String {
        let output = {
            let mut running = self.lock();
            let mut command = Command::new(program);
            command.args(arguments).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null());
            let Some(mut child) = (!running.is_stopped).then(|| command.spawn().ok()).flatten() else {
                return String::new();
            };
            let output = child.stdout.take();
            running.child = Some(child);
            output
        };
        // Another thread reads, so that a program that never ends holds up nobody.
        let (sender, said) = channel();
        // Without room for one it says nothing.
        let _ = thread::Builder::new().spawn(move || {
            let mut bytes = Vec::new();
            let _ = output.map(|output| output.take(MOST_OUTPUT).read_to_end(&mut bytes));
            sender.send(bytes)
        });
        let bytes = said.recv_timeout(PROGRAM_TIME).unwrap_or_default();
        let child = self.lock().child.take();
        if let Some(mut child) = child {
            let _ = child.kill();
            let _ = child.wait();
        }
        String::from_utf8_lossy(&bytes).into_owned()
    }
}

/// Something that takes a while, done beside the game. Dropping it ends the program that it waits for.
pub struct Later<T> {
    result: Receiver<T>,
    work: Work,
}

impl<T: Send + 'static> Later<T> {
    /// None when the system has no room for another thread now.
    pub fn new(look: impl FnOnce(&Work) -> T + Send + 'static) -> Option<Later<T>> {
        let (sender, result) = channel();
        let work = Work::default();
        let own = work.clone();
        thread::Builder::new().spawn(move || sender.send(look(&own))).ok()?;
        Some(Later { result, work })
    }

    /// The result, once.
    pub fn take(&self) -> Option<T> {
        self.result.try_recv().ok()
    }
}

impl<T> Drop for Later<T> {
    fn drop(&mut self) {
        self.work.stop();
    }
}

/// The name and the addresses of this device, and who else is in its Tailscale network.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Addresses {
    pub name: String,
    pub network: Option<Ipv4Addr>,
    pub tailscale: Option<Ipv4Addr>,
    /// Devices that are online, by name.
    pub others: Vec<(String, Ipv4Addr)>,
}

/// A device whose name isn't known, or not yet.
const NAMELESS: &str = "a Cardputer";

/// Tailscale gives out the addresses from 100.64.0.0 to 100.127.255.255.
fn is_tailscale(address: Ipv4Addr) -> bool {
    let [first, second, ..] = address.octets();
    first == 100 && (64..128).contains(&second)
}

/// Systems on which the game can't run.
const PHONES: [&str; 3] = ["ios", "android", "tvos"];

/// The devices in what `tailscale status` prints: address, name, owner, system, and what it does.
fn others_in(status: &str, own: Option<Ipv4Addr>) -> Vec<(String, Ipv4Addr)> {
    let device = |line: &str| {
        let mut words = line.split_whitespace();
        let address: Ipv4Addr = words.next()?.parse().ok()?;
        let name = words.next()?;
        let system = words.nth(1)?.to_ascii_lowercase();
        let can_play = is_tailscale(address) && Some(address) != own && !PHONES.contains(&system.as_str());
        // The name of a device may have the word in it too.
        let is_there = can_play && !words.any(|word| word.trim_matches([',', ';']) == "offline");
        is_there.then(|| (name.to_string(), address))
    };
    status.lines().filter_map(device).collect()
}

/// This device's address in its own network. It is known at once.
fn network_address() -> Option<Ipv4Addr> {
    // A socket that is connected knows its own address, and nothing is sent. The address is one for documents.
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).and_then(|socket| {
        socket.connect((Ipv4Addr::new(192, 0, 2, 1), 9))?;
        socket.local_addr()
    });
    match socket {
        Ok(SocketAddr::V4(address)) => {
            Some(*address.ip()).filter(|address| !address.is_unspecified() && !is_tailscale(*address))
        }
        _ => None,
    }
}

impl Addresses {
    /// What is known before `look` is done, which waits for other programs.
    pub fn at_once() -> Addresses {
        Addresses { name: NAMELESS.into(), network: network_address(), ..Addresses::default() }
    }

    pub fn look(work: &Work) -> Addresses {
        let network = network_address();
        // Without the domain.
        let name = work
            .output_of("hostname", &[])
            .trim()
            .split('.')
            .next()
            .map(str::to_string)
            .filter(|name| !name.is_empty());
        let tailscale = work.output_of("tailscale", &["ip", "-4"]).lines().find_map(|line| line.trim().parse().ok());
        let others =
            tailscale.map_or(Vec::new(), |own| others_in(&work.output_of("tailscale", &["status"]), Some(own)));
        Addresses { name: name.unwrap_or(NAMELESS.into()), network, tailscale, others }
    }
}

fn parts(typed: &str) -> Result<(&str, u16), String> {
    match typed.rsplit_once(':') {
        // A socket of this device may ask for port 0 to get a free one, but nobody waits there.
        Some((name, port)) => match port.parse() {
            Ok(number) if number != 0 => Ok((name, number)),
            _ => Err(format!("{port} is no port.")),
        },
        None => Ok((typed, PORT)),
    }
}

/// Why nothing can be reached with what the player typed, as far as the text alone says it.
pub fn check(typed: &str) -> Result<(), String> {
    let (name, _) = parts(typed)?;
    if name.is_empty() {
        return Err("The name or the address before the port is missing.".into());
    }
    Ok(())
}

/// An address that the player typed in numbers. It needs no lookup.
pub fn in_numbers(typed: &str) -> Option<SocketAddr> {
    let (name, port) = parts(typed).ok()?;
    name.parse::<Ipv4Addr>().ok().map(|address| (address, port).into())
}

/// The address of a host that the player typed: a name or an address, and a port if it isn't the usual one.
pub fn resolve(typed: &str) -> Result<SocketAddr, String> {
    let (name, port) = parts(typed)?;
    let found = (name, port).to_socket_addrs().ok().and_then(|mut all| all.find(SocketAddr::is_ipv4));
    found.ok_or(format!("There is no device named {name}."))
}

/// Looks up what the player typed, unless a lookup before this one still runs. The system has no way to stop one that
/// waits for the network, so they must not pile up.
pub fn look_up(typed: String) -> Option<Later<Result<SocketAddr, String>>> {
    static IS_BUSY: AtomicBool = AtomicBool::new(false);
    if IS_BUSY.swap(true, Ordering::SeqCst) {
        return None;
    }
    let later = Later::new(move |_| {
        let found = resolve(&typed);
        IS_BUSY.store(false, Ordering::SeqCst);
        found
    });
    if later.is_none() {
        IS_BUSY.store(false, Ordering::SeqCst);
    }
    later
}

/// Someone who waits for a second player.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Found {
    pub name: String,
    pub address: SocketAddr,
    pub is_duel: bool,
}

/// Receives without waiting. None when nothing is there. A packet of another version comes without its content.
fn receive(socket: &UdpSocket) -> Option<(Option<Packet>, Vec<u8>, SocketAddr)> {
    let mut buffer = [0; 2 * super::packet::MAX];
    for _ in 0..MOST_AT_ONCE {
        match socket.recv_from(&mut buffer) {
            Ok((length, from)) => {
                let bytes = &buffer[..length];
                let packet = Packet::decode(bytes);
                if packet.is_some() || packet::foreign(bytes).is_some() {
                    return Some((packet, bytes.to_vec(), from));
                }
            }
            // A device that refused an earlier packet says so here.
            Err(error) if error.kind() != ErrorKind::WouldBlock => continue,
            Err(_) => return None,
        }
    }
    None
}

/// Looks for hosts in the network.
pub struct Search {
    socket: UdpSocket,
    targets: Vec<SocketAddr>,
    /// How many times it has asked.
    asked: u32,
    /// The hosts, each with the question that it answered last.
    found: Vec<(Found, u32)>,
}

impl Search {
    pub fn new() -> std::io::Result<Search> {
        // Everyone in the network, and another copy on this computer.
        Search::among(vec![(Ipv4Addr::BROADCAST, PORT).into(), (Ipv4Addr::LOCALHOST, PORT).into()])
    }

    fn among(targets: Vec<SocketAddr>) -> std::io::Result<Search> {
        let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0))?;
        socket.set_broadcast(true)?;
        socket.set_nonblocking(true)?;
        Ok(Search { socket, targets, asked: 0, found: Vec::new() })
    }

    /// Asks everyone once, and forgets who no longer answers. Call it about once a second.
    pub fn ask(&mut self) {
        self.asked += 1;
        self.found.retain(|(_, last)| last + MOST_MISSED >= self.asked);
        // Without a network the list stays empty, and that says it.
        self.targets.iter().for_each(|target| _ = self.socket.send_to(&Packet::Find.encode(), target));
    }

    /// Takes the answers.
    pub fn listen(&mut self) {
        while let Some((packet, _, address)) = receive(&self.socket) {
            let Some(Packet::Here { mode, name, .. }) = packet else { continue };
            // This computer answers from two addresses.
            let is_double = address.ip().is_loopback()
                && self.found.iter().any(|(found, _)| found.address != address && found.name == name);
            if is_double {
                continue;
            }
            let answer = (Found { name, address, is_duel: mode == crate::battle::Mode::Duel }, self.asked);
            // Another game may be hosted there by now.
            if let Some(known) = self.found.iter_mut().find(|(found, _)| found.address == address) {
                *known = answer;
            } else if self.found.len() < MAX_FOUND {
                self.found.push(answer);
            }
        }
    }

    pub fn found(&self) -> impl Iterator<Item = &Found> {
        self.found.iter().map(|(found, _)| found)
    }
}

/// Whether sending works again soon by itself: the buffer is full, or the other device has said that nobody waits there.
fn is_passing(error: &std::io::Error) -> bool {
    /// ENOBUFS, which has no kind of its own, on Linux and on macOS.
    const FULL: [i32; 2] = [105, 55];
    matches!(error.kind(), ErrorKind::WouldBlock | ErrorKind::Interrupted | ErrorKind::ConnectionRefused)
        || error.raw_os_error().is_some_and(|number| FULL.contains(&number))
}

fn sentence(error: &std::io::Error) -> String {
    match error.kind() {
        ErrorKind::NetworkUnreachable | ErrorKind::HostUnreachable | ErrorKind::NetworkDown => {
            "This device has no way to the other one. Settings has Wi-Fi.".into()
        }
        _ => format!("This device can't send to that address: {error}."),
    }
}

pub struct Ip {
    socket: UdpSocket,
    /// The other player. A host has none until someone joins.
    other: Option<SocketAddr>,
    /// Someone with another version of the game, who asked last and has to hear that.
    refused: Option<SocketAddr>,
    /// Since when nothing could be sent, and why.
    blocked: Option<(Instant, String)>,
    /// What a host answers to those who look for one.
    here: Option<Vec<u8>>,
    last_answer: Option<Instant>,
    has_opened: bool,
}

impl Ip {
    fn on(socket: UdpSocket) -> Ip {
        Ip { socket, other: None, refused: None, blocked: None, here: None, last_answer: None, has_opened: false }
    }

    /// Waits for a guest.
    pub fn host(here: &Packet) -> Result<Ip, String> {
        Ip::host_at((Ipv4Addr::UNSPECIFIED, PORT).into(), here)
    }

    fn host_at(address: SocketAddr, here: &Packet) -> Result<Ip, String> {
        let opened = UdpSocket::bind(address).and_then(|socket| socket.set_nonblocking(true).map(|()| socket));
        let socket = opened.map_err(|error| match error.kind() {
            ErrorKind::AddrInUse => "Another game on this device already waits for a player.".to_string(),
            _ => format!("This device can't wait for a player: {error}."),
        })?;
        Ok(Ip { here: Some(here.encode()), ..Ip::on(socket) })
    }

    /// Goes to a host.
    pub fn join(host: SocketAddr) -> Result<Ip, String> {
        let opened = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0))
            .and_then(|socket| socket.set_nonblocking(true).map(|()| socket));
        let socket = opened.map_err(|error| format!("The network can't be used: {error}."))?;
        Ok(Ip { other: Some(host), ..Ip::on(socket) })
    }
}

impl Transport for Ip {
    fn pace(&self) -> Pace {
        Pace::Live
    }

    fn send(&mut self, bytes: &[u8]) -> bool {
        // A packet that is lost, here or on the way, is made up for by the next one. Only when all are, something is wrong.
        if let Some(to) = self.other.or(self.refused) {
            match self.socket.send_to(bytes, to) {
                Err(error) if !is_passing(&error) => {
                    let since = self.blocked.take().map_or_else(Instant::now, |(since, _)| since);
                    self.blocked = Some((since, sentence(&error)));
                }
                Err(_) => {}
                Ok(_) => self.blocked = None,
            }
        }
        true
    }

    fn next(&mut self) -> Option<News> {
        if !std::mem::replace(&mut self.has_opened, true) {
            return Some(News::Open);
        }
        // A host goes on waiting, whatever became of its word to somebody with another version.
        if self.other.is_some() && self.blocked.as_ref().is_some_and(|(since, _)| since.elapsed() >= BLOCKED) {
            return self.blocked.take().map(|(_, why)| News::Closed(why));
        }
        while let Some((packet, bytes, from)) = receive(&self.socket) {
            match (&packet, self.other, &self.here) {
                (None, None, _) if packet::foreign(&bytes) == Some(Foreign::Join) => {
                    self.refused = Some(from);
                    return Some(News::Heard(bytes));
                }
                (Some(Packet::Find), None, Some(here)) => {
                    if self.last_answer.is_none_or(|last| last.elapsed() >= ANSWER_EVERY) {
                        let _ = self.socket.send_to(here, from);
                        self.last_answer = Some(Instant::now());
                    }
                }
                // The first one who joins is the other player. After that nobody else gets in.
                (Some(Packet::Join { .. }), None, _) => {
                    self.other = Some(from);
                    self.blocked = None;
                    return Some(News::Heard(bytes));
                }
                (_, Some(other), _) if other == from => return Some(News::Heard(bytes)),
                _ => {}
            }
        }
        None
    }

    fn relist(&mut self, here: &[u8]) {
        self.here = Some(here.to_vec());
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::battle::{Mode, Setup};

    fn here() -> Packet {
        Packet::Here { mode: Mode::Duel, map: 1, name: "ada".into() }
    }

    /// A host on a free port of this computer, and its address.
    pub fn local_host() -> (Ip, SocketAddr) {
        let host = Ip::host_at((Ipv4Addr::LOCALHOST, 0).into(), &here()).unwrap();
        let address = host.socket.local_addr().unwrap();
        (host, address)
    }

    fn soon<T>(mut look: impl FnMut() -> Option<T>) -> T {
        for _ in 0..300 {
            if let Some(value) = look() {
                return value;
            }
            std::thread::sleep(Duration::from_millis(5));
        }
        panic!("nothing came");
    }

    #[test]
    fn a_host_is_found_and_lets_one_guest_in() {
        let (mut host, address) = local_host();
        assert_eq!(host.next(), Some(News::Open));
        let mut search = Search::among(vec![address]).unwrap();
        search.ask();
        soon(|| {
            host.next();
            search.listen();
            search.found().next().map(drop)
        });
        assert!(search.found().eq([&Found { name: "ada".into(), address, is_duel: true }]));
        let mut guest = Ip::join(address).unwrap();
        let mut stranger = Ip::join(address).unwrap();
        assert_eq!(guest.next(), Some(News::Open));
        guest.send(b"something else");
        let join = |token: u16| Packet::Join { token, after: None };
        guest.send(&join(7).encode());
        assert_eq!(soon(|| host.next()), News::Heard(join(7).encode()));
        // Nobody else gets a word in.
        stranger.send(&join(8).encode());
        stranger.send(&Packet::Leave { session: 0 }.encode());
        let start = Packet::Start { token: 7, session: 1, setup: Setup { mode: Mode::Duel, map: 0, seed: 3 } };
        host.send(&start.encode());
        assert_eq!(soon(|| guest.next()), News::Heard(start.encode()));
        std::thread::sleep(Duration::from_millis(30));
        assert_eq!(host.next(), None);
    }

    #[test]
    fn a_packet_that_never_leaves_this_device_is_said_and_a_moment_without_a_way_is_not() {
        // Nobody may send to everyone without asking the system for it first, so this always fails here.
        let mut guest = Ip::join((Ipv4Addr::BROADCAST, PORT).into()).unwrap();
        assert_eq!(guest.next(), Some(News::Open));
        guest.send(b"a packet");
        assert!(guest.blocked.is_some());
        assert_eq!(guest.next(), None);
        guest.blocked.as_mut().unwrap().0 -= BLOCKED;
        guest.send(b"a packet");
        assert!(matches!(guest.next(), Some(News::Closed(why)) if why.contains("This device")));
        // One that goes out ends it.
        let (_host, address) = local_host();
        guest.send(b"a packet");
        guest.other = Some(address);
        guest.send(b"a packet");
        assert!(guest.blocked.is_none());
        for (kind, passes) in [
            (ErrorKind::WouldBlock, true),
            (ErrorKind::Interrupted, true),
            (ErrorKind::ConnectionRefused, true),
            (ErrorKind::InvalidInput, false),
            (ErrorKind::PermissionDenied, false),
            (ErrorKind::NetworkUnreachable, false),
        ] {
            assert_eq!(is_passing(&kind.into()), passes);
        }
    }

    #[test]
    fn two_hosts_on_one_port_are_one_too_many() {
        let (_host, address) = local_host();
        assert!(Ip::host_at(address, &here()).err().unwrap().contains("already"));
    }

    #[test]
    fn an_address_has_a_name_or_numbers_and_maybe_a_port() {
        assert_eq!(resolve("192.0.2.7"), Ok("192.0.2.7:47655".parse().unwrap()));
        assert_eq!(resolve("192.0.2.7:4000"), Ok("192.0.2.7:4000".parse().unwrap()));
        for bad in ["192.0.2.7:port", "192.0.2.7:0", "ada:0", "192.0.2.7:65536", "192.0.2.7:", ":4000", ":"] {
            assert!(check(bad).is_err() && in_numbers(bad).is_none(), "{bad}");
        }
        assert!(["ada", "ada:4000", "192.0.2.7", "192.0.2.7:1"].iter().all(|good| check(good).is_ok()));
        assert!(resolve("192.0.2.7:port").is_err() && resolve("192.0.2.7:0").is_err());
        assert!(resolve("no-such-device.invalid").unwrap_err().contains("no-such-device.invalid"));
        assert_eq!(in_numbers("192.0.2.7:4000"), Some("192.0.2.7:4000".parse().unwrap()));
        assert!(["ada", "192.0.2.7:port", "192.0.2"].iter().all(|typed| in_numbers(typed).is_none()));
    }

    #[test]
    fn the_list_has_the_game_that_is_hosted_now_and_forgets_who_is_gone() {
        let (mut host, address) = local_host();
        let mut search = Search::among(vec![address]).unwrap();
        let answer = |host: &mut Ip, search: &mut Search, name: &str| {
            host.last_answer = None;
            search.ask();
            soon(|| {
                host.next();
                search.listen();
                search.found().any(|found| found.name == name).then_some(())
            });
        };
        answer(&mut host, &mut search, "ada");
        host.relist(&Packet::Here { mode: Mode::Coop, map: 1, name: "grace".into() }.encode());
        answer(&mut host, &mut search, "grace");
        assert!(search.found().eq([&Found { name: "grace".into(), address, is_duel: false }]));
        drop(host);
        (0..MOST_MISSED).for_each(|_| search.ask());
        assert_eq!(search.found().count(), 1);
        search.ask();
        assert_eq!(search.found().count(), 0);
    }

    #[cfg(unix)]
    #[test]
    fn a_lookup_that_nobody_wants_any_more_leaves_no_program() {
        let is_there =
            |process: &str| Command::new("/bin/kill").args(["-0", process]).output().unwrap().status.success();
        let folder = std::env::temp_dir().join(format!("qubix-tank-lookup-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        for number in 0..3 {
            let name = folder.join(number.to_string());
            let script = format!("echo $$ > {0}.new; mv {0}.new {0}; exec sleep 60", name.display());
            let later = Later::new(move |work| {
                let first = work.output_of("/bin/sh", &["-c", &script]);
                // Nothing starts after it was stopped.
                first + &work.output_of("/bin/echo", &["more"])
            })
            .unwrap();
            let process = soon(|| std::fs::read_to_string(&name).ok());
            assert!(is_there(process.trim()) && later.take().is_none());
            let start = Instant::now();
            drop(later);
            assert!(start.elapsed() < Duration::from_millis(200));
            soon(|| (!is_there(process.trim())).then_some(()));
        }
        std::fs::remove_dir_all(folder).unwrap();
        let later = Later::new(|work| work.output_of("/bin/echo", &["ada"]) + &work.output_of("/no/such/program", &[]))
            .unwrap();
        assert_eq!(soon(|| later.take()), "ada\n");
    }

    #[test]
    fn the_devices_of_tailscale_are_those_online() {
        let status = "100.101.0.1   cardputer   ada@   linux   -\n\
                      100.101.0.2   workbench   ada@   macOS   active; direct 192.0.2.9:41641\n\
                      100.101.0.3   attic       ada@   linux   offline, last seen 3d ago\n\
                      100.101.0.4   pocket      ada@   iOS     -\n\
                      100.101.0.5   offline-lab ada@   linux   idle, tx 5 rx 9\n\
                      100.101.0.6   cellar      ada@   linux   idle; offers exit node; offline, last seen 1h ago\n\
                      \n# Health check:\n#     - something\n";
        let own = Some(Ipv4Addr::new(100, 101, 0, 1));
        assert_eq!(
            others_in(status, own),
            [
                ("workbench".to_string(), Ipv4Addr::new(100, 101, 0, 2)),
                ("offline-lab".to_string(), Ipv4Addr::new(100, 101, 0, 5))
            ]
        );
        assert!(others_in("Tailscale is stopped.\n", None).is_empty());
        assert!(is_tailscale(Ipv4Addr::new(100, 64, 0, 1)) && !is_tailscale(Ipv4Addr::new(100, 128, 0, 1)));
    }
}
