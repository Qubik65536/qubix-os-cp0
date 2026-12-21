//! Messages: short texts and push-to-talk between two devices, over the LoRa cap.
//!
//! The radio comes from the environment:
//!
//!     QUBIX_LORA_SIM=peer        a simulated peer in this process, which texts and talks
//!     QUBIX_LORA_SIM=<folder>    copies of the app that share the folder hear each other
//!     QUBIX_LORA_FAULTS=loss=20,late=500,busy=10    trouble for the simulated link
//!     QUBIX_LORA_SPI=/dev/spidev0.1    the cap's SX1262 (untested; it listens only)
//!     QUBIX_LORA_REGION=eu868 or us915    the airtime rules, eu868 by default
//!     QUBIX_LORA_SETTINGS=sf9-125    the spreading factor and bandwidth in kHz, sf7-250 by default

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const links = @import("link.zig");
const Messages = @import("screen.zig").Messages;
const Peer = @import("peer.zig").Peer;
const sim = @import("sim.zig");
const sx1262 = @import("sx1262.zig");

/// The design's simulation example by default: SF7 at 250 kHz, coding rate 4/5, preamble 8.
var settings: airtime.Settings = .{};

// Too large for the stack, with the conversation. The radios must stay in place, since the
// links point to them.
var messages: Messages = .{};
var air: sim.Air = .{};
var simulated: sim.Sim = undefined;
var folder: sim.Folder = undefined;
var peer: Peer = undefined;
var device: sx1262.Device = undefined;

fn simulatedRadio(io: std.Io, environment: *const std.process.Environ.Map, place: []const u8, id: u16, seed: u64) !*sim.Sim {
    const faults = if (environment.get("QUBIX_LORA_FAULTS")) |text| sim.Faults.parse(text) catch blk: {
        std.log.info("QUBIX_LORA_FAULTS: expected loss=20,late=500,busy=10", .{});
        break :blk sim.Faults{};
    } else sim.Faults{};
    if (std.mem.eql(u8, place, "peer")) {
        simulated = .init(.{ .memory = .{ .air = &air, .side = 0 } }, settings, faults, seed);
        peer.init(&air, id +% 1, settings, .eu868, faults, seed +% 1);
        messages.peer = &peer;
    } else {
        folder = try sim.Folder.open(io, place, id);
        simulated = .init(.{ .folder = &folder }, settings, faults, seed);
    }
    return &simulated;
}

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    var seed_bytes: [8]u8 = undefined;
    init.io.random(&seed_bytes);
    const seed = std.mem.readInt(u64, &seed_bytes, .little);
    // A random name on the air, so that two copies can tell each other apart.
    const id: u16 = @truncate(seed | 1);
    if (environment.get("QUBIX_LORA_SETTINGS")) |text| settings = airtime.Settings.parse(text) catch blk: {
        std.log.info("QUBIX_LORA_SETTINGS: expected such as sf9-125, using sf7-250", .{});
        break :blk .{};
    };
    const region: airtime.Region = if (environment.get("QUBIX_LORA_REGION")) |name| std.meta.stringToEnum(airtime.Region, name) orelse blk: {
        std.log.info("QUBIX_LORA_REGION: expected eu868 or us915, using eu868", .{});
        break :blk .eu868;
    } else .eu868;

    if (environment.get("QUBIX_LORA_SIM")) |place| {
        if (simulatedRadio(init.io, environment, place, id, seed)) |radio| {
            messages.link = .init(.{ .simulated = radio }, id, settings, region, seed);
        } else |err| std.log.info("can't use {s} for the simulated radio: {t}", .{ place, err });
    } else if (environment.get("QUBIX_LORA_SPI")) |spi| {
        const path = try init.arena.allocator().dupeSentinel(u8, spi, 0);
        if (sx1262.Device.open(.{ .spi = path }, settings, region.frequencyHz())) |opened| {
            device = opened;
            messages.link = .init(.{ .device = &device }, id, settings, region, seed);
        } else |err| std.log.info("no LoRa radio on {s}: {t}", .{ spi, err });
    }
    try kit.run(init, &messages);
}

test {
    _ = @import("airtime.zig");
    _ = @import("frame.zig");
    _ = @import("link.zig");
    _ = @import("peer.zig");
    _ = @import("radio.zig");
    _ = @import("screen.zig");
    _ = @import("sim.zig");
    _ = @import("sx1262.zig");
}
