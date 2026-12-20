//! Where the listener's samples come from: a recording played back, or the CC1101 radio. Each
//! tick the listener asks for the channels it listens to; the others get no sample.

const std = @import("std");
const recording = @import("recording.zig");
const cc1101 = @import("cc1101.zig");

pub const max_channels = recording.max_channels;

/// The channels of the radio when no recording names them.
pub const default_channels = [_]u32{ 433_220, 433_420, 433_620, 433_820, 433_920, 434_120 };

pub const Radio = union(enum) {
    none,
    recorded: *recording.Playback,
    cc1101: *cc1101.Radio,

    pub fn channels(self: Radio) []const u32 {
        return switch (self) {
            .none => &.{},
            .recorded => |playback| playback.channels(),
            .cc1101 => &default_channels,
        };
    }

    /// Samples the channels in `listen` for the time that passed.
    pub fn sample(self: Radio, elapsed_ms: u32, listen: []const bool, frame: *recording.Frame) void {
        switch (self) {
            .none => frame.* = .{},
            .recorded => |playback| {
                playback.advance(elapsed_ms, frame);
                for (listen, 0..) |on, channel| {
                    if (!on) frame.dbm[channel] = null;
                }
            },
            .cc1101 => |radio| {
                frame.* = .{};
                for (default_channels, 0..) |khz, channel| {
                    if (channel < listen.len and listen[channel]) frame.dbm[channel] = radio.measure(khz) catch null;
                }
            },
        }
    }
};

test "a recording gives samples only for the channels listened to" {
    var playback: recording.Playback = .init(try recording.Recording.init(recording.sample));
    const radio: Radio = .{ .recorded = &playback };
    try std.testing.expectEqual(6, radio.channels().len);
    var frame: recording.Frame = .{};
    radio.sample(100, &.{ false, false, false, false, true, false }, &frame);
    try std.testing.expect(frame.dbm[4] != null);
    try std.testing.expectEqual(null, frame.dbm[0]);
    (Radio{ .none = {} }).sample(100, &.{true}, &frame);
    try std.testing.expectEqual(null, frame.dbm[0]);
}
