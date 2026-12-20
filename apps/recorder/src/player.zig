//! Playback of a recording from a given time. The rest of the recording from that time is
//! copied to a hidden clip, .playing.wav, which a player program plays: aplay (alsa-utils) on
//! Linux, afplay on macOS. QUBIX_AUDIO_OUT names another program, or "none" for silence. Without
//! a player the position still moves, silently, and the screen says why. The device path is
//! not tested yet.

const builtin = @import("builtin");
const std = @import("std");
const recordings = @import("recordings.zig");
const wav = @import("wav.zig");

const Dir = std.Io.Dir;
const clip_name = ".playing.wav";

/// The player that this system has, unless the environment names one.
fn defaultProgram() ?[]const u8 {
    return switch (builtin.os.tag) {
        .linux => "aplay",
        .macos => "afplay",
        else => null,
    };
}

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
    io: std.Io,
    /// Null plays silently.
    program: ?[]const u8,
    child: ?std.process.Child = null,
    /// The folder of the clip being played.
    folder_buffer: [Dir.max_path_bytes]u8 = undefined,
    folder_len: usize = 0,
    /// Why there is no sound, for the screen.
    problem: ?[]const u8 = null,

    /// QUBIX_AUDIO_OUT, if set, chooses the program.
    pub fn init(io: std.Io, choice: ?[]const u8) Player {
        const chosen = choice orelse defaultProgram();
        if (chosen) |program| if (std.mem.eql(u8, program, "none")) return .{ .io = io, .program = null };
        return .{ .io = io, .program = chosen, .problem = if (chosen == null) "No player on this system." else null };
    }

    /// Ends the program and removes the clip.
    pub fn stop(self: *Player) void {
        if (self.child) |*child| child.kill(self.io);
        self.child = null;
        if (self.folder_len == 0) return;
        var folder = Dir.cwd().openDir(self.io, self.folder_buffer[0..self.folder_len], .{}) catch return;
        defer folder.close(self.io);
        folder.deleteFile(self.io, clip_name) catch {};
        self.folder_len = 0;
    }

    /// Starts playing a recording from a time. Without a program it does nothing, and the
    /// caller moves the position anyway.
    pub fn play(self: *Player, folder_path: []const u8, name: []const u8, from_ms: u64) void {
        self.stop();
        const program = self.program orelse return;
        var folder = Dir.cwd().openDir(self.io, folder_path, .{}) catch return;
        defer folder.close(self.io);
        writeClip(self.io, folder, name, from_ms) catch {
            self.problem = "Can't prepare the recording to play.";
            return;
        };
        @memcpy(self.folder_buffer[0..folder_path.len], folder_path);
        self.folder_len = folder_path.len;
        var clip_path: [Dir.max_path_bytes]u8 = undefined;
        const path = std.fmt.bufPrint(&clip_path, "{s}/{s}", .{ folder_path, clip_name }) catch return;
        const is_aplay = std.mem.eql(u8, std.fs.path.basename(program), "aplay");
        const with_quiet = [_][]const u8{ program, "-q", path };
        const plain = [_][]const u8{ program, path };
        self.child = std.process.spawn(self.io, .{
            .argv = if (is_aplay) &with_quiet else &plain,
            .stdin = .ignore,
            .stdout = .ignore,
            .stderr = .ignore,
        }) catch |err| {
            self.problem = if (err == error.FileNotFound)
                (if (is_aplay) "No aplay: install alsa-utils." else "The player program is missing.")
            else
                "Can't start the player.";
            self.program = null;
            return;
        };
        self.problem = null;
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

test "none plays silently, and a missing program says so" {
    const io = std.testing.io;
    const silent: Player = .init(io, "none");
    try std.testing.expectEqual(null, silent.program);
    try std.testing.expectEqual(null, silent.problem);
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try recordings.testFolder(&directory, &path_buffer);
    var take = try recordings.Take.begin(io, folder, "short");
    try take.append(&.{ 1, 2, 3 });
    var name: [recordings.max_name]u8 = undefined;
    _ = try take.save(&name);
    var missing: Player = .init(io, "qubix-no-such-player");
    missing.play(folder, "short", 0);
    try std.testing.expect(missing.problem != null);
    try std.testing.expectEqual(null, missing.program);
    missing.stop();
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, clip_name, .{}));
}
