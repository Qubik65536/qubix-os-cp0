//! Playback of a recording from a given time, through the kit's audio output. pacat or
//! aplay on Linux and play (sox) read the samples as they play: each tick fills their
//! pipe, so a long recording starts at once and a full card doesn't matter. afplay on macOS
//! reads only files, so there the rest of the recording is copied to a hidden clip,
//! .playing.wav. QUBIX_AUDIO_OUT names one of them, or "none" for silence. Without a player the
//! position still moves, silently, and the screen says why. Untested on a device.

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

/// What the player's end of the pipe says now.
const Pipe = enum { full, ready, closed };

/// Whether the pipe takes more samples. A write that has no room would stop the screen until the
/// player reads on, which one that waits for a busy device may never do.
fn pipeState(pipe: std.Io.File) Pipe {
    if (builtin.os.tag == .windows) return .ready;
    var polled = [_]std.posix.pollfd{.{ .fd = pipe.handle, .events = std.posix.POLL.OUT, .revents = 0 }};
    _ = std.posix.poll(&polled, 0) catch return .full;
    if (polled[0].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP | std.posix.POLL.NVAL) != 0) return .closed;
    return if (polled[0].revents & std.posix.POLL.OUT != 0) .ready else .full;
}

pub const Player = struct {
    output: kit.audio.Output,
    /// The folder of the clip being played.
    folder_buffer: [Dir.max_path_bytes]u8 = undefined,
    folder_len: usize = 0,
    /// The recording that is streamed, and the next frame of it to hand over.
    file: ?std.Io.File = null,
    info: wav.Info = undefined,
    frame: usize = 0,
    /// Why there is no sound, for the screen.
    problem: ?[]const u8 = null,

    pub fn init(output: kit.audio.Output) Player {
        return .{ .output = output };
    }

    /// A player that never makes a sound, for tests and pictures.
    pub fn silent(io: std.Io) Player {
        return .init(.{ .io = io, .rate = recordings.rate, .choice = .off });
    }

    fn closeFile(self: *Player) void {
        if (self.file) |file| file.close(self.output.io);
        self.file = null;
    }

    /// Ends the program and removes the clip.
    pub fn stop(self: *Player) void {
        self.output.close();
        self.closeFile();
        if (self.folder_len == 0) return;
        var folder = Dir.cwd().openDir(self.output.io, self.folder_buffer[0..self.folder_len], .{}) catch return;
        defer folder.close(self.output.io);
        folder.deleteFile(self.output.io, clip_name) catch {};
        self.folder_len = 0;
    }

    /// Opens a recording to be streamed from a time.
    fn openFile(self: *Player, folder: Dir, name: []const u8, from_ms: u64) !void {
        var file_name: [recordings.max_name + 8]u8 = undefined;
        const wav_name = try std.fmt.bufPrint(&file_name, "{s}.wav", .{name});
        self.info = recordings.readInfo(self.output.io, folder, wav_name) orelse return error.NotWav;
        self.file = try folder.openFile(self.output.io, wav_name, .{});
        self.frame = @intCast(@min(from_ms * self.info.rate / 1000, self.info.frames()));
    }

    /// Hands a streaming player what its pipe has room for. The app calls this on each tick.
    pub fn feed(self: *Player) void {
        const file = self.file orelse return;
        const pipe = if (self.output.command) |command| command.child.stdin orelse return else return;
        var bytes: [4096]u8 = undefined;
        // Room for one page at least, so a write of half a page never waits.
        var samples: [1024]i16 = undefined;
        while (true) {
            switch (pipeState(pipe)) {
                .full => return,
                .ready => {},
                .closed => {
                    self.problem = "The sound stopped: is another app using it?";
                    self.output.close();
                    return self.closeFile();
                },
            }
            const count = @min(samples.len, self.info.frames() - self.frame);
            // The pipe stays open: its other end tells whether the player still runs.
            if (count == 0) return;
            const frame_size = 2 * @as(usize, self.info.channels);
            const wanted = bytes[0 .. count * frame_size];
            const got = file.readPositionalAll(self.output.io, wanted, self.info.data_start + self.frame * frame_size) catch 0;
            // A file cut short while it plays: silence for the rest.
            @memset(wanted[got..], 0);
            const piece: wav.Info = .{ .rate = self.info.rate, .channels = self.info.channels, .data_start = 0, .data_size = wanted.len };
            for (samples[0..count], 0..) |*sample, index| sample.* = piece.sample(wanted, index);
            self.output.write(samples[0..count]);
            self.frame += count;
        }
    }

    /// The recording has ended: the player plays what it still has, lets go of the sound and ends.
    pub fn finish(self: *Player) void {
        if (self.file == null) return;
        self.closeFile();
        if (self.output.command) |*command| command.closeInput();
    }

    /// Starts playing a recording from a time. With sound off it does nothing, and the
    /// caller moves the position anyway.
    pub fn play(self: *Player, folder_path: []const u8, name: []const u8, from_ms: u64) void {
        self.stop();
        self.problem = null;
        if (self.output.choice == .off) return;
        const io = self.output.io;
        var folder = Dir.cwd().openDir(io, folder_path, .{}) catch return;
        defer folder.close(io);
        self.openFile(folder, name, from_ms) catch {
            self.problem = "Can't read the recording.";
            return;
        };
        self.output.rate = self.info.rate;
        self.output.open();
        self.problem = self.output.problem;
        if (self.output.kind() == .stream) return self.feed();
        self.closeFile();
        if (self.output.kind() != .clip) return;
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

/// A player whose program is a shell script, in place of aplay, on a recording of three
/// seconds whose samples count up in steps of 1000.
fn startScript(directory: *const std.testing.TmpDir, script: []const u8) !Player {
    const io = std.testing.io;
    var path_buffer: [256]u8 = undefined;
    const folder = try recordings.testFolder(directory, &path_buffer);
    var take = try recordings.Take.begin(io, folder, "count");
    var samples: [recordings.rate * 3]i16 = undefined;
    for (&samples, 0..) |*value, index| value.* = @intCast(index / 1000);
    try take.append(&samples);
    var name: [recordings.max_name]u8 = undefined;
    _ = try take.save(&name);
    var player: Player = .init(.{ .io = io, .rate = recordings.rate, .running = .aplay });
    player.output.command = try .start(io, &.{ "sh", "-c", script }, .{ .input = true });
    try player.openFile(directory.dir, "count", 500);
    return player;
}

test "a recording is streamed from the time asked for, and the player gets all of it" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var player = try startScript(&directory, "cat");
    defer player.stop();
    const expected = (3 * recordings.rate - recordings.rate / 2) * 2;
    var heard: [expected + 1]u8 = undefined;
    var length: usize = 0;
    for (0..2000) |_| {
        player.feed();
        if (player.frame == player.info.frames()) player.finish();
        length += player.output.command.?.read(heard[length..]) catch break;
        io.sleep(.fromMilliseconds(1), .awake) catch {};
    }
    try std.testing.expectEqual(null, player.problem);
    try std.testing.expectEqual(expected, length);
    try std.testing.expectEqual(8, std.mem.readInt(i16, heard[0..2], .little));
    try std.testing.expectEqual(47, std.mem.readInt(i16, heard[expected - 2 ..][0..2], .little));
}

test "a player that reads nothing never stops the screen, and one that ends says so" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var stuck = try startScript(&directory, "sleep 20");
    // This would wait for the 20 seconds if it wrote into a full pipe.
    for (0..5) |_| stuck.feed();
    try std.testing.expect(stuck.frame < stuck.info.frames());
    try std.testing.expectEqual(null, stuck.problem);
    stuck.stop();
    // As aplay does when the sound device is busy.
    var other = std.testing.tmpDir(.{});
    defer other.cleanup();
    var busy = try startScript(&other, "exit 1");
    defer busy.stop();
    for (0..1000) |_| {
        busy.feed();
        if (busy.problem != null) break;
        io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    try std.testing.expect(busy.problem != null);
}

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
    const clip = try directory.dir.openFile(io, clip_name, .{});
    defer clip.close(io);
    _ = try clip.readPositionalAll(io, &first, info.data_start);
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
