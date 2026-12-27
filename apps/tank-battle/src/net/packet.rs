//! What two devices say to each other. A packet is short enough for every way to connect: the longest one of a game
//! over the radio or infrared has 12 bytes.
//!
//! ```text
//! head:1 session:2 fields checksum:2
//! ```
//!
//! The head has the kind in its lowest three bits, then who sends it, and the version in the highest two. These places
//! and the checksum stay the same in every version, so that two different ones can tell each other that they are.
//! Numbers are little-endian. Radio, Bluetooth and the network check their packets themselves. The checksum also finds
//! what they don't: a packet of something else, on the same port or in the same channel.

use crate::battle::{Mode, Order, Setup};

const VERSION: u8 = 2;
pub const MAX: usize = 64;
/// The longest name of a device, in bytes.
pub const MAX_NAME: usize = 16;
/// The most orders of one packet in a game without rounds.
pub const MAX_ORDERS: usize = 40;
/// The orders of a round.
pub const ROUND_ORDERS: usize = 6;

const GUEST: u8 = 1 << 3;
const KIND: u8 = 7;
const JOIN: u8 = 2;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Packet {
    /// Asks everyone in the network who waits for a second player.
    Find,
    /// The answer: this device does.
    Here {
        mode: Mode,
        map: u8,
        name: String,
    },
    /// The guest wants to play. Its token tells its game from that of another guest. `after` is the last game that it has
    /// played with this host, so that a question that comes late asks for no game that nobody wants.
    Join {
        token: u16,
        after: Option<u16>,
    },
    /// The host begins.
    Start {
        token: u16,
        session: u16,
        setup: Setup,
    },
    Live {
        session: u16,
        by_guest: bool,
        live: Live,
    },
    Round {
        session: u16,
        by_guest: bool,
        round: Round,
    },
    /// The orders of that round have arrived, or without a number: the game has begun here too.
    Got {
        session: u16,
        by_guest: bool,
        number: Option<u16>,
    },
    /// Someone has left the game.
    Leave {
        session: u16,
    },
}

/// A whole packet of another version of the game.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Foreign {
    /// It asks to join.
    Join,
    Other,
}

/// A part of a game that runs all the time.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Live {
    /// Where the sender is.
    pub at: u32,
    /// The first step whose order the sender doesn't have yet.
    pub needs: u32,
    /// How many steps the sender believes to be ahead.
    pub lead: i8,
    /// The step of the first order.
    pub first: u32,
    pub orders: Vec<Order>,
    /// A step, and the checksum of the battle after it.
    pub check: (u32, u32),
}

/// What a player does in a round.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Round {
    pub number: u16,
    pub orders: [Order; ROUND_ORDERS],
    /// A part of the checksum of the battle before the round.
    pub check: u16,
}

/// CRC-16/CCITT.
fn checksum(bytes: &[u8]) -> u16 {
    bytes.iter().fold(0xFFFF, |sum, byte| {
        (0..8)
            .fold(sum ^ (*byte as u16) << 8, |sum: u16, _| if sum & 0x8000 != 0 { sum << 1 ^ 0x1021 } else { sum << 1 })
    })
}

/// The content without its checksum. None when something has changed or cut it.
fn whole(bytes: &[u8]) -> Option<&[u8]> {
    let (content, sum) = bytes.split_last_chunk::<2>()?;
    (bytes.len() <= MAX && checksum(content) == u16::from_le_bytes(*sum)).then_some(content)
}

/// What a packet of another version is. None for everything else.
pub fn foreign(bytes: &[u8]) -> Option<Foreign> {
    let head = *whole(bytes)?.first()?;
    let kind = if head & KIND == JOIN { Foreign::Join } else { Foreign::Other };
    (head >> 6 != VERSION).then_some(kind)
}

fn mode_bits(mode: Mode) -> u8 {
    match mode {
        Mode::Waves => 0,
        Mode::Coop => 1,
        Mode::Duel => 2,
    }
}

/// Only the two games for two.
fn mode_of(bits: u8) -> Option<Mode> {
    match bits {
        1 => Some(Mode::Coop),
        2 => Some(Mode::Duel),
        _ => None,
    }
}

/// Two orders in a byte.
fn put_orders(orders: &[Order], out: &mut Vec<u8>) {
    for pair in orders.chunks(2) {
        out.push(pair[0].to_bits() | pair.get(1).map_or(0, |order| order.to_bits() << 4));
    }
}

fn orders_of(bytes: &[u8], count: usize) -> Vec<Order> {
    (0..count).map(|index| Order::from_bits(bytes[index / 2] >> (index % 2 * 4) & 15)).collect()
}

/// The bytes of a packet that are left to read. None stands for a packet that is too short.
struct Reader<'a>(&'a [u8]);

impl Reader<'_> {
    fn take<const N: usize>(&mut self) -> Option<[u8; N]> {
        let (first, rest) = self.0.split_first_chunk::<N>()?;
        self.0 = rest;
        Some(*first)
    }

    fn byte(&mut self) -> Option<u8> {
        self.take::<1>().map(|bytes| bytes[0])
    }

    fn short(&mut self) -> Option<u16> {
        self.take().map(u16::from_le_bytes)
    }

    fn long(&mut self) -> Option<u32> {
        self.take().map(u32::from_le_bytes)
    }
}

impl Packet {
    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(MAX);
        let mut head = |kind: u8, side: u8, session: u16| {
            out.push(VERSION << 6 | side | kind);
            out.extend(session.to_le_bytes());
        };
        let side = |by_guest: bool| if by_guest { GUEST } else { 0 };
        match self {
            Packet::Find => head(0, 0, 0),
            Packet::Here { mode, map, name } => {
                head(1, 0, 0);
                out.extend([mode_bits(*mode), *map]);
                let mut end = name.len().min(MAX_NAME);
                while !name.is_char_boundary(end) {
                    end -= 1;
                }
                out.extend(&name.as_bytes()[..end]);
            }
            Packet::Join { token, after } => {
                head(JOIN, 0, *token);
                out.extend(after.iter().flat_map(|session| session.to_le_bytes()));
            }
            Packet::Start { token, session, setup } => {
                head(3, 0, *token);
                out.extend(session.to_le_bytes());
                out.push(mode_bits(setup.mode) << 6 | setup.map & 63);
                out.extend(setup.seed.to_le_bytes());
            }
            Packet::Live { session, by_guest, live } => {
                head(4, side(*by_guest), *session);
                out.extend(live.at.to_le_bytes());
                out.extend(live.needs.to_le_bytes());
                out.push(live.lead as u8);
                out.extend(live.check.0.to_le_bytes());
                out.extend(live.check.1.to_le_bytes());
                out.extend(live.first.to_le_bytes());
                let orders = &live.orders[..live.orders.len().min(MAX_ORDERS)];
                out.push(orders.len() as u8);
                put_orders(orders, &mut out);
            }
            Packet::Round { session, by_guest, round } => {
                head(5, side(*by_guest), *session);
                out.extend(round.number.to_le_bytes());
                out.extend(round.check.to_le_bytes());
                put_orders(&round.orders, &mut out);
            }
            Packet::Leave { session } => head(6, 0, *session),
            Packet::Got { session, by_guest, number } => {
                head(7, side(*by_guest), *session);
                out.extend(number.iter().flat_map(|number| number.to_le_bytes()));
            }
        }
        out.extend(checksum(&out).to_le_bytes());
        out
    }

    /// None for anything that isn't a whole packet of this version.
    pub fn decode(bytes: &[u8]) -> Option<Packet> {
        let mut reader = Reader(whole(bytes)?);
        let head = reader.byte()?;
        let session = reader.short()?;
        let by_guest = head & GUEST != 0;
        if head >> 6 != VERSION {
            return None;
        }
        let packet = match head & KIND {
            0 => Packet::Find,
            1 => {
                let mode = mode_of(reader.byte()?)?;
                let map = reader.byte()?;
                let name = std::mem::take(&mut reader.0);
                let text = std::str::from_utf8(name).ok().filter(|text| text.len() <= MAX_NAME)?;
                // A line break of another device would break the line on the screen.
                Packet::Here { mode, map, name: text.chars().filter(|character| !character.is_control()).collect() }
            }
            JOIN => Packet::Join { token: session, after: reader.short() },
            3 => {
                let begun = reader.short()?;
                let game = reader.byte()?;
                let setup = Setup { mode: mode_of(game >> 6)?, map: game & 63, seed: reader.long()? };
                Packet::Start { token: session, session: begun, setup }
            }
            4 => {
                let (at, needs, lead) = (reader.long()?, reader.long()?, reader.byte()? as i8);
                let check = (reader.long()?, reader.long()?);
                let (first, count) = (reader.long()?, reader.byte()? as usize);
                let packed = std::mem::take(&mut reader.0);
                if count > MAX_ORDERS || packed.len() != count.div_ceil(2) {
                    return None;
                }
                Packet::Live {
                    session,
                    by_guest,
                    live: Live { at, needs, lead, first, orders: orders_of(packed, count), check },
                }
            }
            5 => {
                let (number, check) = (reader.short()?, reader.short()?);
                let packed = reader.take::<{ ROUND_ORDERS / 2 }>()?;
                let orders = orders_of(&packed, ROUND_ORDERS).try_into().ok()?;
                Packet::Round { session, by_guest, round: Round { number, orders, check } }
            }
            6 => Packet::Leave { session },
            _ => Packet::Got { session, by_guest, number: reader.short() },
        };
        reader.0.is_empty().then_some(packet)
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use arcade::{Direction, Random};

    /// A packet as another version of the game would send it.
    pub fn as_version(version: u8, packet: &Packet) -> Vec<u8> {
        let mut bytes = packet.encode();
        bytes.truncate(bytes.len() - 2);
        bytes[0] = bytes[0] & 63 | version << 6;
        bytes.extend(checksum(&bytes).to_le_bytes());
        bytes
    }

    fn samples() -> Vec<Packet> {
        let fire = Order { direction: Some(Direction::Left), fire: true };
        let setup = Setup { mode: Mode::Duel, map: 7, seed: 0xDEAD_BEEF };
        let live = Live {
            at: 90_000,
            needs: 89_990,
            lead: -3,
            first: 89_980,
            orders: vec![fire; 15],
            check: (89_970, 0x1234_5678),
        };
        let mut orders = [Order::default(); ROUND_ORDERS];
        orders[1] = fire;
        let round = Round { number: 513, orders, check: 0xABCD };
        vec![
            Packet::Find,
            Packet::Here { mode: Mode::Coop, map: 3, name: "Ada's Cardputer".into() },
            Packet::Join { token: 0xFFFF, after: None },
            Packet::Join { token: 1, after: Some(0xFFFF) },
            Packet::Start { token: 1, session: 2, setup },
            Packet::Live { session: 9, by_guest: true, live },
            Packet::Round { session: 9, by_guest: false, round },
            Packet::Leave { session: 9 },
            Packet::Got { session: 9, by_guest: true, number: Some(513) },
            Packet::Got { session: 9, by_guest: true, number: None },
        ]
    }

    #[test]
    fn every_packet_comes_back() {
        for packet in samples() {
            assert_eq!(Packet::decode(&packet.encode()), Some(packet));
        }
    }

    #[test]
    fn a_game_in_rounds_fits_the_radio_and_infrared() {
        for packet in samples() {
            let size = packet.encode().len();
            match packet {
                Packet::Here { .. } | Packet::Live { .. } => assert!(size <= MAX),
                _ => assert!(size <= 12, "{packet:?} has {size} bytes"),
            }
        }
    }

    #[test]
    fn a_changed_or_cut_packet_is_none() {
        for packet in samples() {
            let bytes = packet.encode();
            for bit in 0..bytes.len() * 8 {
                let mut changed = bytes.clone();
                changed[bit / 8] ^= 1 << (bit % 8);
                assert_eq!(Packet::decode(&changed), None);
            }
            assert!((0..bytes.len()).all(|end| Packet::decode(&bytes[..end]).is_none()));
        }
    }

    #[test]
    fn a_packet_of_another_version_is_known_as_one_and_never_read() {
        for packet in samples() {
            let bytes = packet.encode();
            assert_eq!(foreign(&bytes), None);
            for version in (0..4).filter(|version| *version != VERSION) {
                let kind = if matches!(packet, Packet::Join { .. }) { Foreign::Join } else { Foreign::Other };
                let other = as_version(version, &packet);
                assert_eq!((Packet::decode(&other), foreign(&other)), (None, Some(kind)));
                assert_eq!(foreign(&other[1..]), None);
            }
        }
    }

    #[test]
    fn random_bytes_with_a_right_checksum_never_panic() {
        let mut random = Random::new(3);
        for _ in 0..50_000 {
            let mut bytes: Vec<u8> = (0..random.below(MAX as u32 + 4)).map(|_| random.bits() as u8).collect();
            if let Some(head) = bytes.first_mut() {
                *head = *head & 63 | VERSION << 6;
            }
            bytes.extend(checksum(&bytes).to_le_bytes());
            if let Some(packet) = Packet::decode(&bytes) {
                assert!(packet.encode().len() <= MAX);
            }
        }
    }

    #[test]
    fn a_long_name_is_cut_between_characters() {
        let here = Packet::Here { mode: Mode::Duel, map: 0, name: "äöüäöüäöüäöü".into() };
        let Some(Packet::Here { name, .. }) = Packet::decode(&here.encode()) else { panic!() };
        assert_eq!(name, "äöüäöüäö");
    }
}
