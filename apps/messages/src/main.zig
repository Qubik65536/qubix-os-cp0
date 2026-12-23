//! Messages: short texts and push-to-talk between devices, over the LoRa cap or the CC1101 cap.
//!
//! It uses the radio of the cap that is plugged in, on the frequency and with the settings of the region that the
//! user has chosen. The environment can choose another radio or other settings:
//!
//!     QUBIX_MESSAGES_RADIO=sub-ghz    the radio of the CC1101 cap, or lora for that of the LoRa cap; without it
//!                                the app looks for both, and simulates LoRa
//!     QUBIX_LORA_SIM=peer        a simulated peer in this process, which texts and talks
//!     QUBIX_LORA_SIM=<folder>    copies of the app that share the folder hear each other
//!     QUBIX_LORA_FAULTS=loss=20,late=500,busy=10    trouble for the simulated link
//!     QUBIX_LORA_SPI=/dev/spidev0.1    where the radio is
//!     QUBIX_LORA_REGION=europe    the region for this run: north-america, europe or australia. With a real radio the user
//!                                still confirms it, and with any other word nothing is sent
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
//! `qubix-messages --check` says line by line what it finds of the radio, without a screen.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const cc1101 = @import("cc1101.zig");
const codec = @import("codec.zig");
const ledger = @import("ledger.zig");
const links = @import("link.zig");
const Messages = @import("screen.zig").Messages;
const Peer = @import("peer.zig").Peer;
const Radio = @import("radio.zig").Radio;
const saved = @import("saved.zig");
const sim = @import("sim.zig");
const sx1262 = @import("sx1262.zig");
const Sound = @import("voice.zig").Sound;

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

const unknown_region = "QUBIX_LORA_REGION is north-america, europe or australia. With another word nothing is sent.";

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

/// Opens the radio of the cap.
///
/// The bus comes before the power and any reset, so that nothing changes while another app has the cap.
fn openRadio(io: std.Io, environment: *const std.process.Environ.Map, path: [:0]const u8, wanted: ?airtime.Kind, region: airtime.Region) anyerror!Radio {
    if (!kit.hardware.mayUse(environment)) return error.Unsupported;
    // Each driver sets its own speed.
    const spi = try kit.spi.Device.open(path, 0, 1_000_000);
    errdefer spi.close();
    return findRadio(Slot{ .io = io, .spi = spi, .region = region }, wanted);
}

fn closeRadio(radio: Radio) void {
    switch (radio) {
        .simulated => {},
        inline else => |device| device.close(),
    }
}

/// Why the radio didn't open, and what to do.
fn problemOf(io: std.Io, path: []const u8, err: anyerror) ?[]const u8 {
    std.log.info("no radio on {s}: {t}, LoRa status 0x{X:0>2}, CC1101 version 0x{X:0>2}", .{ path, err, lora_found.status, sub_ghz_found.version });
    return switch (err) {
        error.Unsupported => null,
        error.InUse => kit.caps.in_use,
        error.NoPower => std.fmt.bufPrint(&problem_buffer, "The cap has no power. {s}", .{power.problem().?}) catch null,
        error.NoRadio, error.RadioStuckBusy => "No radio answers. Turn the device off, push the LoRa cap or the CC1101 cap on and start again.",
        error.OtherCap => "This is the CC1101 cap, and QUBIX_MESSAGES_RADIO asks for LoRa. Leave it out, or turn the device off and change the cap.",
        error.PinTaken => "GPIO22 or GPIO26 is in use. After an NFC app, sudo dtoverlay -r spi0-spidev2-gpio22-overlay frees it.",
        error.GpioUnavailable => kit.caps.deviceProblem(io, "/dev/gpiochip0", "", &problem_buffer),
        else => kit.caps.deviceProblem(io, path, kit.caps.spi_missing, &problem_buffer),
    };
}

fn clock(io: std.Io) i64 {
    return std.Io.Clock.real.now(io).toSeconds();
}

/// The time since the system started, which nobody can set.
fn steadyClock(io: std.Io) u64 {
    return @intCast(@max(0, std.Io.Clock.awake.now(io).toMilliseconds()));
}

fn check(io: std.Io, environment: *const std.process.Environ.Map, path: [:0]const u8, wanted: ?airtime.Kind, kept: ?airtime.Region) void {
    const out: kit.caps.Check = .init(io);
    const programs = environment.get("PATH") orelse "";
    const chosen = regionFor(environment, kept) catch blk: {
        out.line("region", "{s}", .{unknown_region});
        break :blk null;
    };
    // This only receives, so it needs no answer.
    const region = chosen orelse airtime.Region.default;
    out.line("codec", "{s}", .{if (codec.isInstalled(io, programs)) "codec2 is there, for voice" else "missing, for voice: sudo apt install codec2"});
    if (environment.get("QUBIX_LORA_SIM") != null) return out.line("radio", "simulated, so no cap is looked for", .{});
    if (!kit.hardware.mayUse(environment)) return out.line("hardware", "not used in an emulator, or with QUBIX_HARDWARE=none", .{});
    out.node("node", path);
    out.node("pins", "/dev/gpiochip0");
    out.node("i2c", "/dev/i2c-1");
    const opened = openRadio(io, environment, path, wanted, region);
    defer power.off();
    out.powered(&power);
    const radio = opened catch |err| return if (err == error.InUse)
        out.line("chip", "{s}", .{kit.caps.in_use})
    else if (err == error.OtherCap)
        out.line("chip", "CC1101, version 0x{X:0>2}, but QUBIX_MESSAGES_RADIO asks for LoRa", .{sub_ghz_found.version})
    else
        out.line("chip", "{t}: status 0x{X:0>2}, 0x2X is an SX1262; version 0x{X:0>2}, 0x14 or 0x04 is a CC1101", .{ err, lora_found.status, sub_ghz_found.version });
    defer closeRadio(radio);
    switch (radio) {
        .simulated => {},
        .lora => {
            out.line("antenna", "{s}", .{if (lora_found.has_antenna_switch) "its switch is on" else "no switch answers at 0x43, as on the older cap"});
            out.line("chip", "SX1262, status 0x{X:0>2}", .{lora_found.status});
            out.line("errors", "0x{X:0>4}, 0x0000 is well", .{lora_found.errors});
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
    messages.file = .{ .io = init.io, .path = kit.paths.config(environment, saved.fileName(simulation != null), &path_buffer) };
    messages.saved = messages.file.load();
    messages.saved.useUserName(environment.get("USER") orelse environment.get("LOGNAME") orelse environment.get("USERNAME") orelse "");

    var wanted: ?airtime.Kind = null;
    if (environment.get("QUBIX_MESSAGES_RADIO")) |name| {
        wanted = airtime.Kind.parse(name);
        if (wanted == null) std.log.info("QUBIX_MESSAGES_RADIO: expected lora or sub-ghz", .{});
    }
    const path = try init.arena.allocator().dupeSentinel(u8, environment.get("QUBIX_LORA_SPI") orelse (sx1262.Wiring{}).spi, 0);
    if (try kit.caps.Check.isAsked(init)) return check(init.io, environment, path, wanted, messages.saved.region);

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
    } else |_| messages.problem = unknown_region;
    if (messages.problem != null) {
        // Without a link nothing can be sent.
    } else if (simulation) |place| {
        if (environment.get("QUBIX_LORA_SETTINGS")) |text| {
            options.settings = airtime.Settings.parse(text) catch null;
            if (options.settings == null) std.log.info("QUBIX_LORA_SETTINGS: expected such as sf9-125", .{});
        }
        if (simulatedRadio(init.io, environment, place, id, options)) |radio| {
            messages.link = .init(.{ .simulated = radio }, id, options, 0);
        } else |err| std.log.info("can't use {s} for the simulated radio: {t}", .{ place, err });
    } else if (openRadio(init.io, environment, path, wanted, options.region orelse options.listens_in)) |radio| {
        if (radio == .sub_ghz) options.kind = .sub_ghz;
        // Without a place for it the record can't be kept, which counts as a full hour.
        options.ledger = .{ .io = init.io, .path = ledger.Ledger.pathOf(environment, options.kind, &state_buffer) orelse "", .boot = messages.start };
        messages.steady = steadyClock;
        messages.now_ms = steadyClock(init.io);
        messages.link = .init(radio, id, options, messages.now_ms);
    } else |err| {
        messages.problem = problemOf(init.io, path, err);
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

test "a real radio sends only where the user has confirmed to be, whatever the environment says" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var kept: saved.Saved = .{};
    const today: ledger.Start = @splat('b');
    try std.testing.expectEqual(Regions{ .listens_in = .default, .sends_in = null }, try regionsFor(&environment, &kept, today, false));
    try std.testing.expectEqual(Regions{ .listens_in = .default, .sends_in = .default }, try regionsFor(&environment, &kept, today, true));
    kept.region = .europe;
    kept.confirmed = today;
    try std.testing.expectEqual(Regions{ .listens_in = .europe, .sends_in = .europe }, try regionsFor(&environment, &kept, today, false));
    // The variable was exported in a start file, and is there after every start of the device.
    try environment.put("QUBIX_LORA_REGION", "australia");
    for ([_]ledger.Start{ today, @splat('c'), @splat('d') }) |start| {
        try std.testing.expectEqual(Regions{ .listens_in = .australia, .sends_in = null }, try regionsFor(&environment, &kept, start, false));
    }
    kept.region = .australia;
    try std.testing.expectEqual(.australia, (try regionsFor(&environment, &kept, today, false)).sends_in.?);
    try std.testing.expectEqual(null, (try regionsFor(&environment, &kept, @splat('c'), false)).sends_in);
    try std.testing.expectEqual(null, (try regionsFor(&environment, &kept, null, false)).sends_in);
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
    _ = @import("limits.zig");
    _ = @import("link.zig");
    _ = @import("pages.zig");
    _ = @import("parts.zig");
    _ = @import("peer.zig");
    _ = @import("public.zig");
    _ = @import("radio.zig");
    _ = @import("saved.zig");
    _ = @import("screen.zig");
    _ = @import("sim.zig");
    _ = @import("sx1262.zig");
    _ = @import("voice.zig");
}
