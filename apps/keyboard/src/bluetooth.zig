//! The device as a keyboard, a mouse and a media remote over Bluetooth LE: HID over GATT. BlueZ has
//! the radio, the pairing and the encryption. This gives BlueZ the service with its report map and
//! its reports, lets it advertise, and is its agent while a computer pairs, all over D-Bus. Any user
//! may do that, so nothing here runs as root.
//!
//! BlueZ keeps the service open to every computer that is connected. This file closes it: only the
//! chosen computer may read or subscribe, and reports go through a pair of sockets that BlueZ
//! asks for per computer (AcquireNotify), never through a signal that all of them would get. A new
//! computer needs the user's yes, also one that has paired with this device for another app.
//!
//! The service is there for a session only. A computer then looks for it anew each time, and says
//! again that it wants the reports. Pairing is possible while the user waits for it, for three
//! minutes at most. What was set before is in a file until it is back, also after a crash.
//! It never turns a radio on or off.
//!
//! Music from the same phone or another goes on meanwhile: this app's agent lets it through, and the
//! end of a session doesn't disconnect a device that sends sound.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const computers = @import("computers.zig");
const hid = @import("hid.zig");
const Peer = @import("transport.zig").Peer;
const State = @import("transport.zig").State;

const dbus = kit.dbus;
const net = std.Io.net;
const Address = computers.Address;
const Name = computers.Name;

/// How long a computer may take to connect.
pub const waiting_ms = 180_000;
/// BlueZ gives up a question to its agent after 60 seconds, and one to the service after 25.
const pairing_question_ms = 55_000;
const reading_question_ms = 24_000;
const call_ms = 5000;
/// Setting the pairable state, and an advertisement, talk to the radio.
const change_ms = 10_000;
/// How long a computer that wants the keys may take to ask for the mouse and the media keys.
const settled_ms = 1500;
/// BlueZ refuses a change of a setting while another change of it is on its way.
const retry_ms = 100;
/// How often the settings of before are put back again when BlueZ has refused one.
const max_restores = 4;
/// How long BlueZ may take for the last reports, and for the goodbye after them.
const drain_ms = 300;
const goodbye_ms = 3000;
/// How long the end of the app may take.
const farewell_ms = 600;
const battery_ms = 60_000;
/// While something happens the many short questions of a computer need quick answers.
const busy_ms = 3000;
const max_devices = 32;
const max_refused = 8;
const max_held = 8;

const agent_path = "/qubix/keyboard_agent";
const advert_path = "/qubix/keyboard_advert";
const root_path = "/qubix/keyboard";

const adapter_interface = "org.bluez.Adapter1";
const agent_interface = "org.bluez.Agent1";
const agents_interface = "org.bluez.AgentManager1";
const advert_interface = "org.bluez.LEAdvertisement1";
const adverts_interface = "org.bluez.LEAdvertisingManager1";
const device_interface = "org.bluez.Device1";
const transport_interface = "org.bluez.MediaTransport1";
const services_interface = "org.bluez.GattManager1";
const service_interface = "org.bluez.GattService1";
const characteristic_interface = "org.bluez.GattCharacteristic1";
const descriptor_interface = "org.bluez.GattDescriptor1";
const properties = "org.freedesktop.DBus.Properties";
const objects = "org.freedesktop.DBus.ObjectManager";

/// The end of every number of a service that Bluetooth itself has named.
const base_uuid = "-0000-1000-8000-00805f9b34fb";
const hid_uuid = "00001812" ++ base_uuid;
const information_service = "0000180a";
/// What the bus calls the parts of sending and controlling sound: A2DP and AVRCP.
const audio_services = [_][]const u8{ "0000110a", "0000110d", "0000110c", "0000110e", "0000110f" };
/// Tells this device as a keyboard from the same one as a speaker, in the lists of a phone.
const name_ending = " Keyboard";
/// The answer to a scan has 31 bytes, two of them for the length and the kind.
const max_shown_name = 29;
/// The appearance "keyboard", by which computers choose their picture.
const keyboard_appearance = 0x03c1;

/// The name of an object on the bus, such as /org/bluez/hci0.
const Path = struct {
    text: kit.Text(128) = .{},

    fn of(text: []const u8) Path {
        // A longer one is none of BlueZ's.
        return .{ .text = if (text.len > 128) .{} else .init(text) };
    }

    fn slice(self: *const Path) []const u8 {
        return self.text.get();
    }

    fn isSet(self: *const Path) bool {
        return self.text.length > 0;
    }

    fn is(self: *const Path, text: []const u8) bool {
        return self.isSet() and std.mem.eql(u8, self.slice(), text);
    }
};

/// What a computer can subscribe to. Each has a pair of sockets of its own.
const Channel = enum { keyboard, mouse, media, boot_keyboard, boot_mouse, battery };

/// What an object of the service does when a computer reads or writes it.
const Part = union(enum) {
    service,
    /// A value that never changes.
    fixed: []const u8,
    /// The same, for everyone, as BlueZ gives it.
    open: []const u8,
    /// The computer sleeps or wakes up. Nothing here needs to know.
    control,
    /// Whether the computer wants the reports of the report map or the boot reports.
    mode,
    /// Num Lock and the other lights of the computer. This device has none to show.
    lights,
    input: Channel,
};

const Entry = struct { part: Part, object: dbus.Object };

fn uuidOf(comptime short: []const u8) dbus.Property {
    return .{ .name = "UUID", .value = .{ .text = "0000" ++ short ++ base_uuid } };
}

fn service(comptime name: []const u8, comptime short: []const u8) Entry {
    return .{ .part = .service, .object = .{ .path = root_path ++ "/" ++ name, .interfaces = &.{.{ .name = service_interface, .properties = &.{ uuidOf(short), .{ .name = "Primary", .value = .{ .boolean = true } } } }} } };
}

fn characteristic(comptime name: []const u8, comptime short: []const u8, comptime flags: []const []const u8, comptime part: Part) Entry {
    const parent = root_path ++ "/" ++ name[0..std.mem.indexOfScalar(u8, name, '/').?];
    const all = [_]dbus.Property{
        uuidOf(short),
        .{ .name = "Service", .value = .{ .path = parent } },
        .{ .name = "Flags", .value = .{ .texts = flags } },
        // This property makes BlueZ ask for the sockets.
        .{ .name = "NotifyAcquired", .value = .{ .boolean = false } },
    };
    return .{ .part = part, .object = .{ .path = root_path ++ "/" ++ name, .interfaces = &.{.{ .name = characteristic_interface, .properties = all[0..if (part == .input) 4 else 3] }} } };
}

/// Says which report of the report map a characteristic is.
fn reference(comptime name: []const u8, comptime id: u8, comptime kind: enum(u8) { input = 1, output = 2 }) Entry {
    return .{ .part = .{ .fixed = &.{ id, @backingInt(kind) } }, .object = .{ .path = root_path ++ "/" ++ name ++ "/reference", .interfaces = &.{.{ .name = descriptor_interface, .properties = &.{
        uuidOf("2908"),
        .{ .name = "Characteristic", .value = .{ .path = root_path ++ "/" ++ name } },
        .{ .name = "Flags", .value = .{ .texts = &.{"encrypt-read"} } },
    } }} } };
}

const reads = [_][]const u8{"encrypt-read"};
const notifies = [_][]const u8{ "encrypt-read", "encrypt-notify" };
const outputs = [_][]const u8{ "encrypt-read", "encrypt-write", "write-without-response" };

/// The services, as the HID Service specification lists them. Every value that can be
/// read needs encryption, so a computer has to pair first.
const entries = [_]Entry{
    service("hid", "1812"),
    // Version 1.11 of HID, no country, and it can wake the computer.
    characteristic("hid/information", "2a4a", &reads, .{ .fixed = &.{ 0x11, 0x01, 0x00, 0x01 } }),
    characteristic("hid/map", "2a4b", &reads, .{ .fixed = hid.bluetooth_report_map }),
    characteristic("hid/control", "2a4c", &.{"write-without-response"}, .control),
    characteristic("hid/mode", "2a4e", &.{ "encrypt-read", "write-without-response" }, .mode),
    characteristic("hid/keyboard", "2a4d", &notifies, .{ .input = .keyboard }),
    reference("hid/keyboard", hid.bluetooth_ids.keyboard.?, .input),
    characteristic("hid/lights", "2a4d", &outputs, .lights),
    reference("hid/lights", hid.bluetooth_ids.keyboard.?, .output),
    characteristic("hid/mouse", "2a4d", &notifies, .{ .input = .mouse }),
    reference("hid/mouse", hid.bluetooth_ids.mouse.?, .input),
    characteristic("hid/media", "2a4d", &notifies, .{ .input = .media }),
    reference("hid/media", hid.bluetooth_ids.consumer.?, .input),
    characteristic("hid/boot_keyboard", "2a22", &notifies, .{ .input = .boot_keyboard }),
    characteristic("hid/boot_lights", "2a32", &outputs, .lights),
    characteristic("hid/boot_mouse", "2a33", &notifies, .{ .input = .boot_mouse }),
};
const battery_entries = [_]Entry{
    service("battery", "180f"),
    characteristic("battery/level", "2a19", &notifies, .{ .input = .battery }),
};
/// Only when BlueZ is set up not to say this by itself.
const information_entries = [_]Entry{
    service("device", "180a"),
    // The numbers of the USB gadget: the USB-IF gives them, the Linux Foundation's, version 1.0.
    characteristic("device/id", "2a50", &.{"read"}, .{ .open = &.{ 0x02, 0x6b, 0x1d, 0x04, 0x01, 0x00, 0x01 } }),
};

const base_advert = [_]dbus.Property{
    .{ .name = "Type", .value = .{ .text = "peripheral" } },
    .{ .name = "ServiceUUIDs", .value = .{ .texts = &.{hid_uuid} } },
    .{ .name = "Appearance", .value = .{ .small = keyboard_appearance } },
    .{ .name = "Timeout", .value = .{ .small = waiting_ms / 1000 } },
    // In milliseconds, so that a computer finds it soon.
    .{ .name = "MinInterval", .value = .{ .number = 30 } },
    .{ .name = "MaxInterval", .value = .{ .number = 60 } },
};
/// For a computer that knows this device: no list shows it.
const quiet_advert = [_]dbus.Object{.{ .path = advert_path, .interfaces = &.{.{ .name = advert_interface, .properties = &(base_advert ++ [_]dbus.Property{
    .{ .name = "Discoverable", .value = .{ .boolean = false } },
}) }} }};

/// The name of this device as a keyboard, short enough for BlueZ to send.
fn keyboardName(name: []const u8) Name {
    var end: usize = 0;
    while (end < name.len) {
        const next = end + kit.utf8.decode(name, end).length;
        if (next > max_shown_name - name_ending.len) break;
        end = next;
    }
    var shown: Name = .{};
    shown.print("{s}{s}", .{ std.mem.trim(u8, name[0..end], " "), name_ending });
    return shown;
}

fn isAudio(uuid: []const u8) bool {
    if (uuid.len != 8 + base_uuid.len or !std.ascii.eqlIgnoreCase(uuid[8..], base_uuid)) return false;
    for (audio_services) |each| if (std.ascii.eqlIgnoreCase(uuid[0..8], each)) return true;
    return false;
}

/// Why there is no session, short enough for the line above the list.
const reasons = struct {
    const no_service = "No Bluetooth Service";
    const not_allowed = "Bluetooth isn't allowed.";
    const no_adapter = "No Bluetooth Here";
    const no_low_energy = "No Bluetooth LE Here";
    const off = "Bluetooth is off.";
    const blocked = "Bluetooth is blocked.";
    const failed = "Bluetooth didn't start.";
    const nobody = "No computer connected.";
    const not_paired = "Pair it again.";
};

const Device = struct {
    path: Path = .{},
    name: Name = .{},
    address: ?Address = null,
    is_paired: bool = false,
    is_connected: bool = false,
    /// As it was when the wait started: what this app must not undo.
    was_paired: bool = false,
    was_connected: bool = false,
    /// It is connected for sound, here or there.
    has_sound: bool = false,
};

/// Another computer wants the keyboard.
pub const Question = struct {
    path: Path,
    name: Name,
    /// The code that both screens must show. Null when the computer can't show one.
    code: ?u32 = null,
    /// It has paired with this device before, for something else.
    is_paired: bool = false,
    left_ms: u32,
    /// The agent's call. A question about reading has its calls in `held`.
    caller: ?dbus.Caller = null,
};

/// A call of a computer about the service, which may have to wait for the user.
const Request = struct {
    caller: dbus.Caller,
    entry: *const Entry,
    kind: enum { read, write, acquire },
    device: Path = .{},
    offset: usize = 0,
    /// The most bytes of a message to that computer.
    mtu: u16 = 23,
    /// It came over Bluetooth Classic, the connection for sound. Keys can't go that way.
    is_classic: bool = false,
    value: ?u8 = null,
};

/// What the adapter was set to before a computer could pair.
const Before = struct {
    pairable: bool = false,
    pairable_seconds: u32 = 0,
    /// The address of the adapter, unless it isn't known. Another one that is plugged in has settings of its own.
    adapter: ?Address = null,

    fn isOf(self: *const Before, adapter: ?Address) bool {
        return (self.adapter orelse return true).is(adapter orelse return true);
    }

    fn parse(text: []const u8) ?Before {
        var words = std.mem.tokenizeAny(u8, text, " \n");
        const pairable = std.fmt.parseInt(u1, words.next() orelse return null, 10) catch return null;
        const seconds = std.fmt.parseInt(u32, words.next() orelse return null, 10) catch return null;
        // An older version wrote no address.
        const adapter: ?Address = if (words.next()) |word| Address.parse(word) orelse return null else null;
        return if (words.next() == null) .{ .pairable = pairable == 1, .pairable_seconds = seconds, .adapter = adapter } else null;
    }
};

/// The two settings of the adapter, which count only together.
const Changes = struct {
    asked: [2]u32 = @splat(0),
    left: usize = 0,
    has_failed: bool = false,

    fn of(asked: [2]u32) Changes {
        var changes: Changes = .{ .asked = asked };
        // One that couldn't be asked for gets no answer.
        for (asked) |serial| if (serial == 0) {
            changes.has_failed = true;
        } else {
            changes.left += 1;
        };
        return changes;
    }

    /// Takes the answer to one of them. False when it is about something else.
    fn take(self: *Changes, message: *const dbus.Message) bool {
        for (&self.asked) |*asked| if (message.answers(asked.*)) {
            asked.* = 0;
            self.left -= 1;
            if (message.type == .failure) self.has_failed = true;
            return true;
        };
        return false;
    }
};

/// Whether a name is only an address, as BlueZ writes it: with dashes.
fn isAddress(text: []const u8) bool {
    if (text.len != 17) return false;
    for (text, 0..) |byte, at| if (if (at % 3 == 2) byte != '-' else !std.ascii.isHex(byte)) return false;
    return true;
}

/// What the poll of a socket says now, or 0.
fn pollNow(stream: net.Stream, events: i16) i16 {
    if (!dbus.supported) return 0;
    var polled = [_]std.posix.pollfd{.{ .fd = stream.socket.handle, .events = events, .revents = 0 }};
    _ = std.posix.poll(&polled, 0) catch return 0;
    return polled[0].revents;
}

fn canWrite(stream: net.Stream) bool {
    return dbus.supported and pollNow(stream, std.posix.POLL.OUT) & std.posix.POLL.OUT != 0;
}

/// BlueZ says nothing on this socket, so anything to read is its end.
fn isClosed(stream: net.Stream) bool {
    return dbus.supported and pollNow(stream, std.posix.POLL.IN) != 0;
}

/// Whether BlueZ has read all that was written.
fn isDrained(stream: net.Stream) bool {
    if (builtin.os.tag != .linux) return true;
    var left: c_int = 0;
    const result = std.os.linux.ioctl(stream.socket.handle, std.os.linux.SIOCOUTQ, @intFromPtr(&left));
    return std.os.linux.errno(result) != .SUCCESS or left == 0;
}

/// Two sockets that keep each report whole: this app's end and BlueZ's.
fn openSockets() ![2]std.posix.fd_t {
    if (!dbus.supported) return error.Unsupported;
    const posix = std.posix;
    // macOS, where only the tests run, has no such sockets, but datagrams do for them.
    const kind = if (builtin.os.tag == .linux) posix.SOCK.SEQPACKET | posix.SOCK.CLOEXEC else posix.SOCK.DGRAM;
    var ends: [2]posix.fd_t = undefined;
    if (posix.errno(posix.system.socketpair(posix.AF.UNIX, kind, 0, &ends)) != .SUCCESS) return error.NoSockets;
    return ends;
}

/// The charge of this device in percent, or null where there is no battery.
fn readBattery(io: std.Io, folder: []const u8) ?u8 {
    var supplies = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch return null;
    defer supplies.close(io);
    return if (kit.battery.read(io, supplies)) |reading| reading.percent else null;
}

// Large, and an app has one connection.
var the_bus: dbus.Bus = .{};

pub const BluetoothLe = struct {
    io: std.Io,
    environment: ?*const std.process.Environ.Map = null,
    /// Where the settings of before are kept while a computer can pair.
    state_path: ?[]const u8 = null,
    battery_path: []const u8 = kit.battery.folder,
    bus: *dbus.Bus = &the_bus,

    link: State = .idle,
    /// Why it is unavailable.
    problem: []const u8 = "",
    question: ?Question = null,
    /// Counts questions, so that an answer can't go to another one than the screen shows.
    questions: u32 = 0,
    /// A code that the user has to type on the computer.
    passkey: ?u32 = null,
    /// The name that others see.
    name: Name = .{},

    purpose: enum { recover, look, forget, pair, reconnect } = .look,
    stage: enum { closed, asking, open, leaving } = .closed,
    /// The computer to reconnect to or to forget.
    wanted: ?Address = null,
    /// Those that are in the list already. They reconnect from there.
    known: [computers.max_saved]Address = undefined,
    known_count: usize = 0,
    forgetting: enum { none, busy, done, failed } = .none,

    /// BlueZ's own name on the bus. Only its calls count, and calls to it can't start it.
    owner: Path = .{},
    adapter: Path = .{},
    now: Before = .{},
    is_powered: bool = false,
    is_blocked: bool = false,
    has_services: bool = false,
    has_adverts: bool = false,
    has_information: bool = false,
    devices: [max_devices]Device = undefined,
    device_count: usize = 0,

    before: ?Before = null,
    is_agent: bool = false,
    is_registered: bool = false,
    is_advertised: bool = false,
    /// A computer came, and that ended the advertisement on the air.
    is_hidden: bool = false,
    table: [entries.len + battery_entries.len + information_entries.len]dbus.Object = undefined,
    table_count: usize = 0,

    /// The computer that the user has said yes to, until it is the chosen one.
    allowed: Path = .{},
    /// The one computer that gets the reports.
    chosen: Path = .{},
    /// One that looked at the keyboard over its connection for sound.
    classic: Path = .{},
    refused: [max_refused]Path = undefined,
    refused_count: usize = 0,
    held: [max_held]Request = undefined,
    held_count: usize = 0,
    channels: std.enums.EnumArray(Channel, ?net.Stream) = .initFill(null),
    boot_mode: bool = false,
    lights: u8 = 0,
    keyboard: hid.KeyboardReport = .{},
    buttons: hid.Buttons = .{},
    consumer: u16 = 0,
    battery: ?u8 = null,

    asked_owner: u32 = 0,
    asked_objects: u32 = 0,
    pairing: Changes = .{},
    asked_services: u32 = 0,
    asked_advert: u32 = 0,
    restoring: Changes = .{},
    asked_remove: u32 = 0,
    /// A setting that BlueZ was too busy for, or that isn't back yet.
    again: enum { none, pairable, restore } = .none,
    again_ms: u32 = 0,
    /// How often the settings of before have been put back in vain.
    restores: u32 = 0,
    left_ms: u32 = 0,
    ready_ms: u32 = 0,
    quiet_ms: u32 = 0,
    battery_age_ms: u32 = 0,
    leaving_ms: u32 = 0,
    has_said_goodbye: bool = false,

    // What follows builds calls and keeps what BlueZ says. Public parts are at the end.

    fn call(self: *BluetoothLe, path: []const u8, interface: []const u8, member: []const u8, signature: []const u8, body: ?*const dbus.Writer, limit_ms: u32) u32 {
        if (!self.owner.isSet()) return 0;
        return self.bus.call(.{ .destination = self.owner.slice(), .path = path, .interface = interface, .member = member, .signature = signature }, body, limit_ms);
    }

    /// Calls a method that takes an object, and options when the signature has them.
    fn callWithPath(self: *BluetoothLe, path: []const u8, interface: []const u8, member: []const u8, signature: []const u8, object: []const u8) u32 {
        var buffer: [256]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(object);
        if (signature.len > 1) body.dictionary(&.{});
        return self.call(path, interface, member, signature, &body, change_ms);
    }

    /// Sets a property of the adapter.
    fn set(self: *BluetoothLe, property: []const u8, value: dbus.Value) u32 {
        var buffer: [256]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(adapter_interface);
        body.string(property);
        body.variant(value);
        return self.call(self.adapter.slice(), properties, "Set", "ssv", &body, change_ms);
    }

    fn writeState(self: *BluetoothLe, before: Before) void {
        const path = self.state_path orelse return;
        var buffer: [64]u8 = undefined;
        const adapter: []const u8 = if (before.adapter) |*address| &address.text else "";
        const text = std.fmt.bufPrint(&buffer, "{d} {d} {s}\n", .{ @intFromBool(before.pairable), before.pairable_seconds, adapter }) catch unreachable;
        kit.paths.replaceFile(self.io, path, text) catch |err| std.log.info("can't write {s}: {t}", .{ path, err });
    }

    /// Reads what a crash has left behind. False when there is nothing.
    fn readState(self: *BluetoothLe) bool {
        const path = self.state_path orelse return false;
        var buffer: [64]u8 = undefined;
        const text = kit.paths.readFile(self.io, .cwd(), path, &buffer) catch |err| if (err == error.FileNotFound) return false else "";
        // A file that makes no sense, or can't be read, is the safe side: nobody can pair.
        if (self.before == null) self.before = Before.parse(text) orelse .{};
        return true;
    }

    fn makePairable(self: *BluetoothLe) void {
        self.pairing = .of(.{ self.set("PairableTimeout", .{ .number = waiting_ms / 1000 }), self.set("Pairable", .{ .boolean = true }) });
    }

    /// Puts the adapter back to what it was, once it can be reached.
    fn restore(self: *BluetoothLe) void {
        const before = self.before orelse return;
        if (self.restoring.left != 0 or !self.adapter.isSet() or !before.isOf(self.now.adapter)) return;
        self.again = .none;
        self.restoring = .of(.{ self.set("PairableTimeout", .{ .number = before.pairable_seconds }), self.set("Pairable", .{ .boolean = before.pairable }) });
    }

    fn find(self: *BluetoothLe, path: []const u8) ?*Device {
        for (self.devices[0..self.device_count]) |*device| if (device.path.is(path)) return device;
        return null;
    }

    fn findOrAdd(self: *BluetoothLe, path: []const u8) ?*Device {
        if (self.find(path)) |device| return device;
        const place = if (self.device_count < max_devices) new: {
            self.device_count += 1;
            break :new &self.devices[self.device_count - 1];
        } else for (self.devices[0..self.device_count]) |*device| {
            // One that is neither here nor known makes room.
            if (!device.is_connected and !device.is_paired) break device;
        } else return null;
        place.* = .{ .path = .of(path) };
        return place;
    }

    fn isRefused(self: *const BluetoothLe, path: []const u8) bool {
        for (self.refused[0..self.refused_count]) |*each| if (each.is(path)) return true;
        return false;
    }

    /// Whether it reconnects from its line of the list. One whose pairing was forgotten, such as in
    /// Settings, is new again.
    fn isKnown(self: *const BluetoothLe, device: *const Device) bool {
        if (!device.was_paired) return false;
        const address = device.address orelse return false;
        for (self.known[0..self.known_count]) |*each| if (each.is(address)) return true;
        return false;
    }

    fn closeChannels(self: *BluetoothLe) void {
        for (std.enums.values(Channel)) |channel| if (self.channels.get(channel)) |stream| {
            stream.close(self.io);
            self.channels.set(channel, null);
        };
    }

    /// The bytes of a report now, as a computer may read them: movement is over once it was sent.
    fn reportOf(self: *const BluetoothLe, channel: Channel, buffer: *[9]u8) []const u8 {
        switch (channel) {
            .keyboard, .boot_keyboard => return hid.encode(.{ .keyboard = self.keyboard }, .{}, buffer),
            .mouse => return hid.encode(.{ .mouse = .{ .buttons = self.buttons } }, .{}, buffer),
            .boot_mouse => return hid.encode(.{ .mouse = .{ .buttons = self.buttons } }, .{}, buffer)[0..3],
            .media => return hid.encode(.{ .consumer = .{ .usage = self.consumer } }, .{}, buffer),
            .battery => {
                buffer[0] = self.battery orelse 0;
                return buffer[0..1];
            },
        }
    }

    fn put(self: *BluetoothLe, channel: Channel, bytes: []const u8) !void {
        const stream = self.channels.get(channel) orelse return;
        if (isClosed(stream) and channel != self.keyChannel()) {
            // The computer no longer wants these, but still the keys.
            stream.close(self.io);
            return self.channels.set(channel, null);
        }
        // BlueZ empties the line at once. A full one means that it has stopped.
        if (!canWrite(stream)) return error.NotConnected;
        var writer = stream.writer(self.io, &.{});
        try writer.interface.writeAll(bytes);
    }

    /// The channel for the keys, by what the computer asked for.
    fn keyChannel(self: *const BluetoothLe) Channel {
        return if (self.boot_mode) .boot_keyboard else .keyboard;
    }

    /// The session, or the wait for it, can't go on.
    fn fail(self: *BluetoothLe, problem: []const u8) void {
        if (self.link != .waiting and self.link != .connected) return;
        self.problem = problem;
        self.link = if (self.link == .connected) .lost else .unavailable;
        self.closeChannels();
    }

    /// The chosen computer has gone. While it pairs it may come back, as some do.
    fn dropChosen(self: *BluetoothLe) void {
        self.closeChannels();
        self.ready_ms = 0;
        if (self.link == .connected) self.fail(reasons.nobody) else self.chosen = .{};
    }

    fn adapterChanged(self: *BluetoothLe, name: []const u8, value: dbus.Variant) void {
        if (std.mem.eql(u8, name, "Powered")) self.is_powered = value.boolean() orelse return;
        if (std.mem.eql(u8, name, "PowerState")) self.is_blocked = std.mem.eql(u8, value.string() orelse return, "off-blocked");
        if (std.mem.eql(u8, name, "Pairable")) self.now.pairable = value.boolean() orelse return;
        if (std.mem.eql(u8, name, "PairableTimeout")) self.now.pairable_seconds = std.math.cast(u32, value.number() orelse return) orelse return;
        if (std.mem.eql(u8, name, "Address")) self.now.adapter = Address.parse(value.string() orelse return);
        if (std.mem.eql(u8, name, "Alias")) self.name = computers.cleanName(value.string() orelse return);
        if (std.mem.eql(u8, name, "UUIDs") and !self.is_registered) {
            if (!std.mem.eql(u8, value.kind, "as")) return;
            var reader = value.value;
            var all = reader.array(4) catch return;
            self.has_information = false;
            while (all.more()) if (std.ascii.startsWithIgnoreCase(all.string() catch return, information_service)) {
                self.has_information = true;
            };
        }
    }

    fn deviceChanged(self: *BluetoothLe, device: *Device, name: []const u8, value: dbus.Variant) void {
        if (std.mem.eql(u8, name, "Alias")) {
            const alias = value.string() orelse return;
            // BlueZ writes the address until the computer has told its name.
            device.name = if (isAddress(alias)) .{} else computers.cleanName(alias);
        }
        // A computer that hides its address tells the real one while it pairs.
        if (std.mem.eql(u8, name, "Address")) device.address = Address.parse(value.string() orelse return);
        if (std.mem.eql(u8, name, "Paired")) {
            device.is_paired = value.boolean() orelse return;
            if (device.is_paired) self.passkey = null;
        }
        if (std.mem.eql(u8, name, "Connected")) {
            const was_connected = device.is_connected;
            device.is_connected = value.boolean() orelse return;
            if (device.is_connected and !was_connected and self.link == .waiting) self.is_hidden = true;
            self.quiet_ms = 0;
            if (!device.is_connected and self.classic.is(device.path.slice())) self.classic = .{};
            if (!device.is_connected and self.chosen.is(device.path.slice())) self.dropChosen();
        }
    }

    /// The device that a transport belongs to: /org/bluez/hci0/dev_X of /org/bluez/hci0/dev_X/fd0.
    fn ownerOf(path: []const u8) []const u8 {
        const from = std.mem.indexOf(u8, path, "/dev_") orelse return path;
        return path[0 .. std.mem.indexOfScalarPos(u8, path, from + 1, '/') orelse path.len];
    }

    /// Takes the properties of one interface of an object: a{sv}.
    fn apply(self: *BluetoothLe, path: []const u8, interface: []const u8, values: *dbus.Reader) dbus.Error!void {
        const is_adapter = std.mem.eql(u8, interface, adapter_interface);
        // The first adapter is the one of this device. Others are plugged in.
        if (is_adapter and !self.adapter.isSet()) self.adapter = .of(path);
        const is_device = std.mem.eql(u8, interface, device_interface);
        while (try dbus.nextEntry(values)) |entry| {
            if (is_adapter and self.adapter.is(path)) self.adapterChanged(entry.name, entry.value);
            if (is_device) if (self.findOrAdd(path)) |device| self.deviceChanged(device, entry.name, entry.value);
        }
        if (std.mem.eql(u8, interface, transport_interface)) if (self.findOrAdd(ownerOf(path))) |device| {
            device.has_sound = true;
        };
    }

    /// Takes all interfaces of an object: a{sa{sv}}.
    fn applyObject(self: *BluetoothLe, path: []const u8, reader: *dbus.Reader) dbus.Error!void {
        var interfaces = try reader.array(8);
        var has_services = false;
        var has_adverts = false;
        while (interfaces.more()) {
            try interfaces.alignTo(8);
            const interface = try interfaces.string();
            var values = try interfaces.array(8);
            if (std.mem.eql(u8, interface, services_interface)) has_services = true;
            if (std.mem.eql(u8, interface, adverts_interface)) has_adverts = true;
            try self.apply(path, interface, &values);
        }
        if (!self.adapter.is(path)) return;
        self.has_services = self.has_services or has_services;
        self.has_adverts = self.has_adverts or has_adverts;
    }

    fn applyObjects(self: *BluetoothLe, message: *const dbus.Message) dbus.Error!void {
        var body = try message.body("a{oa{sa{sv}}}");
        var all = try body.array(8);
        while (all.more()) {
            try all.alignTo(8);
            const path = try all.string();
            try self.applyObject(path, &all);
        }
    }

    fn removed(self: *BluetoothLe, message: *const dbus.Message) dbus.Error!void {
        var body = try message.body("oas");
        const path = try body.string();
        var interfaces = try body.array(4);
        while (interfaces.more()) {
            const interface = try interfaces.string();
            if (std.mem.eql(u8, interface, adapter_interface) and self.adapter.is(path)) {
                self.adapter = .{};
                self.is_powered = false;
                self.fail(reasons.no_adapter);
            }
            if (std.mem.eql(u8, interface, transport_interface)) if (self.find(ownerOf(path))) |device| {
                device.has_sound = false;
            };
            if (!std.mem.eql(u8, interface, device_interface)) continue;
            if (self.chosen.is(path)) self.dropChosen();
            const device = self.find(path) orelse continue;
            self.device_count -= 1;
            device.* = self.devices[self.device_count];
        }
    }

    /// Why no computer can connect now, or null.
    fn adapterProblem(self: *const BluetoothLe) ?[]const u8 {
        if (!self.adapter.isSet()) return reasons.no_adapter;
        if (self.is_blocked) return reasons.blocked;
        if (!self.is_powered) return reasons.off;
        return if (self.has_services and self.has_adverts) null else reasons.no_low_energy;
    }

    fn signal(self: *BluetoothLe, message: *const dbus.Message) dbus.Error!void {
        if (message.is("org.freedesktop.DBus", "NameOwnerChanged")) {
            // BlueZ has ended, or another one has begun: what it knew of this app is gone.
            self.owner = .{};
            self.adapter = .{};
            self.is_registered = false;
            self.is_advertised = false;
            self.is_agent = false;
            return self.fail(reasons.no_service);
        }
        if (!self.owner.is(message.sender)) return;
        if (message.is(properties, "PropertiesChanged")) {
            var body = try message.body("sa{sv}as");
            const interface = try body.string();
            var values = try body.array(8);
            try self.apply(message.path, interface, &values);
        }
        if (message.is(objects, "InterfacesAdded")) {
            var body = try message.body("oa{sa{sv}}");
            const path = try body.string();
            try self.applyObject(path, &body);
        }
        if (message.is(objects, "InterfacesRemoved")) try self.removed(message);
        if (self.stage == .open) if (self.adapterProblem()) |problem| self.fail(problem);
    }

    fn refuse(self: *BluetoothLe, request: *const Request) void {
        // After this name BlueZ gives up. After another it would ask in a way that isn't private.
        const name = if (request.kind == .acquire) "org.bluez.Error.Failed" else "org.bluez.Error.NotAuthorized";
        self.bus.fail(&request.caller, name, "not for this computer");
    }

    /// Opens the way for one kind of report. The first one goes out at once: at the start of a session
    /// nothing is down in it, so that nothing stays from an earlier one.
    fn acquire(self: *BluetoothLe, request: *const Request) void {
        const channel = request.entry.part.input;
        const ends = openSockets() catch return self.refuse(request);
        var buffer: [16]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.int(u32, 0);
        body.int(u16, request.mtu);
        const stream: net.Stream = .{ .socket = .{ .handle = ends[0], .address = undefined } };
        if (!self.bus.replyWithFile(&request.caller, "hq", &body, ends[1])) {
            stream.close(self.io);
            return self.refuse(request);
        }
        if (self.channels.get(channel)) |old| old.close(self.io);
        self.channels.set(channel, stream);
        var report: [9]u8 = undefined;
        self.put(channel, self.reportOf(channel, &report)) catch {};
    }

    fn perform(self: *BluetoothLe, request: *const Request) void {
        const part = request.entry.part;
        var buffer: [512]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        switch (request.kind) {
            .acquire => if (part == .input) self.acquire(request) else self.refuse(request),
            .read => {
                var report: [9]u8 = undefined;
                const value: []const u8 = switch (part) {
                    .fixed, .open => |value| value,
                    .mode => &.{@intFromBool(!self.boot_mode)},
                    .lights => &.{self.lights},
                    .input => |channel| self.reportOf(channel, &report),
                    .service, .control => return self.refuse(request),
                };
                if (request.offset > value.len) return self.bus.fail(&request.caller, "org.bluez.Error.InvalidOffset", "past the end");
                body.byteArray(value[request.offset..]);
                self.bus.reply(&request.caller, "ay", &body);
            },
            .write => {
                if (request.value) |value| switch (part) {
                    .mode => self.boot_mode = value == 0,
                    .lights => self.lights = value,
                    else => {},
                };
                self.bus.reply(&request.caller, "", null);
            },
        }
    }

    fn choose(self: *BluetoothLe, path: Path) void {
        self.chosen = path;
        self.boot_mode = false;
        self.lights = 0;
        self.ready_ms = 0;
    }

    /// Whether a computer may use the service. Null: the user has to say.
    fn mayUse(self: *BluetoothLe, path: *const Path) ?bool {
        if (self.link != .waiting and self.link != .connected) return false;
        if (self.chosen.isSet()) return self.chosen.is(path.slice());
        const device = self.find(path.slice()) orelse return false;
        if (self.purpose == .reconnect) {
            if (!(device.address orelse return false).is(self.wanted.?)) return false;
        } else if (!self.allowed.is(path.slice())) {
            if (self.allowed.isSet() or self.isRefused(path.slice()) or self.isKnown(device)) return false;
            return null;
        }
        self.choose(path.*);
        return true;
    }

    /// Answers the calls that waited for the user.
    fn settleHeld(self: *BluetoothLe) void {
        const count = self.held_count;
        self.held_count = 0;
        for (self.held[0..count]) |*request| if (self.mayUse(&request.device) orelse false) self.perform(request) else self.refuse(request);
    }

    fn ask(self: *BluetoothLe, path: Path, code: ?u32, caller: ?dbus.Caller) void {
        self.question = .{ .path = path, .name = .{}, .code = code, .caller = caller, .left_ms = if (caller == null) reading_question_ms else pairing_question_ms };
        self.questions +%= 1;
        const question = &self.question.?;
        if (self.find(path.slice())) |device| {
            question.name = device.name;
            question.is_paired = device.is_paired;
        }
        if (question.name.length == 0) question.name.set("a computer without a name");
    }

    /// A computer reads, writes or subscribes. Null when it is no call of that kind.
    fn requestOf(message: *const dbus.Message, entry: *const Entry) dbus.Error!?Request {
        var request: Request = .{ .caller = message.caller(), .entry = entry, .kind = undefined };
        var body: dbus.Reader = undefined;
        if (std.mem.eql(u8, message.member, "ReadValue")) {
            request.kind = .read;
            body = try message.body("a{sv}");
        } else if (std.mem.eql(u8, message.member, "AcquireNotify")) {
            request.kind = .acquire;
            body = try message.body("a{sv}");
        } else if (std.mem.eql(u8, message.member, "WriteValue")) {
            request.kind = .write;
            body = try message.body("aya{sv}");
            var bytes = try body.array(1);
            if (bytes.more()) request.value = try bytes.int(u8);
        } else return null;
        var options = try body.array(8);
        while (try dbus.nextEntry(&options)) |option| {
            if (std.mem.eql(u8, option.name, "device")) request.device = .of(option.value.string() orelse "");
            if (std.mem.eql(u8, option.name, "link")) request.is_classic = std.mem.eql(u8, option.value.string() orelse "", "BR/EDR");
            if (std.mem.eql(u8, option.name, "offset")) request.offset = @intCast(option.value.number() orelse 0);
            if (std.mem.eql(u8, option.name, "mtu")) request.mtu = std.math.cast(u16, option.value.number() orelse 23) orelse 23;
        }
        return request;
    }

    fn requested(self: *BluetoothLe, request: *const Request) void {
        self.quiet_ms = 0;
        if (request.entry.part == .open) return self.perform(request);
        // An iPhone that paired for Music reads the service this way, and never listens for keys.
        // A question would promise a keyboard that can't work.
        if (request.is_classic) {
            self.classic = request.device;
            return self.refuse(request);
        }
        const is_allowed = self.mayUse(&request.device) orelse {
            if (request.kind == .write) return self.refuse(request);
            if (self.question == null) self.ask(request.device, null, null);
            // One question at a time.
            if (!self.question.?.path.is(request.device.slice()) or self.held_count == max_held) return self.refuse(request);
            self.held[self.held_count] = request.*;
            self.held_count += 1;
            return;
        };
        if (is_allowed) self.perform(request) else self.refuse(request);
    }

    /// Whether a computer may ask to pair now.
    fn mayPair(self: *BluetoothLe, path: []const u8) bool {
        if (self.purpose != .pair or self.link != .waiting or self.chosen.isSet() or self.question != null or self.isRefused(path)) return false;
        if (!self.allowed.isSet() or self.allowed.is(path)) return true;
        // The computer of the first yes has gone.
        return if (self.find(self.allowed.slice())) |device| !device.is_connected else true;
    }

    /// BlueZ asks its agent about a computer that pairs.
    fn agentCalled(self: *BluetoothLe, message: *const dbus.Message) dbus.Error!void {
        const caller = message.caller();
        const member = message.member;
        self.quiet_ms = 0;
        if (std.mem.eql(u8, member, "Release")) return self.bus.reply(&caller, "", null);
        if (std.mem.eql(u8, member, "Cancel")) {
            // The computer has given up, or took too long.
            if (self.question) |question| if (question.caller != null) {
                self.question = null;
            };
            self.passkey = null;
            return self.bus.reply(&caller, "", null);
        }
        const has_code = std.mem.eql(u8, member, "RequestConfirmation");
        if (has_code or std.mem.eql(u8, member, "RequestAuthorization")) {
            var body = try message.body(if (has_code) "ou" else "o");
            const path = try body.string();
            const code = if (has_code) try body.int(u32) else null;
            if (self.mayPair(path)) {
                self.allowed = .{};
                return self.ask(.of(path), code, caller);
            }
        }
        // The computer wants this code typed on its own keyboard. The question comes later, when it
        // reads the service.
        if (std.mem.eql(u8, member, "DisplayPasskey")) {
            var body = try message.body("ouq");
            const path = try body.string();
            if (self.mayPair(path)) {
                self.passkey = try body.int(u32);
                return self.bus.reply(&caller, "", null);
            }
        }
        // This agent stands before that of Music while it waits. A device that has paired before may go
        // on to play there.
        if (std.mem.eql(u8, member, "AuthorizeService")) {
            var body = try message.body("os");
            const path = try body.string();
            const may_play = if (self.find(path)) |device| device.was_paired and !self.isRefused(path) else false;
            if (may_play and isAudio(try body.string())) return self.bus.reply(&caller, "", null);
        }
        // Another service, or a code to type here: no computer needs that for a keyboard.
        self.bus.fail(&caller, "org.bluez.Error.Rejected", "refused");
    }

    /// The service that a call is about.
    fn entryAt(path: []const u8) ?*const Entry {
        for ([_][]const Entry{ &entries, &battery_entries, &information_entries }) |list| {
            for (list) |*entry| if (std.mem.eql(u8, entry.object.path, path)) return entry;
        }
        return null;
    }

    fn called(self: *BluetoothLe, message: *const dbus.Message) dbus.Error!void {
        const caller = message.caller();
        // Others on the bus have no business here.
        if (self.owner.is(message.sender)) {
            if (std.mem.eql(u8, message.path, agent_path) and std.mem.eql(u8, message.interface, agent_interface)) {
                return self.agentCalled(message) catch self.bus.fail(&caller, "org.bluez.Error.Rejected", "refused");
            }
            if (self.bus.answerFrom(message, self.table[0..self.table_count])) return;
            // For pairing it shows in the lists of other devices, with a name.
            const shown = keyboardName(self.name.get());
            const open_advert = [_]dbus.Object{.{ .path = advert_path, .interfaces = &.{.{ .name = advert_interface, .properties = &(base_advert ++ [_]dbus.Property{
                .{ .name = "Discoverable", .value = .{ .boolean = true } },
                .{ .name = "LocalName", .value = .{ .text = shown.get() } },
            }) }} }};
            if (self.bus.answerFrom(message, if (self.purpose == .pair) &open_advert else &quiet_advert)) return;
            // The advertisement has ended by itself. The time of the wait says the same here.
            if (message.is(advert_interface, "Release")) {
                self.is_advertised = false;
                return self.bus.reply(&caller, "", null);
            }
            if (entryAt(message.path)) |entry| {
                const request = requestOf(message, entry) catch return self.bus.fail(&caller, "org.bluez.Error.Failed", "not understood");
                if (request) |*each| return self.requested(each);
            }
        }
        self.bus.fail(&caller, "org.freedesktop.DBus.Error.UnknownMethod", "no such method");
    }

    fn offer(self: *BluetoothLe, list: []const Entry) void {
        for (list) |*entry| {
            self.table[self.table_count] = entry.object;
            self.table_count += 1;
        }
    }

    fn advertise(self: *BluetoothLe) void {
        self.is_advertised = true;
        self.asked_advert = self.callWithPath(self.adapter.slice(), adverts_interface, "RegisterAdvertisement", "oa{sv}", advert_path);
    }

    /// Another computer that came must not keep the right one away: after a connection the adapter
    /// is quiet until that one goes. So the advertisement starts anew.
    fn showAgain(self: *BluetoothLe) void {
        self.is_hidden = false;
        if (!self.is_advertised or self.asked_advert != 0) return;
        const is_other = for (self.devices[0..self.device_count]) |*device| {
            // One that was here before, such as for music, didn't end the advertisement.
            if (!device.is_connected or device.was_connected) continue;
            const address = device.address orelse continue;
            if (if (self.wanted) |wanted| wanted.is(address) else !self.isKnown(device)) break false;
        } else true;
        if (!is_other) return;
        _ = self.callWithPath(self.adapter.slice(), adverts_interface, "UnregisterAdvertisement", "o", advert_path);
        self.advertise();
    }

    /// Gives BlueZ the service. Once it has it, a computer can come.
    fn register(self: *BluetoothLe) void {
        self.table_count = 0;
        self.offer(&entries);
        if (self.battery != null) self.offer(&battery_entries);
        if (!self.has_information) self.offer(&information_entries);
        self.is_registered = true;
        self.asked_services = self.callWithPath(self.adapter.slice(), services_interface, "RegisterApplication", "oa{sv}", root_path);
    }

    /// Lets a computer pair, for as long as the wait lasts. BlueZ gets the same limit, so it stops
    /// by itself when this app is gone.
    fn openPairing(self: *BluetoothLe) void {
        if (self.before == null or !self.before.?.isOf(self.now.adapter)) {
            self.before = self.now;
            self.writeState(self.now);
        }
        var buffer: [128]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(agent_path);
        body.string("DisplayYesNo");
        self.is_agent = true;
        _ = self.call("/org/bluez", agents_interface, "RegisterAgent", "os", &body, call_ms);
        _ = self.callWithPath("/org/bluez", agents_interface, "RequestDefaultAgent", "o", agent_path);
        self.makePairable();
    }

    /// Nobody else can come from here on.
    fn closeDoor(self: *BluetoothLe) void {
        if (self.is_advertised) _ = self.callWithPath(self.adapter.slice(), adverts_interface, "UnregisterAdvertisement", "o", advert_path);
        self.is_advertised = false;
        if (self.is_agent) _ = self.callWithPath("/org/bluez", agents_interface, "UnregisterAgent", "o", agent_path);
        self.is_agent = false;
        self.restore();
    }

    fn removeDevice(self: *BluetoothLe, path: []const u8) u32 {
        return self.callWithPath(self.adapter.slice(), adapter_interface, "RemoveDevice", "o", path);
    }

    fn deviceWith(self: *BluetoothLe, address: Address) ?*Device {
        for (self.devices[0..self.device_count]) |*device| if ((device.address orelse continue).is(address)) return device;
        return null;
    }

    /// Everything that BlueZ knows is here: does what the user wanted.
    fn begin(self: *BluetoothLe) void {
        self.stage = .open;
        const problem = self.adapterProblem();
        switch (self.purpose) {
            .recover, .look => {
                self.problem = problem orelse "";
                self.leave();
            },
            .forget => {
                if (problem) |text| {
                    self.problem = text;
                    self.forgetting = .failed;
                    return self.leave();
                }
                if (self.deviceWith(self.wanted.?)) |device| self.asked_remove = self.removeDevice(device.path.slice());
                if (self.asked_remove != 0) return;
                self.forgetting = .done;
                self.leave();
            },
            .pair, .reconnect => {
                if (problem) |text| return self.fail(text);
                for (self.devices[0..self.device_count]) |*device| {
                    device.was_paired = device.is_paired;
                    device.was_connected = device.is_connected;
                }
                if (self.purpose == .pair) self.openPairing() else {
                    const device = self.deviceWith(self.wanted.?);
                    if (device == null or !device.?.is_paired) return self.fail(reasons.not_paired);
                }
                self.register();
            },
        }
    }

    /// Takes the answer to a setting. BlueZ makes the device pairable by itself when it gets an
    /// agent, and takes that back when the agent goes, so it may be busy with it.
    fn isBusyWith(self: *BluetoothLe, message: *const dbus.Message, what: @FieldType(BluetoothLe, "again")) bool {
        if (!message.isFailure("org.bluez.Error.Busy")) return false;
        self.again = what;
        self.again_ms = 0;
        return true;
    }

    fn answered(self: *BluetoothLe, message: *const dbus.Message) dbus.Error!void {
        const is_failure = message.type == .failure;
        if (is_failure) std.log.info("bluetooth: {s}", .{message.problem});
        if (message.answers(self.asked_owner)) {
            self.asked_owner = 0;
            if (is_failure) return self.giveUp(reasons.no_service);
            var body = try message.body("s");
            self.owner = .of(try body.string());
            self.asked_objects = self.call("/", objects, "GetManagedObjects", "", null, call_ms);
        } else if (message.answers(self.asked_objects)) {
            self.asked_objects = 0;
            if (is_failure) return self.giveUp(if (message.isFailure("org.freedesktop.DBus.Error.AccessDenied")) reasons.not_allowed else reasons.no_service);
            try self.applyObjects(message);
            if (self.stage == .asking) self.begin();
        } else if (self.pairing.take(message)) {
            if (!is_failure) return;
            self.pairing = .{};
            if (!self.isBusyWith(message, .pairable)) self.fail(reasons.failed);
        } else if (message.answers(self.asked_services)) {
            self.asked_services = 0;
            if (is_failure) return self.fail(reasons.failed);
            if (self.link != .waiting) return;
            self.is_hidden = false;
            self.advertise();
        } else if (message.answers(self.asked_advert)) {
            self.asked_advert = 0;
            if (is_failure) self.fail(reasons.failed);
        } else if (message.answers(self.asked_remove)) {
            self.asked_remove = 0;
            // One that BlueZ doesn't know is forgotten.
            const is_gone = !is_failure or message.isFailure("org.bluez.Error.DoesNotExist");
            if (!is_gone) self.problem = reasons.failed;
            self.forgetting = if (is_gone) .done else .failed;
            self.leave();
        } else if (self.restoring.take(message)) {
            if (self.restoring.left != 0) return;
            // As long as one of them isn't back, what it was stays known, also for the next start.
            if (self.restoring.has_failed) {
                self.restores += 1;
                self.again_ms = 0;
                if (self.restores < max_restores) self.again = .restore;
                return;
            }
            self.restores = 0;
            self.before = null;
            if (self.state_path) |path| std.Io.Dir.cwd().deleteFile(self.io, path) catch {};
        }
    }

    /// There is nothing to talk to.
    fn giveUp(self: *BluetoothLe, problem: []const u8) void {
        self.closeChannels();
        self.problem = problem;
        if (self.forgetting == .busy) self.forgetting = .failed;
        self.fail(problem);
        self.stage = .closed;
        self.bus.close();
    }

    fn connect(self: *BluetoothLe) void {
        self.stage = .asking;
        self.owner = .{};
        self.adapter = .{};
        self.now = .{};
        self.name = .{};
        self.device_count = 0;
        self.is_powered = false;
        self.is_blocked = false;
        self.has_services = false;
        self.has_adverts = false;
        self.has_information = false;
        self.is_registered = false;
        self.is_advertised = false;
        self.is_hidden = false;
        self.is_agent = false;
        self.has_said_goodbye = false;
        self.leaving_ms = 0;
        self.again = .none;
        self.pairing = .{};
        self.restoring = .{};
        self.restores = 0;
        self.problem = "";
        for ([_]*u32{ &self.asked_owner, &self.asked_objects, &self.asked_services, &self.asked_advert, &self.asked_remove }) |asked| asked.* = 0;
        self.bus.passes_files = true;
        self.bus.open(self.io, self.environment orelse return self.giveUp(reasons.no_service));
        if (self.bus.state == .closed) return self.giveUp(if (self.bus.problem == .refused) reasons.not_allowed else reasons.no_service);
        self.bus.match("type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='org.bluez'");
        self.bus.match("type='signal',sender='org.bluez',interface='" ++ properties ++ "',member='PropertiesChanged'");
        self.bus.match("type='signal',sender='org.bluez',interface='" ++ objects ++ "'");
        var buffer: [64]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string("org.bluez");
        self.asked_owner = self.bus.call(.{ .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "GetNameOwner", .signature = "s" }, &body, call_ms);
    }

    fn leave(self: *BluetoothLe) void {
        if (self.stage == .closed or self.stage == .leaving) return;
        self.stage = .leaving;
        self.leaving_ms = 0;
        self.has_said_goodbye = false;
    }

    /// Takes everything back, in steps that don't wait: first BlueZ reads the last reports, then
    /// it hears the goodbye, and then the bus is closed.
    fn sayGoodbye(self: *BluetoothLe) void {
        if (!self.has_said_goodbye) {
            const is_drained = for (std.enums.values(Channel)) |channel| {
                if (self.channels.get(channel)) |stream| if (!isDrained(stream)) break false;
            } else true;
            if (!is_drained and self.leaving_ms < drain_ms) return;
            self.has_said_goodbye = true;
            self.closeChannels();
            self.closeDoor();
            if (self.is_registered) _ = self.callWithPath(self.adapter.slice(), services_interface, "UnregisterApplication", "o", root_path);
            self.is_registered = false;
            // One that came for the keyboard goes with it. Another may play music here, and so may this
            // one by now: BlueZ can only end both.
            if (self.find(self.chosen.slice())) |device| if (!device.was_connected and !device.has_sound and device.is_connected) {
                _ = self.call(device.path.slice(), device_interface, "Disconnect", "", null, call_ms);
            };
            self.chosen = .{};
        }
        if ((self.bus.call_count > 0 or self.again != .none) and self.leaving_ms < goodbye_ms) return;
        self.bus.close();
        self.stage = .closed;
    }

    fn passTime(self: *BluetoothLe, elapsed_ms: u32) void {
        self.quiet_ms +|= elapsed_ms;
        if (self.stage == .leaving) self.leaving_ms +|= elapsed_ms;
        self.again_ms +|= elapsed_ms;
        if (self.again != .none and self.again_ms >= retry_ms) {
            const what = self.again;
            self.again = .none;
            if (what == .restore) self.restore() else if (self.link == .waiting) self.makePairable();
        }
        if (self.question) |*question| {
            question.left_ms -|= elapsed_ms;
            if (question.left_ms == 0) self.answer(false);
        }
        if (self.link == .waiting and self.question == null) {
            self.left_ms -|= elapsed_ms;
            if (self.left_ms == 0) self.fail(reasons.nobody);
        }
        if (self.link != .connected) return;
        self.battery_age_ms +|= elapsed_ms;
        if (self.battery_age_ms < battery_ms) return;
        self.battery_age_ms = 0;
        const charge = readBattery(self.io, self.battery_path);
        if (charge == null or charge == self.battery) return;
        self.battery = charge;
        self.put(.battery, &.{charge.?}) catch {};
    }

    /// Looks whether the chosen computer wants the reports by now, or no longer.
    fn followChannels(self: *BluetoothLe, elapsed_ms: u32) void {
        for (std.enums.values(Channel)) |channel| if (self.channels.get(channel)) |stream| if (isClosed(stream)) {
            stream.close(self.io);
            self.channels.set(channel, null);
            if (channel == self.keyChannel() and self.link == .connected) return self.fail(reasons.nobody);
        };
        if (self.link != .waiting or !self.chosen.isSet()) return;
        const device = self.find(self.chosen.slice()) orelse return;
        if (!device.is_paired or self.channels.get(self.keyChannel()) == null) return;
        self.ready_ms +|= elapsed_ms;
        const has_all = self.channels.get(.mouse) != null and self.channels.get(.media) != null;
        if (!has_all and self.ready_ms < settled_ms) return;
        self.link = .connected;
        self.battery_age_ms = 0;
        self.closeDoor();
    }

    fn start(self: *BluetoothLe, purpose: @FieldType(BluetoothLe, "purpose"), wanted: ?Address) void {
        self.finish();
        _ = self.readState();
        self.link = if (purpose == .pair or purpose == .reconnect) .waiting else .idle;
        self.forgetting = if (purpose == .forget) .busy else .none;
        self.purpose = purpose;
        self.wanted = wanted;
        self.question = null;
        self.passkey = null;
        self.allowed = .{};
        self.chosen = .{};
        self.classic = .{};
        self.refused_count = 0;
        self.held_count = 0;
        self.keyboard = .{};
        self.buttons = .{};
        self.consumer = 0;
        self.battery = readBattery(self.io, self.battery_path);
        self.left_ms = waiting_ms;
        self.quiet_ms = 0;
        self.connect();
    }

    /// Puts back what a crash of this app has left behind. Does nothing without a crash.
    pub fn recover(self: *BluetoothLe) void {
        if (self.readState()) self.start(.recover, null);
    }

    /// Finds out whether a computer could connect, and changes nothing. `problem` has the answer
    /// once `isBusy` is false.
    pub fn look(self: *BluetoothLe) void {
        self.start(.look, null);
    }

    /// The name by which other devices find this one as a keyboard.
    pub fn shownName(self: *const BluetoothLe) Name {
        return keyboardName(self.name.get());
    }

    /// Waits for a new computer, for three minutes.
    pub fn pair(self: *BluetoothLe, saved: []const computers.Computer) void {
        self.known_count = 0;
        for (saved) |*computer| if (computer.address) |address| {
            self.known[self.known_count] = address;
            self.known_count += 1;
        };
        self.start(.pair, null);
    }

    /// Waits for a computer that has paired before.
    pub fn reconnect(self: *BluetoothLe, address: ?Address) void {
        if (address != null) return self.start(.reconnect, address);
        // A line of the list from before addresses were kept.
        self.problem = reasons.not_paired;
        self.link = .unavailable;
    }

    /// Takes the pairing of a computer back. `forgetting` says when it is done.
    pub fn forget(self: *BluetoothLe, address: Address) void {
        self.start(.forget, address);
    }

    /// The user's answer to the question. A new computer that was refused is forgotten, and doesn't
    /// ask again until the user pairs anew.
    pub fn answer(self: *BluetoothLe, is_allowed: bool) void {
        const question = self.question orelse return;
        self.question = null;
        self.quiet_ms = 0;
        if (is_allowed) {
            self.allowed = question.path;
        } else if (self.refused_count < max_refused) {
            self.refused[self.refused_count] = question.path;
            self.refused_count += 1;
        }
        if (question.caller) |*caller| {
            if (is_allowed) self.bus.reply(caller, "", null) else self.bus.fail(caller, "org.bluez.Error.Rejected", "refused");
        }
        self.settleHeld();
        if (is_allowed) return;
        if (self.find(question.path.slice())) |device| if (!device.was_paired) {
            _ = self.removeDevice(device.path.slice());
        };
    }

    /// The computer of the session, once it is connected.
    pub fn peer(self: *const BluetoothLe) ?Peer {
        for (self.devices[0..self.device_count]) |*device| {
            if (self.chosen.is(device.path.slice())) return .{ .name = device.name.get(), .address = device.address };
        }
        return null;
    }

    /// The name of a phone or computer that came over its connection for sound, which carries no keys.
    pub fn classicName(self: *const BluetoothLe) ?[]const u8 {
        for (self.devices[0..self.device_count]) |*device| {
            if (self.classic.is(device.path.slice())) return if (device.name.length == 0) "This Phone" else device.name.get();
        }
        return null;
    }

    /// Sends a report. One that the computer hasn't asked for goes nowhere, as on a phone that
    /// takes keys and no mouse.
    pub fn send(self: *BluetoothLe, report: hid.Report) !void {
        if (self.link != .connected) return error.NotConnected;
        var buffer: [9]u8 = undefined;
        const bytes = hid.encode(report, .{}, &buffer);
        switch (report) {
            .keyboard => |keyboard| {
                self.keyboard = keyboard;
                try self.put(self.keyChannel(), bytes);
            },
            .mouse => |mouse| {
                self.buttons = mouse.buttons;
                if (self.boot_mode) try self.put(.boot_mouse, bytes[0..3]) else try self.put(.mouse, bytes);
            },
            .consumer => |consumer| {
                self.consumer = consumer.usage;
                try self.put(.media, bytes);
            },
        }
    }

    /// Takes what has come, and lets the time pass. Never waits.
    pub fn work(self: *BluetoothLe, elapsed_ms: u32) void {
        if (self.stage == .closed) return;
        self.passTime(elapsed_ms);
        while (self.bus.next()) |message| {
            const result = switch (message.type) {
                .reply, .failure => self.answered(&message),
                .signal => self.signal(&message),
                .call => self.called(&message),
                else => {},
            };
            result catch std.log.info("bluetooth: a message that isn't as expected: {s}", .{message.member});
        }
        if (self.bus.state == .closed) {
            if (self.stage != .closed) self.giveUp(if (self.bus.problem == .refused) reasons.not_allowed else reasons.no_service);
            return;
        }
        if (self.is_hidden) self.showAgain();
        self.followChannels(elapsed_ms);
        if (self.stage == .leaving) self.sayGoodbye();
    }

    /// Whether it still has something to do or to put back.
    pub fn isBusy(self: *const BluetoothLe) bool {
        return self.stage != .closed;
    }

    /// When work wants to be called again, in milliseconds.
    pub fn interval(self: *const BluetoothLe) ?u32 {
        if (self.stage == .closed) return null;
        return if (self.link == .connected or (self.stage == .open and self.quiet_ms >= busy_ms)) 100 else 20;
    }

    /// Ends the session or the wait. The reports that were sent still arrive. A pairing that led to
    /// no session leaves no computer behind.
    pub fn end(self: *BluetoothLe) void {
        if (self.question != null) self.answer(false);
        self.passkey = null;
        if (self.link == .waiting or self.link == .unavailable) if (self.find(self.allowed.slice())) |device| if (!device.was_paired) {
            _ = self.removeDevice(device.path.slice());
        };
        self.allowed = .{};
        self.link = .idle;
        self.leave();
    }

    /// Waits until everything is back as it was, but only a moment.
    pub fn finish(self: *BluetoothLe) void {
        if (self.stage == .closed) return;
        self.leave();
        const step_ms = 2;
        var waited: u32 = 0;
        while (self.stage != .closed and waited < farewell_ms) : (waited += step_ms) {
            self.work(step_ms);
            self.io.sleep(.fromMilliseconds(step_ms), .awake) catch break;
        }
        self.closeChannels();
        self.bus.close();
        self.stage = .closed;
    }
};

const test_io = std.testing.io;
const laptop = "/org/bluez/hci0/dev_02_00_00_00_00_01";
const phone = "/org/bluez/hci0/dev_02_00_00_00_00_02";
const laptop_address = Address.parse("02:00:00:00:00:01").?;
const phone_address = Address.parse("02:00:00:00:00:02").?;

/// BlueZ on a bus of its own, and the computers behind it: it answers what the app asks, reads the
/// service as BlueZ does, and keeps the adapter's settings.
pub const FakeBluez = if (!builtin.is_test) void else struct {
    const Self = @This();
    const Computer = struct { path: []const u8, name: []const u8, address: []const u8, is_paired: bool = false, is_connected: bool = false, is_there: bool = false };
    const Answer = enum { none, yes, no };

    bus: dbus.StandIn = undefined,
    app: BluetoothLe = undefined,
    state_buffer: [256]u8 = undefined,
    battery_buffer: [256]u8 = undefined,
    adapter: Before = .{ .pairable_seconds = 7 },
    is_powered: bool = true,
    is_blocked: bool = false,
    is_running: bool = true,
    has_adapter: bool = true,
    has_adverts: bool = true,
    has_information: bool = true,
    /// Fails calls with this name.
    refuses: []const u8 = "",
    /// Refuses this setting so many times.
    refused_name: []const u8 = "",
    refusals: usize = 0,
    computers: [2]Computer = .{
        .{ .path = laptop, .name = "Sample Laptop", .address = "02:00:00:00:00:01" },
        .{ .path = phone, .name = "Sample Phone", .address = "02:00:00:00:00:02" },
    },
    is_agent: bool = false,
    is_registered: bool = false,
    is_advertised: bool = false,
    adverts: u32 = 0,
    /// An agent that came or went changes the pairable state, and the next change of it fails.
    is_busy: bool = false,
    /// The service as the app described it, and the properties of its advertisement.
    objects_seen: usize = 0,
    is_discoverable: bool = false,
    shown_name: Name = .{},
    removed: usize = 0,
    disconnected: usize = 0,
    /// The answer to the last call of the app's objects.
    serial: u32 = 0,
    answer: Answer = .none,
    problem_buffer: [64]u8 = undefined,
    problem_length: usize = 0,
    value: [300]u8 = undefined,
    value_length: usize = 0,
    /// Its calls come over the connection for sound.
    is_classic: bool = false,
    /// The ends that a computer listens at.
    sockets: std.enums.EnumArray(Channel, ?net.Stream) = .initFill(null),

    pub fn begin(self: *Self) !void {
        try self.bus.init();
        const directory = self.bus.directory;
        try directory.dir.createDirPath(test_io, "supply/bq27220-0");
        try directory.dir.writeFile(test_io, .{ .sub_path = "supply/bq27220-0/type", .data = "Battery\n" });
        try directory.dir.writeFile(test_io, .{ .sub_path = "supply/bq27220-0/present", .data = "1\n" });
        try directory.dir.writeFile(test_io, .{ .sub_path = "supply/bq27220-0/capacity", .data = "63\n" });
        try directory.dir.writeFile(test_io, .{ .sub_path = "supply/bq27220-0/status", .data = "Discharging\n" });
        self.app = .{
            .io = test_io,
            .environment = &self.bus.environment,
            .state_path = try std.fmt.bufPrint(&self.state_buffer, ".zig-cache/tmp/{s}/state/bluetooth", .{directory.sub_path}),
            .battery_path = try std.fmt.bufPrint(&self.battery_buffer, ".zig-cache/tmp/{s}/supply", .{directory.sub_path}),
        };
    }

    pub fn end(self: *Self) void {
        for (std.enums.values(Channel)) |channel| self.unsubscribe(channel);
        self.app.closeChannels();
        self.app.bus.close();
        self.app.stage = .closed;
        self.bus.deinit();
    }

    fn unsubscribe(self: *Self, channel: Channel) void {
        if (self.sockets.get(channel)) |stream| stream.close(test_io);
        self.sockets.set(channel, null);
    }

    fn adapterProperties(self: *Self) [7]dbus.Property {
        return .{
            .{ .name = "Powered", .value = .{ .boolean = self.is_powered } },
            .{ .name = "PowerState", .value = .{ .text = if (self.is_blocked) "off-blocked" else if (self.is_powered) "on" else "off" } },
            .{ .name = "Alias", .value = .{ .text = "sample-device" } },
            .{ .name = "Discoverable", .value = .{ .boolean = false } },
            .{ .name = "Pairable", .value = .{ .boolean = self.adapter.pairable } },
            .{ .name = "PairableTimeout", .value = .{ .number = self.adapter.pairable_seconds } },
            .{ .name = "UUIDs", .value = .{ .texts = if (self.has_information) &.{information_service ++ base_uuid} else &.{} } },
        };
    }

    fn deviceProperties(computer: *const Computer) [4]dbus.Property {
        return .{
            .{ .name = "Address", .value = .{ .text = computer.address } },
            .{ .name = "Alias", .value = .{ .text = computer.name } },
            .{ .name = "Paired", .value = .{ .boolean = computer.is_paired } },
            .{ .name = "Connected", .value = .{ .boolean = computer.is_connected } },
        };
    }

    fn writeObject(body: *dbus.Writer, path: []const u8, interfaces: []const dbus.Interface) void {
        body.string(path);
        const started = body.array(8);
        for (interfaces) |interface| {
            body.alignTo(8);
            body.string(interface.name);
            body.dictionary(interface.properties);
        }
        body.endArray(started);
    }

    /// Takes what the app says about its service or its advertisement.
    fn takeAnswer(self: *Self, message: *const dbus.Message) !void {
        if (message.reply_to != self.serial) return;
        self.answer = if (message.type == .reply) .yes else .no;
        self.problem_length = message.problem.len;
        @memcpy(self.problem_buffer[0..message.problem.len], message.problem);
        self.value_length = 0;
        if (std.mem.eql(u8, message.signature, "ay")) {
            var body = try message.body("ay");
            var bytes = try body.array(1);
            while (bytes.more()) : (self.value_length += 1) self.value[self.value_length] = try bytes.int(u8);
        } else if (std.mem.eql(u8, message.signature, "a{oa{sa{sv}}}")) {
            var body = try message.body(message.signature);
            var all = try body.array(8);
            self.objects_seen = 0;
            while (all.more()) : (self.objects_seen += 1) try all.skip("{oa{sa{sv}}}");
        } else if (std.mem.eql(u8, message.signature, "a{sv}")) {
            var body = try message.body("a{sv}");
            var values = try body.array(8);
            while (try dbus.nextEntry(&values)) |entry| {
                if (std.mem.eql(u8, entry.name, "Discoverable")) self.is_discoverable = entry.value.boolean().?;
                if (std.mem.eql(u8, entry.name, "LocalName")) self.shown_name = .init(entry.value.string().?);
            }
        }
    }

    fn say(self: *Self, path: []const u8, interface: []const u8, values: []const dbus.Property) !void {
        var buffer: [2048]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(interface);
        body.dictionary(values);
        body.endArray(body.array(4));
        try self.bus.signal(.{ .path = path, .interface = properties, .member = "PropertiesChanged", .signature = "sa{sv}as" }, &body);
    }

    pub fn handle(self: *Self, message: *const dbus.Message) !void {
        if (message.type != .call) return self.takeAnswer(message);
        var buffer: [4096]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        const member = message.member;
        if (std.mem.eql(u8, member, self.refuses)) return self.bus.refuse(message.serial, "org.bluez.Error.Failed");
        if (std.mem.eql(u8, member, "GetNameOwner")) {
            if (!self.is_running) return self.bus.refuse(message.serial, "org.freedesktop.DBus.Error.NameHasNoOwner");
            body.string(":1.2");
            return self.bus.answer(message.serial, "s", &body);
        }
        if (std.mem.eql(u8, member, "GetManagedObjects")) {
            const all = body.array(8);
            if (self.has_adapter) {
                body.alignTo(8);
                const values = self.adapterProperties();
                const interfaces = [_]dbus.Interface{ .{ .name = adapter_interface, .properties = &values }, .{ .name = services_interface }, .{ .name = adverts_interface } };
                writeObject(&body, "/org/bluez/hci0", interfaces[0..if (self.has_adverts) 3 else 2]);
            }
            for (&self.computers) |*computer| if (computer.is_there) {
                body.alignTo(8);
                writeObject(&body, computer.path, &.{.{ .name = device_interface, .properties = &deviceProperties(computer) }});
            };
            body.endArray(all);
            return self.bus.answer(message.serial, "a{oa{sa{sv}}}", &body);
        }
        if (std.mem.eql(u8, member, "Set")) {
            var values = try message.body("ssv");
            _ = try values.string();
            const name = try values.string();
            const value = try values.variant();
            if (std.mem.eql(u8, name, "Pairable") and self.is_busy) {
                self.is_busy = false;
                return self.bus.refuse(message.serial, "org.bluez.Error.Busy");
            }
            if (self.refusals > 0 and std.mem.eql(u8, name, self.refused_name)) {
                self.refusals -= 1;
                return self.bus.refuse(message.serial, "org.bluez.Error.Failed");
            }
            if (std.mem.eql(u8, name, "Pairable")) self.adapter.pairable = value.boolean().?;
            if (std.mem.eql(u8, name, "PairableTimeout")) self.adapter.pairable_seconds = @intCast(value.number().?);
            // It never touches these.
            for ([_][]const u8{ "Powered", "Discoverable", "Alias" }) |other| try std.testing.expect(!std.mem.eql(u8, name, other));
            try self.bus.answer(message.serial, "", null);
            return self.say("/org/bluez/hci0", adapter_interface, &self.adapterProperties());
        }
        const is_leaving = std.mem.eql(u8, member, "UnregisterAgent");
        if (std.mem.eql(u8, member, "RequestDefaultAgent") or is_leaving) {
            self.is_agent = !is_leaving;
            self.adapter.pairable = self.is_agent;
            self.is_busy = true;
        }
        if (std.mem.eql(u8, member, "RegisterApplication")) {
            self.is_registered = true;
            self.serial = try self.bus.call(.{ .path = root_path, .interface = objects, .member = "GetManagedObjects" }, null);
        }
        if (std.mem.eql(u8, member, "UnregisterApplication")) self.is_registered = false;
        if (std.mem.eql(u8, member, "RegisterAdvertisement")) {
            try std.testing.expect(self.is_registered and !self.is_advertised);
            self.is_advertised = true;
            self.adverts += 1;
            body.string(advert_interface);
            self.serial = try self.bus.call(.{ .path = advert_path, .interface = properties, .member = "GetAll", .signature = "s" }, &body);
        }
        if (std.mem.eql(u8, member, "UnregisterAdvertisement")) self.is_advertised = false;
        if (std.mem.eql(u8, member, "RemoveDevice")) {
            self.removed += 1;
            var asked = try message.body("o");
            const path = try asked.string();
            for (&self.computers) |*computer| if (std.mem.eql(u8, computer.path, path)) {
                computer.is_paired = false;
                computer.is_there = false;
            };
        }
        if (std.mem.eql(u8, member, "Disconnect")) self.disconnected += 1;
        try self.bus.answer(message.serial, "", null);
    }

    /// Lets both sides work for a moment, as if so much time had passed.
    pub fn pass(self: *Self, elapsed_ms: u32) !void {
        self.app.work(elapsed_ms);
        var quiet: usize = 0;
        while (quiet < 5) {
            var is_quiet = true;
            while (try self.bus.next()) |message| {
                try self.handle(&message);
                is_quiet = false;
            }
            self.app.work(0);
            quiet = if (is_quiet) quiet + 1 else 0;
            if (is_quiet) test_io.sleep(.fromMilliseconds(1), .awake) catch {};
        }
    }

    /// A computer comes or goes, or has paired.
    fn become(self: *Self, computer: *Computer, is_paired: bool, is_connected: bool) !void {
        computer.is_paired = is_paired;
        computer.is_connected = is_connected;
        if (computer.is_there) {
            try self.say(computer.path, device_interface, &deviceProperties(computer));
        } else {
            computer.is_there = true;
            var buffer: [1024]u8 = undefined;
            var body: dbus.Writer = .{ .buffer = &buffer };
            writeObject(&body, computer.path, &.{.{ .name = device_interface, .properties = &deviceProperties(computer) }});
            try self.bus.signal(.{ .path = "/", .interface = objects, .member = "InterfacesAdded", .signature = "oa{sa{sv}}" }, &body);
        }
        try self.pass(0);
    }

    fn callAgent(self: *Self, member: []const u8, path: []const u8, code: ?u32) !void {
        var buffer: [512]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(path);
        if (code) |number| body.int(u32, number);
        const has_count = std.mem.eql(u8, member, "DisplayPasskey");
        if (has_count) body.int(u16, 0);
        self.answer = .none;
        self.serial = try self.bus.call(.{ .path = agent_path, .interface = agent_interface, .member = member, .signature = if (has_count) "ouq" else if (code != null) "ou" else "o" }, &body);
        try self.pass(0);
    }

    /// A computer reads, writes or subscribes, as BlueZ passes it on.
    fn send(self: *Self, computer: []const u8, name: []const u8, member: []const u8, offset: u16, written: ?u8) !void {
        var path_buffer: [128]u8 = undefined;
        var buffer: [512]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        if (written) |byte| body.byteArray(&.{byte});
        body.dictionary(&.{
            .{ .name = "device", .value = .{ .path = computer } },
            .{ .name = "offset", .value = .{ .small = offset } },
            .{ .name = "mtu", .value = .{ .small = 185 } },
            .{ .name = "link", .value = .{ .text = if (self.is_classic) "BR/EDR" else "LE" } },
        });
        const is_descriptor = std.mem.endsWith(u8, name, "/reference");
        self.answer = .none;
        self.serial = try self.bus.call(.{
            .path = try std.fmt.bufPrint(&path_buffer, root_path ++ "/{s}", .{name}),
            .interface = if (is_descriptor) descriptor_interface else characteristic_interface,
            .member = member,
            .signature = if (written != null) "aya{sv}" else "a{sv}",
        }, &body);
    }

    /// The same for a test that lets the app work by itself.
    pub fn request(self: *Self, computer: []const u8, name: []const u8, member: []const u8) !void {
        return self.send(computer, name, member, 0, null);
    }

    fn use(self: *Self, computer: []const u8, name: []const u8, member: []const u8, offset: u16, written: ?u8) !void {
        try self.send(computer, name, member, offset, written);
        try self.pass(0);
    }

    /// Takes the socket that came last as that of a kind of report.
    pub fn listen(self: *Self, channel: Channel) void {
        self.unsubscribe(channel);
        self.sockets.set(channel, .{ .socket = .{ .handle = self.bus.takeFile().?, .address = undefined } });
    }

    fn read(self: *Self, computer: []const u8, name: []const u8) ![]const u8 {
        try self.use(computer, name, "ReadValue", 0, null);
        return if (self.answer == .yes) self.value[0..self.value_length] else error.Refused;
    }

    fn subscribe(self: *Self, computer: []const u8, comptime channel: Channel) !void {
        try self.use(computer, if (channel == .battery) "battery/level" else "hid/" ++ @tagName(channel), "AcquireNotify", 0, null);
        if (self.answer == .yes) self.listen(channel);
    }

    /// The next report that came to a computer, or null.
    pub fn report(self: *Self, channel: Channel, buffer: *[16]u8) !?[]const u8 {
        const stream = self.sockets.get(channel).?;
        if (!dbus.supported or pollNow(stream, std.posix.POLL.IN) & std.posix.POLL.IN == 0) return null;
        var room = [_][]u8{buffer};
        // An end that is closed is an error on macOS, and nothing on Linux.
        const result = stream.readWithControl(test_io, &room, &.{}) catch return null;
        return if (result.data_len == 0) null else buffer[0..result.data_len];
    }

    fn expectReports(self: *Self, channel: Channel, expected: []const []const u8) !void {
        var buffer: [16]u8 = undefined;
        for (expected) |bytes| try std.testing.expectEqualSlices(u8, bytes, (try self.report(channel, &buffer)) orelse return error.NoReport);
        try std.testing.expectEqual(null, try self.report(channel, &buffer));
    }

    /// The first computer pairs, the user says yes, and it takes the keyboard.
    pub fn connectLaptop(self: *Self) !void {
        const computer = &self.computers[0];
        try self.become(computer, computer.is_paired, true);
        if (!computer.is_paired) {
            try self.callAgent("RequestConfirmation", laptop, 482913);
            self.app.answer(true);
            try self.pass(0);
            try self.become(computer, true, true);
        }
        _ = try self.read(laptop, "hid/map");
        inline for (.{ .keyboard, .mouse, .media }) |channel| try self.subscribe(laptop, channel);
        try self.pass(0);
    }

    fn hasStateFile(self: *const Self) bool {
        _ = std.Io.Dir.cwd().statFile(test_io, self.app.state_path.?, .{}) catch return false;
        return true;
    }

    /// Everything that a session or a wait changed is as it was.
    fn expectClean(self: *Self, before: Before) !void {
        // Longer than BlueZ may take for the last reports.
        for (0..4) |_| try self.pass(drain_ms / 2);
        try std.testing.expect(!self.app.isBusy() and self.app.bus.state == .closed);
        try std.testing.expect(!self.is_agent and !self.is_registered and !self.is_advertised and !self.hasStateFile());
        try std.testing.expectEqual(before, self.adapter);
        self.bus.hangUp();
    }
};

// Large, so not on the stack.
var fake: FakeBluez = undefined;

test "a new computer pairs after a yes, gets every report, and leaves nothing behind" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const before = fake.adapter;
    const app = &fake.app;
    app.pair(&.{});
    try std.testing.expectEqual(State.waiting, app.link);
    try fake.pass(0);
    try std.testing.expectEqualStrings("sample-device", app.name.get());
    try std.testing.expect(fake.is_agent and fake.is_registered and fake.is_advertised and fake.is_discoverable and fake.hasStateFile());
    try std.testing.expectEqualStrings("sample-device Keyboard", fake.shown_name.get());
    try std.testing.expectEqual(entries.len + battery_entries.len, fake.objects_seen);
    try std.testing.expectEqual(Before{ .pairable = true, .pairable_seconds = 180 }, fake.adapter);

    // Before the yes nothing is given, and the question has the code.
    const computer = &fake.computers[0];
    try fake.become(computer, false, true);
    try fake.callAgent("RequestConfirmation", laptop, 482913);
    try std.testing.expectEqual(.none, fake.answer);
    try std.testing.expectEqualStrings("Sample Laptop", app.question.?.name.get());
    try std.testing.expectEqual(482913, app.question.?.code.?);
    app.answer(true);
    try fake.pass(0);
    try std.testing.expectEqual(.yes, fake.answer);
    try fake.become(computer, true, true);

    // It reads the service, a long value in pieces.
    try std.testing.expectEqualSlices(u8, hid.bluetooth_report_map, try fake.read(laptop, "hid/map"));
    try fake.use(laptop, "hid/map", "ReadValue", 100, null);
    try std.testing.expectEqualSlices(u8, hid.bluetooth_report_map[100..], fake.value[0..fake.value_length]);
    try fake.use(laptop, "hid/map", "ReadValue", 400, null);
    try std.testing.expectEqualStrings("org.bluez.Error.InvalidOffset", fake.problem_buffer[0..fake.problem_length]);
    try std.testing.expectEqualSlices(u8, &.{ 0x11, 0x01, 0, 1 }, try fake.read(laptop, "hid/information"));
    try std.testing.expectEqualSlices(u8, &.{1}, try fake.read(laptop, "hid/mode"));
    try std.testing.expectEqualSlices(u8, &.{ 1, 1 }, try fake.read(laptop, "hid/keyboard/reference"));
    try std.testing.expectEqualSlices(u8, &.{ 1, 2 }, try fake.read(laptop, "hid/lights/reference"));
    try std.testing.expectEqualSlices(u8, &.{ 3, 1 }, try fake.read(laptop, "hid/media/reference"));
    try std.testing.expectEqualSlices(u8, &.{63}, try fake.read(laptop, "battery/level"));
    try fake.use(laptop, "hid/lights", "WriteValue", 0, 2);
    try std.testing.expectEqualSlices(u8, &.{2}, try fake.read(laptop, "hid/lights"));

    // The session starts when it has asked for the reports, and nobody else can come then.
    try fake.subscribe(laptop, .keyboard);
    try fake.subscribe(laptop, .mouse);
    try std.testing.expectEqual(State.waiting, app.link);
    try std.testing.expectError(error.NotConnected, app.send(.{ .keyboard = .{} }));
    try fake.subscribe(laptop, .media);
    try std.testing.expectEqual(State.connected, app.link);
    try std.testing.expectEqualStrings("Sample Laptop", app.peer().?.name);
    try std.testing.expect(app.peer().?.address.?.is(laptop_address));
    // BlueZ is busy at first: the agent that goes changes the same setting.
    try fake.pass(0);
    try std.testing.expect(fake.hasStateFile());
    try fake.pass(retry_ms);
    try std.testing.expect(!fake.is_agent and !fake.is_advertised and !fake.hasStateFile() and fake.is_registered);
    try std.testing.expectEqual(before, fake.adapter);

    // Each kind starts with nothing held down. A report has no ID here.
    try app.send(.{ .keyboard = .{ .modifiers = .{ .shift = true }, .keys = .{ 4, 0, 0, 0, 0, 0 } } });
    try std.testing.expectEqualSlices(u8, &.{ 2, 0, 4, 0, 0, 0, 0, 0 }, try fake.read(laptop, "hid/keyboard"));
    try app.send(.{ .keyboard = .{} });
    try app.send(.{ .mouse = .{ .buttons = .{ .left = true }, .x = -1, .wheel = 1 } });
    try app.send(.{ .consumer = .{ .usage = 0xcd } });
    try fake.expectReports(.keyboard, &.{ &@as([8]u8, @splat(0)), &.{ 2, 0, 4, 0, 0, 0, 0, 0 }, &@as([8]u8, @splat(0)) });
    try fake.expectReports(.mouse, &.{ &@as([5]u8, @splat(0)), &.{ 1, 0xff, 0, 1, 0 } });
    try fake.expectReports(.media, &.{ &.{ 0, 0 }, &.{ 0xcd, 0 } });

    // What was sent last still arrives, and the computer that came for this goes with it.
    try app.send(.{ .mouse = .{} });
    app.end();
    try std.testing.expectEqual(State.idle, app.link);
    try std.testing.expectError(error.NotConnected, app.send(.{ .keyboard = .{} }));
    try fake.pass(0);
    try fake.expectReports(.mouse, &.{&@as([5]u8, @splat(0))});
    try fake.expectClean(before);
    try std.testing.expectEqual(1, fake.disconnected);
    try std.testing.expectEqual(0, fake.removed);
}

test "a refused computer is forgotten, gets nothing and doesn't ask again" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    // A phone tells its name late. Until then BlueZ gives its address in place of it.
    fake.computers[1].name = "02-00-00-00-00-02";
    app.pair(&.{});
    try fake.pass(0);
    try fake.become(&fake.computers[1], false, true);
    try fake.callAgent("RequestAuthorization", phone, null);
    try std.testing.expectEqualStrings("a computer without a name", app.question.?.name.get());
    try std.testing.expectEqual(null, app.question.?.code);
    app.answer(false);
    try fake.pass(0);
    try std.testing.expectEqual(.no, fake.answer);
    try std.testing.expectEqual(1, fake.removed);
    try fake.become(&fake.computers[1], false, true);
    try fake.callAgent("RequestConfirmation", phone, 1);
    try std.testing.expectEqual(.no, fake.answer);
    try std.testing.expectError(error.Refused, fake.read(phone, "hid/map"));
    try std.testing.expect(app.question == null and app.link == .waiting);
    // Nothing that a keyboard has to answer.
    for ([_][]const u8{ "RequestPinCode", "RequestPasskey", "AuthorizeService" }) |member| {
        try fake.callAgent(member, laptop, null);
        try std.testing.expectEqual(.no, fake.answer);
    }

    // Nobody answers: that is a no. The wait stands still meanwhile, and then ends.
    try fake.become(&fake.computers[0], false, true);
    try fake.callAgent("RequestConfirmation", laptop, 7);
    try fake.pass(pairing_question_ms - 1);
    try std.testing.expect(app.question != null);
    try fake.pass(1);
    try std.testing.expect(app.question == null and fake.answer == .no and fake.removed == 2);
    try fake.pass(waiting_ms);
    try std.testing.expectEqual(State.unavailable, app.link);
    try std.testing.expectEqualStrings(reasons.nobody, app.problem);
    app.end();
    try fake.expectClean(.{ .pairable_seconds = 7 });
}

test "a computer that has paired for something else is asked about before it reads" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    fake.computers[0].is_there = true;
    fake.computers[0].is_paired = true;
    fake.computers[0].is_connected = true;
    app.pair(&.{});
    try fake.pass(0);
    // The call waits for the user, and so does the next.
    try fake.use(laptop, "hid/map", "ReadValue", 0, null);
    try std.testing.expectEqual(.none, fake.answer);
    try std.testing.expect(app.question.?.is_paired);
    try fake.use(laptop, "hid/information", "ReadValue", 0, null);
    // Another one can't come in between.
    try fake.use(phone, "hid/information", "ReadValue", 0, null);
    try std.testing.expectEqual(.no, fake.answer);
    fake.serial = app.held[1].caller.serial;
    app.answer(true);
    try fake.pass(0);
    try std.testing.expectEqual(4, fake.value_length);
    inline for (.{ .keyboard, .mouse, .media }) |channel| try fake.subscribe(laptop, channel);
    try std.testing.expectEqual(State.connected, app.link);
    app.end();
    for (0..4) |_| try fake.pass(drain_ms / 2);
    // It was here before, perhaps with music, and stays.
    try std.testing.expectEqual(0, fake.disconnected);
    fake.bus.hangUp();

    // A no leaves its pairing alone: it belongs to the other app.
    app.pair(&.{});
    try fake.pass(0);
    try fake.use(laptop, "hid/map", "ReadValue", 0, null);
    app.answer(false);
    try fake.pass(0);
    try std.testing.expectEqualStrings("org.bluez.Error.NotAuthorized", fake.problem_buffer[0..fake.problem_length]);
    try std.testing.expectEqual(0, fake.removed);
    app.end();
    try fake.expectClean(.{ .pairable_seconds = 7 });
}

test "the name as a keyboard fits the answer to a scan, in whole characters" {
    try std.testing.expectEqualStrings("Qubix Keyboard", keyboardName("Qubix").get());
    try std.testing.expectEqualStrings("my-cardputer-zero-on Keyboard", keyboardName("my-cardputer-zero-on-the-desk").get());
    try std.testing.expectEqualStrings("nineteen-letters-ab Keyboard", keyboardName("nineteen-letters-ab\u{e9}").get());
}

test "a phone goes on playing: while another one pairs, and when its own session ends" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    fake.computers[1].is_there = true;
    fake.computers[1].is_paired = true;
    app.pair(&.{});
    try fake.pass(0);
    // The phone, which has paired for Music, may play. Not so one that hasn't, nor for calls.
    for ([_]struct { []const u8, []const u8, FakeBluez.Answer }{
        .{ phone, "0000110d" ++ base_uuid, .yes },
        .{ phone, "0000111e" ++ base_uuid, .no },
        .{ laptop, "0000110d" ++ base_uuid, .no },
    }) |case| {
        var buffer: [256]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(case[0]);
        body.string(case[1]);
        fake.answer = .none;
        fake.serial = try fake.bus.call(.{ .path = agent_path, .interface = agent_interface, .member = "AuthorizeService", .signature = "os" }, &body);
        try fake.pass(0);
        try std.testing.expectEqual(case[2], fake.answer);
    }
    // The laptop takes the keyboard, and then it sends sound too.
    try fake.connectLaptop();
    var buffer: [512]u8 = undefined;
    var body: dbus.Writer = .{ .buffer = &buffer };
    FakeBluez.writeObject(&body, laptop ++ "/fd0", &.{.{ .name = transport_interface }});
    try fake.bus.signal(.{ .path = "/", .interface = objects, .member = "InterfacesAdded", .signature = "oa{sa{sv}}" }, &body);
    try fake.pass(0);
    app.end();
    for (0..4) |_| try fake.pass(drain_ms / 2);
    try std.testing.expectEqual(0, fake.disconnected);
}

test "only the chosen computer gets the reports, and a saved one never asks" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    for (&fake.computers) |*computer| {
        computer.is_there = true;
        computer.is_paired = true;
    }
    // A saved one that comes while the user pairs another is turned away without a question.
    app.pair(&.{.{ .address = phone_address }});
    try fake.pass(0);
    try fake.become(&fake.computers[1], true, true);
    try std.testing.expectError(error.Refused, fake.read(phone, "hid/map"));
    try std.testing.expect(app.question == null);
    // After it has come the advertisement starts anew, or nobody else could find this device.
    try std.testing.expect(fake.adverts == 2 and fake.is_advertised);
    app.end();
    try fake.expectClean(.{ .pairable_seconds = 7 });

    fake.computers[1].is_connected = false;
    app.reconnect(laptop_address);
    try fake.pass(0);
    // Nobody can pair now, and no list shows this device.
    try std.testing.expect(!fake.is_agent and !fake.is_discoverable and fake.is_advertised and !fake.hasStateFile());
    try fake.become(&fake.computers[1], true, true);
    try std.testing.expectEqual(4, fake.adverts);
    try std.testing.expectError(error.Refused, fake.read(phone, "hid/map"));
    try fake.subscribe(phone, .keyboard);
    // After this name BlueZ doesn't try the way that everybody hears.
    try std.testing.expectEqualStrings("org.bluez.Error.Failed", fake.problem_buffer[0..fake.problem_length]);
    try fake.connectLaptop();
    try std.testing.expectEqual(State.connected, app.link);
    try std.testing.expect(app.question == null);
    try std.testing.expectError(error.Refused, fake.read(phone, "hid/keyboard"));
    try fake.use(phone, "hid/mode", "WriteValue", 0, 0);
    try std.testing.expectEqual(.no, fake.answer);
    try std.testing.expectEqualSlices(u8, &.{1}, try fake.read(laptop, "hid/mode"));
    try fake.subscribe(phone, .mouse);
    try std.testing.expectEqual(.no, fake.answer);
    // Others on the bus aren't BlueZ.
    app.owner = .of(":1.9");
    try fake.use(laptop, "hid/map", "ReadValue", 0, null);
    try std.testing.expectEqual(.no, fake.answer);
}

test "a saved computer whose pairing was forgotten elsewhere is asked about again" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    app.pair(&.{.{ .address = phone_address }});
    try fake.pass(0);
    // It pairs without a code, so its first question comes when it reads.
    try fake.become(&fake.computers[1], true, true);
    try fake.use(phone, "hid/map", "ReadValue", 0, null);
    try std.testing.expect(app.question != null);
    app.answer(true);
    try fake.pass(0);
    try std.testing.expect(app.chosen.is(phone));
}

test "a phone on its connection for sound gets no question, and can still pair over Bluetooth LE" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    fake.computers[1].is_there = true;
    fake.computers[1].is_paired = true;
    app.pair(&.{});
    try fake.pass(0);
    try fake.become(&fake.computers[1], true, true);
    try std.testing.expect(app.classicName() == null);
    fake.is_classic = true;
    try std.testing.expectError(error.Refused, fake.read(phone, "hid/map"));
    try fake.subscribe(phone, .keyboard);
    try std.testing.expectEqual(.no, fake.answer);
    try std.testing.expect(app.question == null and !app.chosen.isSet() and app.link == .waiting);
    try std.testing.expectEqualStrings("Sample Phone", app.classicName().?);
    // Over Bluetooth LE the same phone is asked about as before.
    fake.is_classic = false;
    try fake.use(phone, "hid/map", "ReadValue", 0, null);
    try std.testing.expect(app.question != null and app.question.?.is_paired);
    app.answer(false);
    try fake.become(&fake.computers[1], true, false);
    try std.testing.expect(app.classicName() == null);
}

test "a computer that goes ends the session, and one that only pairs may come back" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    const computer = &fake.computers[0];
    app.pair(&.{});
    try fake.pass(0);
    try fake.become(computer, false, true);
    try fake.callAgent("RequestConfirmation", laptop, 1);
    app.answer(true);
    try fake.become(computer, true, true);
    try fake.subscribe(laptop, .keyboard);
    try fake.become(computer, true, false);
    try std.testing.expectEqual(State.waiting, app.link);
    try fake.connectLaptop();
    try std.testing.expectEqual(State.connected, app.link);
    try fake.become(computer, true, false);
    try std.testing.expectEqual(State.lost, app.link);
    try std.testing.expectError(error.NotConnected, app.send(.{ .keyboard = .{} }));
    app.end();
    try fake.expectClean(.{ .pairable_seconds = 7 });
    // It was used, so it stays paired.
    try std.testing.expectEqual(0, fake.removed);

    // The computer takes the keyboard out while it stays connected. Only Linux tells so at once.
    if (builtin.os.tag != .linux) return;
    app.reconnect(laptop_address);
    try fake.pass(0);
    try fake.connectLaptop();
    fake.unsubscribe(.mouse);
    try fake.pass(0);
    try std.testing.expectEqual(State.connected, app.link);
    try app.send(.{ .mouse = .{ .x = 1 } });
    fake.unsubscribe(.keyboard);
    try fake.pass(0);
    try std.testing.expectEqual(State.lost, app.link);
}

test "a pairing that is cancelled leaves no computer, and a code to type is shown" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    app.pair(&.{});
    try fake.pass(0);
    try fake.become(&fake.computers[0], false, true);
    try fake.callAgent("RequestConfirmation", laptop, 1);
    _ = try fake.bus.call(.{ .path = agent_path, .interface = agent_interface, .member = "Cancel" }, null);
    try fake.pass(0);
    try std.testing.expect(app.question == null and app.link == .waiting);
    try fake.callAgent("DisplayPasskey", laptop, 42);
    try std.testing.expectEqual(42, app.passkey.?);
    // Typing it is no yes: the question comes when the computer reads.
    try fake.become(&fake.computers[0], true, true);
    try std.testing.expect(app.passkey == null);
    try fake.use(laptop, "hid/map", "ReadValue", 0, null);
    try std.testing.expect(app.question != null);
    app.answer(true);
    try fake.pass(0);
    app.end();
    try fake.expectClean(.{ .pairable_seconds = 7 });
    try std.testing.expectEqual(1, fake.removed);
}

test "a phone that takes only the keys, and a computer that wants boot reports" {
    fake = .{ .has_information = false };
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    fake.computers[0].is_there = true;
    fake.computers[0].is_paired = true;
    app.reconnect(laptop_address);
    try fake.pass(0);
    try std.testing.expectEqual(entries.len + battery_entries.len + information_entries.len, fake.objects_seen);
    try fake.become(&fake.computers[0], true, true);
    // Everybody may read what the device is, as from BlueZ itself.
    try std.testing.expectEqual(7, (try fake.read(phone, "device/id")).len);
    try fake.subscribe(laptop, .keyboard);
    try fake.pass(settled_ms - 1);
    try std.testing.expectEqual(State.waiting, app.link);
    try fake.pass(1);
    try std.testing.expectEqual(State.connected, app.link);
    // Without a subscription a report goes nowhere, and that is no error.
    try app.send(.{ .mouse = .{ .x = 5 } });
    try app.send(.{ .consumer = .{ .usage = 0xcd } });

    try fake.subscribe(laptop, .boot_keyboard);
    try fake.subscribe(laptop, .boot_mouse);
    try fake.use(laptop, "hid/mode", "WriteValue", 0, 0);
    try app.send(.{ .keyboard = .{ .keys = .{ 5, 0, 0, 0, 0, 0 } } });
    try app.send(.{ .mouse = .{ .x = 5, .wheel = 1 } });
    try fake.expectReports(.boot_keyboard, &.{ &@as([8]u8, @splat(0)), &.{ 0, 0, 5, 0, 0, 0, 0, 0 } });
    try fake.expectReports(.boot_mouse, &.{ &.{ 0, 0, 0 }, &.{ 0, 5, 0 } });
    try fake.expectReports(.keyboard, &.{&@as([8]u8, @splat(0))});

    // The charge goes to a computer that asked for it.
    try fake.subscribe(laptop, .battery);
    try fake.bus.directory.dir.writeFile(test_io, .{ .sub_path = "supply/bq27220-0/capacity", .data = "62\n" });
    try fake.pass(battery_ms);
    try fake.expectReports(.battery, &.{ &.{63}, &.{62} });
}

test "Bluetooth that is off, blocked, missing or not allowed is said plainly" {
    const Case = struct { FakeBluez, []const u8 };
    for ([_]Case{
        .{ .{ .is_powered = false }, reasons.off },
        .{ .{ .is_powered = false, .is_blocked = true }, reasons.blocked },
        .{ .{ .has_adapter = false }, reasons.no_adapter },
        .{ .{ .has_adverts = false }, reasons.no_low_energy },
        .{ .{ .is_running = false }, reasons.no_service },
        .{ .{ .refuses = "RegisterApplication" }, reasons.failed },
        .{ .{ .refuses = "RegisterAdvertisement" }, reasons.failed },
    }) |case| {
        fake = case[0];
        try fake.begin();
        defer fake.end();
        fake.app.pair(&.{});
        try fake.pass(0);
        try std.testing.expectEqual(State.unavailable, fake.app.link);
        try std.testing.expectEqualStrings(case[1], fake.app.problem);
        fake.app.end();
        try std.testing.expectEqual(State.idle, fake.app.link);
        try fake.expectClean(.{ .pairable_seconds = 7 });
        // Looking says the same and changes nothing.
        fake.refuses = "";
        fake.app.look();
        try fake.pass(0);
        try std.testing.expect(!fake.app.isBusy());
        if (case[1].ptr != reasons.failed.ptr) try std.testing.expectEqualStrings(case[1], fake.app.problem);
    }
    // No bus at all, and a computer that BlueZ no longer knows.
    fake = .{};
    try fake.begin();
    defer fake.end();
    fake.app.environment = null;
    fake.app.pair(&.{});
    try std.testing.expectEqualStrings(reasons.no_service, fake.app.problem);
    try std.testing.expectEqual(State.unavailable, fake.app.link);
    fake.app.environment = &fake.bus.environment;
    for ([_]?Address{ laptop_address, null }) |address| {
        fake.app.reconnect(address);
        try fake.pass(0);
        try std.testing.expectEqualStrings(reasons.not_paired, fake.app.problem);
        fake.app.end();
        for (0..3) |_| try fake.pass(0);
        fake.bus.hangUp();
    }

    // Turned off, or BlueZ ends, during a session.
    fake.computers[0].is_there = true;
    fake.computers[0].is_paired = true;
    for ([_]bool{ true, false }) |is_off| {
        fake.app.reconnect(laptop_address);
        try fake.pass(0);
        try fake.connectLaptop();
        try std.testing.expectEqual(State.connected, fake.app.link);
        if (is_off) {
            try fake.say("/org/bluez/hci0", adapter_interface, &.{.{ .name = "Powered", .value = .{ .boolean = false } }});
        } else fake.bus.hangUp();
        try fake.pass(0);
        try std.testing.expectEqual(State.lost, fake.app.link);
        fake.app.end();
        for (0..4) |_| try fake.pass(drain_ms);
        fake.bus.hangUp();
    }
}

test "a crash is put right at the next start, and quitting waits only a moment" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    app.pair(&.{});
    try fake.pass(0);
    // As if the app had crashed: only the file knows.
    app.bus.close();
    fake.bus.hangUp();
    fake.is_agent = false;
    fake.is_registered = false;
    fake.is_advertised = false;
    const paths = .{ app.state_path, app.battery_path };
    app.* = .{ .io = test_io, .environment = &fake.bus.environment, .state_path = paths[0], .battery_path = paths[1] };
    app.recover();
    try std.testing.expect(app.isBusy());
    try fake.expectClean(.{ .pairable_seconds = 7 });
    app.recover();
    try std.testing.expect(!app.isBusy());

    // Nobody answers the goodbye: the file stays for the next start.
    app.pair(&.{});
    try fake.pass(0);
    app.end();
    app.finish();
    try std.testing.expect(!app.isBusy());
    while (try fake.bus.next()) |message| fake.handle(&message) catch {};
    try std.testing.expectEqual(Before{ .pairable_seconds = 7 }, fake.adapter);
    try std.testing.expect(fake.hasStateFile() and !fake.is_registered and !fake.is_advertised);
}

test "what BlueZ refuses to put back is tried again, and stays known until all of it is back" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    for ([_][]const u8{ "Pairable", "PairableTimeout" }) |name| {
        app.pair(&.{});
        for (0..3) |_| try fake.pass(retry_ms);
        fake.refused_name = name;
        fake.refusals = 1;
        app.end();
        try fake.pass(0);
        try std.testing.expect(app.before != null and fake.hasStateFile());
        try fake.expectClean(.{ .pairable_seconds = 7 });
        try std.testing.expectEqual(0, fake.refusals);
    }
    // It doesn't go on for ever, and the file stays for the next start.
    app.pair(&.{});
    for (0..3) |_| try fake.pass(retry_ms);
    fake.refusals = 100;
    app.end();
    for (0..10) |_| try fake.pass(retry_ms);
    try std.testing.expect(!app.isBusy() and fake.hasStateFile());
    try std.testing.expectEqual(100 - max_restores, fake.refusals);
    fake.bus.hangUp();
    fake.refusals = 0;
    app.recover();
    try fake.expectClean(.{ .pairable_seconds = 7 });
    // Without the time limit nobody can pair.
    fake.refusals = 1;
    app.pair(&.{});
    try fake.pass(0);
    try std.testing.expectEqual(.unavailable, app.link);
    app.end();
    try fake.expectClean(.{ .pairable_seconds = 7 });
}

test "a saved computer is forgotten in BlueZ too" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const app = &fake.app;
    fake.computers[0].is_there = true;
    fake.computers[0].is_paired = true;
    // The second time BlueZ doesn't know it, and that is as good.
    for ([_]usize{ 1, 1 }) |removed| {
        app.forget(laptop_address);
        try std.testing.expectEqual(.busy, app.forgetting);
        try fake.expectClean(.{ .pairable_seconds = 7 });
        try std.testing.expectEqual(.done, app.forgetting);
        try std.testing.expectEqual(removed, fake.removed);
    }
    // It can't be done while Bluetooth is off.
    fake.is_powered = false;
    app.forget(laptop_address);
    try fake.expectClean(.{ .pairable_seconds = 7 });
    try std.testing.expectEqual(.failed, app.forgetting);
    try std.testing.expectEqualStrings(reasons.off, app.problem);
}

test "a pipe in the place of the settings holds nothing up, and is the safe side" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [128]u8 = undefined;
    fake.app = .{ .io = test_io, .environment = undefined, .state_path = try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/bluetooth", .{directory.sub_path}) };
    var pipes: kit.paths.TestPipes = try .make(test_io, &.{fake.app.state_path.?});
    const is_there = fake.app.readState();
    fake.app.writeState(.{ .pairable = true });
    try pipes.expectNoWait();
    try std.testing.expect(is_there);
    try std.testing.expectEqual(Before{}, fake.app.before.?);
    fake.app.before = null;
    try std.testing.expect(fake.app.readState());
    try std.testing.expectEqual(Before{ .pairable = true }, fake.app.before.?);
}

test "settings that make no sense are the safe side" {
    try std.testing.expectEqual(Before{ .pairable = true, .pairable_seconds = 9 }, Before.parse("1 9\n").?);
    try std.testing.expect(Before.parse("1 9 02:00:00:00:00:01\n").?.adapter.?.is(laptop_address));
    for ([_][]const u8{ "", "1", "2 0", "1 0 5", "x" }) |text| try std.testing.expectEqual(null, Before.parse(text));
}
