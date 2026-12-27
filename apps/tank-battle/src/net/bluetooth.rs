//! Plays over Bluetooth, between two devices that are paired. They connect directly, without a network. The game uses a
//! channel of L2CAP, the layer of Bluetooth that keeps packets whole and in order. Linux has it as a kind of socket, which
//! needs no library, but calls into C: this file is the only one of the game with unsafe code.
//!
//! UNTESTED between two devices: only one was there. The host's side was started on a CardputerZero.

use super::ip::Work;
use super::transport::{News, Pace, Transport};

/// A Bluetooth address, as it is written, from the highest byte.
pub type Address = [u8; 6];

fn address_of(text: &str) -> Option<Address> {
    let bytes: Option<Vec<u8>> =
        text.split(':').map(|part| (part.len() == 2).then(|| u8::from_str_radix(part, 16).ok())?).collect();
    bytes?.try_into().ok()
}

/// The devices in what `bluetoothctl devices Paired` prints.
fn devices_in(text: &str) -> Vec<(String, Address)> {
    let device = |line: &str| {
        let (address, name) = line.trim().strip_prefix("Device ")?.split_once(' ')?;
        Some((name.to_string(), address_of(address)?))
    };
    text.lines().filter_map(device).collect()
}

/// The devices that this one is paired with.
pub fn paired(work: &Work) -> Vec<(String, Address)> {
    devices_in(&work.output_of("bluetoothctl", &["devices", "Paired"]))
}

#[cfg(target_os = "linux")]
mod socket {
    use super::Address;
    use std::io::{Error, ErrorKind, Result};
    use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
    use std::os::raw::{c_int, c_void};

    /// The number of the game's channel. Those from 0x1001 on are free for programs, and the lowest bit of the first byte
    /// is set in all of them.
    const PSM: u16 = 0x1047;

    // From sys/socket.h, poll.h and bluetooth/bluetooth.h, the same on every Linux that Qubix OS runs on.
    const AF_BLUETOOTH: c_int = 31;
    const SOCK_SEQPACKET: c_int = 5;
    const SOCK_NONBLOCK: c_int = 0o4000;
    const SOCK_CLOEXEC: c_int = 0o2000000;
    const BTPROTO_L2CAP: c_int = 0;
    const MSG_NOSIGNAL: c_int = 0x4000;
    const SOL_SOCKET: c_int = 1;
    const SO_ERROR: c_int = 4;
    const SOL_BLUETOOTH: c_int = 274;
    const BT_SECURITY: c_int = 4;
    /// Only between paired devices, and encrypted.
    const BT_SECURITY_MEDIUM: u8 = 2;
    const POLLOUT: i16 = 4;
    const EINPROGRESS: i32 = 115;

    #[repr(C)]
    struct Place {
        family: u16,
        psm: u16,
        /// From the lowest byte.
        address: Address,
        channel: u16,
        kind: u8,
    }

    #[repr(C)]
    struct Poll {
        socket: c_int,
        events: i16,
        answers: i16,
    }

    extern "C" {
        fn socket(domain: c_int, kind: c_int, protocol: c_int) -> c_int;
        fn bind(socket: c_int, place: *const Place, length: u32) -> c_int;
        fn listen(socket: c_int, backlog: c_int) -> c_int;
        fn accept4(socket: c_int, place: *mut c_void, length: *mut u32, flags: c_int) -> c_int;
        fn connect(socket: c_int, place: *const Place, length: u32) -> c_int;
        fn send(socket: c_int, bytes: *const c_void, length: usize, flags: c_int) -> isize;
        fn recv(socket: c_int, bytes: *mut c_void, length: usize, flags: c_int) -> isize;
        fn setsockopt(socket: c_int, level: c_int, option: c_int, value: *const c_void, length: u32) -> c_int;
        fn getsockopt(socket: c_int, level: c_int, option: c_int, value: *mut c_int, length: *mut u32) -> c_int;
        fn poll(polls: *mut Poll, count: std::os::raw::c_ulong, wait_ms: c_int) -> c_int;
    }

    const PLACE_SIZE: u32 = std::mem::size_of::<Place>() as u32;

    fn place(address: Address) -> Place {
        let mut lowest_first = address;
        lowest_first.reverse();
        Place { family: AF_BLUETOOTH as u16, psm: PSM.to_le(), address: lowest_first, channel: 0, kind: 0 }
    }

    fn checked(result: c_int) -> Result<c_int> {
        if result < 0 {
            Err(Error::last_os_error())
        } else {
            Ok(result)
        }
    }

    fn open() -> Result<OwnedFd> {
        // SAFETY: the call takes numbers only, and a socket that it gives belongs to nobody else.
        let socket = unsafe {
            OwnedFd::from_raw_fd(checked(socket(
                AF_BLUETOOTH,
                SOCK_SEQPACKET | SOCK_NONBLOCK | SOCK_CLOEXEC,
                BTPROTO_L2CAP,
            ))?)
        };
        // The level, and the size of the key, which the system chooses.
        let security = [BT_SECURITY_MEDIUM, 0];
        // SAFETY: the two bytes live until the call returns, and their number is the one that is given.
        unsafe { checked(setsockopt(socket.as_raw_fd(), SOL_BLUETOOTH, BT_SECURITY, security.as_ptr().cast(), 2))? };
        Ok(socket)
    }

    /// Waits for others at this device's address.
    pub fn host() -> Result<OwnedFd> {
        let socket = open()?;
        // SAFETY: the place lives until the call returns, and its size is the one that is given.
        unsafe {
            checked(bind(socket.as_raw_fd(), &place([0; 6]), PLACE_SIZE))?;
            checked(listen(socket.as_raw_fd(), 1))?;
        }
        Ok(socket)
    }

    /// Someone who has connected.
    pub fn accept(host: &OwnedFd) -> Result<OwnedFd> {
        // SAFETY: null for the place says that nobody wants it. The new socket belongs to nobody else.
        unsafe {
            checked(accept4(host.as_raw_fd(), std::ptr::null_mut(), std::ptr::null_mut(), SOCK_NONBLOCK | SOCK_CLOEXEC))
                .map(|raw| OwnedFd::from_raw_fd(raw))
        }
    }

    /// Starts to connect. `is_connected` tells when it is done.
    pub fn join(address: Address) -> Result<OwnedFd> {
        let socket = open()?;
        // SAFETY: as in `host`.
        match unsafe { checked(connect(socket.as_raw_fd(), &place(address), PLACE_SIZE)) } {
            Err(error) if error.raw_os_error() != Some(EINPROGRESS) => Err(error),
            _ => Ok(socket),
        }
    }

    pub fn is_connected(socket: &OwnedFd) -> Result<bool> {
        let mut asked = Poll { socket: socket.as_raw_fd(), events: POLLOUT, answers: 0 };
        let (mut failure, mut length) = (0, std::mem::size_of::<c_int>() as u32);
        // SAFETY: both calls write into values that live here, and get their right sizes.
        unsafe {
            if checked(poll(&mut asked, 1, 0))? == 0 {
                return Ok(false);
            }
            checked(getsockopt(socket.as_raw_fd(), SOL_SOCKET, SO_ERROR, &mut failure, &mut length))?;
        }
        if failure != 0 {
            Err(Error::from_raw_os_error(failure))
        } else {
            Ok(true)
        }
    }

    pub fn write(socket: &OwnedFd, bytes: &[u8]) -> Result<()> {
        // SAFETY: the bytes live until the call returns, and their number is the one that is given.
        let sent = unsafe { send(socket.as_raw_fd(), bytes.as_ptr().cast(), bytes.len(), MSG_NOSIGNAL) };
        if sent < 0 {
            Err(Error::last_os_error())
        } else {
            Ok(())
        }
    }

    /// The next packet, or None when there is none yet. An error says that the other side is gone.
    pub fn read(socket: &OwnedFd) -> Result<Option<Vec<u8>>> {
        let mut buffer = [0u8; 2 * super::super::packet::MAX];
        // SAFETY: the call writes at most as many bytes as the buffer has.
        let length = unsafe { recv(socket.as_raw_fd(), buffer.as_mut_ptr().cast(), buffer.len(), 0) };
        match length {
            1.. => Ok(Some(buffer[..length as usize].to_vec())),
            0 => Err(ErrorKind::ConnectionReset.into()),
            _ => match Error::last_os_error() {
                error if error.kind() == ErrorKind::WouldBlock => Ok(None),
                error => Err(error),
            },
        }
    }

    #[cfg(test)]
    mod tests {
        #[test]
        fn the_place_has_the_layout_of_linux() {
            assert_eq!(std::mem::size_of::<super::Place>(), 14);
            assert_eq!(std::mem::offset_of!(super::Place, channel), 10);
            let place = super::place([1, 2, 3, 4, 5, 6]);
            assert_eq!((place.address, place.psm & 0x0101), ([6, 5, 4, 3, 2, 1], 1));
        }
    }
}

/// Other systems have no such sockets, so an emulator there has no Bluetooth.
#[cfg(not(target_os = "linux"))]
mod socket {
    use super::Address;
    use std::io::{ErrorKind, Result};
    use std::os::fd::OwnedFd;

    pub fn host() -> Result<OwnedFd> {
        Err(ErrorKind::Unsupported.into())
    }

    pub fn accept(_: &OwnedFd) -> Result<OwnedFd> {
        Err(ErrorKind::Unsupported.into())
    }

    pub fn join(_: Address) -> Result<OwnedFd> {
        Err(ErrorKind::Unsupported.into())
    }

    pub fn is_connected(_: &OwnedFd) -> Result<bool> {
        Err(ErrorKind::Unsupported.into())
    }

    pub fn write(_: &OwnedFd, _: &[u8]) -> Result<()> {
        Err(ErrorKind::Unsupported.into())
    }

    pub fn read(_: &OwnedFd) -> Result<Option<Vec<u8>>> {
        Err(ErrorKind::Unsupported.into())
    }
}

enum Stage {
    Hosting(std::os::fd::OwnedFd),
    Joining(std::os::fd::OwnedFd),
    Connected(std::os::fd::OwnedFd),
    Over,
}

pub struct Bluetooth {
    stage: Stage,
    /// Why nothing goes out any more. What has come in before that is still read first.
    failure: Option<std::io::Error>,
}

/// Whether a call works again soon by itself: nobody is there yet, the buffer is full, or who came has gone already.
fn is_passing(error: &std::io::Error) -> bool {
    use std::io::ErrorKind;
    /// ENOBUFS of Linux, which has no kind of its own.
    const FULL: i32 = 105;
    matches!(
        error.kind(),
        ErrorKind::WouldBlock | ErrorKind::Interrupted | ErrorKind::ConnectionAborted | ErrorKind::OutOfMemory
    ) || error.raw_os_error() == Some(FULL)
}

fn sentence(error: &std::io::Error) -> String {
    use std::io::ErrorKind;
    match error.kind() {
        ErrorKind::Unsupported => "This computer has no Bluetooth for games.".into(),
        ErrorKind::ConnectionRefused => "The other device doesn't wait for a player.".into(),
        ErrorKind::TimedOut | ErrorKind::HostUnreachable => {
            "The other device is out of reach, or its Bluetooth is off.".into()
        }
        ErrorKind::AddrInUse => "Another game on this device already waits for a player.".into(),
        ErrorKind::ConnectionReset | ErrorKind::ConnectionAborted | ErrorKind::NotConnected => {
            "The other player is gone.".into()
        }
        ErrorKind::NetworkDown => "Bluetooth is off. Settings turns it on.".into(),
        _ => format!("Bluetooth doesn't work: {error}."),
    }
}

impl Bluetooth {
    fn at(stage: Stage) -> Bluetooth {
        Bluetooth { stage, failure: None }
    }

    pub fn host() -> Result<Bluetooth, String> {
        socket::host().map(|socket| Bluetooth::at(Stage::Hosting(socket))).map_err(|error| sentence(&error))
    }

    pub fn join(address: Address) -> Result<Bluetooth, String> {
        socket::join(address).map(|socket| Bluetooth::at(Stage::Joining(socket))).map_err(|error| sentence(&error))
    }

    fn close(&mut self, error: &std::io::Error) -> Option<News> {
        self.stage = Stage::Over;
        Some(News::Closed(sentence(error)))
    }
}

impl Transport for Bluetooth {
    fn pace(&self) -> Pace {
        Pace::Live
    }

    fn send(&mut self, bytes: &[u8]) -> bool {
        if let Stage::Connected(socket) = &self.stage {
            // A full buffer drops the packet, and the next one makes up for it.
            self.failure = socket::write(socket, bytes).err().filter(|error| !is_passing(error));
        }
        true
    }

    fn next(&mut self) -> Option<News> {
        match std::mem::replace(&mut self.stage, Stage::Over) {
            Stage::Hosting(host) => match socket::accept(&host) {
                // Nobody else can connect after the first one, as the waiting socket closes.
                Ok(guest) => {
                    self.stage = Stage::Connected(guest);
                    Some(News::Open)
                }
                Err(error) if is_passing(&error) => {
                    self.stage = Stage::Hosting(host);
                    None
                }
                Err(error) => self.close(&error),
            },
            Stage::Joining(socket) => match socket::is_connected(&socket) {
                Ok(is_done) => {
                    self.stage = if is_done { Stage::Connected(socket) } else { Stage::Joining(socket) };
                    is_done.then_some(News::Open)
                }
                Err(error) => self.close(&error),
            },
            Stage::Connected(socket) => match (socket::read(&socket), self.failure.take()) {
                (Ok(None), Some(error)) | (Err(error), _) => self.close(&error),
                (Ok(packet), failure) => {
                    self.failure = failure;
                    self.stage = Stage::Connected(socket);
                    packet.map(News::Heard)
                }
            },
            Stage::Over => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn paired_devices_are_read_with_their_names() {
        let text =
            "Device 02:00:00:00:00:01 Ada's Cardputer\nDevice 02:00:00:00:00 Broken\nNo default controller available\n";
        assert_eq!(devices_in(text), [("Ada's Cardputer".to_string(), [2, 0, 0, 0, 0, 1])]);
        assert!(devices_in("").is_empty() && address_of("02:00:00:00:00:0").is_none());
    }

    /// A file stands for a socket that is broken for good.
    #[cfg(unix)]
    #[test]
    fn an_error_that_stays_ends_the_game_and_one_that_passes_does_not() {
        let broken = || std::os::fd::OwnedFd::from(std::fs::File::open("/dev/null").unwrap());
        let mut host = Bluetooth::at(Stage::Hosting(broken()));
        assert!(matches!(host.next(), Some(News::Closed(why)) if why.contains("Bluetooth")));
        assert_eq!(host.next(), None);
        let mut guest = Bluetooth::at(Stage::Connected(broken()));
        assert!(guest.send(&[1]) && guest.failure.is_some());
        assert!(matches!(guest.next(), Some(News::Closed(why)) if why.contains("Bluetooth")));
        for (error, passes) in [
            (std::io::ErrorKind::WouldBlock.into(), true),
            (std::io::ErrorKind::ConnectionAborted.into(), true),
            (std::io::Error::from_raw_os_error(105), true),
            (std::io::ErrorKind::NotConnected.into(), false),
            (std::io::ErrorKind::ConnectionReset.into(), false),
        ] {
            assert_eq!(is_passing(&error), passes, "{error}");
        }
    }

    #[cfg(not(target_os = "linux"))]
    #[test]
    fn a_computer_without_it_says_so() {
        assert!(Bluetooth::host().err().unwrap().contains("no Bluetooth"));
        assert!(Bluetooth::join([0; 6]).is_err());
    }
}
