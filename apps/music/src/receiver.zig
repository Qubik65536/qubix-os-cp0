//! Music from another device over Bluetooth. BlueZ does the radio's work and WirePlumber plays the
//! sound. This asks BlueZ for what they know, over D-Bus: whether Bluetooth is on, which device sends,
//! the title of its song, and the keys that it understands.
//!
//! Others can see and pair this device for three minutes after the user asks for it, and only then.
//! What was set before is written to a file first, and put back on success, on stop, at the end of
//! the time and when the app ends. After a crash the next start does it. BlueZ also gets the time
//! limit, so it stops by itself when the app is gone.
//!
//! This is also BlueZ's agent: it is asked before a device pairs, and which services a device may
//! use. A new device needs the user's yes, and all of them get audio and nothing else. A device
//! isn't marked as trusted, as that would open every service to it without asking.
//!
//! Without a bus, as in the emulator, sample_device.zig stands in for the other device.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const Text = @import("tags.zig").Text;

const dbus = kit.dbus;

/// How long others can see this device.
pub const visible_ms = 180_000;
/// BlueZ gives up a question after a minute.
const question_ms = 55_000;
const call_ms = 5000;
/// Setting the discoverable state talks to the radio.
const change_ms = 10_000;
/// How long to wait before the bus or BlueZ is tried again.
const retry_ms = 5000;
/// How often the settings of before are put back again when BlueZ has refused one, and how long to wait until then.
const max_restores = 4;
const restore_ms = 50;
/// How long the end of the app may take.
const farewell_ms = 400;
/// How long sound comes against the word of the player until it counts as sound from another app:
/// when it began after that word, and when it may be the end of a song that was just paused.
const sure_ms = 2000;
const linger_ms = 30_000;
const max_devices = 32;
const max_refused = 8;

const agent_path = "/qubix/music/agent";
const adapter_interface = "org.bluez.Adapter1";
const agent_interface = "org.bluez.Agent1";
const device_interface = "org.bluez.Device1";
const manager_interface = "org.bluez.AgentManager1";
const player_interface = "org.bluez.MediaPlayer1";
const transport_interface = "org.bluez.MediaTransport1";
const properties = "org.freedesktop.DBus.Properties";
const objects = "org.freedesktop.DBus.ObjectManager";
const rejected = "org.bluez.Error.Rejected";

/// Audio from the other device, and the remote control that goes with it.
const audio_services = [_][]const u8{ "0000110a", "0000110b", "0000110c", "0000110d", "0000110e", "0000110f" };
const sink_service = "0000110b";
const source_service = "0000110a";
/// The end of every number of a service that Bluetooth itself has named.
const base_service = "-0000-1000-8000-00805f9b34fb";

/// The name of an object on the bus, such as /org/bluez/hci0.
pub const Path = struct {
    buffer: [128]u8 = undefined,
    length: u8 = 0,

    pub fn of(text: []const u8) Path {
        var path: Path = .{};
        // A longer one is none of BlueZ's.
        if (text.len > path.buffer.len) return path;
        @memcpy(path.buffer[0..text.len], text);
        path.length = @intCast(text.len);
        return path;
    }

    pub fn slice(self: *const Path) []const u8 {
        return self.buffer[0..self.length];
    }

    pub fn is(self: *const Path, text: []const u8) bool {
        return self.length > 0 and std.mem.eql(u8, self.slice(), text);
    }

    /// Whether another object belongs to this one: /a/b/c to /a/b.
    fn holds(self: *const Path, text: []const u8) bool {
        return self.length > 0 and text.len > self.length and std.mem.startsWith(u8, text, self.slice()) and text[self.length] == '/';
    }
};

pub const Status = enum { stopped, playing, paused };

pub const Device = struct {
    path: Path = .{},
    name: Text = .{},
    is_paired: bool = false,
    is_connected: bool = false,
    /// Goes up with each connection, to tell which device came last.
    order: u32 = 0,
    /// The connection for the sound, and whether sound comes through it.
    transport: Path = .{},
    is_streaming: bool = false,
    /// The player on the other device, which some don't tell about.
    player: Path = .{},
    status: Status = .stopped,
    /// The app that plays over there, such as "Podcasts".
    app: Text = .{},
    /// How long sound has come although the player says that nothing plays, and whether the sound
    /// began after it said so.
    unnamed_ms: u32 = 0,
    began_later: bool = false,
    title: Text = .{},
    artist: Text = .{},
    length_ms: u64 = 0,
    position_ms: u64 = 0,
    /// The name of its cover. A phone tells it only to those that can ask for the picture: see
    /// phone_cover.zig.
    cover: Text = .{},

    /// Whether it plays, as far as is known.
    pub fn isPlaying(self: *const Device) bool {
        return if (self.player.length > 0) self.status == .playing or self.isUnnamed() else self.is_streaming;
    }

    /// Whether the sound is from something that the player doesn't tell about. A phone goes on
    /// telling about the song that was paused when another app plays, which gives no names.
    pub fn isUnnamed(self: *const Device) bool {
        return self.unnamed_ms >= @as(u32, if (self.began_later) sure_ms else linger_ms);
    }

    /// Lets the time pass for a song, or for sound without a name.
    fn pass(self: *Device, elapsed_ms: u32) void {
        if (self.player.length > 0 and self.is_streaming and self.status != .playing) self.unnamed_ms +|= elapsed_ms else self.unnamed_ms = 0;
        if (self.player.length == 0 or self.status != .playing) return;
        self.position_ms += elapsed_ms;
        if (self.length_ms > 0) self.position_ms = @min(self.position_ms, self.length_ms);
    }

    fn endPlayer(self: *Device) void {
        self.player = .{};
        self.status = .stopped;
        self.app = .{};
        self.unnamed_ms = 0;
        self.title = .{};
        self.artist = .{};
        self.cover = .{};
        self.length_ms = 0;
        self.position_ms = 0;
    }
};

/// A device that wants to pair.
pub const Question = struct {
    path: Path,
    name: Text,
    /// The code that both screens must show. Null when the other device can't show one.
    code: ?u32,
    left_ms: u32 = question_ms,
    caller: dbus.Caller,

    /// The code as people read it: "482 913".
    pub fn codeText(self: *const Question, buffer: *[7]u8) ?[]const u8 {
        const code = self.code orelse return null;
        return std.fmt.bufPrint(buffer, "{d:0>3} {d:0>3}", .{ code / 1000 % 1000, code % 1000 }) catch unreachable;
    }
};

pub const State = enum {
    /// BlueZ hasn't answered yet.
    asking,
    /// No bus, or no BlueZ on it.
    no_service,
    no_access,
    no_adapter,
    /// Turned off by hand, or by a switch.
    off,
    blocked,
    /// On, but nothing here would play the sound.
    no_audio,
    ready,
};

pub const Command = enum {
    play,
    pause,
    next,
    previous,

    fn member(self: Command) []const u8 {
        return switch (self) {
            .play => "Play",
            .pause => "Pause",
            .next => "Next",
            .previous => "Previous",
        };
    }
};

/// What the adapter was set to before it was made visible.
const Before = struct {
    discoverable: bool = false,
    pairable: bool = false,
    discoverable_seconds: u32 = 180,
    pairable_seconds: u32 = 0,
    /// The address of the adapter, unless it isn't known. Another one that is plugged in has settings of its own.
    adapter: ?[17]u8 = null,

    fn isOf(self: *const Before, adapter: ?[17]u8) bool {
        return std.mem.eql(u8, &(self.adapter orelse return true), &(adapter orelse return true));
    }

    fn parse(text: []const u8) ?Before {
        var words = std.mem.tokenizeAny(u8, text, " \n");
        var numbers: [4]u32 = undefined;
        for (&numbers) |*number| number.* = std.fmt.parseInt(u32, words.next() orelse return null, 10) catch return null;
        var before: Before = .{ .discoverable = numbers[0] == 1, .pairable = numbers[1] == 1, .discoverable_seconds = numbers[2], .pairable_seconds = numbers[3] };
        // An older version wrote no address.
        if (words.next()) |word| before.adapter = if (word.len == 17) word[0..17].* else return null;
        if (numbers[0] > 1 or numbers[1] > 1 or words.next() != null) return null;
        return before;
    }
};

/// Several settings of the adapter that count only together.
const Changes = struct {
    asked: [4]u32 = @splat(0),
    left: usize = 0,
    has_failed: bool = false,

    fn of(asked: [4]u32) Changes {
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
            if (message.type == .failure) {
                std.log.info("bluetooth: {s}", .{message.problem});
                self.has_failed = true;
            }
            return true;
        };
        return false;
    }
};

fn isAudio(service: []const u8) bool {
    if (service.len != 8 + base_service.len or !std.ascii.eqlIgnoreCase(service[8..], base_service)) return false;
    for (audio_services) |each| if (std.ascii.eqlIgnoreCase(service[0..8], each)) return true;
    return false;
}

// Large, and an app has one connection.
var the_bus: dbus.Bus = .{};

pub const Receiver = struct {
    io: std.Io,
    /// The other device is an invented one. See sample_device.zig.
    is_sample: bool = false,
    environment: ?*const std.process.Environ.Map = null,
    /// Where the settings of before are kept while others can see this device.
    state_path: ?[]const u8 = null,
    bus: *dbus.Bus = &the_bus,
    state: State = .asking,
    /// The name that others see.
    name: Text = .{},
    devices: [max_devices]Device = undefined,
    device_count: usize = 0,
    connections: u32 = 0,
    /// How long others can still see this device, or null when they can't.
    visible_left_ms: ?u32 = null,
    question: ?Question = null,
    /// Why making it visible failed, for the screen.
    problem: ?[]const u8 = null,

    /// BlueZ's own name on the bus. Only what comes from it counts, and calls to it can't start it
    /// when it isn't running.
    owner: Path = .{},
    adapter: Path = .{},
    now: Before = .{},
    is_powered: bool = false,
    is_blocked: bool = false,
    has_sink: bool = false,
    /// The settings of before, until all of them are back.
    before: ?Before = null,
    /// How often they have been put back in vain, and when to try again.
    restores: u32 = 0,
    restore_left_ms: ?u32 = null,
    /// The device that the user has allowed, until it has paired.
    allowed: Path = .{},
    /// Those that the user has refused since others can see this device: they don't ask again.
    refused: [max_refused]Path = @splat(.{}),
    refused_count: usize = 0,

    asked_owner: u32 = 0,
    asked_objects: u32 = 0,
    change: Changes = .{},
    restoring: Changes = .{},
    retry_left_ms: u32 = 0,
    /// How long the invented device has been connecting.
    sample_ms: u32 = 0,

    // What follows builds calls and reads properties. Public parts are at the end.

    fn call(self: *Receiver, path: []const u8, interface: []const u8, member: []const u8, signature: []const u8, body: ?*const dbus.Writer, limit_ms: u32) u32 {
        if (self.owner.length == 0) return 0;
        return self.bus.call(.{ .destination = self.owner.slice(), .path = path, .interface = interface, .member = member, .signature = signature }, body, limit_ms);
    }

    fn callWithPath(self: *Receiver, path: []const u8, interface: []const u8, member: []const u8, object: []const u8) u32 {
        var buffer: [256]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(object);
        return self.call(path, interface, member, "o", &body, call_ms);
    }

    /// Sets a property of the adapter: a switch or a number of seconds.
    fn set(self: *Receiver, property: []const u8, value: union(enum) { on: bool, seconds: u32 }) u32 {
        var buffer: [256]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(adapter_interface);
        body.string(property);
        switch (value) {
            .on => |on| body.variantBoolean(on),
            .seconds => |seconds| body.variantNumber(seconds),
        }
        return self.call(self.adapter.slice(), properties, "Set", "ssv", &body, change_ms);
    }

    fn register(self: *Receiver) void {
        var buffer: [128]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(agent_path);
        body.string("DisplayYesNo");
        _ = self.call("/org/bluez", manager_interface, "RegisterAgent", "os", &body, call_ms);
    }

    fn unregister(self: *Receiver) void {
        _ = self.callWithPath("/org/bluez", manager_interface, "UnregisterAgent", agent_path);
    }

    fn deleteState(self: *Receiver) void {
        const path = self.state_path orelse return;
        std.Io.Dir.cwd().deleteFile(self.io, path) catch {};
    }

    fn writeState(self: *Receiver, before: Before) void {
        const path = self.state_path orelse return;
        var buffer: [64]u8 = undefined;
        const adapter: []const u8 = if (before.adapter) |*address| address else "";
        const text = std.fmt.bufPrint(&buffer, "{d} {d} {d} {d} {s}\n", .{ @intFromBool(before.discoverable), @intFromBool(before.pairable), before.discoverable_seconds, before.pairable_seconds, adapter }) catch unreachable;
        kit.paths.replaceFile(self.io, path, text) catch |err| std.log.info("can't write {s}: {t}", .{ path, err });
    }

    /// Reads what a crash has left behind.
    fn readState(self: *Receiver) void {
        const path = self.state_path orelse return;
        var buffer: [64]u8 = undefined;
        const text = kit.paths.readFile(self.io, .cwd(), path, &buffer) catch |err| if (err == error.FileNotFound) return else "";
        // A file that makes no sense, or can't be read, is the safe side: nobody finds this device, and nobody can pair.
        self.before = Before.parse(text) orelse .{};
    }

    /// Puts the adapter back to what it was, once it can be reached.
    fn restore(self: *Receiver) void {
        const before = self.before orelse return;
        if (self.restoring.left != 0 or self.adapter.length == 0 or !before.isOf(self.now.adapter)) return;
        self.restore_left_ms = null;
        self.restoring = .of(.{
            self.set("Discoverable", .{ .on = before.discoverable }),
            self.set("DiscoverableTimeout", .{ .seconds = before.discoverable_seconds }),
            self.set("PairableTimeout", .{ .seconds = before.pairable_seconds }),
            self.set("Pairable", .{ .on = before.pairable }),
        });
    }

    /// BlueZ has answered about each setting. As long as one isn't back, what it was stays known, also for the next start.
    fn finishRestore(self: *Receiver) void {
        if (self.restoring.has_failed) {
            self.restores += 1;
            if (self.restores < max_restores) self.restore_left_ms = restore_ms;
            return;
        }
        self.restores = 0;
        self.before = null;
        self.deleteState();
    }

    fn forgetAll(self: *Receiver) void {
        self.owner = .{};
        self.adapter = .{};
        self.device_count = 0;
        self.question = null;
        self.visible_left_ms = null;
        self.allowed = .{};
        self.asked_objects = 0;
        self.change = .{};
        self.restoring = .{};
        self.restores = 0;
        self.restore_left_ms = null;
        self.now = .{};
        self.is_powered = false;
        self.is_blocked = false;
        self.has_sink = false;
    }

    fn fail(self: *Receiver, state: State) void {
        self.forgetAll();
        self.state = state;
        self.retry_left_ms = retry_ms;
    }

    fn connect(self: *Receiver) void {
        self.bus.open(self.io, self.environment.?);
        if (self.bus.state == .closed) return self.fail(.no_service);
        self.bus.match("type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='org.bluez'");
        self.bus.match("type='signal',sender='org.bluez',interface='" ++ properties ++ "',member='PropertiesChanged'");
        self.bus.match("type='signal',sender='org.bluez',interface='" ++ objects ++ "'");
        self.askOwner();
    }

    fn askOwner(self: *Receiver) void {
        var buffer: [64]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string("org.bluez");
        self.asked_owner = self.bus.call(.{ .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "GetNameOwner", .signature = "s" }, &body, call_ms);
    }

    fn takeOwner(self: *Receiver, name: []const u8) void {
        self.forgetAll();
        self.owner = .of(name);
        self.state = .asking;
        self.register();
        self.asked_objects = self.call("/", objects, "GetManagedObjects", "", null, call_ms);
    }

    fn find(self: *Receiver, path: []const u8) ?*Device {
        for (self.devices[0..self.device_count]) |*device| if (device.path.is(path)) return device;
        return null;
    }

    /// The device that a transport or a player belongs to.
    fn holderOf(self: *Receiver, path: []const u8) ?*Device {
        for (self.devices[0..self.device_count]) |*device| if (device.path.holds(path)) return device;
        return null;
    }

    fn findOrAdd(self: *Receiver, path: []const u8) ?*Device {
        if (self.find(path)) |device| return device;
        if (path.len > @typeInfo(@FieldType(Path, "buffer")).array.len) return null;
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

    fn remove(self: *Receiver, path: []const u8) void {
        const device = self.find(path) orelse return;
        self.device_count -= 1;
        device.* = self.devices[self.device_count];
    }

    /// Whether a list of services has one.
    fn hasService(value: dbus.Variant, service: []const u8) bool {
        if (!std.mem.eql(u8, value.kind, "as")) return false;
        var reader = value.value;
        var names = reader.array(4) catch return false;
        while (names.more()) if (std.ascii.startsWithIgnoreCase(names.string() catch return false, service)) return true;
        return false;
    }

    fn adapterChanged(self: *Receiver, name: []const u8, value: dbus.Variant) void {
        if (std.mem.eql(u8, name, "Powered")) self.is_powered = value.boolean() orelse return;
        if (std.mem.eql(u8, name, "PowerState")) self.is_blocked = std.mem.eql(u8, value.string() orelse return, "off-blocked");
        if (std.mem.eql(u8, name, "Discoverable")) {
            self.now.discoverable = value.boolean() orelse return;
        }
        if (std.mem.eql(u8, name, "Pairable")) self.now.pairable = value.boolean() orelse return;
        if (std.mem.eql(u8, name, "DiscoverableTimeout")) self.now.discoverable_seconds = @truncate(value.number() orelse return);
        if (std.mem.eql(u8, name, "PairableTimeout")) self.now.pairable_seconds = @truncate(value.number() orelse return);
        if (std.mem.eql(u8, name, "Address")) {
            const address = value.string() orelse return;
            if (address.len == 17) self.now.adapter = address[0..17].*;
        }
        if (std.mem.eql(u8, name, "Alias")) self.name.set(value.string() orelse return);
        if (std.mem.eql(u8, name, "UUIDs")) self.has_sink = hasService(value, sink_service);
    }

    fn deviceChanged(self: *Receiver, device: *Device, name: []const u8, value: dbus.Variant) void {
        if (std.mem.eql(u8, name, "Alias")) device.name.set(value.string() orelse return);
        if (std.mem.eql(u8, name, "Paired")) {
            device.is_paired = value.boolean() orelse return;
            // The device that the user allowed is in: nobody else has to see this one.
            if (device.is_paired and self.allowed.is(device.path.slice())) self.endVisible();
        }
        if (std.mem.eql(u8, name, "Connected")) {
            const is_connected = value.boolean() orelse return;
            if (is_connected and !device.is_connected) {
                self.connections += 1;
                device.order = self.connections;
            }
            device.is_connected = is_connected;
            if (!is_connected) {
                device.transport = .{};
                device.is_streaming = false;
                device.endPlayer();
            }
        }
    }

    fn transportChanged(self: *Receiver, device: *Device, path: []const u8, name: []const u8, value: dbus.Variant) void {
        if (std.mem.eql(u8, name, "UUID")) {
            // Headphones that are connected to this device have one too, the other way round.
            if (std.ascii.startsWithIgnoreCase(value.string() orelse return, source_service)) return;
            device.transport = .of(path);
            if (!device.is_connected) {
                self.connections += 1;
                device.order = self.connections;
                device.is_connected = true;
            }
            self.endVisible();
        }
        if (std.mem.eql(u8, name, "State") and device.transport.is(path)) {
            device.is_streaming = std.mem.eql(u8, value.string() orelse return, "active");
            device.began_later = true;
        }
    }

    fn playerChanged(device: *Device, path: []const u8, name: []const u8, value: dbus.Variant) void {
        if (!device.player.is(path)) {
            device.endPlayer();
            device.player = .of(path);
        }
        if (std.mem.eql(u8, name, "Name")) device.app.set(value.string() orelse return);
        if (std.mem.eql(u8, name, "Status")) {
            const status = value.string() orelse return;
            device.began_later = false;
            device.unnamed_ms = 0;
            device.status = if (std.mem.eql(u8, status, "playing")) .playing else if (std.mem.eql(u8, status, "paused")) .paused else .stopped;
        }
        // Devices that don't know the place send the largest number.
        if (std.mem.eql(u8, name, "Position")) {
            const position = value.number() orelse return;
            device.position_ms = if (position >= std.math.maxInt(u32)) 0 else position;
        }
        if (std.mem.eql(u8, name, "Track")) {
            var track = value.dictionary() orelse return;
            device.title = .{};
            device.artist = .{};
            device.cover = .{};
            device.length_ms = 0;
            while (dbus.nextEntry(&track) catch null) |entry| {
                if (std.mem.eql(u8, entry.name, "Title")) device.title.set(entry.value.string() orelse continue);
                if (std.mem.eql(u8, entry.name, "Artist")) device.artist.set(entry.value.string() orelse continue);
                if (std.mem.eql(u8, entry.name, "ImgHandle")) device.cover.set(entry.value.string() orelse continue);
                if (std.mem.eql(u8, entry.name, "Duration")) {
                    const length = entry.value.number() orelse continue;
                    device.length_ms = if (length >= std.math.maxInt(u32)) 0 else length;
                }
            }
        }
    }

    /// Takes the properties of one interface of an object: a{sv}.
    fn apply(self: *Receiver, path: []const u8, interface: []const u8, entries: *dbus.Reader) dbus.Error!void {
        const is_adapter = std.mem.eql(u8, interface, adapter_interface);
        // The first adapter is the one of this device. Others are plugged in.
        if (is_adapter and self.adapter.length == 0) self.adapter = .of(path);
        // A transport says its service first, whatever the order in the message.
        const is_transport = std.mem.eql(u8, interface, transport_interface);
        if (is_transport) {
            var again = entries.*;
            while (try dbus.nextEntry(&again)) |entry| {
                if (std.mem.eql(u8, entry.name, "UUID")) if (self.holderOf(path)) |device| self.transportChanged(device, path, entry.name, entry.value);
            }
        }
        while (try dbus.nextEntry(entries)) |entry| {
            if (is_adapter) {
                if (self.adapter.is(path)) self.adapterChanged(entry.name, entry.value);
            } else if (std.mem.eql(u8, interface, device_interface)) {
                if (self.findOrAdd(path)) |device| self.deviceChanged(device, entry.name, entry.value);
            } else if (is_transport) {
                if (self.holderOf(path)) |device| if (!std.mem.eql(u8, entry.name, "UUID")) self.transportChanged(device, path, entry.name, entry.value);
            } else if (std.mem.eql(u8, interface, player_interface)) {
                if (self.holderOf(path)) |device| playerChanged(device, path, entry.name, entry.value);
            }
        }
    }

    /// Takes all interfaces of an object: a{sa{sv}}.
    fn applyObject(self: *Receiver, path: []const u8, reader: *dbus.Reader) dbus.Error!void {
        var interfaces = try reader.array(8);
        while (interfaces.more()) {
            try interfaces.alignTo(8);
            const interface = try interfaces.string();
            var entries = try interfaces.array(8);
            try self.apply(path, interface, &entries);
        }
    }

    fn applyObjects(self: *Receiver, message: *const dbus.Message) dbus.Error!void {
        var body = try message.body("a{oa{sa{sv}}}");
        // A device comes before what belongs to it only by chance, so they are read twice.
        var again = body;
        for ([_]*dbus.Reader{ &body, &again }) |reader| {
            var entries = try reader.array(8);
            while (entries.more()) {
                try entries.alignTo(8);
                const path = try entries.string();
                try self.applyObject(path, &entries);
            }
        }
        // Which came first isn't known, and most often a pause ends the sound soon.
        for (self.devices[0..self.device_count]) |*device| device.began_later = true;
    }

    fn removed(self: *Receiver, message: *const dbus.Message) dbus.Error!void {
        var body = try message.body("oas");
        const path = try body.string();
        var interfaces = try body.array(4);
        while (interfaces.more()) {
            const interface = try interfaces.string();
            if (std.mem.eql(u8, interface, adapter_interface) and self.adapter.is(path)) {
                self.adapter = .{};
                self.now = .{};
                self.is_powered = false;
                self.visible_left_ms = null;
                // Another one may be there.
                self.asked_objects = self.call("/", objects, "GetManagedObjects", "", null, call_ms);
            } else if (std.mem.eql(u8, interface, device_interface)) {
                self.remove(path);
            } else if (self.holderOf(path)) |device| {
                if (device.transport.is(path)) {
                    device.transport = .{};
                    device.is_streaming = false;
                }
                if (device.player.is(path)) device.endPlayer();
            }
        }
    }

    fn signal(self: *Receiver, message: *const dbus.Message) dbus.Error!void {
        if (message.is("org.freedesktop.DBus", "NameOwnerChanged")) {
            var body = try message.body("sss");
            if (!std.mem.eql(u8, try body.string(), "org.bluez")) return;
            _ = try body.string();
            const owner = try body.string();
            return if (owner.len > 0) self.takeOwner(owner) else self.fail(.no_service);
        }
        if (!self.owner.is(message.sender)) return;
        if (message.is(properties, "PropertiesChanged")) {
            var body = try message.body("sa{sv}as");
            const interface = try body.string();
            var entries = try body.array(8);
            // A phone may have several players. The last that came is the one it uses.
            if (std.mem.eql(u8, interface, player_interface)) if (self.holderOf(message.path)) |device| {
                if (device.player.length > 0 and !device.player.is(message.path)) return;
            };
            return self.apply(message.path, interface, &entries);
        }
        if (message.is(objects, "InterfacesAdded")) {
            var body = try message.body("oa{sa{sv}}");
            const path = try body.string();
            return self.applyObject(path, &body);
        }
        if (message.is(objects, "InterfacesRemoved")) return self.removed(message);
    }

    fn isRefused(self: *const Receiver, path: []const u8) bool {
        for (self.refused[0..self.refused_count]) |*each| if (each.is(path)) return true;
        return false;
    }

    fn reject(self: *Receiver, caller: *const dbus.Caller) void {
        self.bus.fail(caller, rejected, "refused");
    }

    /// A device wants to pair. The user is asked, but only while others may see this device.
    fn ask(self: *Receiver, caller: dbus.Caller, path: []const u8, code: ?u32) void {
        if (self.visible_left_ms == null or self.question != null or self.isRefused(path)) return self.reject(&caller);
        var question: Question = .{ .path = .of(path), .name = .{}, .code = code, .caller = caller };
        if (question.path.length == 0) return self.reject(&caller);
        if (self.find(path)) |device| question.name = device.name;
        if (question.name.isEmpty()) question.name.set("Unnamed Device");
        self.question = question;
    }

    /// Whether a device may use a service: audio, and only one that has paired.
    fn mayUse(self: *Receiver, path: []const u8, service: []const u8) bool {
        if (!isAudio(service) or self.isRefused(path)) return false;
        if (self.allowed.is(path)) return true;
        return if (self.find(path)) |device| device.is_paired else false;
    }

    /// BlueZ calls the agent.
    fn called(self: *Receiver, message: *const dbus.Message) dbus.Error!void {
        const caller = message.caller();
        // Others on the bus have no business here.
        if (!self.owner.is(message.sender) or !std.mem.eql(u8, message.path, agent_path) or !std.mem.eql(u8, message.interface, agent_interface))
            return self.bus.fail(&caller, "org.freedesktop.DBus.Error.UnknownMethod", "no such method");
        if (std.mem.eql(u8, message.member, "Release")) return self.bus.reply(&caller, "", null);
        if (std.mem.eql(u8, message.member, "Cancel")) {
            // The other device has given up, or took too long.
            self.question = null;
            return self.bus.reply(&caller, "", null);
        }
        if (std.mem.eql(u8, message.member, "RequestConfirmation")) {
            var body = message.body("ou") catch return self.reject(&caller);
            const path = try body.string();
            return self.ask(caller, path, try body.int(u32));
        }
        if (std.mem.eql(u8, message.member, "RequestAuthorization")) {
            var body = message.body("o") catch return self.reject(&caller);
            return self.ask(caller, try body.string(), null);
        }
        if (std.mem.eql(u8, message.member, "AuthorizeService")) {
            var body = message.body("os") catch return self.reject(&caller);
            const path = try body.string();
            if (self.mayUse(path, try body.string())) return self.bus.reply(&caller, "", null);
        }
        // A code to type or a PIN: nothing that plays music asks for that.
        self.reject(&caller);
    }

    fn answered(self: *Receiver, message: *const dbus.Message) dbus.Error!void {
        const is_failure = message.type == .failure;
        if (message.answers(self.asked_owner)) {
            if (is_failure) return self.fail(.no_service);
            var body = try message.body("s");
            return self.takeOwner(try body.string());
        }
        if (message.answers(self.asked_objects)) {
            self.asked_objects = 0;
            if (is_failure) return self.fail(if (message.isFailure("org.freedesktop.DBus.Error.AccessDenied")) .no_access else .no_service);
            try self.applyObjects(message);
            self.updateState();
            // What a crash has left behind.
            if (self.visible_left_ms == null) self.restore();
            return;
        }
        if (self.change.take(message)) {
            if (!is_failure) return;
            self.change = .{};
            self.problem = "Bluetooth didn't allow it.";
            return self.endVisible();
        }
        if (self.restoring.take(message) and self.restoring.left == 0) self.finishRestore();
    }

    fn updateState(self: *Receiver) void {
        if (self.owner.length == 0 or self.asked_objects != 0) return;
        self.state = if (self.adapter.length == 0)
            .no_adapter
        else if (self.is_blocked)
            .blocked
        else if (!self.is_powered)
            .off
        else if (!self.has_sink)
            .no_audio
        else
            .ready;
        if (self.state != .ready and self.visible_left_ms != null) self.endVisible();
    }

    /// Others no longer see this device, and nobody can pair.
    fn endVisible(self: *Receiver) void {
        self.allowed = .{};
        if (self.visible_left_ms == null) return;
        self.visible_left_ms = null;
        if (self.question != null) self.answer(false);
        if (self.is_sample) return;
        self.restore();
        // Registered again it no longer comes before other agents.
        self.unregister();
        self.register();
    }

    /// Starts to listen. The environment has the address of the bus, and stays.
    pub fn start(self: *Receiver, environment: *const std.process.Environ.Map) void {
        self.environment = environment;
        if (self.is_sample) return;
        self.readState();
        self.connect();
    }

    /// The device that plays here: the one that sends sound, or else the one that came last.
    pub fn current(self: *Receiver) ?*Device {
        var best: ?*Device = null;
        for (self.devices[0..self.device_count]) |*device| {
            if (device.transport.length == 0) continue;
            const other = best orelse {
                best = device;
                continue;
            };
            if (device.is_streaming != other.is_streaming) {
                if (device.is_streaming) best = device;
            } else if (device.order > other.order) best = device;
        }
        return best;
    }

    /// Lets others see this device and pair with it, for three minutes.
    pub fn makeVisible(self: *Receiver) void {
        if (self.state != .ready or self.visible_left_ms != null) return;
        self.problem = null;
        self.refused_count = 0;
        self.visible_left_ms = visible_ms;
        if (self.is_sample) return;
        if (self.before == null or !self.before.?.isOf(self.now.adapter)) {
            self.before = self.now;
            self.writeState(self.now);
        }
        // A restore that is on its way would delete what is needed again.
        self.restoring = .{};
        self.restores = 0;
        self.restore_left_ms = null;
        _ = self.callWithPath("/org/bluez", manager_interface, "RequestDefaultAgent", agent_path);
        const seconds = visible_ms / 1000;
        self.change = .of(.{
            self.set("DiscoverableTimeout", .{ .seconds = seconds }),
            self.set("PairableTimeout", .{ .seconds = seconds }),
            self.set("Pairable", .{ .on = true }),
            self.set("Discoverable", .{ .on = true }),
        });
    }

    pub fn stopVisible(self: *Receiver) void {
        self.endVisible();
    }

    /// The user's answer to the question. A device that was refused is forgotten.
    pub fn answer(self: *Receiver, is_allowed: bool) void {
        const question = self.question orelse return;
        self.question = null;
        if (is_allowed) {
            self.allowed = question.path;
            if (!self.is_sample) self.bus.reply(&question.caller, "", null);
            return;
        }
        if (self.refused_count < max_refused) {
            self.refused[self.refused_count] = question.path;
            self.refused_count += 1;
        }
        if (self.is_sample) return;
        self.reject(&question.caller);
        _ = self.callWithPath(self.adapter.slice(), adapter_interface, "RemoveDevice", question.path.slice());
    }

    /// A key for the player on the other device. False when it has none that could be told.
    pub fn control(self: *Receiver, command: Command) bool {
        const device = self.current() orelse return false;
        if (device.player.length == 0) return false;
        if (self.is_sample) {
            sample_device.control(device, command);
            return true;
        }
        return self.call(device.player.slice(), player_interface, command.member(), "", null, call_ms) != 0;
    }

    pub fn disconnect(self: *Receiver) void {
        const device = self.current() orelse return;
        if (self.is_sample) return self.remove(device.path.slice());
        _ = self.call(device.path.slice(), device_interface, "Disconnect", "", null, change_ms);
    }

    /// Takes what has come, and lets the time pass. Never waits.
    pub fn work(self: *Receiver, elapsed_ms: u32) void {
        for (self.devices[0..self.device_count]) |*device| device.pass(elapsed_ms);
        if (self.question) |*question| {
            question.left_ms -|= elapsed_ms;
            if (question.left_ms == 0) self.answer(false);
        }
        if (self.visible_left_ms) |*left| {
            left.* -|= elapsed_ms;
            // A question that is open may still be answered.
            if (left.* == 0 and self.question == null) self.endVisible();
        }
        if (self.is_sample) return sample_device.work(self, elapsed_ms);
        if (self.restore_left_ms) |*left| {
            left.* -|= elapsed_ms;
            if (left.* == 0) self.restore();
        }
        while (self.bus.next()) |message| {
            const result = switch (message.type) {
                .reply, .failure => self.answered(&message),
                .signal => self.signal(&message),
                .call => self.called(&message),
                else => {},
            };
            result catch std.log.info("bluetooth: a message that isn't as expected: {s}", .{message.member});
            self.updateState();
        }
        if (self.bus.state == .closed) {
            if (self.state != .no_service) self.fail(.no_service);
            self.retry_left_ms -|= elapsed_ms;
            if (self.retry_left_ms == 0) self.connect();
        }
    }

    /// When work wants to be called again, in milliseconds.
    pub fn interval(self: *const Receiver) u32 {
        return if (self.visible_left_ms != null or self.question != null or self.state == .asking or self.restore_left_ms != null) 100 else 500;
    }

    /// Puts everything back and leaves the bus. Waits a moment for BlueZ, and no longer.
    pub fn close(self: *Receiver) void {
        if (self.is_sample or self.bus.state == .closed) return;
        if (self.question != null) self.answer(false);
        self.visible_left_ms = null;
        self.restore();
        self.unregister();
        const until = std.Io.Clock.awake.now(self.io).toMilliseconds() + farewell_ms;
        while ((self.restoring.left != 0 or self.restore_left_ms != null) and self.bus.state != .closed and std.Io.Clock.awake.now(self.io).toMilliseconds() < until) {
            self.work(2);
            self.io.sleep(.fromMilliseconds(2), .awake) catch break;
        }
        self.bus.settle(50);
        self.bus.close();
    }
};

const sample_device = @import("sample_device.zig");

const test_io = std.testing.io;
const laptop = "/org/bluez/hci0/dev_00_00_5E_00_53_01";
const phone = "/org/bluez/hci0/dev_00_00_5E_00_53_02";
const a2dp_source = source_service ++ base_service;
const a2dp_sink = sink_service ++ base_service;

const Value = union(enum) { on: bool, number: u32, text: []const u8, services: []const []const u8, track: []const Property };
const Property = struct { []const u8, Value };

/// BlueZ on a bus of its own, for the tests: it answers what the receiver asks, and keeps the
/// adapter's settings.
const FakeBluez = if (!builtin.is_test) void else struct {
    const Self = @This();

    bus: dbus.StandIn = undefined,
    receiver: Receiver = undefined,
    state_buffer: [256]u8 = undefined,
    adapter: Before = .{ .discoverable_seconds = 60, .pairable_seconds = 7 },
    is_powered: bool = true,
    is_running: bool = true,
    has_adapter: bool = true,
    has_sink: bool = true,
    refuses: bool = false,
    /// Refuses this setting so many times.
    refused_name: []const u8 = "",
    refusals: usize = 0,
    is_registered: bool = false,
    is_default: bool = false,
    removed: usize = 0,
    /// The last thing that a device was told.
    told: [32]u8 = undefined,
    told_length: usize = 0,
    /// The answer to the last call of the agent.
    agent_serial: u32 = 0,
    agent_answer: enum { none, yes, no } = .none,

    fn writeProperties(body: *dbus.Writer, values: []const Property) void {
        const entries = body.array(8);
        for (values) |value| {
            body.alignTo(8);
            body.string(value[0]);
            switch (value[1]) {
                .on => |on| body.variantBoolean(on),
                .number => |number| body.variantNumber(number),
                .text => |text| body.variantString(text),
                .services => |services| {
                    body.signature("as");
                    const names = body.array(4);
                    for (services) |service| body.string(service);
                    body.endArray(names);
                },
                .track => |track| {
                    body.signature("a{sv}");
                    writeProperties(body, track);
                },
            }
        }
        body.endArray(entries);
    }

    fn writeAdapter(self: *Self, body: *dbus.Writer) void {
        writeProperties(body, &.{
            .{ "Powered", .{ .on = self.is_powered } },
            .{ "PowerState", .{ .text = if (self.is_powered) "on" else "off" } },
            .{ "Alias", .{ .text = "sample-device" } },
            .{ "Discoverable", .{ .on = self.adapter.discoverable } },
            .{ "Pairable", .{ .on = self.adapter.pairable } },
            .{ "DiscoverableTimeout", .{ .number = self.adapter.discoverable_seconds } },
            .{ "PairableTimeout", .{ .number = self.adapter.pairable_seconds } },
            .{ "UUIDs", .{ .services = if (self.has_sink) &.{ a2dp_source, a2dp_sink } else &.{a2dp_source} } },
        });
    }

    fn setProperty(self: *Self, message: *const dbus.Message) !void {
        var body = try message.body("ssv");
        _ = try body.string();
        const name = try body.string();
        const value = try body.variant();
        if (std.mem.eql(u8, name, "Discoverable")) self.adapter.discoverable = value.boolean().?;
        if (std.mem.eql(u8, name, "Pairable")) self.adapter.pairable = value.boolean().?;
        if (std.mem.eql(u8, name, "DiscoverableTimeout")) self.adapter.discoverable_seconds = @intCast(value.number().?);
        if (std.mem.eql(u8, name, "PairableTimeout")) self.adapter.pairable_seconds = @intCast(value.number().?);
    }

    fn handle(self: *Self, message: *const dbus.Message) !void {
        var buffer: [2048]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        if (message.type != .call) {
            if (message.reply_to == self.agent_serial) self.agent_answer = if (message.type == .reply) .yes else .no;
            return;
        }
        const member = message.member;
        if (std.mem.eql(u8, member, "GetNameOwner")) {
            if (!self.is_running) return self.bus.refuse(message.serial, "org.freedesktop.DBus.Error.NameHasNoOwner");
            body.string(":1.2");
            return self.bus.answer(message.serial, "s", &body);
        }
        if (std.mem.eql(u8, member, "GetManagedObjects")) {
            const paths = body.array(8);
            if (self.has_adapter) {
                body.alignTo(8);
                body.string("/org/bluez/hci0");
                const interfaces = body.array(8);
                body.alignTo(8);
                body.string(adapter_interface);
                self.writeAdapter(&body);
                body.endArray(interfaces);
            }
            body.endArray(paths);
            return self.bus.answer(message.serial, "a{oa{sa{sv}}}", &body);
        }
        if (std.mem.eql(u8, member, "Set")) {
            if (self.refuses) return self.bus.refuse(message.serial, "org.bluez.Error.Failed");
            var asked = try message.body("ssv");
            _ = try asked.string();
            if (self.refusals > 0 and std.mem.eql(u8, try asked.string(), self.refused_name)) {
                self.refusals -= 1;
                return self.bus.refuse(message.serial, "org.bluez.Error.Failed");
            }
            try self.setProperty(message);
            // As BlueZ does, it says what has changed.
            var values = try message.body("ssv");
            _ = try values.string();
            const name = try values.string();
            const value = try values.variant();
            body.string(adapter_interface);
            writeProperties(&body, &.{.{ name, if (value.boolean()) |on| .{ .on = on } else .{ .number = @intCast(value.number().?) } }});
            body.endArray(body.array(4));
            try self.bus.signal(.{ .path = "/org/bluez/hci0", .interface = properties, .member = "PropertiesChanged", .signature = "sa{sv}as" }, &body);
        }
        if (std.mem.eql(u8, member, "RegisterAgent")) self.is_registered = true;
        if (std.mem.eql(u8, member, "RequestDefaultAgent")) self.is_default = true;
        if (std.mem.eql(u8, member, "UnregisterAgent")) {
            self.is_registered = false;
            self.is_default = false;
        }
        if (std.mem.eql(u8, member, "RemoveDevice")) self.removed += 1;
        if (!std.mem.eql(u8, message.interface, properties)) {
            self.told_length = member.len;
            @memcpy(self.told[0..member.len], member);
        }
        try self.bus.answer(message.serial, "", null);
    }

    /// Lets both sides work for a moment, as if so much time had passed.
    fn pass(self: *Self, elapsed_ms: u32) !void {
        self.receiver.work(elapsed_ms);
        // Several rounds without news, as each side may have to answer the other.
        var quiet: usize = 0;
        while (quiet < 5) {
            var is_quiet = true;
            while (try self.bus.next()) |message| {
                try self.handle(&message);
                is_quiet = false;
            }
            self.receiver.work(0);
            quiet = if (is_quiet) quiet + 1 else 0;
            if (is_quiet) test_io.sleep(.fromMilliseconds(1), .awake) catch {};
        }
    }

    fn begin(self: *Self) !void {
        try self.bus.init();
        var folder: [128]u8 = undefined;
        const base = try std.fmt.bufPrint(&folder, ".zig-cache/tmp/{s}", .{self.bus.directory.sub_path});
        const path = try std.fmt.bufPrint(&self.state_buffer, "{s}/state/bluetooth", .{base});
        self.receiver = .{ .io = test_io, .state_path = path };
    }

    fn start(self: *Self) !void {
        self.receiver.start(&self.bus.environment);
        try self.pass(0);
    }

    fn end(self: *Self) void {
        self.receiver.bus.close();
        self.bus.deinit();
    }

    fn added(self: *Self, path: []const u8, interface: []const u8, values: []const Property) !void {
        var buffer: [2048]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(path);
        const interfaces = body.array(8);
        body.alignTo(8);
        body.string(interface);
        writeProperties(&body, values);
        body.endArray(interfaces);
        try self.bus.signal(.{ .path = "/", .interface = objects, .member = "InterfacesAdded", .signature = "oa{sa{sv}}" }, &body);
        try self.pass(0);
    }

    fn changed(self: *Self, path: []const u8, interface: []const u8, values: []const Property) !void {
        var buffer: [2048]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(interface);
        writeProperties(&body, values);
        body.endArray(body.array(4));
        try self.bus.signal(.{ .path = path, .interface = properties, .member = "PropertiesChanged", .signature = "sa{sv}as" }, &body);
        try self.pass(0);
    }

    fn gone(self: *Self, path: []const u8, interface: []const u8) !void {
        var buffer: [512]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(path);
        const interfaces = body.array(4);
        body.string(interface);
        body.endArray(interfaces);
        try self.bus.signal(.{ .path = "/", .interface = objects, .member = "InterfacesRemoved", .signature = "oas" }, &body);
        try self.pass(0);
    }

    fn callAgent(self: *Self, member: []const u8, path: []const u8, code: ?u32, service: ?[]const u8) !void {
        var buffer: [512]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &buffer };
        body.string(path);
        if (code) |number| body.int(u32, number);
        if (service) |name| body.string(name);
        self.agent_answer = .none;
        self.agent_serial = try self.bus.call(.{ .path = agent_path, .interface = agent_interface, .member = member, .signature = if (code != null) "ou" else if (service != null) "os" else "o" }, &body);
        try self.pass(0);
    }

    fn expectTold(self: *const Self, member: []const u8) !void {
        try std.testing.expectEqualStrings(member, self.told[0..self.told_length]);
    }

    fn hasStateFile(self: *const Self) bool {
        _ = std.Io.Dir.cwd().statFile(test_io, self.receiver.state_path.?, .{}) catch return false;
        return true;
    }
};

// Large, so not on the stack.
var fake: FakeBluez = undefined;

fn addDevice(path: []const u8, name: []const u8) !void {
    try fake.added(path, device_interface, &.{ .{ "Alias", .{ .text = name } }, .{ "Paired", .{ .on = false } }, .{ "Connected", .{ .on = true } } });
}

fn addTransport(comptime device: []const u8, service: []const u8) !void {
    try fake.added(device ++ "/fd0", transport_interface, &.{ .{ "State", .{ .text = "idle" } }, .{ "UUID", .{ .text = service } } });
}

test "a device is seen, asks, pairs and plays, and the settings are put back" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    fake.adapter.pairable = true;
    const before = fake.adapter;
    const receiver = &fake.receiver;
    try fake.start();
    try std.testing.expectEqual(State.ready, receiver.state);
    try std.testing.expectEqualStrings("sample-device", receiver.name.slice());
    try std.testing.expect(fake.is_registered and !fake.is_default);

    // Nobody can ask before the user wants it.
    try addDevice(laptop, "Sample Laptop");
    try fake.callAgent("RequestConfirmation", laptop, 482913, null);
    try std.testing.expectEqual(.no, fake.agent_answer);
    try std.testing.expect(receiver.question == null);

    receiver.makeVisible();
    try fake.pass(0);
    try std.testing.expect(fake.is_default and fake.hasStateFile());
    try std.testing.expectEqual(Before{ .discoverable = true, .pairable = true, .discoverable_seconds = 180, .pairable_seconds = 180 }, fake.adapter);
    try fake.pass(20_000);
    try std.testing.expectEqual(160_000, receiver.visible_left_ms);

    try fake.callAgent("RequestConfirmation", laptop, 482913, null);
    try std.testing.expectEqual(.none, fake.agent_answer);
    var code: [7]u8 = undefined;
    try std.testing.expectEqualStrings("482 913", receiver.question.?.codeText(&code).?);
    try std.testing.expectEqualStrings("Sample Laptop", receiver.question.?.name.slice());
    // A second device has to wait.
    try fake.callAgent("RequestConfirmation", phone, 1, null);
    try std.testing.expectEqual(.no, fake.agent_answer);
    fake.agent_serial = receiver.question.?.caller.serial;
    receiver.answer(true);
    try fake.pass(0);
    try std.testing.expectEqual(.yes, fake.agent_answer);
    // Audio only, also before BlueZ says that it has paired.
    try fake.callAgent("AuthorizeService", laptop, null, a2dp_source);
    try std.testing.expectEqual(.yes, fake.agent_answer);
    try fake.callAgent("AuthorizeService", laptop, null, "00001124" ++ base_service);
    try std.testing.expectEqual(.no, fake.agent_answer);
    try fake.callAgent("AuthorizeService", laptop, null, "0000110a-ffff-1000-8000-00805f9b34fb");
    try std.testing.expectEqual(.no, fake.agent_answer);

    try fake.changed(laptop, device_interface, &.{.{ "Paired", .{ .on = true } }});
    try std.testing.expectEqual(null, receiver.visible_left_ms);
    try std.testing.expectEqual(before, fake.adapter);
    try std.testing.expect(!fake.hasStateFile() and fake.is_registered and !fake.is_default);

    // It plays, and tells what.
    try std.testing.expectEqual(null, receiver.current());
    try addTransport(laptop, a2dp_sink);
    try fake.added(laptop ++ "/player0", player_interface, &.{
        .{ "Status", .{ .text = "playing" } },
        .{ "Position", .{ .number = 14_000 } },
        .{ "Track", .{ .track = &.{ .{ "Title", .{ .text = "Glass\xffGarden\n" } }, .{ "Artist", .{ .text = "Nora Vale" } }, .{ "Duration", .{ .number = 226_000 } }, .{ "ImgHandle", .{ .text = "1000006" } } } } },
    });
    try fake.changed(laptop ++ "/fd0", transport_interface, &.{.{ "State", .{ .text = "active" } }});
    const device = receiver.current().?;
    try std.testing.expect(device.is_streaming and device.isPlaying());
    // Bytes that are no UTF-8 are taken as Latin-1.
    try std.testing.expectEqualStrings("Glass\u{ff}Garden", device.title.slice());
    try fake.pass(1000);
    try std.testing.expectEqual(15_000, device.position_ms);
    try std.testing.expect(receiver.control(.pause));
    try fake.pass(0);
    try fake.expectTold("Pause");
    try fake.changed(laptop ++ "/player0", player_interface, &.{.{ "Status", .{ .text = "paused" } }});
    try fake.pass(1000);
    try std.testing.expectEqual(15_000, device.position_ms);
    receiver.disconnect();
    try fake.pass(0);
    try fake.expectTold("Disconnect");
    try fake.changed(laptop, device_interface, &.{.{ "Connected", .{ .on = false } }});
    try std.testing.expectEqual(null, receiver.current());
}

test "a refused device is forgotten and doesn't ask again" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const before = fake.adapter;
    const receiver = &fake.receiver;
    try fake.start();
    receiver.makeVisible();
    try addDevice(phone, "\x1b[31mPhone");
    try fake.callAgent("RequestAuthorization", phone, null, null);
    var code: [7]u8 = undefined;
    try std.testing.expectEqual(null, receiver.question.?.codeText(&code));
    // A control character in the name can't do anything.
    try std.testing.expectEqualStrings("[31mPhone", receiver.question.?.name.slice());
    receiver.answer(false);
    try fake.pass(0);
    try std.testing.expectEqual(.no, fake.agent_answer);
    try std.testing.expectEqual(1, fake.removed);
    for ([_][]const u8{ "RequestAuthorization", "RequestConfirmation" }, [_]?u32{ null, 5 }) |member, number| {
        try fake.callAgent(member, phone, number, null);
        try std.testing.expectEqual(.no, fake.agent_answer);
    }
    try fake.callAgent("AuthorizeService", phone, null, a2dp_source);
    try std.testing.expectEqual(.no, fake.agent_answer);
    // Things that no player of music asks for.
    for ([_][]const u8{ "RequestPinCode", "RequestPasskey", "Unknown" }) |member| {
        try fake.callAgent(member, laptop, null, null);
        try std.testing.expectEqual(.no, fake.agent_answer);
    }

    // The time is up, also for a question that nobody answers.
    try addDevice(laptop, "Sample Laptop");
    try fake.callAgent("RequestConfirmation", laptop, 7, null);
    try fake.pass(question_ms - 1);
    try std.testing.expect(receiver.question != null);
    try fake.pass(1);
    try std.testing.expect(receiver.question == null);
    try std.testing.expectEqual(.no, fake.agent_answer);
    try fake.pass(visible_ms - question_ms);
    try std.testing.expectEqual(null, receiver.visible_left_ms);
    try std.testing.expectEqual(before, fake.adapter);
    try std.testing.expect(!fake.hasStateFile());
}

test "the other device gives up its question" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    try fake.start();
    fake.receiver.makeVisible();
    try fake.callAgent("RequestConfirmation", laptop, 7, null);
    try std.testing.expect(fake.receiver.question != null);
    _ = try fake.bus.call(.{ .path = agent_path, .interface = agent_interface, .member = "Cancel" }, null);
    try fake.pass(0);
    try std.testing.expect(fake.receiver.question == null and fake.receiver.visible_left_ms != null);
}

test "leaving puts the settings back, and after a crash the next start does" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const before = fake.adapter;
    try fake.start();
    fake.receiver.makeVisible();
    try fake.pass(0);
    try std.testing.expect(fake.adapter.discoverable);
    // As if the app had crashed: only the file knows.
    const state_path = fake.receiver.state_path;
    fake.receiver.bus.close();
    fake.bus.hangUp();
    try std.testing.expect(fake.hasStateFile());
    fake.receiver = .{ .io = test_io, .state_path = state_path };
    try fake.start();
    try fake.pass(0);
    try std.testing.expectEqual(before, fake.adapter);
    try std.testing.expect(!fake.hasStateFile());

    // The end of the app waits only a moment for an answer that doesn't come, and the file stays.
    fake.receiver.makeVisible();
    try fake.pass(0);
    fake.receiver.close();
    while (try fake.bus.next()) |message| {
        if (message.is(properties, "Set")) try fake.setProperty(&message);
    }
    try std.testing.expectEqual(before, fake.adapter);
    try std.testing.expect(fake.hasStateFile());
}

test "what BlueZ refuses to put back is tried again, and stays known until all of it is back" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const before = fake.adapter;
    const receiver = &fake.receiver;
    try fake.start();
    for ([_][]const u8{ "Discoverable", "DiscoverableTimeout", "PairableTimeout", "Pairable" }) |name| {
        errdefer std.debug.print("{s}\n", .{name});
        receiver.makeVisible();
        try fake.pass(0);
        fake.refused_name = name;
        fake.refusals = 1;
        receiver.stopVisible();
        try fake.pass(0);
        try std.testing.expect(receiver.before != null and fake.hasStateFile());
        try fake.pass(restore_ms);
        try std.testing.expectEqual(before, fake.adapter);
        try std.testing.expect(receiver.before == null and !fake.hasStateFile());
    }
    // It doesn't go on for ever, and the file stays for the next start.
    receiver.makeVisible();
    try fake.pass(0);
    fake.refusals = 100;
    receiver.stopVisible();
    for (0..10) |_| try fake.pass(restore_ms);
    try std.testing.expectEqual(100 - max_restores, fake.refusals);
    try std.testing.expect(receiver.before != null and fake.hasStateFile());
    // One setting that can't be made for others to see this device takes all of them back.
    fake.refusals = 0;
    receiver.stopVisible();
    fake.refused_name = "DiscoverableTimeout";
    fake.refusals = 1;
    receiver.makeVisible();
    try fake.pass(0);
    try std.testing.expect(receiver.visible_left_ms == null and receiver.problem != null);
    try std.testing.expectEqual(before, fake.adapter);
    try std.testing.expect(!fake.hasStateFile());
    // What was is that of one adapter, and another one keeps its own.
    receiver.before = .{ .discoverable = true, .adapter = "02:00:00:00:00:01".* };
    receiver.now.adapter = "02:00:00:00:00:02".*;
    receiver.restore();
    try fake.pass(0);
    try std.testing.expectEqual(before, fake.adapter);
    try std.testing.expect(receiver.before != null);
    receiver.now.adapter = "02:00:00:00:00:01".*;
    receiver.restore();
    try fake.pass(0);
    try std.testing.expect(fake.adapter.discoverable and receiver.before == null);
}

test "an invented device leaves the bus and the settings of a crash alone" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const state_path = fake.receiver.state_path.?;
    fake.receiver.writeState(.{ .discoverable = true, .pairable = true, .discoverable_seconds = 180, .pairable_seconds = 9 });
    fake.receiver = .{ .io = test_io, .is_sample = true, .state_path = state_path };
    fake.receiver.start(&fake.bus.environment);
    fake.receiver.makeVisible();
    for (0..10) |_| fake.receiver.work(1000);
    fake.receiver.close();
    try std.testing.expectEqual(null, fake.receiver.bus.connection);
    try std.testing.expect(try fake.bus.next() == null and fake.bus.stream == null);
    try std.testing.expect(fake.hasStateFile());
}

test "Bluetooth that is off, blocked, missing or not allowed" {
    fake = .{ .is_powered = false };
    try fake.begin();
    defer fake.end();
    const receiver = &fake.receiver;
    const adapter = "/org/bluez/hci0";
    try fake.start();
    try std.testing.expectEqual(State.off, receiver.state);
    receiver.makeVisible();
    try std.testing.expectEqual(null, receiver.visible_left_ms);
    try fake.changed(adapter, adapter_interface, &.{.{ "PowerState", .{ .text = "off-blocked" } }});
    try std.testing.expectEqual(State.blocked, receiver.state);
    try fake.changed(adapter, adapter_interface, &.{ .{ "PowerState", .{ .text = "on" } }, .{ "Powered", .{ .on = true } } });
    try std.testing.expectEqual(State.ready, receiver.state);
    try fake.changed(adapter, adapter_interface, &.{.{ "UUIDs", .{ .services = &.{a2dp_source} } }});
    try std.testing.expectEqual(State.no_audio, receiver.state);
    try fake.changed(adapter, adapter_interface, &.{.{ "UUIDs", .{ .services = &.{a2dp_sink} } }});

    // BlueZ says no, and it is tried again only when the user asks.
    fake.refuses = true;
    receiver.makeVisible();
    try fake.pass(0);
    try std.testing.expectEqual(null, receiver.visible_left_ms);
    try std.testing.expect(receiver.problem != null);
    fake.refuses = false;

    // Turned off while others see it.
    receiver.makeVisible();
    try fake.changed(adapter, adapter_interface, &.{.{ "Powered", .{ .on = false } }});
    try std.testing.expectEqual(null, receiver.visible_left_ms);
    fake.has_adapter = false;
    try fake.gone(adapter, adapter_interface);
    try std.testing.expectEqual(State.no_adapter, receiver.state);

    // BlueZ ends, and starts again.
    var buffer: [64]u8 = undefined;
    for ([_][]const u8{ "", ":1.2" }, [_]State{ .no_service, .ready }) |owner, state| {
        fake.has_adapter = true;
        fake.is_powered = true;
        var body: dbus.Writer = .{ .buffer = &buffer };
        for ([_][]const u8{ "org.bluez", "", owner }) |text| body.string(text);
        try fake.bus.signal(.{ .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "NameOwnerChanged", .signature = "sss" }, &body);
        try fake.pass(0);
        try std.testing.expectEqual(state, receiver.state);
    }

    // The bus itself goes away, and a new one is found after a while.
    fake.bus.hangUp();
    try fake.pass(0);
    try std.testing.expectEqual(State.no_service, receiver.state);
    try fake.pass(retry_ms);
    try fake.pass(0);
    try std.testing.expectEqual(State.ready, receiver.state);
}

test "without BlueZ nothing starts it" {
    fake = .{ .is_running = false };
    try fake.begin();
    defer fake.end();
    try fake.start();
    try std.testing.expectEqual(State.no_service, fake.receiver.state);
    try std.testing.expectEqual(0, fake.told_length);
}

test "of two devices the one that plays counts, and then the last one" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    const receiver = &fake.receiver;
    try fake.start();
    try addDevice(laptop, "Sample Laptop");
    try addDevice(phone, "Sample Phone");
    // Headphones have a transport too, but send nothing.
    try addTransport(phone, a2dp_source);
    try std.testing.expectEqual(null, receiver.current());
    try addTransport(laptop, a2dp_sink);
    try std.testing.expect(receiver.current().?.path.is(laptop));
    try addTransport(phone, a2dp_sink);
    try std.testing.expect(receiver.current().?.path.is(phone));
    try fake.changed(laptop ++ "/fd0", transport_interface, &.{.{ "State", .{ .text = "active" } }});
    try std.testing.expect(receiver.current().?.path.is(laptop));
    // Without a player on the other side there is no key to send.
    try std.testing.expect(receiver.current().?.isPlaying() and !receiver.control(.pause));
    try fake.gone(laptop ++ "/fd0", transport_interface);
    try std.testing.expect(receiver.current().?.path.is(phone));
    try fake.gone(phone, device_interface);
    try std.testing.expectEqual(null, receiver.current());
}

test "sound without a name counts as playing, also when the player tells of a paused song" {
    fake = .{};
    try fake.begin();
    defer fake.end();
    try fake.start();
    try addDevice(phone, "Sample Phone");
    try addTransport(phone, a2dp_sink);
    const paused = [_]Property{ .{ "Name", .{ .text = "Songs" } }, .{ "Status", .{ .text = "paused" } }, .{ "Track", .{ .track = &.{.{ "Title", .{ .text = "Field Notes" } }} } } };
    try fake.added(phone ++ "/player0", player_interface, &paused);
    const device = fake.receiver.current().?;
    try std.testing.expect(!device.isPlaying());
    // Another app starts, and the player says nothing.
    try fake.changed(phone ++ "/fd0", transport_interface, &.{.{ "State", .{ .text = "active" } }});
    try fake.pass(sure_ms - 1);
    try std.testing.expect(!device.isPlaying());
    try fake.pass(1);
    try std.testing.expect(device.isPlaying() and device.isUnnamed());
    // Then its player comes, with a name but without a song, and the old one is ignored.
    try fake.added(phone ++ "/player2", player_interface, &.{ .{ "Name", .{ .text = "Clips" } }, .{ "Status", .{ .text = "playing" } } });
    try std.testing.expect(device.isPlaying() and !device.isUnnamed() and device.title.isEmpty());
    try std.testing.expectEqualStrings("Clips", device.app.slice());
    try fake.changed(phone ++ "/player0", player_interface, paused[1..]);
    try std.testing.expect(device.isPlaying() and device.title.isEmpty());
    // After a pause the sound may last a moment longer.
    try fake.changed(phone ++ "/player2", player_interface, &.{.{ "Status", .{ .text = "paused" } }});
    try fake.pass(10_000);
    try std.testing.expect(!device.isPlaying());
    try fake.changed(phone ++ "/fd0", transport_interface, &.{.{ "State", .{ .text = "idle" } }});
    try fake.pass(60_000);
    try std.testing.expect(!device.isPlaying());
}

test "a pipe in the place of the settings holds nothing up, and is the safe side" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [128]u8 = undefined;
    var receiver: Receiver = .{ .io = test_io, .state_path = try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/receiver", .{directory.sub_path}) };
    var pipes: kit.paths.TestPipes = try .make(test_io, &.{receiver.state_path.?});
    receiver.readState();
    receiver.writeState(.{ .discoverable = true });
    try pipes.expectNoWait();
    try std.testing.expectEqual(Before{}, receiver.before.?);
    receiver.readState();
    try std.testing.expectEqual(Before{ .discoverable = true }, receiver.before.?);
}

test "a settings file that makes no sense is the safe side" {
    try std.testing.expectEqual(Before{ .discoverable = true, .pairable_seconds = 9 }, Before.parse("1 0 180 9\n").?);
    try std.testing.expectEqualStrings("02:00:00:00:00:01", &Before.parse("1 0 180 9 02:00:00:00:00:01\n").?.adapter.?);
    for ([_][]const u8{ "", "1 0 180", "2 0 180 0", "1 0 180 0 5", "x" }) |text| try std.testing.expectEqual(null, Before.parse(text));
    try std.testing.expect(!(Before{}).discoverable);
}
