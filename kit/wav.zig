//! WAV files: the RIFF header of 16-bit PCM, read and written. Apps save mono files, and
//! read any 16-bit PCM file, mono or stereo.

const std = @import("std");

/// The size of the header that this file writes: RIFF, the format and the start of the data.
pub const header_size = 44;

pub const Error = error{ NotWav, NotPcm, NoData };

/// What a WAV file holds, and where.
pub const Info = struct {
    rate: u32,
    channels: u16,
    /// Where the samples start, in bytes from the start of the file.
    data_start: usize,
    /// The bytes of samples. Never more than the file has, so a file cut short still plays.
    data_size: usize,

    /// The number of frames: one sample of each channel.
    pub fn frames(self: Info) usize {
        return self.data_size / (2 * @as(usize, self.channels));
    }

    pub fn durationMs(self: Info) u64 {
        return @as(u64, self.frames()) * 1000 / self.rate;
    }

    /// One frame as a mono sample: the channels averaged. The bytes are the whole file.
    pub fn sample(self: Info, bytes: []const u8, frame: usize) i16 {
        const start = self.data_start + frame * 2 * @as(usize, self.channels);
        var sum: i32 = 0;
        for (0..self.channels) |channel| sum += std.mem.readInt(i16, bytes[start + channel * 2 ..][0..2], .little);
        return @intCast(@divTrunc(sum, self.channels));
    }
};

/// The highest rate that a header can have: it also says the bytes of a second, in 32 bits. `parse` gives none above it.
fn highestRate(channels: u16) u32 {
    return std.math.maxInt(u32) / (2 * @as(u32, channels));
}

/// The header of a mono 16-bit file with this many bytes of samples.
pub fn header(rate: u32, data_size: u32) [header_size]u8 {
    return headerOf(rate, 1, data_size);
}

/// The header of a 16-bit file with this many channels and bytes of samples.
pub fn headerOf(rate: u32, channels: u16, data_size: u32) [header_size]u8 {
    var bytes: [header_size]u8 = undefined;
    @memcpy(bytes[0..4], "RIFF");
    std.mem.writeInt(u32, bytes[4..8], 36 +| data_size, .little);
    @memcpy(bytes[8..16], "WAVEfmt ");
    std.mem.writeInt(u32, bytes[16..20], 16, .little);
    std.mem.writeInt(u16, bytes[20..22], 1, .little); // PCM
    std.mem.writeInt(u16, bytes[22..24], channels, .little);
    std.mem.writeInt(u32, bytes[24..28], rate, .little);
    std.mem.writeInt(u32, bytes[28..32], rate * 2 * channels, .little); // bytes a second
    std.mem.writeInt(u16, bytes[32..34], 2 * channels, .little); // bytes a frame
    std.mem.writeInt(u16, bytes[34..36], 16, .little);
    @memcpy(bytes[36..40], "data");
    std.mem.writeInt(u32, bytes[40..44], data_size, .little);
    return bytes;
}

/// Reads the header. `head` is the start of the file, at least up to the data chunk, and
/// `file_size` its whole size. A data size of 0 or one past the end means "to the end": a
/// recording that was cut short before its header was written.
pub fn parse(head: []const u8, file_size: u64) Error!Info {
    if (head.len < 12 or !std.mem.eql(u8, head[0..4], "RIFF") or !std.mem.eql(u8, head[8..12], "WAVE")) return error.NotWav;
    var format: ?struct { rate: u32, channels: u16 } = null;
    var at: usize = 12;
    while (at + 8 <= head.len) {
        const id = head[at..][0..4];
        const size = std.mem.readInt(u32, head[at + 4 ..][0..4], .little);
        const body = at + 8;
        if (std.mem.eql(u8, id, "fmt ")) {
            if (size < 16 or body + 16 > head.len) return error.NotWav;
            var tag = std.mem.readInt(u16, head[body..][0..2], .little);
            // WAVE_FORMAT_EXTENSIBLE names the real format in its sub-format.
            if (tag == 0xFFFE and size >= 26 and body + 26 <= head.len) tag = std.mem.readInt(u16, head[body + 24 ..][0..2], .little);
            const channels = std.mem.readInt(u16, head[body + 2 ..][0..2], .little);
            const rate = std.mem.readInt(u32, head[body + 4 ..][0..4], .little);
            const bits = std.mem.readInt(u16, head[body + 14 ..][0..2], .little);
            if (tag != 1 or bits != 16 or channels == 0 or channels > 2 or rate == 0) return error.NotPcm;
            // Only a damaged file has such a rate, and no copy of it could say the same.
            if (rate > highestRate(channels)) return error.NotPcm;
            format = .{ .rate = rate, .channels = channels };
        } else if (std.mem.eql(u8, id, "data")) {
            const found = format orelse return error.NotWav;
            if (body > file_size) return error.NoData;
            const rest: u64 = file_size - body;
            const declared: u64 = if (size == 0) rest else size;
            const frame: u64 = 2 * @as(u64, found.channels);
            const data_size = @min(declared, rest) / frame * frame;
            return .{ .rate = found.rate, .channels = found.channels, .data_start = body, .data_size = @intCast(data_size) };
        }
        // Chunks of an odd size are padded to an even one.
        at = body + size + (size & 1);
    }
    return error.NoData;
}

/// Writes samples as little-endian bytes, as WAV files and S16_LE want them. Returns the bytes
/// written: two a sample.
pub fn encode(samples: []const i16, bytes: []u8) []u8 {
    for (samples, 0..) |value, index| std.mem.writeInt(i16, bytes[index * 2 ..][0..2], value, .little);
    return bytes[0 .. samples.len * 2];
}

/// Writes the header and the samples of a mono file into an empty one, a piece at a time.
pub fn writeTo(io: std.Io, file: std.Io.File, rate: u32, samples: []const i16) !void {
    if (samples.len > (std.math.maxInt(u32) - 36) / 2) return error.FileTooBig;
    var buffer: [8192]u8 = undefined;
    var writer = file.writer(io, &buffer);
    const out = &writer.interface;
    out.writeAll(&header(rate, @intCast(samples.len * 2))) catch return writer.err orelse error.WriteFailed;
    var bytes: [4096]u8 = undefined;
    var at: usize = 0;
    while (at < samples.len) {
        const piece = samples[at..@min(samples.len, at + bytes.len / 2)];
        out.writeAll(encode(piece, &bytes)) catch return writer.err orelse error.WriteFailed;
        at += piece.len;
    }
    out.flush() catch return writer.err orelse error.WriteFailed;
}

/// Writes a mono file of samples.
pub fn writeFile(io: std.Io, path: []const u8, rate: u32, samples: []const i16) !void {
    const file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    try writeTo(io, file, rate, samples);
}

test "a header that is written reads back" {
    var file: [header_size + 8]u8 = undefined;
    file[0..header_size].* = header(16000, 8);
    _ = encode(&.{ 1, -2, 300, -32768 }, file[header_size..]);
    const info = try parse(&file, file.len);
    try std.testing.expectEqual(16000, info.rate);
    try std.testing.expectEqual(1, info.channels);
    try std.testing.expectEqual(header_size, info.data_start);
    try std.testing.expectEqual(4, info.frames());
    try std.testing.expectEqual(-32768, info.sample(&file, 3));
    try std.testing.expectEqual(300, info.sample(&file, 2));
}

test "stereo is mixed to mono, other chunks are skipped and a short file is clamped" {
    var file: [128]u8 = @splat(0);
    @memcpy(file[0..12], "RIFF\x00\x00\x00\x00WAVE");
    // A LIST chunk of odd size first, with its pad byte.
    @memcpy(file[12..20], "LIST\x03\x00\x00\x00");
    var at: usize = 20 + 4;
    @memcpy(file[at..][0..8], "fmt \x10\x00\x00\x00");
    std.mem.writeInt(u16, file[at + 8 ..][0..2], 1, .little);
    std.mem.writeInt(u16, file[at + 10 ..][0..2], 2, .little);
    std.mem.writeInt(u32, file[at + 12 ..][0..4], 48000, .little);
    std.mem.writeInt(u16, file[at + 22 ..][0..2], 16, .little);
    at += 24;
    @memcpy(file[at..][0..4], "data");
    std.mem.writeInt(u32, file[at + 4 ..][0..4], 1000, .little); // more than there is
    std.mem.writeInt(i16, file[at + 8 ..][0..2], 100, .little);
    std.mem.writeInt(i16, file[at + 10 ..][0..2], -50, .little);
    const end = at + 8 + 8; // two frames
    const info = try parse(file[0..end], end);
    try std.testing.expectEqual(2, info.channels);
    try std.testing.expectEqual(48000, info.rate);
    try std.testing.expectEqual(2, info.frames());
    try std.testing.expectEqual(25, info.sample(&file, 0));
}

test "a header never patched means the samples run to the end" {
    var file: [header_size + 6]u8 = undefined;
    file[0..header_size].* = header(16000, 0);
    const info = try parse(&file, file.len);
    try std.testing.expectEqual(3, info.frames());
}

test "a rate whose bytes of a second don't fit in the header is refused" {
    for ([_]u16{ 1, 2 }) |channels| {
        const highest = highestRate(channels);
        var file: [header_size + 4]u8 = @splat(0);
        file[0..header_size].* = headerOf(highest, channels, 4);
        const info = try parse(&file, file.len);
        try std.testing.expectEqual(highest, info.rate);
        try std.testing.expectEqualSlices(u8, file[0..header_size], &headerOf(info.rate, info.channels, 4));
        // One more, and a good rate with its top bit set.
        for ([_]u32{ highest + 1, 16000 | 1 << 31, std.math.maxInt(u32) }) |rate| {
            std.mem.writeInt(u32, file[24..28], rate, .little);
            try std.testing.expectError(error.NotPcm, parse(&file, file.len));
        }
    }
}

test "a damaged file in place of the microphone is said, and gives no samples" {
    const audio = @import("audio.zig");
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var file = header(16000, 4) ++ [4]u8{ 1, 0, 2, 0 };
    var path_buffer: [std.Io.Dir.max_path_bytes + 16]u8 = undefined;
    var folder: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const root = folder[0..try directory.dir.realPathFile(io, ".", &folder)];
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/sound.wav", .{root});
    for ([_]u8{ 0, 0x80 }) |top| {
        file[27] = top;
        try directory.dir.writeFile(io, .{ .sub_path = "sound.wav", .data = &file });
        var room: [128]u8 = undefined;
        var input = audio.openSpec(io, path, null, 16000, &room);
        defer input.close();
        var samples: [16]i16 = undefined;
        try std.testing.expectEqual(top == 0, input.problem == null);
        try std.testing.expectEqual(if (top == 0) samples.len else 0, input.read(1, &samples));
    }
}

test "a file of samples is written and reads back" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const root = folder[0..try directory.dir.realPathFile(io, ".", &folder)];
    var path: [1100]u8 = undefined;
    var samples: [5000]i16 = undefined;
    for (&samples, 0..) |*value, index| value.* = @intCast(@as(i32, @intCast(index)) - 2500);
    try writeFile(io, try std.fmt.bufPrint(&path, "{s}/ramp.wav", .{root}), 22050, &samples);
    var contents: [header_size + samples.len * 2]u8 = undefined;
    const bytes = try directory.dir.readFile(io, "ramp.wav", &contents);
    const info = try parse(bytes, bytes.len);
    try std.testing.expectEqual(22050, info.rate);
    try std.testing.expectEqual(samples.len, info.frames());
    for (samples, 0..) |value, index| try std.testing.expectEqual(value, info.sample(bytes, index));
}

test "other files are refused" {
    try std.testing.expectError(error.NotWav, parse("hello", 5));
    var float = header(16000, 0);
    std.mem.writeInt(u16, float[20..22], 3, .little); // IEEE float
    try std.testing.expectError(error.NotPcm, parse(&float, float.len));
    var eight_bit = header(16000, 0);
    std.mem.writeInt(u16, eight_bit[34..36], 8, .little);
    try std.testing.expectError(error.NotPcm, parse(&eight_bit, eight_bit.len));
    try std.testing.expectError(error.NoData, parse(header(16000, 0)[0..36], 36));
}
