//! Playback of a recording from a given time. The rest of the recording from that time is
//! copied to a hidden clip, .playing.wav, which the kit's audio output plays: aplay
//! (alsa-utils) on Linux, play (sox) or afplay on macOS. QUBIX_AUDIO_OUT names one of them, or
//! "none" for silence. Without a player the position still moves, silently, and the screen
//! says why. The device path is not tested yet.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const recordings = @import("recordings.zig");

const Dir = std.Io.Dir;
const wav = kit.wav;
const clip_name = ".playing.wav";

/// Copies the samples of a recording from a time on into the clip file.
fn writeClip(io: std.Io, folder: Dir, name: []const u8, from_ms: u64) !void {
    var file_name: [recordings.max_name + 8]u8 = undefined;
    const wav_name = try std.fmt.bufPrint(&file_name, "{s}.wav", .{name});
    const info = recordings.readInfo(io, folder, wav_name) orelse return error.NotWav;
    const source = try folder.openFile(io, wav_name, .{});
    defer source.close(io);
    const frame_size = 2 * @as(usize, info.channels);
    const first: usize = @intCast(@min(from_ms * info.rate / 1000, info.frames()));
    const size = (info.frames() - first) * frame_size;
    const clip = try folder.createFile(io, clip_name, .{});
    defer clip.close(io);
    try clip.writePositionalAll(io, &wav.headerOf(info.rate, info.channels, @intCast(size)), 0);
    var chunk: [32768]u8 = undefined;
    var done: usize = 0;
    while (done < size) {
        const want = @min(chunk.len, size - done);
        const got = try source.readPositionalAll(io, chunk[0..want], info.data_start + first * frame_size + done);
        if (got == 0) break;
        try clip.writePositionalAll(io, chunk[0..got], wav.header_size + done);
        done += got;
    }
}

pub const Player = struct {
    output: kit.audio.Output,
    /// The folder of the clip being played.
    folder_buffer: [Dir.max_path_bytes]u8 = undefined,
    folder_len: usize = 0,
    /// Why there is no sound, for the screen.
    problem: ?[]const u8 = null,

    pub fn init(output: kit.audio.Output) Player {
        return .{ .output = output };
    }

    /// A player that never makes a sound, for tests and pictures.
    pub fn silent(io: std.Io) Player {
        return .init(.{ .io = io, .rate = recordings.rate, .choice = .off });
    }

    /// Ends the program and removes the clip.
    pub fn stop(self: *Player) void {
        self.output.stop();
        if (self.folder_len == 0) return;
        var folder = Dir.cwd().openDir(self.output.io, self.folder_buffer[0..self.folder_len], .{}) catch return;
        defer folder.close(self.output.io);
        folder.deleteFile(self.output.io, clip_name) catch {};
        self.folder_len = 0;
    }

    /// Starts playing a recording from a time. With sound off it does nothing, and the
    /// caller moves the position anyway.
    pub fn play(self: *Player, folder_path: []const u8, name: []const u8, from_ms: u64) void {
        self.stop();
        if (self.output.choice == .off) return;
        const io = self.output.io;
        var folder = Dir.cwd().openDir(io, folder_path, .{}) catch return;
        defer folder.close(io);
        writeClip(io, folder, name, from_ms) catch {
            self.problem = "Can't prepare the recording to play.";
            return;
        };
        @memcpy(self.folder_buffer[0..folder_path.len], folder_path);
        self.folder_len = folder_path.len;
        var clip_path: [Dir.max_path_bytes]u8 = undefined;
        const path = std.fmt.bufPrint(&clip_path, "{s}/{s}", .{ folder_path, clip_name }) catch return;
        self.problem = if (self.output.playFile(path)) null else self.output.problem;
    }
};

test "the clip starts at the time asked for" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try recordings.testFolder(&directory, &path_buffer);
    var take = try recordings.Take.begin(io, folder, "count");
    var samples: [recordings.rate * 2]i16 = undefined;
    for (&samples, 0..) |*value, index| value.* = @intCast(index / 1000);
    try take.append(&samples);
    var name: [recordings.max_name]u8 = undefined;
    _ = try take.save(&name);
    try writeClip(io, directory.dir, "count", 1500);
    const info = recordings.readInfo(io, directory.dir, clip_name).?;
    try std.testing.expectEqual(recordings.rate / 2, info.frames());
    var first: [2]u8 = undefined;
    _ = try (try directory.dir.openFile(io, clip_name, .{})).readPositionalAll(io, &first, info.data_start);
    try std.testing.expectEqual(24, std.mem.readInt(i16, &first, .little));
    // Past the end, the clip is empty but valid.
    try writeClip(io, directory.dir, "count", 60_000);
    try std.testing.expectEqual(0, recordings.readInfo(io, directory.dir, clip_name).?.frames());
}

test "none plays silently, and a missing player says so" {
    const io = std.testing.io;
    var silent: Player = .silent(io);
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try recordings.testFolder(&directory, &path_buffer);
    var take = try recordings.Take.begin(io, folder, "short");
    try take.append(&.{ 1, 2, 3 });
    var name: [recordings.max_name]u8 = undefined;
    _ = try take.save(&name);
    silent.play(folder, "short", 0);
    try std.testing.expectEqual(null, silent.problem);
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, clip_name, .{}));
    // afplay is only on macOS.
    if (builtin.os.tag == .macos) return;
    var missing: Player = .init(.{ .io = io, .rate = recordings.rate, .choice = .{ .player = .afplay } });
    missing.play(folder, "short", 0);
    try std.testing.expect(missing.problem != null);
    missing.stop();
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, clip_name, .{}));
}
