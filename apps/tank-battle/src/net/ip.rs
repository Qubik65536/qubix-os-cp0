//! Plays over the network: Wi-Fi, a cable, or Tailscale. All of them carry the same packets of UDP. A host answers whoever
//! looks for one in the same network. Tailscale passes no such call on, so there the guest chooses a device by its name
//! or types an address.
//!
//! The packets aren't encrypted by the game. Tailscale encrypts them, a plain network doesn't. They hold nothing but tanks.

use super::packet::Packet;
use super::transport::{News, Pace, Transport};
use std::io::ErrorKind;
use std::net::{Ipv4Addr, SocketAddr, ToSocketAddrs, UdpSocket};
use std::process::{Command, Stdio};
use std::sync::mpsc::{channel, Receiver};
use std::time::{Duration, Instant};

/// Where a host waits.
pub const PORT: u16 = 47655;
/// A host answers so often at most, however many ask.
const ANSWER_EVERY: Duration = Duration::from_millis(50);
/// Packets taken in one go, so that a flood can't stop the game.
const MOST_AT_ONCE: usize = 64;
const MAX_FOUND: usize = 8;

/// Something that takes a while, done beside the game.
pub struct Later<T>(Receiver<T>);

impl<T: Send + 'static> Later<T> {
    pub fn new(work: impl FnOnce() -> T + Send + 'static) -> Later<T> {
        let (sender, receiver) = channel();
        std::thread::spawn(move || sender.send(work()));
        Later(receiver)
    }

    /// The result, once.
    pub fn take(&self) -> Option<T> {
        self.0.try_recv().ok()
    }
}

/// What a program says, or nothing when it isn't there.
pub fn output_of(program: &str, arguments: &[&str]) -> String {
    let output = Command::new(program).args(arguments).stdin(Stdio::null()).stderr(Stdio::null()).output();
    output.map_or(String::new(), |output| String::from_utf8_lossy(&output.stdout).into_owned())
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
        let is_there = can_play && !line.contains("offline");
        is_there.then(|| (name.to_string(), address))
    };
    status.lines().filter_map(device).collect()
}

impl Addresses {
    pub fn look() -> Addresses {
        // A socket that is connected knows its own address, and nothing is sent. The address is one for documents.
        let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).and_then(|socket| {
            socket.connect((Ipv4Addr::new(192, 0, 2, 1), 9))?;
            socket.local_addr()
        });
        let network = match socket {
            Ok(SocketAddr::V4(address)) => {
                Some(*address.ip()).filter(|address| !address.is_unspecified() && !is_tailscale(*address))
            }
            _ => None,
        };
        // Without the domain.
        let name =
            output_of("hostname", &[]).trim().split('.').next().map(str::to_string).filter(|name| !name.is_empty());
        let tailscale = output_of("tailscale", &["ip", "-4"]).lines().find_map(|line| line.trim().parse().ok());
        let others =
            if tailscale.is_some() { others_in(&output_of("tailscale", &["status"]), tailscale) } else { Vec::new() };
        Addresses { name: name.unwrap_or("a Cardputer".into()), network, tailscale, others }
    }
}

/// The address of a host that the player typed: a name or an address, and a port if it isn't the usual one.
pub fn resolve(typed: &str) -> Result<SocketAddr, String> {
    let (name, port) = match typed.rsplit_once(':') {
        Some((name, port)) => (name, port.parse().map_err(|_| format!("{port} is no port."))?),
        None => (typed, PORT),
    };
    let found = (name, port).to_socket_addrs().ok().and_then(|mut all| all.find(SocketAddr::is_ipv4));
    found.ok_or(format!("There is no device named {name}."))
}

/// Someone who waits for a second player.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Found {
    pub name: String,
    pub address: SocketAddr,
    pub is_duel: bool,
}

/// Receives without waiting. None when nothing is there.
fn receive(socket: &UdpSocket) -> Option<(Packet, Vec<u8>, SocketAddr)> {
    let mut buffer = [0; 2 * super::packet::MAX];
    for _ in 0..MOST_AT_ONCE {
        match socket.recv_from(&mut buffer) {
            Ok((length, from)) => match Packet::decode(&buffer[..length]) {
                Some(packet) => return Some((packet, buffer[..length].to_vec(), from)),
                None => continue,
            },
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
    found: Vec<Found>,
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
        Ok(Search { socket, targets, found: Vec::new() })
    }

    /// Asks everyone once. Call it about once a second.
    pub fn ask(&self) {
        // Without a network the list stays empty, and that says it.
        self.targets.iter().for_each(|target| _ = self.socket.send_to(&Packet::Find.encode(), target));
    }

    /// Takes the answers. True when the list has changed.
    pub fn listen(&mut self) -> bool {
        let count = self.found.len();
        while let Some((packet, _, address)) = receive(&self.socket) {
            let Packet::Here { mode, name, .. } = packet else { continue };
            // This computer answers from two addresses.
            let is_known = self
                .found
                .iter()
                .any(|found| found.address == address || address.ip().is_loopback() && found.name == name);
            if !is_known && self.found.len() < MAX_FOUND {
                self.found.push(Found { name, address, is_duel: mode == crate::battle::Mode::Duel });
            }
        }
        self.found.len() != count
    }

    pub fn found(&self) -> &[Found] {
        &self.found
    }
}

pub struct Ip {
    socket: UdpSocket,
    /// The other player. A host has none until someone joins.
    other: Option<SocketAddr>,
    /// What a host answers to those who look for one.
    here: Option<Vec<u8>>,
    last_answer: Option<Instant>,
    has_opened: bool,
}

impl Ip {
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
        Ok(Ip { socket, other: None, here: Some(here.encode()), last_answer: None, has_opened: false })
    }

    /// Goes to a host.
    pub fn join(host: SocketAddr) -> Result<Ip, String> {
        let opened = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0))
            .and_then(|socket| socket.set_nonblocking(true).map(|()| socket));
        let socket = opened.map_err(|error| format!("The network can't be used: {error}."))?;
        Ok(Ip { socket, other: Some(host), here: None, last_answer: None, has_opened: false })
    }
}

impl Transport for Ip {
    fn pace(&self) -> Pace {
        Pace::Live
    }

    fn send(&mut self, bytes: &[u8]) {
        // A packet that is lost, here or on the way, is made up for by the next one.
        if let Some(other) = self.other {
            let _ = self.socket.send_to(bytes, other);
        }
    }

    fn next(&mut self) -> Option<News> {
        if !std::mem::replace(&mut self.has_opened, true) {
            return Some(News::Open);
        }
        while let Some((packet, bytes, from)) = receive(&self.socket) {
            match (&packet, self.other, &self.here) {
                (Packet::Find, None, Some(here)) => {
                    if self.last_answer.is_none_or(|last| last.elapsed() >= ANSWER_EVERY) {
                        let _ = self.socket.send_to(here, from);
                        self.last_answer = Some(Instant::now());
                    }
                }
                // The first one who joins is the other player. After that nobody else gets in.
                (Packet::Join { .. }, None, _) => {
                    self.other = Some(from);
                    return Some(News::Heard(bytes));
                }
                (_, Some(other), _) if other == from => return Some(News::Heard(bytes)),
                _ => {}
            }
        }
        None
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
            search.listen().then_some(())
        });
        assert_eq!(search.found(), [Found { name: "ada".into(), address, is_duel: true }]);
        let mut guest = Ip::join(address).unwrap();
        let mut stranger = Ip::join(address).unwrap();
        assert_eq!(guest.next(), Some(News::Open));
        guest.send(b"something else");
        guest.send(&Packet::Join { token: 7 }.encode());
        assert_eq!(soon(|| host.next()), News::Heard(Packet::Join { token: 7 }.encode()));
        // Nobody else gets a word in.
        stranger.send(&Packet::Join { token: 8 }.encode());
        stranger.send(&Packet::Leave { session: 0 }.encode());
        let start = Packet::Start { token: 7, session: 1, setup: Setup { mode: Mode::Duel, map: 0, seed: 3 } };
        host.send(&start.encode());
        assert_eq!(soon(|| guest.next()), News::Heard(start.encode()));
        std::thread::sleep(Duration::from_millis(30));
        assert_eq!(host.next(), None);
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
        assert!(resolve("192.0.2.7:port").is_err());
        assert!(resolve("no-such-device.invalid").unwrap_err().contains("no-such-device.invalid"));
    }

    #[test]
    fn the_devices_of_tailscale_are_those_online() {
        let status = "100.101.0.1   cardputer   ada@   linux   -\n\
                      100.101.0.2   workbench   ada@   macOS   active; direct 192.0.2.9:41641\n\
                      100.101.0.3   attic       ada@   linux   offline, last seen 3d ago\n\
                      100.101.0.4   pocket      ada@   iOS     -\n\
                      \n# Health check:\n#     - something\n";
        let own = Some(Ipv4Addr::new(100, 101, 0, 1));
        assert_eq!(others_in(status, own), [("workbench".to_string(), Ipv4Addr::new(100, 101, 0, 2))]);
        assert!(others_in("Tailscale is stopped.\n", None).is_empty());
        assert!(is_tailscale(Ipv4Addr::new(100, 64, 0, 1)) && !is_tailscale(Ipv4Addr::new(100, 128, 0, 1)));
    }
}
