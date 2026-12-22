//! Messages: short texts and push-to-talk between two devices, over the LoRa cap.
//!
//! It uses the SX1262 of the cap, on the frequency and with the settings of the region that the user has
//! chosen. The environment can choose another radio or other settings:
//!
//!     QUBIX_LORA_SIM=peer        a simulated peer in this process, which texts and talks
//!     QUBIX_LORA_SIM=<folder>    copies of the app that share the folder hear each other
//!     QUBIX_LORA_FAULTS=loss=20,late=500,busy=10    trouble for the simulated link
//!     QUBIX_LORA_SPI=/dev/spidev0.1    where the cap's SX1262 is
//!     QUBIX_LORA_REGION=europe    the region for this run: north-america, europe or australia
//!     QUBIX_LORA_SETTINGS=sf9-125    for the simulated radio alone: the spreading factor and the bandwidth in kHz
//!
//!     QUBIX_AUDIO_IN, QUBIX_AUDIO_OUT    stand-ins for the microphone and the speaker; see kit/audio.zig
//!
//! Voice needs the programs c2enc and c2dec of the package codec2.
//!
//! `qubix-messages --check` says line by line what it finds of the radio, without a screen.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const codec = @import("codec.zig");
const links = @import("link.zig");
const Messages = @import("screen.zig").Messages;
const Peer = @import("peer.zig").Peer;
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
var device: sx1262.Device = undefined;
var power: kit.caps.Power = .{};
var found: sx1262.Found = .{};
var problem_buffer: [200]u8 = undefined;

fn simulatedRadio(io: std.Io, environment: *const std.process.Environ.Map, place: []const u8, id: u16, settings: airtime.Settings, region: airtime.Region, seed: u64) !*sim.Sim {
    const faults = if (environment.get("QUBIX_LORA_FAULTS")) |text| sim.Faults.parse(text) catch blk: {
        std.log.info("QUBIX_LORA_FAULTS: expected loss=20,late=500,busy=10", .{});
        break :blk sim.Faults{};
    } else sim.Faults{};
    if (std.mem.eql(u8, place, "peer")) {
        simulated = .init(.{ .memory = .{ .air = &air, .side = 0 } }, settings, faults, seed);
        peer.init(&air, id +% 1, settings, region, faults, seed +% 1);
        messages.peer = &peer;
    } else {
        folder = try sim.Folder.open(io, place, id);
        simulated = .init(.{ .folder = &folder }, settings, faults, seed);
    }
    return &simulated;
}

fn keepPower(keeper: *kit.helper.Keeper) void {
    kit.caps.hold(keeper, sx1262.need);
}

/// Turns the cap on and opens its radio.
fn openRadio(io: std.Io, path: [:0]const u8, region: airtime.Region) !sx1262.Device {
    power.on(io, sx1262.need);
    if (power.problem() != null) return error.NoPower;
    return sx1262.Device.open(.{ .spi = path }, region.settings(), region.frequencyHz(), &found);
}

/// Why the radio didn't open, and what to do.
fn problemOf(io: std.Io, path: []const u8, err: anyerror) ?[]const u8 {
    std.log.info("no LoRa radio on {s}: {t}, status 0x{X:0>2}", .{ path, err, found.status });
    return switch (err) {
        error.Unsupported => null,
        error.NoPower => std.fmt.bufPrint(&problem_buffer, "The cap has no power. {s}", .{power.problem().?}) catch null,
        error.NoRadio => std.fmt.bufPrint(&problem_buffer, "The chip answers 0x{X:0>2}, not 0x2X. Turn the device off, push the LoRa cap on and start again.", .{found.status}) catch null,
        error.RadioStuckBusy => "The radio stays busy. Turn the device off, push the LoRa cap on and start again.",
        error.PinTaken => "GPIO22 or GPIO26 is in use. After an NFC app, sudo dtoverlay -r spi0-spidev2-gpio22-overlay frees it.",
        error.GpioUnavailable => kit.caps.deviceProblem(io, "/dev/gpiochip0", "", &problem_buffer),
        else => kit.caps.deviceProblem(io, path, kit.caps.spi_missing, &problem_buffer),
    };
}

fn clock(io: std.Io) i64 {
    return std.Io.Clock.real.now(io).toSeconds();
}

fn check(io: std.Io, path: [:0]const u8, region: airtime.Region, programs: []const u8) void {
    const out: kit.caps.Check = .init(io);
    out.line("codec", "{s}", .{if (codec.isInstalled(io, programs)) "codec2 is there, for voice" else "missing, for voice: sudo apt install codec2"});
    out.node("node", path);
    out.node("pins", "/dev/gpiochip0");
    out.node("i2c", "/dev/i2c-1");
    const opened = openRadio(io, path, region);
    defer power.off();
    out.powered(&power);
    if (opened) |radio| {
        device = radio;
        defer device.close();
        out.line("antenna", "{s}", .{if (found.has_antenna_switch) "its switch is on" else "no switch answers at 0x43, as on the older cap"});
        out.line("chip", "SX1262, status 0x{X:0>2}", .{found.status});
        out.line("errors", "0x{X:0>4}, 0x0000 is well", .{found.errors});
        for (0..5) |_| {
            io.sleep(.fromMilliseconds(20), .awake) catch {};
            if (device.signal()) |dbm| out.line("signal", "{d} dBm at {d} kHz", .{ dbm, region.frequencyHz() / 1000 }) else |err| out.line("signal", "{t}", .{err});
        }
    } else |err| out.line("chip", "{t}, status 0x{X:0>2}, 0x2X is an SX1262", .{ err, found.status });
}

pub fn main(init: std.process.Init) !void {
    if (try kit.helper.serve(init, &.{.{ .name = kit.caps.step_name, .run = keepPower }})) return;
    const environment = init.environ_map;
    var seed_bytes: [8]u8 = undefined;
    init.io.random(&seed_bytes);
    const seed = std.mem.readInt(u64, &seed_bytes, .little);
    // A random name on the air, so that two copies can tell each other apart.
    const id: u16 = @truncate(seed | 1);
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    messages.file = .{ .io = init.io, .path = kit.paths.config(environment, "messages.conf", &path_buffer) };
    messages.saved = messages.file.load();
    if (environment.get("QUBIX_LORA_REGION")) |name| {
        messages.saved.region = airtime.Region.parse(name) orelse blk: {
            std.log.info("QUBIX_LORA_REGION: expected north-america, europe or australia", .{});
            break :blk messages.saved.region;
        };
    }

    const path = try init.arena.allocator().dupeSentinel(u8, environment.get("QUBIX_LORA_SPI") orelse (sx1262.Wiring{}).spi, 0);
    if (try kit.caps.Check.isAsked(init)) return check(init.io, path, messages.saved.region orelse .default, environment.get("PATH") orelse "");

    // After the radio is asleep.
    defer power.off();
    defer if (messages.link) |*link| if (link.radio == .device) device.close();
    if (environment.get("QUBIX_LORA_SIM")) |place| {
        // Nothing goes on the air, so there is no rule to ask about.
        const region: airtime.Region = messages.saved.region orelse .default;
        const settings = if (environment.get("QUBIX_LORA_SETTINGS")) |text| airtime.Settings.parse(text) catch blk: {
            std.log.info("QUBIX_LORA_SETTINGS: expected such as sf9-125", .{});
            break :blk region.settings();
        } else region.settings();
        if (simulatedRadio(init.io, environment, place, id, settings, region, seed)) |radio| {
            messages.link = .init(.{ .simulated = radio }, id, settings, region, seed);
        } else |err| std.log.info("can't use {s} for the simulated radio: {t}", .{ place, err });
    } else if (openRadio(init.io, path, messages.saved.region orelse .default)) |opened| {
        device = opened;
        messages.link = .init(.{ .device = &device }, id, (messages.saved.region orelse airtime.Region.default).settings(), messages.saved.region, seed);
    } else |err| messages.problem = problemOf(init.io, path, err);
    messages.clock = clock;
    messages.joinAll();
    sound.initFrom(init.io, environment);
    messages.sound = &sound;
    defer messages.close();
    try kit.run(init, &messages);
}

test {
    _ = @import("airtime.zig");
    _ = @import("channel.zig");
    _ = @import("codec.zig");
    _ = @import("frame.zig");
    _ = @import("link.zig");
    _ = @import("pages.zig");
    _ = @import("peer.zig");
    _ = @import("radio.zig");
    _ = @import("saved.zig");
    _ = @import("screen.zig");
    _ = @import("sim.zig");
    _ = @import("sx1262.zig");
    _ = @import("voice.zig");
}
