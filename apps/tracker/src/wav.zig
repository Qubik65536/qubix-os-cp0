//! The export of a pattern to a WAV file.

const std = @import("std");
const kit = @import("kit");
const patterns = @import("pattern.zig");
const synth = @import("synth.zig");

const wav = kit.wav;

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
    out.writeAll(&wav.header(synth.rate, @intCast(total * 2))) catch return writer.err orelse error.WriteFailed;
    var left = total;
    while (left > 0) {
        const piece = samples[0..@min(left, samples.len)];
        player.render(pattern, piece);
        out.writeAll(wav.encode(piece, &bytes)) catch return writer.err orelse error.WriteFailed;
        left -= piece.len;
    }
    out.flush() catch return writer.err orelse error.WriteFailed;
    return total;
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
    var contents: [wav.header_size + 4 * synth.rate]u8 = undefined;
    const read = try std.Io.Dir.cwd().readFile(std.testing.io, path, &contents);
    try std.testing.expectEqual(wav.header_size + 2 * written, read.len);
    const info = try wav.parse(read, read.len);
    try std.testing.expectEqual(synth.rate, info.rate);
    try std.testing.expectEqual(written, info.frames());
    var expected: [64]i16 = undefined;
    var player: synth.Synth = .{};
    player.render(&pattern, &expected);
    for (expected, 0..) |sample, index| try std.testing.expectEqual(sample, std.mem.readInt(i16, read[wav.header_size + index * 2 ..][0..2], .little));
}
