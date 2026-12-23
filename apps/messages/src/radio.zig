//! The radio as Messages uses it: send a packet, hear packets, and sense a busy channel. The
//! simulated radio stands in for a cap in the emulator and the tests.

const std = @import("std");
const airtime = @import("airtime.zig");
const cc1101 = @import("cc1101.zig");
const frame = @import("frame.zig");
const sim = @import("sim.zig");
const sx1262 = @import("sx1262.zig");

pub const SendError = error{ Transmitting, RadioFailed };

pub const Radio = union(enum) {
    simulated: *sim.Sim,
    lora: *sx1262.Device,
    sub_ghz: *cc1101.Device,

    /// Starts sending a packet. It is on the air for its time on air from `now_ms`.
    pub fn send(self: Radio, bytes: []const u8, now_ms: u64) SendError!void {
        switch (self) {
            inline else => |radio| try radio.send(bytes, now_ms),
        }
    }

    /// The next packet heard by now, copied into `buffer`.
    pub fn receive(self: Radio, now_ms: u64, buffer: *[frame.max_packet]u8) ?[]const u8 {
        return switch (self) {
            inline else => |radio| radio.receive(now_ms, buffer),
        };
    }

    /// Whether someone else is on the channel.
    pub fn channelBusy(self: Radio, now_ms: u64) bool {
        return switch (self) {
            inline else => |radio| radio.channelBusy(now_ms),
        };
    }

    /// Changes to the frequency, the settings and the power of a plan. Nothing may be going out.
    pub fn tune(self: Radio, plan: airtime.Plan) !void {
        switch (self) {
            .simulated => |radio| radio.tune(plan),
            inline else => |radio| try radio.tune(plan),
        }
    }

    pub fn transmitting(self: Radio, now_ms: u64) bool {
        return switch (self) {
            inline else => |radio| radio.transmitting(now_ms),
        };
    }

    /// How soon the app should look at the radio again.
    pub fn lookAgainMs(self: Radio, now_ms: u64) u32 {
        return switch (self) {
            .simulated => 50,
            // After a packet the chip listens again only when the app looks.
            .lora => |radio| if (radio.transmitting(now_ms)) 5 else 50,
            // Its memory holds one packet, which has to be read before the next one comes.
            .sub_ghz => |radio| if (radio.transmitting(now_ms)) 5 else if (radio.isHearing()) 20 else 50,
        };
    }
};
