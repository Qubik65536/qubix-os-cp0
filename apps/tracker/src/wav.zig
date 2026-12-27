//! The export of a pattern to a WAV file.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const patterns = @import("pattern.zig");
const synth = @import("synth.zig");

const wav = kit.wav;

/// Writes that many samples of the pattern, a piece at a time.
fn writeSamples(io: std.Io, file: std.Io.File, pattern: *const patterns.Pattern, total: u64) !void {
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
}

/// Writes the samples beside a file and puts them in its place once all are there.
fn replace(io: std.Io, path: []const u8, pattern: *const patterns.Pattern, total: u64) !void {
    const folder = std.Io.Dir.cwd();
    const old = folder.statFile(io, path, .{}) catch |err| if (err == error.FileNotFound) null else return err;
    if (old) |stat| if (stat.kind != .file) {
        // A device or a pipe has nothing to lose, and must stay what it is.
        const file = try folder.openFile(io, path, .{ .mode = .write_only });
        defer file.close(io);
        return writeSamples(io, file, pattern, total);
    };
    // The file that a link leads to is meant, not the link.
    var real: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const target = if (old == null) path else real[0..try folder.realPathFile(io, path, &real)];
    var file = try folder.createFileAtomic(io, target, .{ .replace = true, .permissions = if (old) |stat| stat.permissions else .default_file });
    defer file.deinit(io);
    try writeSamples(io, file.file, pattern, total);
    try file.replace(io);
}

/// Writes passes of the pattern to a WAV file. Returns the samples written. A file that is already
/// there gives error.PathAlreadyExists, unless `replaces` is set. Then it stays until the new one is
/// complete.
pub fn exportPattern(io: std.Io, path: []const u8, pattern: *const patterns.Pattern, loops: u32, replaces: bool) !u64 {
    const total = synth.loopLength(pattern.tempo) * loops;
    if (total > std.math.maxInt(u32) / 2) return error.FileTooBig;
    if (replaces) {
        try replace(io, path, pattern, total);
        return total;
    }
    const file = try std.Io.Dir.cwd().createFile(io, path, .{ .exclusive = true });
    // Half a song isn't kept.
    errdefer std.Io.Dir.cwd().deleteFile(io, path) catch {};
    defer file.close(io);
    try writeSamples(io, file, pattern, total);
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
    const written = try exportPattern(std.testing.io, path, &pattern, 1, false);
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

test "an export replaces a file only when told to" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{ .iterate = true });
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const folder_path = folder[0..try directory.dir.realPathFile(io, ".", &folder)];
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/song.wav", .{folder_path});
    try directory.dir.writeFile(io, .{ .sub_path = "song.wav", .data = "my only recording" });
    const pattern = patterns.sample();
    try std.testing.expectError(error.PathAlreadyExists, exportPattern(io, path, &pattern, 1, false));
    var contents: [64]u8 = undefined;
    try std.testing.expectEqualStrings("my only recording", try directory.dir.readFile(io, "song.wav", &contents));
    const written = try exportPattern(io, path, &pattern, 1, true);
    try std.testing.expectEqual(wav.header_size + 2 * written, (try directory.dir.statFile(io, "song.wav", .{})).size);
    // Only the song is left in the folder.
    var entries = directory.dir.iterate();
    var count: usize = 0;
    while (try entries.next(io)) |_| count += 1;
    try std.testing.expectEqual(1, count);
}

test "an export that fails halfway leaves the old file, or none" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{ .iterate = true });
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const folder_path = folder[0..try directory.dir.realPathFile(io, ".", &folder)];
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/song.wav", .{folder_path});
    try directory.dir.writeFile(io, .{ .sub_path = "song.wav", .data = "my only recording", .flags = .{ .permissions = .fromMode(0o600) } });
    // A file may be no longer than this now, as on a full disk.
    const old_limit = try std.posix.getrlimit(.FSIZE);
    const ignored: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.IGN }, .mask = std.posix.sigemptyset(), .flags = 0 };
    var old_action: std.posix.Sigaction = undefined;
    std.posix.sigaction(.XFSZ, &ignored, &old_action);
    defer std.posix.sigaction(.XFSZ, &old_action, null);
    try std.posix.setrlimit(.FSIZE, .{ .cur = 100_000, .max = old_limit.max });
    const pattern = patterns.sample();
    const replaced = exportPattern(io, path, &pattern, 4, true);
    var other_buffer: [1100]u8 = undefined;
    const added = exportPattern(io, try std.fmt.bufPrint(&other_buffer, "{s}/other.wav", .{folder_path}), &pattern, 4, false);
    try std.posix.setrlimit(.FSIZE, old_limit);
    try std.testing.expectError(error.FileTooBig, replaced);
    try std.testing.expectError(error.FileTooBig, added);
    var contents: [64]u8 = undefined;
    try std.testing.expectEqualStrings("my only recording", try directory.dir.readFile(io, "song.wav", &contents));
    var entries = directory.dir.iterate();
    var count: usize = 0;
    while (try entries.next(io)) |_| count += 1;
    try std.testing.expectEqual(1, count);
    // A new one keeps who may read the old one, and a link leads to it as before.
    try directory.dir.symLink(io, "song.wav", "link.wav", .{});
    const written = try exportPattern(io, try std.fmt.bufPrint(&other_buffer, "{s}/link.wav", .{folder_path}), &pattern, 1, true);
    const stat = try directory.dir.statFile(io, "song.wav", .{ .follow_symlinks = false });
    try std.testing.expectEqual(wav.header_size + 2 * written, stat.size);
    try std.testing.expectEqual(0o600, stat.permissions.toMode() & 0o777);
    try std.testing.expectEqual(.sym_link, (try directory.dir.statFile(io, "link.wav", .{ .follow_symlinks = false })).kind);
}
