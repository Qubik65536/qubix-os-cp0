//! What comes before a game for two: the kind of connection, who hosts, and the address or the code that has to be typed.

use std::net::{Ipv4Addr, SocketAddr};

use arcade::{place, Direction, Random};
use qubix::{
    key, Canvas, Context, Field, FieldOutcome, Hint, Key, ListEvent, ListItem, ListOptions, ListState, Role as Paint,
};
use qubix::{Space, Ui};

use crate::battle::maps::MAPS;
use crate::battle::{Mode, Setup};
use crate::net::bluetooth::{self, Bluetooth};
use crate::net::duo::Role;
use crate::net::ip::{self, Addresses, Found, Ip, Later, Search, Work};
use crate::net::packet::Packet;
use crate::net::relay::{Kind, Relay, CODE_LENGTH};
use crate::net::transport::Transport;
use crate::shared::Shared;

const ROWS: u32 = 5;
const ASK_EVERY_MS: u32 = 1000;
const LOOK_MS: u32 = 100;
/// Nobody waits longer than this for the address of a name.
const NAME_MS: u32 = 15_000;
const ADDRESS_LIMIT: usize = 64;
const CAPS: &str = "Both need the same cap:\nCap-LoRa-1262 or Cap-CC1101.";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Way {
    Network,
    Bluetooth,
    Radio,
    Infrared,
}

impl Way {
    const ALL: [Way; 4] = [Way::Network, Way::Bluetooth, Way::Radio, Way::Infrared];

    pub fn name(self) -> &'static str {
        ["Network", "Bluetooth", "LoRa or Sub-GHz", "Infrared"][self as usize]
    }

    fn pace(self) -> &'static str {
        match self {
            Way::Network | Way::Bluetooth => "Live",
            Way::Radio | Way::Infrared => "In Rounds",
        }
    }

    fn about(self) -> &'static str {
        match self {
            Way::Network => "Both devices are in the same network, or both use Tailscale.",
            Way::Bluetooth => "Both devices are paired, and in the same room.",
            Way::Radio => "Both need the LoRa Cap, or both the CC1101 Cap. It may send little, so you plan in turns.",
            Way::Infrared => "Both point at each other, close by. Light is slow, so you plan in turns.",
        }
    }
}

/// A row behind a kind of connection.
#[derive(Clone, Debug, PartialEq, Eq)]
enum Door {
    Host(Mode),
    /// Asks for the address of a host.
    Address,
    /// Infrared, and the radio after its code.
    Join,
    Found(Found),
    Tailscale(String, Ipv4Addr),
    Paired(String, bluetooth::Address),
}

impl Door {
    fn row(&self) -> (&str, &str) {
        let mode = |is_duel: bool| if is_duel { "Duel" } else { "Co-op" };
        match self {
            Door::Host(mode) => ("Host a Game", if *mode == Mode::Duel { "Duel" } else { "Co-op" }),
            Door::Address => ("Join by Address", ""),
            Door::Join => ("Join a Game", ""),
            Door::Found(found) => (&found.name, mode(found.is_duel)),
            Door::Tailscale(name, _) => (name, "Tailscale"),
            Door::Paired(name, _) => (name, "Paired"),
        }
    }

    /// Whether it leads to the same place, also when another game is hosted there by now.
    fn is_same(&self, other: &Door) -> bool {
        match (self, other) {
            (Door::Found(one), Door::Found(other)) => one.address == other.address,
            _ => self == other,
        }
    }
}

/// A connection that has begun, and what the player should know while it waits.
pub struct Opened {
    pub transport: Box<dyn Transport>,
    pub role: Role,
    /// The code that the other player has to type.
    pub code: Option<String>,
    pub notes: Vec<String>,
    /// What is hosted, if the list of the network has it.
    pub listed: Option<(Mode, u8)>,
}

pub enum Went {
    Stay,
    Back,
    Play(Opened),
}

/// What a thread has found out about this device.
struct Known {
    addresses: Addresses,
    paired: Vec<(String, bluetooth::Address)>,
}

/// A name that is being looked up.
struct Resolving {
    name: String,
    answer: Later<Result<SocketAddr, String>>,
    waited_ms: u32,
}

struct Typing {
    field: Field,
    is_code: bool,
}

pub struct Connect {
    /// The tests press random keys, and must call nobody.
    may_connect: bool,
    way: Option<Way>,
    ways: ListState,
    doors: ListState,
    known: Option<Known>,
    /// Finds out what is known, on a thread.
    look: fn(Way, &Work) -> Known,
    looking: Option<Later<Known>>,
    search: Option<Search>,
    since_ask_ms: u32,
    typing: Option<Typing>,
    resolving: Option<Resolving>,
    /// Why the last try didn't work.
    pub problem: Option<String>,
}

fn has_bluetooth() -> bool {
    place::may_use_hardware(place::environment)
}

fn look(way: Way, work: &Work) -> Known {
    if way == Way::Bluetooth {
        Known { addresses: Addresses::default(), paired: bluetooth::paired(work) }
    } else {
        Known { addresses: Addresses::look(work), paired: Vec::new() }
    }
}

/// A code as it was typed, or None when it can't be one.
fn code_of(typed: &str) -> Option<String> {
    let code = typed.trim();
    (code.len() == CODE_LENGTH && code.bytes().all(|digit| digit.is_ascii_digit())).then(|| code.to_string())
}

fn new_code(random: &mut Random) -> String {
    (0..CODE_LENGTH).map(|_| char::from(b'0' + random.below(10) as u8)).collect()
}

fn guest(transport: impl Transport + 'static, notes: &[&str]) -> Opened {
    let notes = notes.iter().map(|note| note.to_string()).collect();
    Opened { transport: Box::new(transport), role: Role::Guest, code: None, notes, listed: None }
}

#[cfg(test)]
impl Connect {
    /// Looks up addresses in another way, as if the player had just opened the network.
    pub fn stand_in(&mut self, look: impl FnOnce(&Work) -> Addresses + Send + 'static) {
        self.way = Some(Way::Network);
        self.looking = Some(Later::new(|work| Known { addresses: look(work), paired: Vec::new() }));
    }
}

impl Connect {
    pub fn new() -> Connect {
        Connect {
            may_connect: !cfg!(test),
            way: None,
            ways: ListState::new(),
            doors: ListState { rows: ROWS, ..ListState::new() },
            known: None,
            look,
            looking: None,
            search: None,
            since_ask_ms: 0,
            typing: None,
            resolving: None,
            problem: None,
        }
    }

    fn rows(&self) -> Vec<Door> {
        let mut doors = vec![Door::Host(Mode::Duel), Door::Host(Mode::Coop)];
        match self.way {
            Some(Way::Network) => {
                doors.push(Door::Address);
                doors.extend(self.search.iter().flat_map(Search::found).cloned().map(Door::Found));
                let others = self.known.iter().flat_map(|known| &known.addresses.others);
                doors.extend(others.map(|(name, address)| Door::Tailscale(name.clone(), *address)));
            }
            Some(Way::Bluetooth) => {
                let paired = self.known.iter().flat_map(|known| &known.paired);
                doors.extend(paired.map(|(name, address)| Door::Paired(name.clone(), *address)));
            }
            _ => doors.push(Door::Join),
        }
        doors
    }

    /// Changes the list, and keeps the same row selected.
    fn change(&mut self, change: impl FnOnce(&mut Connect)) {
        let selected = self.rows().into_iter().nth(self.doors.selected as usize);
        change(self);
        let rows = self.rows();
        self.doors.selected =
            rows.iter().position(|door| selected.as_ref().is_some_and(|old| old.is_same(door))).unwrap_or(0) as u32;
    }

    /// Back to the kinds of connections. A lookup that still runs ends with its answer.
    fn reset(&mut self) {
        self.way = None;
        self.doors.selected = 0;
        self.problem = None;
        self.known = None;
        self.looking = None;
        self.search = None;
    }

    fn start_looking(&mut self, way: Way) {
        // The one before ends first.
        self.looking = None;
        let look = self.look;
        self.looking = Some(Later::new(move |work| look(way, work)));
    }

    fn enter(&mut self, way: Way) {
        self.reset();
        self.way = Some(way);
        match way {
            _ if !self.may_connect => {}
            Way::Network => {
                self.start_looking(way);
                self.search = Search::new().ok();
                self.since_ask_ms = ASK_EVERY_MS;
            }
            Way::Bluetooth if has_bluetooth() => self.start_looking(way),
            _ => {}
        }
    }

    fn type_in(&mut self, is_code: bool, text: &str) {
        let limit = if is_code { CODE_LENGTH } else { ADDRESS_LIMIT };
        self.typing = Field::new(limit, false).map(|mut field| {
            field.set_text(text);
            Typing { field, is_code }
        });
    }

    /// What a host in the network tells: the packet for those who look for one, and the notes for the own screen. The
    /// lookup may still run. Then the address of the network is known already, and the rest comes with `learn`.
    pub fn listing(&self, mode: Mode, map: u8) -> (Packet, Vec<String>) {
        let addresses = self.known.as_ref().map_or_else(Addresses::at_once, |known| known.addresses.clone());
        let mut notes = vec![format!("In this network you are listed as {}.", addresses.name)];
        notes.extend(addresses.network.map(|address| format!("Address: {address}")));
        notes.extend(addresses.tailscale.map(|address| format!("Tailscale: {address}")));
        (Packet::Here { mode, map, name: addresses.name }, notes)
    }

    /// Takes what the lookup has found, also while a game waits for a player. True when it has just come.
    pub fn learn(&mut self) -> bool {
        let Some(known) = self.looking.as_ref().and_then(Later::take) else { return false };
        self.change(|connect| connect.known = Some(known));
        self.looking = None;
        true
    }

    fn host(&self, mode: Mode, map: u8) -> Result<Opened, String> {
        // The seed comes when someone joins.
        let role = Role::Host(Setup { mode, map, seed: 0 });
        let (transport, code, notes): (Box<dyn Transport>, _, _) = match self.way {
            Some(Way::Network) => {
                let (here, notes) = self.listing(mode, map);
                (Box::new(Ip::host(&here)?), None, notes)
            }
            Some(Way::Bluetooth) if !has_bluetooth() => return Err("An emulator has no Bluetooth.".into()),
            Some(Way::Bluetooth) => {
                let notes = vec!["The other player chooses this device in the list of paired ones.".to_string()];
                (Box::new(Bluetooth::host()?), None, notes)
            }
            Some(Way::Radio) => {
                let code = new_code(&mut Random::from_clock());
                let notes = vec!["The other player chooses Join a Game and types this code.".to_string()];
                (Box::new(Relay::open(Kind::Radio, &code)?), Some(code), notes)
            }
            _ => {
                let notes = vec!["Point both devices at each other, with nothing in between.".to_string()];
                (Box::new(Relay::open(Kind::Infrared, "")?), None, notes)
            }
        };
        let listed = (self.way == Some(Way::Network)).then_some((mode, map));
        Ok(Opened { transport, role, code, notes, listed })
    }

    fn open(&mut self, door: Door, shared: &Shared) -> Result<Went, String> {
        if !self.may_connect && !matches!(door, Door::Address | Door::Join) {
            return Err("A test connects to nobody.".into());
        }
        Ok(Went::Play(match door {
            Door::Host(mode) => self.host(mode, shared.map)?,
            Door::Address => {
                self.type_in(false, &shared.address());
                return Ok(Went::Stay);
            }
            Door::Join if self.way == Some(Way::Radio) => {
                self.type_in(true, "");
                return Ok(Went::Stay);
            }
            Door::Join => {
                let relay = Relay::open(Kind::Infrared, "")?;
                guest(relay, &["Point both devices at each other, with nothing in between."])
            }
            Door::Found(found) => guest(Ip::join(found.address)?, &[]),
            Door::Tailscale(_, address) => guest(Ip::join((address, ip::PORT).into())?, &[]),
            Door::Paired(_, address) => guest(Bluetooth::join(address)?, &[]),
        }))
    }

    /// Enter in the text field.
    fn confirm(&mut self, shared: &mut Shared) -> Result<Went, String> {
        let Some(typing) = self.typing.take() else { return Ok(Went::Stay) };
        let text = typing.field.text().trim().to_string();
        if typing.is_code {
            let Some(code) = code_of(&text) else {
                self.typing = Some(typing);
                return Err(format!("A code has {CODE_LENGTH} digits."));
            };
            return Ok(Went::Play(guest(Relay::open(Kind::Radio, &code)?, &[])));
        }
        if !text.is_empty() {
            if let Err(problem) = ip::check(&text) {
                self.typing = Some(typing);
                return Err(problem);
            }
        }
        if !text.is_empty() && self.may_connect {
            shared.keep_address(&text);
            if let Some(address) = ip::in_numbers(&text) {
                return Ok(Went::Play(guest(Ip::join(address)?, &[])));
            }
            let busy = "The name before this one is still looked up. Try again soon, or type an address in numbers.";
            let answer = ip::look_up(text.clone()).ok_or(busy)?;
            self.resolving = Some(Resolving { name: text, answer, waited_ms: 0 });
        }
        Ok(Went::Stay)
    }

    fn settle(&mut self, went: Result<Went, String>) -> Went {
        self.problem = None;
        went.unwrap_or_else(|problem| {
            self.problem = Some(problem);
            Went::Stay
        })
    }

    pub fn handle_key(&mut self, key: &Key, shared: &mut Shared) -> Went {
        if let Some(typing) = &mut self.typing {
            // The field gets every key first, as Enter may belong to a word that is being spelled.
            if typing.field.key(*key) != FieldOutcome::Ignored || !key.down || key.repeat {
                return Went::Stay;
            }
            if key.is(key::ENTER) {
                let went = self.confirm(shared);
                return self.settle(went);
            }
            if key.is(key::ESC) {
                self.typing = None;
                self.problem = None;
            }
            return Went::Stay;
        }
        if !key.down || key.ctrl || key.alt {
            return Went::Stay;
        }
        if self.resolving.is_some() {
            if key.is(key::ESC) {
                self.resolving = None;
            }
            return Went::Stay;
        }
        if self.way.is_none() {
            match self.ways.handle_key(&Direction::for_list(key), Way::ALL.len()) {
                Some(ListEvent::Confirm(row)) if !key.repeat => self.enter(Way::ALL[row]),
                Some(ListEvent::Cancel) => return Went::Back,
                Some(_) => self.problem = None,
                None => {}
            }
            return Went::Stay;
        }
        let mut rows = self.rows();
        match self.doors.handle_key(&Direction::for_list(key), rows.len()) {
            Some(ListEvent::Confirm(row)) if !key.repeat => {
                let went = self.open(rows.swap_remove(row), shared);
                return self.settle(went);
            }
            Some(ListEvent::Cancel) => self.reset(),
            Some(_) => self.problem = None,
            None => {}
        }
        Went::Stay
    }

    pub fn tick_interval(&self) -> Option<u32> {
        (self.looking.is_some() || self.search.is_some() || self.resolving.is_some()).then_some(LOOK_MS)
    }

    pub fn tick(&mut self, elapsed_ms: u32) -> Went {
        self.learn();
        if self.search.is_some() {
            self.since_ask_ms += elapsed_ms;
            if self.since_ask_ms >= ASK_EVERY_MS {
                self.since_ask_ms = 0;
                self.change(|connect| _ = connect.search.as_mut().map(Search::ask));
            }
            self.change(|connect| _ = connect.search.as_mut().map(Search::listen));
        }
        let Some(resolving) = &mut self.resolving else { return Went::Stay };
        resolving.waited_ms += elapsed_ms;
        let late = || Err(format!("The address of {} didn't come in time.", resolving.name));
        let answer = resolving.answer.take().or_else(|| (resolving.waited_ms >= NAME_MS).then(late));
        let Some(address) = answer else { return Went::Stay };
        self.resolving = None;
        let went = address.and_then(|address| Ok(Went::Play(guest(Ip::join(address)?, &[]))));
        self.settle(went)
    }

    /// The game leaves the front, and nobody hears its question then.
    pub fn rest(&mut self) {
        if let Some(typing) = &mut self.typing {
            typing.field.leave();
        }
    }

    fn note(&self, map: u8) -> String {
        let row = self.rows().into_iter().nth(self.doors.selected as usize);
        let addresses = self.known.as_ref().map(|known| &known.addresses);
        match (self.way, row) {
            (Some(Way::Radio), Some(Door::Host(_))) => {
                format!("You choose the map, now {}.\n{CAPS}", MAPS[map as usize].name)
            }
            (_, Some(Door::Host(_))) => format!("You choose the map, now {}.", MAPS[map as usize].name),
            (Some(Way::Network), Some(Door::Address)) => match addresses {
                None => "Looking for the network.".into(),
                Some(Addresses { network: None, tailscale: None, .. }) => {
                    "There is no network. Settings has Wi-Fi.".into()
                }
                Some(known) => {
                    let own = [("Address", known.network), ("Tailscale", known.tailscale)];
                    let lines =
                        own.iter().filter_map(|(name, address)| address.map(|address| format!("{name}: {address}")));
                    lines.collect::<Vec<_>>().join("\n")
                }
            },
            (_, Some(Door::Tailscale(..))) => "Someone has to host a game there.".into(),
            (Some(Way::Radio), _) => format!("{CAPS}\nMessages must know your region."),
            (Some(Way::Infrared), _) => "Stay close, and point both devices at each other.".into(),
            _ => String::new(),
        }
    }

    pub fn render(&self, canvas: &mut Canvas, context: &Context, shared: &Shared) {
        canvas.clear(context.theme().background);
        let line = |text: &str, paint: Paint| (text.to_string(), paint);
        let note = |usual: String| match &self.problem {
            Some(problem) => (problem.clone(), Paint::Highlight),
            None => (usual, Paint::Text),
        };
        Ui::frame(canvas, context, |ui| {
            let below = |(text, paint): (String, Paint)| {
                let column = ui.column().fill_width().padding_x(Space::Small);
                text.lines().fold(column, |column, line| column.child(ui.text(line).wrap().color(paint)))
            };
            if let Some(Resolving { name, .. }) = &self.resolving {
                ui.title("Two Devices");
                ui.add(below(line(&format!("Looking for {name}."), Paint::Text)));
                ui.hints(&[Hint { key: "Esc", action: "Stop" }]);
            } else if let Some(typing) = &self.typing {
                let (title, prompt, usual) = if typing.is_code {
                    ("Join a Game", "Code", "The other device shows it.")
                } else {
                    ("Address", "Host", "A device in this network or in Tailscale, by its name or address.")
                };
                ui.title(title);
                ui.add([ui.input(&typing.field, prompt), below(note(usual.into()))]);
                ui.hints(&[Hint { key: "Ent", action: "Join" }, Hint { key: "Esc", action: "Back" }]);
            } else if let Some(way) = self.way {
                let doors = self.rows();
                let items: Vec<ListItem> = doors
                    .iter()
                    .map(|door| {
                        let (label, value) = door.row();
                        ListItem { label, value: Some(value), ..ListItem::default() }
                    })
                    .collect();
                let options =
                    ListOptions { compact: true, scroll_bar: doors.len() > ROWS as usize, ..ListOptions::default() };
                ui.title(way.name());
                ui.add([ui.list(&self.doors, &items, options), below(note(self.note(shared.map)))]);
                ui.hints(&[
                    Hint { key: "Ent", action: "Choose" },
                    Hint { key: "Fn+H", action: "Keys" },
                    Hint { key: "Esc", action: "Back" },
                ]);
            } else {
                let items =
                    Way::ALL.map(|way| ListItem { label: way.name(), value: Some(way.pace()), ..ListItem::default() });
                let about = Way::ALL[self.ways.selected as usize % Way::ALL.len()].about();
                let options = ListOptions { compact: true, ..ListOptions::default() };
                ui.title("Two Devices");
                ui.add([ui.list(&self.ways, &items, options), below(note(about.into()))]);
                ui.hints(&[
                    Hint { key: "Ent", action: "Choose" },
                    Hint { key: "Fn+H", action: "Keys" },
                    Hint { key: "Esc", action: "Back" },
                ]);
            }
        });
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::draw::palette::tests::themes;
    use crate::shared::tests::quiet;

    pub fn show(connect: &Connect) {
        for theme in &themes() {
            connect.render(&mut Canvas::new(std::ptr::null_mut()), &qubix::stand_ins::context(theme), &quiet());
        }
    }

    #[test]
    fn a_code_has_six_digits_and_a_wrong_one_is_refused() {
        assert_eq!(code_of(" 271828 "), Some("271828".into()));
        assert!(["", "27182", "2718281", "27182o", "2718é"].iter().all(|bad| code_of(bad).is_none()));
        let mut random = Random::new(3);
        assert!((0..100).all(|_| code_of(&new_code(&mut random)).is_some()));
    }

    #[test]
    fn each_kind_of_connection_has_its_rows() {
        let mut shared = quiet();
        let mut connect = Connect::new();
        for way in [Way::Bluetooth, Way::Radio, Way::Infrared] {
            connect.way = Some(way);
            show(&connect);
            assert_eq!(connect.rows().len(), if way == Way::Bluetooth { 2 } else { 3 });
        }
        connect.way = Some(Way::Network);
        let other = ("workbench".to_string(), Ipv4Addr::new(100, 101, 0, 2));
        let addresses = Addresses { others: vec![other.clone()], ..Addresses::default() };
        connect.doors.selected = 2;
        connect.change(|connect| connect.known = Some(Known { addresses, paired: Vec::new() }));
        assert_eq!(connect.doors.selected, 2);
        assert_eq!(connect.rows()[3], Door::Tailscale(other.0, other.1));
        show(&connect);
        // The radio asks for the code, and stays there until it is one.
        connect.way = Some(Way::Radio);
        assert!(matches!(connect.handle_key(&Key::named(key::ENTER), &mut shared), Went::Stay));
        for letter in "27a".chars() {
            connect.handle_key(&Key::typed(letter), &mut shared);
        }
        assert!(matches!(connect.handle_key(&Key::named(key::ENTER), &mut shared), Went::Stay));
        assert!(connect.typing.is_some() && connect.problem.is_some());
        show(&connect);
        connect.handle_key(&Key::named(key::ESC), &mut shared);
        assert!(connect.typing.is_none() && connect.way.is_some());
        connect.handle_key(&Key::named(key::ESC), &mut shared);
        assert!(connect.way.is_none());
        assert!(matches!(connect.handle_key(&Key::named(key::ESC), &mut shared), Went::Back));
    }

    #[test]
    fn w_and_s_move_in_the_lists_too() {
        let mut connect = Connect::new();
        for (letter, row) in [('s', 1), ('x', 2), ('w', 1), ('F', 0)] {
            connect.handle_key(&Key::typed(letter), &mut quiet());
            assert_eq!(connect.ways.selected, row);
        }
    }

    #[test]
    fn going_back_ends_the_lookup_and_starts_no_other() {
        use std::sync::atomic::{AtomicU32, Ordering};
        static STARTED: AtomicU32 = AtomicU32::new(0);
        static ENDED: AtomicU32 = AtomicU32::new(0);
        let mut connect = Connect::new();
        connect.may_connect = true;
        connect.look = |_, work| {
            STARTED.fetch_add(1, Ordering::SeqCst);
            work.output_of("/bin/sleep", &["60"]);
            ENDED.fetch_add(1, Ordering::SeqCst);
            Known { addresses: Addresses::default(), paired: Vec::new() }
        };
        for round in 1..=3 {
            connect.way = Some(Way::Bluetooth);
            connect.start_looking(Way::Bluetooth);
            while STARTED.load(Ordering::SeqCst) < round {
                std::thread::sleep(std::time::Duration::from_millis(5));
            }
            assert!(connect.tick_interval().is_some());
            connect.handle_key(&Key::named(key::ESC), &mut quiet());
            assert!(connect.way.is_none() && connect.looking.is_none() && connect.tick_interval().is_none());
        }
        for _ in 0..400 {
            if ENDED.load(Ordering::SeqCst) == 3 {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        assert_eq!((STARTED.load(Ordering::SeqCst), ENDED.load(Ordering::SeqCst)), (3, 3));
    }

    #[test]
    fn an_address_that_cant_be_one_stays_in_the_field_and_isnt_kept() {
        let mut shared = quiet();
        let mut connect = Connect::new();
        connect.may_connect = true;
        connect.way = Some(Way::Network);
        for typed in ["192.0.2.7:0", "ada:0", ":4000"] {
            connect.type_in(false, typed);
            assert!(matches!(connect.handle_key(&Key::named(key::ENTER), &mut shared), Went::Stay));
            assert!(connect.problem.is_some() && connect.resolving.is_none(), "{typed}");
            assert_eq!(connect.typing.as_ref().map(|typing| typing.field.text()), Some(typed));
            assert_eq!(shared.address(), "");
            show(&connect);
        }
    }

    #[test]
    fn a_typed_address_is_kept_and_a_wrong_one_says_so() {
        let mut shared = quiet();
        let mut connect = Connect::new();
        connect.may_connect = true;
        connect.way = Some(Way::Network);
        connect.type_in(false, "no-such-device.invalid");
        connect.handle_key(&Key::named(key::ENTER), &mut shared);
        assert_eq!(shared.address(), "no-such-device.invalid");
        show(&connect);
        for _ in 0..1000 {
            connect.tick(LOOK_MS);
            if connect.problem.is_some() {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        assert!(connect.problem.as_ref().is_some_and(|problem| problem.contains("no-such-device")));
        show(&connect);
    }
}
