//! Messages: short texts and push-to-talk between devices, over the LoRa cap or the CC1101 cap.
//!
//! It uses the radio of the cap that is plugged in, on the frequency and with the settings of the region that the
//! user has chosen. The environment can choose another radio or other settings:
//!
//!     QUBIX_MESSAGES_RADIO=sub-ghz    the radio of the CC1101 cap, or lora for that of the LoRa cap; without it
//!                                the app looks for both, and simulates LoRa. With any other word it uses none
//!     QUBIX_LORA_SIM=peer        a simulated peer in this process, which texts and talks
//!     QUBIX_LORA_SIM=<folder>    copies of the app that share the folder hear each other
//!     QUBIX_LORA_FAULTS=loss=20,late=500,busy=10    trouble for the simulated link
//!     QUBIX_LORA_SPI=/dev/spidev0.1    where the radio is
//!     QUBIX_LORA_REGION=europe    the region for this run: north-america, europe, australia, new-zealand or
//!                                north-america-amateur. With a real radio the user still confirms it, and with any other
//!                                word nothing is sent
//!     QUBIX_LORA_SETTINGS=sf9-125    for the private channels of the simulated radio alone: the spreading factor
//!                                and the bandwidth in kHz
//!
//!     QUBIX_AUDIO_IN, QUBIX_AUDIO_OUT    stand-ins for the microphone and the speaker; see kit/audio.zig
//!
//! An emulator uses no real radio, unless QUBIX_HARDWARE is "real": see hardware.zig of the kit. A simulation has its own
//! settings, so nothing that was tried there counts for a real radio.
//!
//! Voice needs the programs c2enc and c2dec of the package codec2.
//!
//! `qubix-messages --check` says line by line what it finds of the radio, without a screen. `qubix-messages --relay` sends
//! and hears for a game: see relay.zig.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const cc1101 = @import("cc1101.zig");
const codec = @import("codec.zig");
const ledger = @import("ledger.zig");
const links = @import("link.zig");
const Peer = @import("peer.zig").Peer;
const Radio = @import("radio.zig").Radio;
const relays = @import("relay.zig");
const saved = @import("saved.zig");
const screen = @import("screen.zig");
const sim = @import("sim.zig");
const sx1262 = @import("sx1262.zig");
const Sound = @import("voice.zig").Sound;
const Messages = screen.Messages;

// Too large for the stack, with the conversation. The radios must stay in place, since the
// links point to them.
var messages: Messages = .{};
var sound: Sound = undefined;
var air: sim.Air = .{};
var simulated: sim.Sim = undefined;
var folder: sim.Folder = undefined;
var peer: Peer = undefined;
var lora: sx1262.Device = undefined;
var sub_ghz: cc1101.Device = undefined;
var power: kit.caps.Power = .{};
var lora_found: sx1262.Found = .{};
var sub_ghz_found: cc1101.Found = .{};
var problem_buffer: [200]u8 = undefined;

const no_cap_in_emulator = "QUBIX_LORA_SIM=peer tries Messages without a cap.";
const antenna_failed = "The antenna switch of the LoRa Cap didn't turn on. Turn the device off, push the cap on firmly, and start again.";
const i2c_path = (sx1262.Wiring{}).i2c;
const no_simulation = "The simulated radio can't use its folder. See QUBIX_LORA_SIM.";
const unknown_radio = "QUBIX_MESSAGES_RADIO is lora or sub-ghz. With another word no radio is used.";
/// For the screen of the app and of a game, which have no room for all words.
const unknown_region = "QUBIX_LORA_REGION names no region, so nothing is sent. qubix-messages --check lists all.";
/// It names every word that is known, so a new region can't be missing here.
const known_regions = blk: {
    const all = std.enums.values(airtime.Region);
    var words: []const u8 = all[0].key();
    for (all[1..], 2..) |region, count| words = words ++ (if (count == all.len) " or " else ", ") ++ region.key();
    break :blk "QUBIX_LORA_REGION is " ++ words ++ ". With another word nothing is sent.";
};
const unreadable_settings = "The settings of Messages can't be read. It saves nothing over them, and has no channels, name or region until it can.";

/// The radio that the environment asks for, or null when it leaves the choice to the app. A word that isn't a radio is an error:
/// whoever writes one wants one radio, and the app could switch the power of the other one on.
fn radioFor(environment: *const std.process.Environ.Map) error{UnknownRadio}!?airtime.Kind {
    return airtime.Kind.parse(environment.get("QUBIX_MESSAGES_RADIO") orelse return null) orelse error.UnknownRadio;
}

/// The region for this run: that of the environment, or else the saved one. It stays apart from the saved settings, so that
/// it ends with the run. A word that isn't a region is an error: with the saved region the radio would do something else
/// than what was asked for.
fn regionFor(environment: *const std.process.Environ.Map, kept: ?airtime.Region) error{UnknownRegion}!?airtime.Region {
    return airtime.Region.parse(environment.get("QUBIX_LORA_REGION") orelse return kept) orelse error.UnknownRegion;
}

/// Where the radio listens, and where it may send.
const Regions = struct { listens_in: airtime.Region, sends_in: ?airtime.Region };

/// A real radio may send where the user has confirmed to be since the device started. A variable is no confirmation: it can
/// be left from another place. Nothing goes on the air in a simulation, so there is no rule to ask about.
fn regionsFor(environment: *const std.process.Environ.Map, kept: *const saved.Saved, start: ?ledger.Start, is_simulated: bool) error{UnknownRegion}!Regions {
    const region = try regionFor(environment, kept.region) orelse airtime.Region.default;
    if (is_simulated) return .{ .listens_in = region, .sends_in = region };
    const confirmed = kept.regionSince(start) orelse return .{ .listens_in = region, .sends_in = null };
    return .{ .listens_in = region, .sends_in = if (confirmed == region) region else null };
}

fn simulatedRadio(io: std.Io, environment: *const std.process.Environ.Map, place: []const u8, id: u16, options: links.Options) !*sim.Sim {
    const faults = if (environment.get("QUBIX_LORA_FAULTS")) |text| sim.Faults.parse(text) catch blk: {
        std.log.info("QUBIX_LORA_FAULTS: expected loss=20,late=500,busy=10", .{});
        break :blk sim.Faults{};
    } else sim.Faults{};
    if (std.mem.eql(u8, place, "peer")) {
        simulated = .init(.{ .memory = .{ .air = &air, .side = 0 } }, faults, options.seed);
        var theirs = options;
        theirs.seed +%= 1;
        peer.init(&air, id +% 1, theirs, faults);
        messages.peer = &peer;
    } else {
        folder = try sim.Folder.open(io, place, id);
        simulated = .init(.{ .folder = &folder }, faults, options.seed);
    }
    return &simulated;
}

const sub_ghz_step = "sub-ghz-power";

fn keepLoraPower(keeper: *kit.helper.Keeper) void {
    kit.caps.hold(keeper, sx1262.need);
}

fn keepSubGhzPower(keeper: *kit.helper.Keeper) void {
    kit.caps.hold(keeper, cc1101.need);
}

/// Turns a cap on and opens its radio.
fn openKind(io: std.Io, spi: kit.spi.Device, kind: airtime.Kind, region: airtime.Region) !Radio {
    power.step = if (kind == .lora) kit.caps.step_name else sub_ghz_step;
    power.on(io, if (kind == .lora) sx1262.need else cc1101.need);
    if (power.problem() != null) return error.NoPower;
    const plan = region.plan(kind, .public);
    switch (kind) {
        .lora => {
            lora = try sx1262.Device.open(spi, .{}, plan, &lora_found);
            return .{ .lora = &lora };
        },
        .sub_ghz => {
            sub_ghz = try cc1101.Device.open(spi, plan, &sub_ghz_found);
            return .{ .sub_ghz = &sub_ghz };
        },
    }
}

/// The steps of `findRadio` on the device.
const Slot = struct {
    io: std.Io,
    spi: kit.spi.Device,
    region: airtime.Region,

    fn open(self: Slot, kind: airtime.Kind) anyerror!Radio {
        return openKind(self.io, self.spi, kind, self.region);
    }

    /// The bus stays the caller's.
    fn sleep(_: Slot) void {
        sub_ghz.sleep();
    }

    fn turnOff(self: Slot) void {
        power.offAndWait(self.io);
    }
};

/// Finds the radio of the cap that is there. Both caps have it at the same place, and each driver knows its own.
/// The CC1101 comes first, also when the user asks for LoRa: the reset of the LoRa chip is the power pin of the other cap,
/// and a CC1101 cap that has 5 V but not that pin can stop the display.
fn findRadio(slot: anytype, wanted: ?airtime.Kind) anyerror!Radio {
    if (slot.open(.sub_ghz)) |radio| {
        if (wanted != .lora) return radio;
        slot.sleep();
        return error.OtherCap;
    } else |err| if (err != error.NoRadio or wanted == .sub_ghz) return err;
    slot.turnOff();
    return slot.open(.lora);
}

/// Why the CC1101 that the user asks for isn't there. The LoRa chip isn't asked then, but an app may have found it since the
/// device started, and a cap only changes while the device is off.
fn missingSubGhz(seen: ?kit.cap_record.Seen) error{ OtherCap, NoRadio } {
    const known = seen orelse return error.NoRadio;
    return if (known.is_now and known.cap == .lora) error.OtherCap else error.NoRadio;
}

/// Opens the radio of the cap.
///
/// The bus comes before the power and any reset, so that nothing changes while another app has the cap.
fn openRadio(io: std.Io, environment: *const std.process.Environ.Map, path: [:0]const u8, wanted: ?airtime.Kind, region: airtime.Region) anyerror!Radio {
    if (!kit.hardware.mayUse(environment)) return error.Unsupported;
    // Each driver sets its own speed.
    const spi = try kit.spi.Device.open(path, 0, 1_000_000);
    errdefer spi.close();
    const radio = findRadio(Slot{ .io = io, .spi = spi, .region = region }, wanted) catch |err| {
        switch (err) {
            error.OtherCap => kit.cap_record.note(io, environment, .cc1101),
            // Both were looked for, unless only the CC1101 was wanted.
            error.NoRadio => if (wanted == .sub_ghz) return missingSubGhz(kit.cap_record.read(io, environment)) else kit.cap_record.note(io, environment, .none),
            else => {},
        }
        return err;
    };
    kit.cap_record.note(io, environment, if (radio == .sub_ghz) .cc1101 else .lora);
    return radio;
}

fn closeRadio(radio: Radio) void {
    switch (radio) {
        .simulated => {},
        inline else => |device| device.close(),
    }
}

/// The cap to put on: the one for the radio that the user asks for, or one of both.
fn missingCap(wanted: ?airtime.Kind) []const u8 {
    return switch (wanted orelse return "Turn the device off and put on the LoRa Cap (Cap-LoRa-1262) or the CC1101 Cap (Cap-CC1101).") {
        .lora => "Turn the device off and put on the LoRa Cap (Cap-LoRa-1262). QUBIX_MESSAGES_RADIO asks for it.",
        .sub_ghz => "Turn the device off and put on the CC1101 Cap (Cap-CC1101). QUBIX_MESSAGES_RADIO asks for it.",
    };
}

/// The cap is there, but not the one for the radio that the user asks for.
fn otherCap(wanted: airtime.Kind) []const u8 {
    return switch (wanted) {
        .lora => "QUBIX_MESSAGES_RADIO asks for LoRa. Unset it, or turn the device off and put on the LoRa Cap (Cap-LoRa-1262).",
        .sub_ghz => "QUBIX_MESSAGES_RADIO asks for Sub-GHz. Unset it, or turn the device off and put on the CC1101 Cap (Cap-CC1101).",
    };
}

/// Why the radio didn't open, and what to do. `wanted` is the radio that the user asks for.
fn problemOf(io: std.Io, path: []const u8, err: anyerror, wanted: ?airtime.Kind) ?[]const u8 {
    std.log.info("no radio on {s}: {t}, LoRa status 0x{X:0>2}, CC1101 version 0x{X:0>2}", .{ path, err, lora_found.status, sub_ghz_found.version });
    return switch (err) {
        error.Unsupported => null,
        error.InUse => kit.caps.in_use,
        error.NoPower => std.fmt.bufPrint(&problem_buffer, "The cap has no power. {s}", .{power.problem().?}) catch null,
        error.NoRadio, error.RadioStuckBusy => missingCap(wanted),
        // Only who asks for one radio can have the other cap.
        error.OtherCap => otherCap(wanted.?),
        error.PinTaken => "Restart the device. An app such as NFC has left GPIO22 or GPIO26 in use.",
        error.AntennaSwitch => antenna_failed,
        error.NoBus => kit.caps.deviceProblem(io, i2c_path, "Put dtparam=i2c_arm=on in /boot/firmware/config.txt and restart.", &problem_buffer),
        error.GpioUnavailable => kit.caps.deviceProblem(io, "/dev/gpiochip0", "", &problem_buffer),
        else => kit.caps.deviceProblem(io, path, kit.caps.spi_missing, &problem_buffer),
    };
}

/// What is wrong, in a few words above `problemOf`. A cap that is there but busy isn't missing.
fn titleOf(err: anyerror, problem: ?[]const u8, wanted: ?airtime.Kind) []const u8 {
    const text = problem orelse return "An emulator has no radio.";
    if (std.mem.eql(u8, text, kit.caps.in_use)) return "The cap is busy.";
    if (std.mem.startsWith(u8, text, "There is no permission")) return "You may not use the radio.";
    return switch (err) {
        error.PinTaken => "The cap is busy.",
        error.OtherCap => if (wanted == .sub_ghz) "This is the LoRa Cap." else "This is the CC1101 Cap.",
        error.NoPower => "The cap has no power.",
        error.AntennaSwitch => "The antenna is off.",
        else => screen.no_radio_title,
    };
}

fn clock(io: std.Io) i64 {
    return std.Io.Clock.real.now(io).toSeconds();
}

/// The time since the system started, which nobody can set.
fn steadyClock(io: std.Io) u64 {
    return @intCast(@max(0, std.Io.Clock.awake.now(io).toMilliseconds()));
}

/// The version of a package in the list that dpkg keeps, or null when it isn't installed.
fn installedVersion(status: []const u8, package: []const u8) ?[]const u8 {
    var installed: kit.debian.InstalledPackages = .init(status);
    while (installed.next()) |found| if (std.mem.eql(u8, found.name, package)) return found.version;
    return null;
}

/// Whether an official app and Public can hear each other, and what it needs for that. Its setting depends on the region, so
/// without one there is only the version.
fn describeOfficial(buffer: []u8, kind: airtime.Kind, version: []const u8, region: ?airtime.Region) []const u8 {
    const app: airtime.Official = .of(kind);
    var writer: std.Io.Writer = .fixed(buffer);
    if (kit.debian.order(version, app.first_version) == .lt)
        writer.print("{s} {s} has no setting that fits Public, so they can't hear each other. Update it to {s} or newer.", .{ app.name, version, app.first_version }) catch {}
    else
        writer.print("{s} {s} is new enough for Public.", .{ app.name, version }) catch {};
    if (region) |known|
        writer.print(" In {s} set it to {s}. {s}", .{ known.label(), known.officialSetting(kind), known.officialAdvice(kind) }) catch {}
    else
        writer.writeAll(" What to set there depends on the region: choose yours in Messages first.") catch {};
    return writer.buffered();
}

/// The official apps on this device. What the other device has decides, but it often has the same ones.
fn checkOfficial(io: std.Io, out: kit.caps.Check, region: ?airtime.Region) void {
    const allocator = std.heap.page_allocator;
    const status = std.Io.Dir.cwd().readFileAlloc(io, "/var/lib/dpkg/status", allocator, .limited(32 * 1024 * 1024)) catch return;
    defer allocator.free(status);
    for (std.enums.values(airtime.Kind)) |kind| {
        var buffer: [400]u8 = undefined;
        const version = installedVersion(status, airtime.Official.of(kind).package) orelse continue;
        out.line("official", "{s}", .{describeOfficial(&buffer, kind, version, region)});
    }
}

/// Level, direction and high impedance of the pins of the switch. Only the lowest bit is ours, so the others must be the same.
fn describeSwitch(buffer: []u8, found: *const sx1262.antenna.Switch) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    for ([_]?sx1262.antenna.State{ found.before, found.now }, [_][]const u8{ "Its registers were ", ", and are " }) |state, words| {
        writer.writeAll(words) catch {};
        if (state) |bytes| writer.print("{X:0>2} {X:0>2} {X:0>2}", .{ bytes[0], bytes[1], bytes[2] }) catch {} else writer.writeAll("unknown") catch {};
    }
    writer.writeByte('.') catch {};
    return writer.buffered();
}

/// What answered in place of the radio, and what to do.
fn checkMissing(io: std.Io, out: kit.caps.Check, path: []const u8, err: anyerror, wanted: ?airtime.Kind) void {
    var buffer: [100]u8 = undefined;
    switch (err) {
        error.InUse => return out.line("chip", "{s}", .{kit.caps.in_use}),
        error.AntennaSwitch => return out.line("antenna", "{s} {s}", .{ antenna_failed, describeSwitch(&buffer, &lora_found.antenna) }),
        error.NoBus => return out.line("antenna", "{s} can't be used, so nobody knows whether the cap has a switch and which way it is set", .{i2c_path}),
        else => {},
    }
    // When the user asks for Sub-GHz, the LoRa chip isn't asked, so it has no status.
    if (wanted == .sub_ghz)
        out.line("chip", "{t}: version 0x{X:0>2}, 0x14 or 0x04 is a CC1101", .{ err, sub_ghz_found.version })
    else if (err == error.OtherCap)
        out.line("chip", "CC1101, version 0x{X:0>2}", .{sub_ghz_found.version})
    else
        out.line("chip", "{t}: status 0x{X:0>2}, 0x2X is an SX1262; version 0x{X:0>2}, 0x14 or 0x04 is a CC1101", .{ err, lora_found.status, sub_ghz_found.version });
    switch (err) {
        error.NoRadio, error.RadioStuckBusy, error.OtherCap => {
            const problem = problemOf(io, path, err, wanted);
            out.line("cap", "{s} {s}", .{ titleOf(err, problem, wanted), problem.? });
        },
        // The lines above say it.
        else => {},
    }
}

fn check(io: std.Io, out: kit.caps.Check, environment: *const std.process.Environ.Map, path: [:0]const u8, kept: ?airtime.Region) void {
    const programs = environment.get("PATH") orelse "";
    const asked = regionFor(environment, kept);
    if (messages.file.is_unreadable) out.line("settings", "{s}", .{unreadable_settings});
    if (std.meta.isError(asked)) out.line("region", "{s}", .{known_regions});
    const chosen = asked catch null;
    // This only receives, so without a region it listens somewhere.
    const region = chosen orelse airtime.Region.default;
    out.line("codec", "{s}", .{if (codec.isInstalled(io, programs)) "codec2 is there, for voice" else "missing, for voice: sudo apt install codec2"});
    // A setting for the wrong region would be bad advice.
    checkOfficial(io, out, chosen);
    // A word that isn't known is a mistake, and then no cap is touched, as when the app opens.
    if (std.meta.isError(asked)) return out.line("radio", "not looked for, because the region isn't known", .{});
    const wanted = radioFor(environment) catch return out.line("radio", "{s}", .{unknown_radio});
    if (environment.get("QUBIX_LORA_SIM") != null) return out.line("radio", "simulated, so no cap is looked for", .{});
    if (!kit.hardware.mayUse(environment)) return out.line("hardware", "not used in an emulator, or with QUBIX_HARDWARE=none", .{});
    out.node("node", path);
    out.node("pins", "/dev/gpiochip0");
    out.node("i2c", i2c_path);
    var switch_buffer: [100]u8 = undefined;
    const opened = openRadio(io, environment, path, wanted, region);
    defer power.off();
    out.powered(&power);
    const radio = opened catch |err| return checkMissing(io, out, path, err, wanted);
    defer closeRadio(radio);
    switch (radio) {
        .simulated => {},
        .lora => {
            if (lora_found.antenna.is_there)
                out.line("antenna", "its switch is on. {s}", .{describeSwitch(&switch_buffer, &lora_found.antenna)})
            else
                out.line("antenna", "no switch answers at 0x43, as on the older cap", .{});
            out.line("chip", "SX1262, status 0x{X:0>2}", .{lora_found.status});
            out.line("errors", "0x{X:0>4}, 0x0000 is well", .{lora_found.errors});
            // Read back, since a chip that only seems to take commands answers something else.
            if (radio.lora.registers()) |found| out.line("registers", "sync word 0x{X:0>2}, gain {s}, clamp {s}", .{
                found.sync_word,
                if (found.has_high_gain) "high" else "not set",
                if (found.has_clamp) "set" else "not set",
            }) else |err| out.line("registers", "{t}", .{err});
            if (radio.lora.status()) |status| out.line("listening", "status 0x{X:0>2}, 0x5X or 0xDX is an SX1262 that listens", .{status}) else |err| out.line("listening", "{t}", .{err});
        },
        .sub_ghz => out.line("chip", "CC1101, version 0x{X:0>2}", .{sub_ghz_found.version}),
    }
    const khz = region.plan(if (radio == .sub_ghz) .sub_ghz else .lora, .public).frequency_hz / 1000;
    for (0..5) |_| {
        io.sleep(.fromMilliseconds(20), .awake) catch {};
        const signal = switch (radio) {
            .simulated => return,
            inline else => |device| device.signal(),
        };
        if (signal) |dbm| out.line("signal", "{d} dBm at {d} kHz", .{ dbm, khz }) else |err| out.line("signal", "{t}", .{err});
    }
}

/// How long the relay waits for the channel that the game names first.
const join_ms = 5000;

/// Passes the packets of a game on. It says a sentence when it can't, for the screen of the game.
fn relay(init: std.process.Init, path: [:0]const u8, id: u16, seed: u64) !void {
    const io = init.io;
    const environment = init.environ_map;
    var lines: kit.relay.Lines = .init(io);
    const line = lines.next(join_ms) catch return orelse return;
    const channel = try relays.channelOf(io, line) orelse return lines.say("problem The game named no channel.", .{});
    const simulation = environment.get("QUBIX_LORA_SIM");
    const start = ledger.Ledger.bootId(io);
    const wanted = radioFor(environment) catch return lines.say("problem {s}", .{unknown_radio});
    const regions = regionsFor(environment, &messages.saved, start, simulation != null) catch return lines.say("problem {s}", .{unknown_region});
    var options: links.Options = .{ .kind = wanted orelse .lora, .region = regions.sends_in, .listens_in = regions.listens_in, .seed = seed };
    // A game with one player who can only listen makes no sense, so the radio stays off.
    if (options.region == null and messages.file.is_unreadable) return lines.say("problem {s}", .{unreadable_settings});
    if (options.region == null) return lines.say("problem Open Messages first and confirm your region. It asks after each start of the device.", .{});
    defer power.off();
    var state_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const radio: Radio = if (simulation) |place| .{ .simulated = simulatedRadio(io, environment, place, id, options) catch |err| return lines.say("problem The simulated radio can't use {s}: {t}.", .{ place, err }) } else real: {
        const opened = openRadio(io, environment, path, wanted, regions.listens_in) catch |err|
            return lines.say("problem {s}", .{problemOf(io, path, err, wanted) orelse "An emulator has no radio."});
        options.kind = if (opened == .sub_ghz) .sub_ghz else .lora;
        options.ledger = .{ .io = io, .path = ledger.Ledger.pathOf(environment, options.kind, &state_buffer) orelse "", .boot = start };
        break :real opened;
    };
    var link: links.Link = .init(radio, id, options, steadyClock(io));
    defer {
        link.close(steadyClock(io));
        closeRadio(radio);
    }
    var passing: relays.Relay = .init(&link, channel);
    try relays.run(&passing, &lines, steadyClock);
}

pub fn main(init: std.process.Init) !void {
    if (try kit.helper.serve(init, &.{ .{ .name = kit.caps.step_name, .run = keepLoraPower }, .{ .name = sub_ghz_step, .run = keepSubGhzPower } })) return;
    const environment = init.environ_map;
    var seed_bytes: [8]u8 = undefined;
    init.io.random(&seed_bytes);
    const seed = std.mem.readInt(u64, &seed_bytes, .little);
    // A random name on the air, so that two copies can tell each other apart.
    const id: u16 = @truncate(seed | 1);
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const simulation = environment.get("QUBIX_LORA_SIM");
    messages.openSettings(.{ .io = init.io, .path = kit.paths.config(environment, saved.fileName(simulation != null), &path_buffer) });
    messages.saved.useUserName(environment.get("USER") orelse environment.get("LOGNAME") orelse environment.get("USERNAME") orelse "");

    const path = try init.arena.allocator().dupeSentinel(u8, environment.get("QUBIX_LORA_SPI") orelse (sx1262.Wiring{}).spi, 0);
    if (try kit.caps.Check.isAsked(init)) return check(init.io, .init(init.io), environment, path, messages.saved.region);
    if (try kit.relay.isAsked(init)) return relay(init, path, id, seed);
    const wanted = radioFor(environment) catch null;
    if (std.meta.isError(radioFor(environment))) messages.problem = unknown_radio;

    // After the radio is asleep.
    defer power.off();
    defer if (messages.link) |*link| {
        link.close(messages.now_ms);
        closeRadio(link.radio);
    };
    var state_buffer: [std.fs.max_path_bytes]u8 = undefined;
    var options: links.Options = .{ .kind = wanted orelse .lora, .region = null, .seed = seed };
    messages.start = ledger.Ledger.bootId(init.io);
    if (regionsFor(environment, &messages.saved, messages.start, simulation != null)) |regions| {
        options.listens_in = regions.listens_in;
        options.region = regions.sends_in;
        messages.asked_region = regionFor(environment, null) catch null;
    } else |_| messages.problem = messages.problem orelse unknown_region;
    if (messages.problem != null) {
        // Without a link nothing can be sent.
    } else if (simulation) |place| {
        if (environment.get("QUBIX_LORA_SETTINGS")) |text| {
            options.settings = airtime.Settings.parse(text) catch null;
            if (options.settings == null) std.log.info("QUBIX_LORA_SETTINGS: expected such as sf9-125", .{});
        }
        if (simulatedRadio(init.io, environment, place, id, options)) |radio| {
            messages.link = .init(.{ .simulated = radio }, id, options, 0);
        } else |err| {
            std.log.info("can't use {s} for the simulated radio: {t}", .{ place, err });
            messages.problem = no_simulation;
        }
    } else if (openRadio(init.io, environment, path, wanted, options.region orelse options.listens_in)) |radio| {
        if (radio == .sub_ghz) options.kind = .sub_ghz;
        // Without a place for it the record can't be kept, which counts as a full hour.
        options.ledger = .{ .io = init.io, .path = ledger.Ledger.pathOf(environment, options.kind, &state_buffer) orelse "", .boot = messages.start };
        messages.steady = steadyClock;
        messages.now_ms = steadyClock(init.io);
        messages.link = .init(radio, id, options, messages.now_ms);
    } else |err| {
        const problem = problemOf(init.io, path, err, wanted);
        messages.problem_title = titleOf(err, problem, wanted);
        messages.problem = problem orelse no_cap_in_emulator;
        // Nothing is there that needs it.
        power.off();
    }
    messages.clock = clock;
    messages.joinAll();
    sound.initFrom(init.io, environment);
    messages.sound = &sound;
    defer messages.close();
    try kit.run(init, &messages);
}

test "a region of the environment is for one run, and one that isn't known is an error" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqual(null, try regionFor(&environment, null));
    try std.testing.expectEqual(.europe, (try regionFor(&environment, .europe)).?);
    try environment.put("QUBIX_LORA_REGION", "australia");
    try std.testing.expectEqual(.australia, (try regionFor(&environment, .europe)).?);
    for ([_][]const u8{ "", "eu", "Europe " }) |name| {
        try environment.put("QUBIX_LORA_REGION", name);
        try std.testing.expectError(error.UnknownRegion, regionFor(&environment, .europe));
    }
}

test "about a word that is no region the check names all of them, and the screen says where" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    for (std.enums.values(airtime.Region)) |region| {
        try std.testing.expect(std.mem.indexOf(u8, known_regions, region.key()) != null);
        try environment.put("QUBIX_LORA_REGION", region.key());
        try std.testing.expectEqual(region, (try regionFor(&environment, null)).?);
    }
    try std.testing.expectEqualStrings("QUBIX_LORA_REGION is north-america, europe, australia, new-zealand or north-america-amateur. With another word nothing is sent.", known_regions);
    messages = .{ .problem = unknown_region };
    defer messages = .{};
    try std.testing.expect(messages.fits());
}

test "a radio that isn't there says what is wrong, what to put on, and fits the screen" {
    defer messages = .{};
    const title = struct {
        fn of(err: anyerror, wanted: ?airtime.Kind) []const u8 {
            const problem = problemOf(std.testing.io, "/dev/spidev9.9", err, wanted);
            messages = .{ .problem = problem orelse no_cap_in_emulator, .problem_title = titleOf(err, problem, wanted) };
            return messages.problem_title;
        }
    }.of;
    for ([_]struct { anyerror, []const u8, []const u8 }{
        .{ error.NoRadio, "There is no radio.", "(Cap-LoRa-1262) or the CC1101 Cap (Cap-CC1101)" },
        .{ error.FileNotFound, "There is no radio.", "/dev/spidev9.9 is missing." },
        .{ error.InUse, "The cap is busy.", "Quit it in the App Switcher" },
        .{ error.PinTaken, "The cap is busy.", "Restart the device." },
        .{ error.Unsupported, "An emulator has no radio.", "QUBIX_LORA_SIM=peer" },
    }) |case| {
        const err, const expected, const part = case;
        try std.testing.expectEqualStrings(expected, title(err, null));
        try std.testing.expect(std.mem.indexOf(u8, messages.problem.?, part) != null);
        try std.testing.expect(messages.fits());
    }
    // Who asks for one radio reads only about the cap that has it.
    const lora_cap = "the LoRa Cap (Cap-LoRa-1262)";
    const sub_ghz_cap = "the CC1101 Cap (Cap-CC1101)";
    for ([_]struct { airtime.Kind, []const u8, []const u8, []const u8 }{
        .{ .lora, lora_cap, "Cap-CC1101", "This is the CC1101 Cap." },
        .{ .sub_ghz, sub_ghz_cap, "Cap-LoRa-1262", "This is the LoRa Cap." },
    }) |case| {
        const wanted, const cap, const never, const other = case;
        for ([_]anyerror{ error.NoRadio, error.RadioStuckBusy, error.OtherCap }) |err| {
            try std.testing.expectEqualStrings(if (err == error.OtherCap) other else "There is no radio.", title(err, wanted));
            for ([_][]const u8{ "urn the device off and put on ", cap, "QUBIX_MESSAGES_RADIO asks for " }) |part| try std.testing.expect(std.mem.indexOf(u8, messages.problem.?, part) != null);
            try std.testing.expectEqual(null, std.mem.indexOf(u8, messages.problem.?, never));
            try std.testing.expect(messages.fits());
        }
    }
    const no_permission = "There is no permission for /dev/spidev0.1. See its group with ls -l and add yours with sudo usermod.";
    try std.testing.expectEqualStrings("You may not use the radio.", titleOf(error.AccessDenied, no_permission, null));
    for ([_][]const u8{ unknown_radio, no_simulation, no_permission }) |problem| {
        messages = .{ .problem = problem };
        try std.testing.expect(messages.fits());
    }
}

test "the check names the cap for the radio that the user asks for, and both when the app chooses" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_]struct { ?airtime.Kind, anyerror, []const u8 }{
        .{ null, error.NoRadio, "cap         There is no radio. Turn the device off and put on the LoRa Cap (Cap-LoRa-1262) or the CC1101 Cap (Cap-CC1101).\n" },
        .{ .lora, error.NoRadio, "cap         There is no radio. Turn the device off and put on the LoRa Cap (Cap-LoRa-1262). QUBIX_MESSAGES_RADIO asks for it.\n" },
        .{ .lora, error.OtherCap, "cap         This is the CC1101 Cap. QUBIX_MESSAGES_RADIO asks for LoRa. " },
        .{ .sub_ghz, error.NoRadio, "cap         There is no radio. Turn the device off and put on the CC1101 Cap (Cap-CC1101). QUBIX_MESSAGES_RADIO asks for it.\n" },
        .{ .sub_ghz, error.OtherCap, "cap         This is the LoRa Cap. QUBIX_MESSAGES_RADIO asks for Sub-GHz. " },
    }) |case| {
        const wanted, const err, const expected = case;
        const out = try directory.dir.createFile(io, "said", .{});
        checkMissing(io, .{ .io = io, .out = out }, "/no/such/spi", err, wanted);
        out.close(io);
        var buffer: [1024]u8 = undefined;
        const said = try directory.dir.readFile(io, "said", &buffer);
        try std.testing.expect(std.mem.startsWith(u8, said, "chip "));
        try std.testing.expect(std.mem.indexOf(u8, said, expected) != null);
        if (wanted == .sub_ghz) try std.testing.expectEqual(null, std.mem.indexOf(u8, said, "SX1262"));
    }
}

test "a missing CC1101 is the LoRa cap only when that was found since the start" {
    try std.testing.expectEqual(error.NoRadio, missingSubGhz(null));
    try std.testing.expectEqual(error.OtherCap, missingSubGhz(.{ .cap = .lora, .is_now = true }));
    try std.testing.expectEqual(error.NoRadio, missingSubGhz(.{ .cap = .lora, .is_now = false }));
    for ([_]kit.cap_record.Cap{ .cc1101, .none }) |cap| try std.testing.expectEqual(error.NoRadio, missingSubGhz(.{ .cap = cap, .is_now = true }));
}

test "an antenna that stays off is said, and the check shows the registers of its switch" {
    defer messages = .{};
    messages = .{ .problem = antenna_failed, .problem_title = titleOf(error.AntennaSwitch, antenna_failed, null) };
    try std.testing.expectEqualStrings("The antenna is off.", messages.problem_title);
    try std.testing.expect(messages.fits());
    var buffer: [100]u8 = undefined;
    try std.testing.expectEqualStrings("Its registers were 80 80 7F, and are 81 81 7E.", describeSwitch(&buffer, &.{ .is_there = true, .now = .{ 0x81, 0x81, 0x7E }, .before = .{ 0x80, 0x80, 0x7F } }));
    try std.testing.expectEqualStrings("Its registers were unknown, and are unknown.", describeSwitch(&buffer, &.{ .is_there = true }));
}

test "a radio of the environment that isn't known is an error, and no radio is looked for" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqual(null, try radioFor(&environment));
    try environment.put("QUBIX_MESSAGES_RADIO", "Sub-GHz");
    try std.testing.expectEqual(.sub_ghz, (try radioFor(&environment)).?);
    for ([_][]const u8{ "", "loraa", "cc1101" }) |name| {
        try environment.put("QUBIX_MESSAGES_RADIO", name);
        try std.testing.expectError(error.UnknownRadio, radioFor(&environment));
    }
}

test "the check says whether an official app fits Public, and what it may do there" {
    const status =
        \\Package: m5cardputerzero-cap-lora-1262
        \\Status: install ok installed
        \\Version: 1.0.1-m5stack1
        \\
        \\Package: m5cardputerzero-cap-cc1101-subg-chat
        \\Status: deinstall ok config-files
        \\Version: 1.0.3
        \\
    ;
    const version = installedVersion(status, airtime.Official.of(.lora).package).?;
    try std.testing.expectEqualStrings("1.0.1-m5stack1", version);
    try std.testing.expectEqual(null, installedVersion(status, airtime.Official.of(.sub_ghz).package));
    var buffer: [400]u8 = undefined;
    for ([_][]const u8{ version, "1.0.2-m5stack1", "1.0.2~rc1" }) |old| {
        const words = describeOfficial(&buffer, .lora, old, .north_america);
        try std.testing.expect(std.mem.indexOf(u8, words, "has no setting that fits Public, so they can't hear each other. Update it to 1.0.3 or newer. In North America set it to US. With it, only read") != null);
    }
    try std.testing.expectEqualStrings("LoRa 1.0.5 is new enough for Public. In Europe set it to EU_868. Both of you can write.", describeOfficial(&buffer, .lora, "1.0.5", .europe));
    try std.testing.expectEqualStrings("SubG Chat 1.0.2-m5stack1 is new enough for Public. In Europe set it to 433.920 MHz and 5 dBm. It answers by itself, so set it before the cap is on: see the guide.", describeOfficial(&buffer, .sub_ghz, "1.0.2-m5stack1", .europe));
    // Without a region no setting is named.
    for (std.enums.values(airtime.Kind)) |kind| for ([_][]const u8{ "1.0.1", "1.0.5" }) |each| {
        const words = describeOfficial(&buffer, kind, each, null);
        try std.testing.expect(std.mem.endsWith(u8, words, "choose yours in Messages first."));
        for (std.enums.values(airtime.Region)) |region| try std.testing.expect(std.mem.indexOf(u8, words, region.officialSetting(kind)) == null);
    };
}

test "the check looks for a cap without a region, but not with a word that it doesn't know" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_]struct { ?[]const u8, ?[]const u8, bool }{
        .{ null, null, true },
        .{ "europe", null, true },
        .{ "moon", null, false },
        .{ "", null, false },
        .{ null, "lora1262", false },
        .{ "moon", "lora1262", false },
    }) |case| {
        var environment: std.process.Environ.Map = .init(std.testing.allocator);
        defer environment.deinit();
        try environment.put("QUBIX_HARDWARE", "real");
        if (case[0]) |region| try environment.put("QUBIX_LORA_REGION", region);
        if (case[1]) |radio| try environment.put("QUBIX_MESSAGES_RADIO", radio);
        const out = try directory.dir.createFile(io, "said", .{});
        check(io, .{ .io = io, .out = out }, &environment, "/no/such/spi", null);
        out.close(io);
        var buffer: [4096]u8 = undefined;
        const said = try directory.dir.readFile(io, "said", &buffer);
        try std.testing.expectEqual(case[2], std.mem.indexOf(u8, said, "/no/such/spi is missing") != null);
        try std.testing.expectEqual(case[2], std.mem.indexOf(u8, said, "\nchip ") != null);
    }
}

test "a real radio sends only where the user has confirmed to be, whatever the environment says" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var kept: saved.Saved = .{};
    const today: ledger.Start = @splat('b');
    try std.testing.expectEqual(Regions{ .listens_in = .default, .sends_in = null }, try regionsFor(&environment, &kept, today, false));
    try std.testing.expectEqual(Regions{ .listens_in = .default, .sends_in = .default }, try regionsFor(&environment, &kept, today, true));
    kept.choose(.europe, today);
    try std.testing.expectEqual(Regions{ .listens_in = .europe, .sends_in = .europe }, try regionsFor(&environment, &kept, today, false));
    // The variable was exported in a start file, and is there after every start of the device.
    try environment.put("QUBIX_LORA_REGION", "australia");
    for ([_]ledger.Start{ today, @splat('c'), @splat('d') }) |start| {
        try std.testing.expectEqual(Regions{ .listens_in = .australia, .sends_in = null }, try regionsFor(&environment, &kept, start, false));
    }
    kept.region = .australia;
    try std.testing.expectEqual(null, (try regionsFor(&environment, &kept, today, false)).sends_in);
    kept.choose(.australia, today);
    try std.testing.expectEqual(.australia, (try regionsFor(&environment, &kept, today, false)).sends_in.?);
    try std.testing.expectEqual(null, (try regionsFor(&environment, &kept, @splat('c'), false)).sends_in);
    try std.testing.expectEqual(null, (try regionsFor(&environment, &kept, null, false)).sends_in);
}

var test_air: sim.Air = .{};
var test_radios: [2]sim.Sim = undefined;
var test_links: [2]links.Link = undefined;

test "a region that gets into the settings beside a permission for another one sends nothing, over both radios and for a game" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    const today: ledger.Start = @splat('b');
    const said = "confirmed " ++ today;
    for (std.enums.values(airtime.Kind)) |kind| for ([_]struct { []const u8, bool }{
        // The user confirmed it on the screen.
        .{ "region australia\n" ++ said ++ " australia\n", true },
        // Two files were merged.
        .{ "region europe\n" ++ said ++ " europe\nregion australia\n", false },
        // Only the region was changed.
        .{ "region australia\n" ++ said ++ " europe\n", false },
        // The file is from before the permission had a region.
        .{ "region australia\n" ++ said ++ "\n", false },
        // The device has started again since.
        .{ "region australia\nconfirmed " ++ @as(ledger.Start, @splat('a')) ++ " australia\n", false },
    }) |case| {
        const text, const may_send = case;
        errdefer std.debug.print("{t}: {s}\n", .{ kind, text });
        var buffer: [400]u8 = undefined;
        const kept: saved.Saved = .parse(try std.fmt.bufPrint(&buffer, "{s}channel {x} Friends\n", .{ text, &@as(@import("channel.zig").Key, @splat(7)) }));
        const regions = try regionsFor(&environment, &kept, today, false);
        try std.testing.expectEqual(Regions{ .listens_in = .australia, .sends_in = if (may_send) .australia else null }, regions);
        const id = kept.list()[0].id();
        test_air = .{};
        test_radios = sim.pair(&test_air, .{}, 9);
        for (&test_links, &test_radios, 1..) |*link, *radio, number| {
            link.* = .init(.{ .simulated = radio }, @intCast(number), .{ .kind = kind, .region = if (number == 1) .australia else regions.sends_in, .listens_in = regions.listens_in, .seed = number }, 0);
            link.join(kept.list());
            link.current = id;
            link.update(0);
        }
        const link = &test_links[1];
        // It hears a text, and doesn't answer by itself.
        const sequence = try test_links[0].sendText(id, "Hello", 0);
        var now: u64 = 0;
        while (now < 12_000) : (now += 10) for (&test_links) |*each| each.update(now);
        try std.testing.expectEqualStrings("Hello", link.nextEvent().?.received.text());
        var was_answered = false;
        while (test_links[0].nextEvent()) |event| switch (event) {
            .delivered => |delivered| was_answered = delivered == sequence,
            else => {},
        };
        try std.testing.expectEqual(may_send, was_answered);
        try std.testing.expectEqual(may_send, link.budget.used(now) > 0);
        if (may_send) continue;
        try std.testing.expectError(error.NoRegion, link.sendText(id, "Hi", now));
        try std.testing.expectError(error.NoRegion, link.sendVoice(id, &.{ .session = 1, .sequence = 0, .speech = null }, now));
        var game: relays.Relay = .init(link, kept.list()[0]);
        try std.testing.expectEqualStrings("region", game.send("AAEC", now).?);
        while (now < 14_000) : (now += 10) link.update(now);
        try std.testing.expectEqual(0, link.budget.used(now));
    };
}

test "nothing that a simulation saves is read by a real radio" {
    try std.testing.expect(!std.mem.eql(u8, saved.fileName(true), saved.fileName(false)));
}

test "the CC1101 is looked for before the LoRa chip is reset, whatever the user asks for" {
    const Bench = struct {
        cap: ?airtime.Kind,
        steps: [4]u8 = undefined,
        count: usize = 0,

        fn note(self: *@This(), step: u8) void {
            self.steps[self.count] = step;
            self.count += 1;
        }

        fn open(self: *@This(), kind: airtime.Kind) anyerror!Radio {
            self.note(if (kind == .lora) 'L' else 'C');
            if (self.cap != kind) return error.NoRadio;
            return if (kind == .lora) .{ .lora = &lora } else .{ .sub_ghz = &sub_ghz };
        }

        fn sleep(self: *@This()) void {
            self.note('s');
        }

        fn turnOff(self: *@This()) void {
            self.note('0');
        }
    };
    const Case = struct { cap: ?airtime.Kind, wanted: ?airtime.Kind, steps: []const u8, failure: ?anyerror = null };
    for ([_]Case{
        .{ .cap = .sub_ghz, .wanted = null, .steps = "C" },
        .{ .cap = .sub_ghz, .wanted = .sub_ghz, .steps = "C" },
        .{ .cap = .sub_ghz, .wanted = .lora, .steps = "Cs", .failure = error.OtherCap },
        .{ .cap = .lora, .wanted = null, .steps = "C0L" },
        .{ .cap = .lora, .wanted = .lora, .steps = "C0L" },
        .{ .cap = .lora, .wanted = .sub_ghz, .steps = "C", .failure = error.NoRadio },
        .{ .cap = null, .wanted = .lora, .steps = "C0L", .failure = error.NoRadio },
    }) |case| {
        var bench: Bench = .{ .cap = case.cap };
        const found = findRadio(&bench, case.wanted);
        if (case.failure) |failure| try std.testing.expectError(failure, found) else try std.testing.expect((try found == .lora) == (case.cap == .lora));
        try std.testing.expectEqualStrings(case.steps, bench.steps[0..bench.count]);
    }
}

test "an emulator opens no radio" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    try std.testing.expectError(error.Unsupported, openRadio(std.testing.io, &environment, "/no/such/device", null, .europe));
}

test {
    _ = @import("airtime.zig");
    _ = @import("cc1101.zig");
    _ = @import("channel.zig");
    _ = @import("codec.zig");
    _ = @import("frame.zig");
    _ = @import("ledger.zig");
    _ = @import("leveler.zig");
    _ = @import("limits.zig");
    _ = @import("link.zig");
    _ = @import("pages.zig");
    _ = @import("parts.zig");
    _ = @import("peer.zig");
    _ = @import("public.zig");
    _ = @import("radio.zig");
    _ = @import("relay.zig");
    _ = @import("saved.zig");
    _ = @import("screen.zig");
    _ = @import("sim.zig");
    _ = @import("sx1262.zig");
    _ = @import("trouble.zig");
    _ = @import("voice.zig");
}
