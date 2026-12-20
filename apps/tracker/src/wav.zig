//! WAV files: the header for 16-bit mono samples, and the export of a pattern to a file.

const std = @import("std");
const patterns = @import("pattern.zig");
const synth = @import("synth.zig");

pub const header_size = 44;

/// The header of a WAV file of 16-bit mono PCM at the synthesizer's rate.
pub fn header(samples: u32) [header_size]u8 {
    var bytes: [header_size]u8 = undefined;
    const data_size = samples * 2;
    @memcpy(bytes[0..4], "RIFF");
    std.mem.writeInt(u32, bytes[4..8], 36 + data_size, .little);
    @memcpy(bytes[8..16], "WAVEfmt ");
    std.mem.writeInt(u32, bytes[16..20], 16, .little); // size of the format part
    std.mem.writeInt(u16, bytes[20..22], 1, .little); // PCM
    std.mem.writeInt(u16, bytes[22..24], 1, .little); // mono
    std.mem.writeInt(u32, bytes[24..28], synth.rate, .little);
    std.mem.writeInt(u32, bytes[28..32], synth.rate * 2, .little); // bytes per second
    std.mem.writeInt(u16, bytes[32..34], 2, .little); // bytes per sample
    std.mem.writeInt(u16, bytes[34..36], 16, .little); // bits per sample
    @memcpy(bytes[36..40], "data");
    std.mem.writeInt(u32, bytes[40..44], data_size, .little);
    return bytes;
}

/// Samples as bytes, little-endian as WAV files and S16_LE want them.
pub fn toBytes(samples: []const i16, bytes: []u8) []const u8 {
    for (samples, 0..) |sample, index| std.mem.writeInt(i16, bytes[index * 2 ..][0..2], sample, .little);
    return bytes[0 .. samples.len * 2];
}

/// Writes passes of the pattern to a WAV file, a piece at a time. Returns the samples written.
pub fn exportPattern(io: std.Io, path: []const u8, pattern: *const patterns.Pattern, loops: u32) !u64 {
    const total = synth.loopLength(pattern.tempo) * loops;
    if (total > std.math.maxInt(u32) / 2) return error.FileTooBig;
    const file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [4096]u8 = undefined;
    var writer = file.writer(io, &buffer);
    const out = &writer.interface;
    var player: synth.Synth = .{};
    var samples: [1024]i16 = undefined;
    var bytes: [2048]u8 = undefined;
    out.writeAll(&header(@intCast(total))) catch return writer.err orelse error.WriteFailed;
    var left = total;
    while (left > 0) {
        const piece = samples[0..@min(left, samples.len)];
        player.render(pattern, piece);
        out.writeAll(toBytes(piece, &bytes)) catch return writer.err orelse error.WriteFailed;
        left -= piece.len;
    }
    out.flush() catch return writer.err orelse error.WriteFailed;
    return total;
}

test "the header describes 16-bit mono at the synthesizer's rate" {
    const bytes = header(100);
    try std.testing.expectEqualStrings("RIFF", bytes[0..4]);
    try std.testing.expectEqual(236, std.mem.readInt(u32, bytes[4..8], .little));
    try std.testing.expectEqual(synth.rate, std.mem.readInt(u32, bytes[24..28], .little));
    try std.testing.expectEqual(200, std.mem.readInt(u32, bytes[40..44], .little));
}

test "an exported pattern is the synthesizer's samples behind a header" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const folder_path = folder[0..try directory.dir.realPathFile(std.testing.io, ".", &folder)];
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/song.wav", .{folder_path});
    const pattern = patterns.sample();
    const written = try exportPattern(std.testing.io, path, &pattern, 1);
    try std.testing.expectEqual(2 * synth.rate, written);
    var contents: [header_size + 4 * synth.rate]u8 = undefined;
    const read = try std.Io.Dir.cwd().readFile(std.testing.io, path, &contents);
    try std.testing.expectEqual(header_size + 2 * written, read.len);
    var expected: [64]i16 = undefined;
    var player: synth.Synth = .{};
    player.render(&pattern, &expected);
    for (expected, 0..) |sample, index| try std.testing.expectEqual(sample, std.mem.readInt(i16, read[header_size + index * 2 ..][0..2], .little));
}
