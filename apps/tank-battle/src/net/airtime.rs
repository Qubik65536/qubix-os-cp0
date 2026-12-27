//! How much a game over the radio may send. Messages decides that, with the rules of the region that the user has
//! confirmed, and counts what is really sent. This file reads what it says, holds packets back until they may go out,
//! and refuses a game that doesn't fit the rules.

/// A round needs one packet of the game from each side, and each answers the other's.
const HOUR_MS: u64 = 60 * 60 * 1000;
/// With less than this many rounds left in the hour a game isn't worth its start.
const FEWEST_ROUNDS: u64 = 20;

/// The first line of Messages, without its first word.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Airtime {
    pub radio: &'static str,
    pub region: String,
    pub power_dbm: i32,
    /// How long the longest packet of a game takes, and an answer.
    pub packet_us: u64,
    pub answer_us: u64,
    /// The share of an hour that this device may send.
    pub percent: u64,
    pub left_us: u64,
    /// The least time between two packets.
    pub pace_ms: u64,
}

fn title(region: &str) -> String {
    region
        .split('-')
        .map(|word| word.split_at_checked(1).map_or(String::new(), |(first, rest)| first.to_uppercase() + rest))
        .collect::<Vec<_>>()
        .join(" ")
}

impl Airtime {
    /// None when a value is missing or makes no sense, and then nothing is sent.
    pub fn parse(line: &str) -> Option<Airtime> {
        let mut words = line.split(' ');
        let radio = match words.next()? {
            "lora" => "LoRa",
            "sub-ghz" => "Sub-GHz",
            _ => return None,
        };
        let region = title(words.next().filter(|region| !region.is_empty())?);
        let power_dbm = words.next()?.parse().ok()?;
        let mut number = || words.next()?.parse::<u64>().ok();
        let (packet_us, answer_us) = (number()?, number()?);
        let (percent, left_us, pace_ms) = (number()?, number()?, number()?);
        let makes_sense =
            packet_us > 0 && answer_us > 0 && (1..=100).contains(&percent) && pace_ms > 0 && words.next().is_none();
        makes_sense.then_some(Airtime { radio, region, power_dbm, packet_us, answer_us, percent, left_us, pace_ms })
    }

    fn round_us(&self) -> u64 {
        self.packet_us + self.answer_us
    }

    /// The most that a game at its pace sends in an hour, in thousandths of the hour.
    fn permille(&self) -> u64 {
        (HOUR_MS.div_ceil(self.pace_ms) + 1) * self.round_us() / HOUR_MS
    }

    /// The name of the cap that has this radio.
    pub fn cap(&self) -> &'static str {
        if self.radio == "LoRa" {
            "LoRa Cap (Cap-LoRa-1262)"
        } else {
            "CC1101 Cap (Cap-CC1101)"
        }
    }

    pub fn has_limit(&self) -> bool {
        self.percent < 100
    }

    /// How many rounds fit into what is left of the hour. None without a limit.
    pub fn rounds_left(&self) -> Option<u64> {
        self.has_limit().then(|| self.left_us / self.round_us())
    }

    /// Why no game may start.
    pub fn refusal(&self) -> Option<String> {
        if self.permille() > self.percent * 10 {
            return Some(format!("A game would send for longer than {} % of an hour.", self.percent));
        }
        if self.rounds_left().is_some_and(|rounds| rounds < FEWEST_ROUNDS) {
            return Some("The radio may hardly send any more in this hour. Please try again later.".into());
        }
        None
    }

    pub fn describe(&self) -> String {
        format!("{}, {}, {} dBm", self.radio, self.region, self.power_dbm)
    }
}

/// Holds packets back so that they keep the pace.
#[derive(Clone, Copy, Debug, Default)]
pub struct Gate {
    pace_ms: u64,
    last_ms: Option<u64>,
}

impl Gate {
    pub fn new(pace_ms: u64) -> Gate {
        Gate { pace_ms, last_ms: None }
    }

    pub fn wait_ms(&self, now_ms: u64) -> u64 {
        self.last_ms.map_or(0, |last| (last + self.pace_ms).saturating_sub(now_ms))
    }

    /// Whether a packet may go out now. If so it counts as sent.
    pub fn pass(&mut self, now_ms: u64) -> bool {
        let is_open = self.wait_ms(now_ms) == 0;
        if is_open {
            self.last_ms = Some(now_ms);
        }
        is_open
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What Messages says for each region and radio.
    const LINES: [&str; 8] = [
        "lora europe 22 69760 51840 10 360000000 1824",
        "lora north-america 11 53888 38528 100 3600000000 555",
        "lora australia 14 53888 38528 100 3600000000 555",
        "lora new-zealand 22 53888 38528 100 3600000000 555",
        "sub-ghz europe 6 343516 203442 10 360000000 8205",
        "sub-ghz north-america -8 343516 203442 100 3600000000 3282",
        "sub-ghz australia 8 343516 203442 100 3600000000 3282",
        "sub-ghz new-zealand 8 343516 203442 100 3600000000 3282",
    ];

    #[test]
    fn a_game_fits_the_rules_of_every_region_with_both_radios() {
        for line in LINES {
            let airtime = Airtime::parse(line).unwrap();
            assert_eq!(airtime.refusal(), None, "{line}");
            assert!(airtime.permille() <= airtime.percent * 10, "{line}");
        }
        assert_eq!(Airtime::parse(LINES[1]).unwrap().describe(), "LoRa, North America, 11 dBm");
    }

    #[test]
    fn an_hour_through_the_gate_never_sends_for_longer_than_the_region_allows() {
        for line in LINES {
            let airtime = Airtime::parse(line).unwrap();
            let mut gate = Gate::new(airtime.pace_ms);
            // A player who would send all the time.
            let sent = (0..HOUR_MS).step_by(5).filter(|now| gate.pass(*now)).count() as u64;
            assert!(sent > 300, "{line}");
            assert!(sent * airtime.round_us() <= airtime.percent * HOUR_MS * 10, "{line}");
        }
    }

    #[test]
    fn a_game_without_rounds_would_break_the_rules_or_fill_the_channel() {
        // Fifteen packets a second from each side, as over the network. That is why the radio has rounds.
        for line in LINES {
            let live = Airtime { pace_ms: 1000 / 15, ..Airtime::parse(line).unwrap() };
            let is_refused = live.refusal().is_some();
            assert!(is_refused || live.permille() * 2 > 1000, "{line}");
            assert!(is_refused || !live.has_limit(), "{line}");
        }
    }

    #[test]
    fn a_used_up_hour_a_wrong_pace_and_a_broken_line_start_no_game() {
        let europe = Airtime::parse(LINES[0]).unwrap();
        assert_eq!(europe.rounds_left(), Some(2960));
        assert!(Airtime { left_us: 1_000_000, ..europe.clone() }.refusal().unwrap().contains("this hour"));
        assert!(Airtime { pace_ms: 900, ..europe }.refusal().unwrap().contains("10 %"));
        for bad in [
            "",
            "lora",
            "lora europe 22 69760 51840 10 360000000",
            "lora europe 22 0 0 10 1 0",
            "wifi europe 1 1 1 1 1 1",
            "lora europe 22 69760 51840 0 1 1824",
            "lora europe 22 1 1 101 1 1",
            "lora europe 22 1 1 10 1 1 1",
        ] {
            assert_eq!(Airtime::parse(bad), None, "{bad}");
        }
    }

    #[test]
    fn the_gate_says_how_long_it_stays_closed() {
        let mut gate = Gate::new(1000);
        assert!(gate.pass(50) && !gate.pass(1049));
        assert_eq!((gate.wait_ms(550), gate.wait_ms(1050)), (500, 0));
        assert!(gate.pass(1050));
    }
}
