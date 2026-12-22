//! The speech codec: Codec 2 at 1,300 bit/s, through the programs c2enc and c2dec of Debian's
//! package codec2. They run beside the app and hand over a frame of 40 ms at a time.
//!
//! A frame is 52 bits. The programs give each one 7 bytes, whose last 4 bits are empty. A packet
//! holds four frames without those gaps, in 26 bytes.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

/// Samples a second, mono.
pub const rate = 8000;
pub const frame_samples = 320;
pub const frames_per_packet = 4;
pub const packet_samples = frames_per_packet * frame_samples;
pub const packet_ms = packet_samples * 1000 / rate;
pub const packet_bytes = 26;

pub const Frame = [7]u8;
/// What the encoder makes of silence.
pub const silence: Frame = .{ 0x00, 0x40, 0x02, 0x57, 0x5d, 0xdf, 0x20 };

pub const encoder_name = "c2enc";
pub const decoder_name = "c2dec";
const mode = "1300";

/// Puts four frames into the bytes of a packet, one right after the other.
pub fn pack(frames: *const [frames_per_packet]Frame) [packet_bytes]u8 {
    var bits: u208 = 0;
    for (frames) |frame| bits = bits << 52 | std.mem.readInt(u56, &frame, .big) >> 4;
    var bytes: [packet_bytes]u8 = undefined;
    std.mem.writeInt(u208, &bytes, bits, .big);
    return bytes;
}

pub fn unpack(bytes: *const [packet_bytes]u8) [frames_per_packet]Frame {
    var bits = std.mem.readInt(u208, bytes, .big);
    var frames: [frames_per_packet]Frame = undefined;
    var index: usize = frames_per_packet;
    while (index > 0) {
        index -= 1;
        std.mem.writeInt(u56, &frames[index], @as(u56, @as(u52, @truncate(bits))) << 4, .big);
        bits >>= 52;
    }
    return frames;
}

/// Whether both programs are in one of the folders of `path`, the value of PATH.
pub fn isInstalled(io: std.Io, path: []const u8) bool {
    if (builtin.os.tag == .windows) return false;
    for ([_][]const u8{ encoder_name, decoder_name }) |name| {
        var folders = std.mem.tokenizeScalar(u8, path, ':');
        while (folders.next()) |folder| {
            var buffer: [1024]u8 = undefined;
            const program = std.fmt.bufPrint(&buffer, "{s}/{s}", .{ folder, name }) catch continue;
            if (std.Io.Dir.cwd().access(io, program, .{ .execute = true })) |_| break else |_| {}
        } else return false;
    }
    return true;
}

pub const Error = error{CodecStopped};

/// Hands bytes to a program that reads at once what it gets. One that doesn't is stuck, and the
/// screen must not wait for it.
fn give(command: *kit.Command, bytes: []const u8) Error!void {
    if (command.room() != .ready) return error.CodecStopped;
    command.write(bytes) catch return error.CodecStopped;
}

/// Stands in for the codec in the tests, without a program: a frame keeps only how loud it is.
const Imitation = struct {
    peak: u16 = 0,
    samples: usize = 0,
    /// The loudness of each frame that hasn't been read.
    levels: [256]u16 = undefined,
    start: usize = 0,
    count: usize = 0,

    fn push(self: *Imitation, level: u16) void {
        self.levels[(self.start + self.count) % self.levels.len] = level;
        self.count += 1;
    }

    fn pop(self: *Imitation) ?u16 {
        if (self.count == 0) return null;
        defer self.start = (self.start + 1) % self.levels.len;
        self.count -= 1;
        return self.levels[self.start];
    }
};

pub const Kind = enum { programs, imitation };
const Engine = union(Kind) { programs: kit.Command, imitation: Imitation };

/// Samples in, frames out.
pub const Encoder = struct {
    engine: Engine,
    /// A frame of which only a part has come.
    partial: Frame = undefined,
    partial_len: usize = 0,

    pub fn start(io: std.Io, kind: Kind) !Encoder {
        return .{ .engine = switch (kind) {
            .programs => .{ .programs = try .start(io, &.{ encoder_name, mode, "-", "-" }, .{ .input = true }) },
            .imitation => .{ .imitation = .{} },
        } };
    }

    pub fn write(self: *Encoder, samples: []const i16) Error!void {
        switch (self.engine) {
            .programs => |*command| {
                var bytes: [2 * frame_samples]u8 = undefined;
                var at: usize = 0;
                while (at < samples.len) : (at += frame_samples) {
                    try give(command, kit.wav.encode(samples[at..@min(samples.len, at + frame_samples)], &bytes));
                }
            },
            .imitation => |*imitation| for (samples) |sample| {
                imitation.peak = @max(imitation.peak, @abs(sample));
                imitation.samples += 1;
                if (imitation.samples % frame_samples > 0) continue;
                imitation.push(imitation.peak);
                imitation.peak = 0;
            },
        }
    }

    /// No more samples come: the program writes what is left and ends.
    pub fn finish(self: *Encoder) void {
        if (self.engine == .programs) self.engine.programs.closeInput();
    }

    /// The next frame, or null while there is none yet.
    pub fn read(self: *Encoder) Error!?Frame {
        switch (self.engine) {
            .programs => |*command| {
                self.partial_len += command.read(self.partial[self.partial_len..]) catch return error.CodecStopped;
                if (self.partial_len < self.partial.len) return null;
                self.partial_len = 0;
                return self.partial;
            },
            .imitation => |*imitation| {
                var frame: Frame = @splat(0);
                std.mem.writeInt(u16, frame[0..2], imitation.pop() orelse return null, .big);
                return frame;
            },
        }
    }

    pub fn close(self: *Encoder) void {
        if (self.engine == .programs) self.engine.programs.stop();
    }
};

/// Frames in, samples out.
pub const Decoder = struct {
    engine: Engine,
    /// The first byte of a sample whose second one hasn't come.
    odd: ?u8 = null,

    pub fn start(io: std.Io, kind: Kind) !Decoder {
        return .{ .engine = switch (kind) {
            .programs => .{ .programs = try .start(io, &.{ decoder_name, mode, "-", "-" }, .{ .input = true }) },
            .imitation => .{ .imitation = .{} },
        } };
    }

    pub fn write(self: *Decoder, frame: Frame) Error!void {
        switch (self.engine) {
            .programs => |*command| try give(command, &frame),
            .imitation => |*imitation| imitation.push(std.mem.readInt(u16, frame[0..2], .big)),
        }
    }

    /// Samples that are ready, none while there are none. `out` holds at least a frame.
    pub fn read(self: *Decoder, out: []i16) Error![]const i16 {
        switch (self.engine) {
            .programs => |*command| {
                var bytes: [2 * packet_samples]u8 = undefined;
                var length: usize = 0;
                if (self.odd) |byte| {
                    bytes[0] = byte;
                    length = 1;
                }
                length += command.read(bytes[length..@min(bytes.len, 2 * out.len)]) catch return error.CodecStopped;
                const count = length / 2;
                for (out[0..count], 0..) |*sample, index| sample.* = std.mem.readInt(i16, bytes[2 * index ..][0..2], .little);
                self.odd = if (length % 2 == 1) bytes[length - 1] else null;
                return out[0..count];
            },
            .imitation => |*imitation| {
                const level: i16 = @intCast(@min(imitation.pop() orelse return out[0..0], std.math.maxInt(i16)));
                for (out[0..frame_samples], 0..) |*sample, index| sample.* = if (index / 16 % 2 == 0) level else -level;
                return out[0..frame_samples];
            },
        }
    }

    pub fn close(self: *Decoder) void {
        if (self.engine == .programs) self.engine.programs.stop();
    }
};

test "four frames fill 26 bytes and come back" {
    var frames: [frames_per_packet]Frame = undefined;
    var prng: std.Random.DefaultPrng = .init(0xc2);
    for (0..100) |_| {
        for (&frames) |*frame| {
            prng.random().bytes(frame);
            frame[6] &= 0xF0;
        }
        try std.testing.expectEqual(frames, unpack(&pack(&frames)));
    }
    // The bits stay in the codec's order, without the four empty ones.
    try std.testing.expectEqualSlices(u8, &.{ 0x00, 0x40, 0x02, 0x57, 0x5d, 0xdf, 0x20, 0x04, 0x00 }, pack(&@splat(silence))[0..9]);
}

test "both programs have to be there, and able to run" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPath(io, &buffer)];
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "/no/such/folder:{s}", .{folder});
    try directory.dir.writeFile(io, .{ .sub_path = encoder_name, .data = "#!/bin/sh\n", .flags = .{ .permissions = .executable_file } });
    try std.testing.expect(!isInstalled(io, path));
    try directory.dir.writeFile(io, .{ .sub_path = decoder_name, .data = "not a program" });
    try std.testing.expect(!isInstalled(io, path));
    try directory.dir.deleteFile(io, decoder_name);
    try directory.dir.writeFile(io, .{ .sub_path = decoder_name, .data = "#!/bin/sh\n", .flags = .{ .permissions = .executable_file } });
    try std.testing.expect(isInstalled(io, path));
    try std.testing.expect(!isInstalled(io, ""));
}

test "a program's frames and samples are put together from any pieces" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    // cat stands in for the codec: what goes in comes out.
    var encoder: Encoder = .{ .engine = .{ .programs = try .start(io, &.{"cat"}, .{ .input = true }) } };
    defer encoder.close();
    // Five samples are ten bytes: one frame and three bytes of the next.
    try encoder.write(&.{ 0x0201, 0x0403, 0x0605, 0x0807, 0x0a09 });
    var frame: ?Frame = null;
    while (frame == null) frame = try encoder.read();
    try std.testing.expectEqual(Frame{ 1, 2, 3, 4, 5, 6, 7 }, frame.?);
    try std.testing.expectEqual(null, try encoder.read());
    encoder.finish();
    while (encoder.read()) |more| try std.testing.expectEqual(null, more) else |err| try std.testing.expectEqual(error.CodecStopped, err);

    var decoder: Decoder = .{ .engine = .{ .programs = try .start(io, &.{"cat"}, .{ .input = true }) } };
    defer decoder.close();
    try decoder.write(.{ 1, 0, 2, 0, 3, 0, 4 });
    try decoder.write(.{ 0, 5, 0, 6, 0, 7, 0 });
    var samples: [8]i16 = undefined;
    var count: usize = 0;
    while (count < 7) count += (try decoder.read(samples[count..])).len;
    try std.testing.expectEqualSlices(i16, &.{ 1, 2, 3, 4, 5, 6, 7 }, samples[0..count]);
}
