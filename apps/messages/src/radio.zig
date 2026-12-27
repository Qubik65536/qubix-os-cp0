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

    /// The next packet heard by now, copied into `buffer`. A radio that misses a look or two hears nothing meanwhile. An error says
    /// that it goes on failing, so nothing may be sent until `restart` succeeds.
    pub fn receive(self: Radio, now_ms: u64, buffer: *[frame.max_packet]u8) error{RadioFailed}!?[]const u8 {
        return switch (self) {
            inline else => |radio| radio.receive(now_ms, buffer),
        };
    }

    /// How strong the packet of the last `receive` came in, in dBm, if the radio said so.
    pub fn lastSignal(self: Radio) ?i16 {
        return switch (self) {
            inline else => |radio| radio.lastSignal(),
        };
    }

    /// Whether someone else is on the channel. A radio that doesn't say so may not send.
    pub fn channelBusy(self: Radio, now_ms: u64) error{RadioFailed}!bool {
        return switch (self) {
            inline else => |radio| radio.channelBusy(now_ms) catch error.RadioFailed,
        };
    }

    /// Changes to the frequency, the settings and the power of a plan. After an error the radio may have
    /// some of the new settings and some of the old ones, so nothing may be sent until `restart` succeeds.
    pub fn tune(self: Radio, plan: airtime.Plan) error{RadioFailed}!void {
        switch (self) {
            inline else => |radio| radio.tune(plan) catch return error.RadioFailed,
        }
    }

    /// Sets the radio up from its reset, as when the app opens.
    pub fn restart(self: Radio, plan: airtime.Plan) error{RadioFailed}!void {
        switch (self) {
            inline else => |radio| radio.restart(plan) catch return error.RadioFailed,
        }
    }

    /// Whether the last packet left the antenna, as far as the radio knows, once it isn't transmitting any more.
    pub fn wasSent(self: Radio) bool {
        return switch (self) {
            inline else => |radio| radio.wasSent(),
        };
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
            // Its memory holds one packet, which has to be read before the next one comes. A part of speech is over in 20 ms.
            .sub_ghz => |radio| if (radio.transmitting(now_ms)) 5 else if (radio.isHearing() or radio.traffic.plan.modem.sub_ghz.speed != .texts) 20 else 50,
        };
    }
};
