//! Where infrared goes out and comes in: the LIRC devices of Linux, a simulation for the
//! emulator and the tests, or nothing.
//!
//! The simulation plays a file of recorded timings when learning, as if someone pressed the
//! buttons of a remote, and records what it is asked to send.

const std = @import("std");
const timings = @import("timings.zig");
const lirc = @import("lirc.zig");

/// The simulated remote is pressed this long after learning starts.
const lead_in_us = 300_000;
/// The most frames read in one go, so that a long pause can't stall the app.
const max_frames_per_poll = 64;

pub const Simulated = struct {
    /// The recording, as mode2 samples. It starts again at the end.
    samples: []const u32 = &.{},
    at: usize = 0,
    /// Microseconds of the recording due to arrive; negative until the remote is pressed.
    due_us: i64 = 0,
    sends: usize = 0,
    last: [timings.max_timings]u32 = undefined,
    last_len: usize = 0,
    last_carrier_hz: u32 = 0,
    /// A file that gets each frame sent, in the text form, so that it can be read back.
    log_path: ?[]const u8 = null,
    log_text: [1 << 16]u8 = undefined,
    log_len: usize = 0,

    pub fn lastSent(self: *const Simulated) []const u32 {
        return self.last[0..self.last_len];
    }

    fn record(self: *Simulated, io: std.Io, frame: []const u32, carrier_hz: u32) void {
        self.sends += 1;
        @memcpy(self.last[0..frame.len], frame);
        self.last_len = frame.len;
        self.last_carrier_hz = carrier_hz;
        const path = self.log_path orelse return;
        var writer: std.Io.Writer = .fixed(self.log_text[self.log_len..]);
        writer.print("carrier {d} ", .{carrier_hz}) catch return;
        timings.write(&writer, frame) catch return;
        // The gap after it ends the frame when the file is read back.
        writer.print(" -{d}\n", .{2 * timings.gap_us}) catch return;
        self.log_len += writer.buffered().len;
        std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = self.log_text[0..self.log_len] }) catch |err|
            std.log.info("can't write {s}: {t}", .{ path, err });
    }

    fn poll(self: *Simulated, elapsed_ms: u32, assembler: *timings.Assembler) bool {
        if (self.samples.len == 0) return false;
        self.due_us += @as(i64, elapsed_ms) * 1000;
        for (0..self.samples.len + 1) |_| {
            if (self.at == self.samples.len) {
                // Between two plays of the recording the remote is quiet.
                self.at = 0;
                if (assembler.feed(timings.sample(.timeout, 0))) return true;
            }
            const value = self.samples[self.at];
            const takes: i64 = switch (timings.kindOf(value)) {
                .pulse, .space, .timeout => value & timings.value_mask,
                else => 0,
            };
            if (takes > self.due_us) return false;
            self.due_us -= takes;
            self.at += 1;
            if (assembler.feed(value)) return true;
        }
        return false;
    }
};

pub const Port = union(enum) {
    none,
    simulated: *Simulated,
    lirc: *lirc.Device,

    pub fn canSend(self: Port) bool {
        return switch (self) {
            .none => false,
            .simulated => true,
            .lirc => |device| device.transmitter != null,
        };
    }

    pub fn canLearn(self: Port) bool {
        return switch (self) {
            .none => false,
            .simulated => |simulated| simulated.samples.len > 0,
            .lirc => |device| device.receiver != null,
        };
    }

    /// Sends one frame: pulses at even places, spaces at odd ones.
    pub fn send(self: Port, io: std.Io, frame: []const u32, carrier_hz: u32) !void {
        switch (self) {
            .none => return error.NoTransmitter,
            .simulated => |simulated| simulated.record(io, frame, carrier_hz),
            .lirc => |device| try device.send(frame, carrier_hz),
        }
    }

    /// Starts learning: what arrived before is forgotten.
    pub fn listen(self: Port, assembler: *timings.Assembler) void {
        assembler.reset();
        switch (self) {
            .none => {},
            .simulated => |simulated| simulated.due_us = -lead_in_us,
            .lirc => |device| device.listen(assembler),
        }
    }

    /// Passes what arrived in the time that passed to the assembler. Returns true when a frame
    /// is complete; calling again with no time goes on with the rest.
    pub fn poll(self: Port, elapsed_ms: u32, assembler: *timings.Assembler) bool {
        return switch (self) {
            .none => false,
            .simulated => |simulated| simulated.poll(elapsed_ms, assembler),
            .lirc => |device| device.poll(elapsed_ms, assembler),
        };
    }

    pub const max_frames = max_frames_per_poll;
};

var test_simulated: Simulated = .{};

test "the simulation plays its recording in time, frame by frame, and again from the start" {
    var buffer: [16]u32 = undefined;
    test_simulated = .{ .samples = try timings.parse("+9000 -2250 +560 -50000 +2400 -600 +600 -600 +1200", &buffer) };
    const port: Port = .{ .simulated = &test_simulated };
    var assembler: timings.Assembler = .{};
    port.listen(&assembler);
    try std.testing.expect(!port.poll(250, &assembler));
    try std.testing.expect(!port.poll(50, &assembler));
    try std.testing.expect(port.poll(70, &assembler)); // the end of the gap after the first frame
    try std.testing.expectEqual(3, assembler.frame().len);
    try std.testing.expect(port.poll(10, &assembler)); // ended by the restart
    try std.testing.expectEqual(5, assembler.frame().len);
    try std.testing.expect(!port.poll(20, &assembler)); // in the gap after the frame
    try std.testing.expect(port.poll(30, &assembler));
    try std.testing.expectEqual(3, assembler.frame().len);
}

test "the simulation records what it sends, and nothing can't send" {
    test_simulated = .{};
    const port: Port = .{ .simulated = &test_simulated };
    try port.send(std.testing.io, &.{ 9000, 2250, 560 }, 38_000);
    try std.testing.expectEqual(1, test_simulated.sends);
    try std.testing.expectEqualSlices(u32, &.{ 9000, 2250, 560 }, test_simulated.lastSent());
    try std.testing.expect(!port.canLearn());
    const none: Port = .none;
    try std.testing.expect(!none.canSend() and !none.canLearn());
    try std.testing.expectError(error.NoTransmitter, none.send(std.testing.io, &.{1}, 38_000));
}
