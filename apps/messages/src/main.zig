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
//!     QUBIX_LORA_REGION=europe    the region for this run: north-america, europe or australia
//!     QUBIX_LORA_SETTINGS=sf9-125    for the private channels of the simulated radio alone: the spreading factor
//!                                and the bandwidth in kHz
//!
//!     QUBIX_AUDIO_IN, QUBIX_AUDIO_OUT    stand-ins for the microphone and the speaker; see kit/audio.zig
//!
//! Voice needs the programs c2enc and c2dec of the package codec2.
//!
//! `qubix-messages --check` says line by line what it finds of the radio, without a screen.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const cc1101 = @import("cc1101.zig");
const codec = @import("codec.zig");
const links = @import("link.zig");
const Messages = @import("screen.zig").Messages;
const Peer = @import("peer.zig").Peer;
const Radio = @import("radio.zig").Radio;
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
fn openKind(io: std.Io, path: [:0]const u8, kind: airtime.Kind, region: airtime.Region) !Radio {
    power.step = if (kind == .lora) kit.caps.step_name else sub_ghz_step;
    power.on(io, if (kind == .lora) sx1262.need else cc1101.need);
    if (power.problem() != null) return error.NoPower;
    const plan = region.plan(kind, .public);
    switch (kind) {
        .lora => {
            lora = try sx1262.Device.open(.{ .spi = path }, plan, &lora_found);
            return .{ .lora = &lora };
        },
        .sub_ghz => {
            sub_ghz = try cc1101.Device.open(path, plan, &sub_ghz_found);
            return .{ .sub_ghz = &sub_ghz };
        },
    }
}

/// Opens the radio of the cap that is there. Both caps have it at the same place, and each driver knows its own.
/// The CC1101 comes first: the reset of the LoRa chip is the power pin of the other cap, and a CC1101 cap that has
/// 5 V but not that pin can stop the display.
fn openRadio(io: std.Io, path: [:0]const u8, wanted: ?airtime.Kind, region: airtime.Region) !Radio {
    if (wanted) |kind| return openKind(io, path, kind, region);
    if (openKind(io, path, .sub_ghz, region)) |radio| return radio else |err| if (err != error.NoRadio) return err;
    power.offAndWait(io);
    return openKind(io, path, .lora, region);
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
        error.NoPower => std.fmt.bufPrint(&problem_buffer, "The cap has no power. {s}", .{power.problem().?}) catch null,
        error.NoRadio, error.RadioStuckBusy => "No radio answers. Turn the device off, push the LoRa cap or the CC1101 cap on and start again.",
        error.PinTaken => "GPIO22 or GPIO26 is in use. After an NFC app, sudo dtoverlay -r spi0-spidev2-gpio22-overlay frees it.",
        error.GpioUnavailable => kit.caps.deviceProblem(io, "/dev/gpiochip0", "", &problem_buffer),
        else => kit.caps.deviceProblem(io, path, kit.caps.spi_missing, &problem_buffer),
    };
}

fn clock(io: std.Io) i64 {
    return std.Io.Clock.real.now(io).toSeconds();
}

fn check(io: std.Io, path: [:0]const u8, wanted: ?airtime.Kind, region: airtime.Region, programs: []const u8) void {
    const out: kit.caps.Check = .init(io);
    out.line("codec", "{s}", .{if (codec.isInstalled(io, programs)) "codec2 is there, for voice" else "missing, for voice: sudo apt install codec2"});
    out.node("node", path);
    out.node("pins", "/dev/gpiochip0");
    out.node("i2c", "/dev/i2c-1");
    const opened = openRadio(io, path, wanted, region);
    defer power.off();
    out.powered(&power);
    const radio = opened catch |err|
        return out.line("chip", "{t}: status 0x{X:0>2}, 0x2X is an SX1262; version 0x{X:0>2}, 0x14 or 0x04 is a CC1101", .{ err, lora_found.status, sub_ghz_found.version });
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
    messages.file = .{ .io = init.io, .path = kit.paths.config(environment, "messages.conf", &path_buffer) };
    messages.saved = messages.file.load();
    messages.saved.useUserName(environment.get("USER") orelse environment.get("LOGNAME") orelse environment.get("USERNAME") orelse "");
    if (environment.get("QUBIX_LORA_REGION")) |name| {
        messages.saved.region = airtime.Region.parse(name) orelse blk: {
            std.log.info("QUBIX_LORA_REGION: expected north-america, europe or australia", .{});
            break :blk messages.saved.region;
        };
    }

    var wanted: ?airtime.Kind = null;
    if (environment.get("QUBIX_MESSAGES_RADIO")) |name| {
        wanted = airtime.Kind.parse(name);
        if (wanted == null) std.log.info("QUBIX_MESSAGES_RADIO: expected lora or sub-ghz", .{});
    }
    const path = try init.arena.allocator().dupeSentinel(u8, environment.get("QUBIX_LORA_SPI") orelse (sx1262.Wiring{}).spi, 0);
    if (try kit.caps.Check.isAsked(init)) return check(init.io, path, wanted, messages.saved.region orelse .default, environment.get("PATH") orelse "");

    // After the radio is asleep.
    defer power.off();
    defer if (messages.link) |*link| closeRadio(link.radio);
    var options: links.Options = .{ .kind = wanted orelse .lora, .region = messages.saved.region, .seed = seed };
    if (environment.get("QUBIX_LORA_SIM")) |place| {
        // Nothing goes on the air, so there is no rule to ask about.
        options.region = messages.saved.region orelse .default;
        if (environment.get("QUBIX_LORA_SETTINGS")) |text| {
            options.settings = airtime.Settings.parse(text) catch null;
            if (options.settings == null) std.log.info("QUBIX_LORA_SETTINGS: expected such as sf9-125", .{});
        }
        if (simulatedRadio(init.io, environment, place, id, options)) |radio| {
            messages.link = .init(.{ .simulated = radio }, id, options);
        } else |err| std.log.info("can't use {s} for the simulated radio: {t}", .{ place, err });
    } else if (openRadio(init.io, path, wanted, messages.saved.region orelse .default)) |radio| {
        if (radio == .sub_ghz) options.kind = .sub_ghz;
        messages.link = .init(radio, id, options);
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

test {
    _ = @import("airtime.zig");
    _ = @import("cc1101.zig");
    _ = @import("channel.zig");
    _ = @import("codec.zig");
    _ = @import("frame.zig");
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
