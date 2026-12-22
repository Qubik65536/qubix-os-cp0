//! The radio as Messages uses it: send a frame, hear frames, and sense a busy channel. The
//! simulated radio stands in for the cap in the emulator and the tests.

const std = @import("std");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");
const sim = @import("sim.zig");
const sx1262 = @import("sx1262.zig");

/// The kind of radio, which stands in the title of every page. The CC1101 cap uses other signals in some of the same
/// bands, and the two can't hear each other.
pub const label = "LoRa";

pub const SendError = error{ Transmitting, RadioFailed };

pub const Radio = union(enum) {
    simulated: *sim.Sim,
    device: *sx1262.Device,

    /// Starts sending a frame. It is on the air for its time on air from `now_ms`.
    pub fn send(self: Radio, bytes: []const u8, now_ms: u64) SendError!void {
        switch (self) {
            inline else => |radio| try radio.send(bytes, now_ms),
        }
    }

    /// The next frame heard by now, copied into `buffer`.
    pub fn receive(self: Radio, now_ms: u64, buffer: *[frame.max_packet]u8) ?[]const u8 {
        return switch (self) {
            inline else => |radio| radio.receive(now_ms, buffer),
        };
    }

    /// Whether someone else is on the channel, by channel activity detection.
    pub fn channelBusy(self: Radio, now_ms: u64) bool {
        return switch (self) {
            inline else => |radio| radio.channelBusy(now_ms),
        };
    }

    /// Changes to the frequency and the settings of a region.
    pub fn tune(self: Radio, region: airtime.Region) !void {
        switch (self) {
            .simulated => |radio| radio.settings = region.settings(),
            .device => |radio| try radio.tune(region.settings(), region.frequencyHz()),
        }
    }

    pub fn transmitting(self: Radio, now_ms: u64) bool {
        return switch (self) {
            inline else => |radio| radio.transmitting(now_ms),
        };
    }
};
