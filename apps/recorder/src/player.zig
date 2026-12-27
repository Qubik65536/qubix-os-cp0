//! Playback of a recording from a given time, through the kit's audio output. pacat or
//! aplay on Linux and play (sox) read the samples as they play: each tick fills their
//! pipe, so a long recording starts at once and a full card doesn't matter. afplay on macOS
//! reads only files, so there the rest of the recording is copied to a hidden clip,
//! .playing.wav. QUBIX_AUDIO_OUT names one of them, or "none" for silence. Without a player the
//! position still moves, silently, and the screen says why.
//!
//! The samples can be louder than in the file and come faster, at the same pitch: see stretch.zig.
//! The file itself never changes.
const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const recordings = @import("recordings.zig");
const stretching = @import("stretch.zig");

const Dir = std.Io.Dir;
const wav = kit.wav;
const clip_name = ".playing.wav";

/// How a recording is played.
pub const Manner = struct {
    /// 100 is as it was spoken, and 200 twice as fast.
    percent: u32 = 100,
    /// What each sample is multiplied by.
    gain: f32 = 1,
};

/// The samples to play, made from a recording's file: mono, louder and faster as asked.
const Source = struct {
    io: std.Io,
    file: std.Io.File,
    info: wav.Info,
    gain: f32,
    /// The next frame at normal speed.
    frame: usize,
    stretch: ?stretching.Stretch,

    fn open(io: std.Io, folder: Dir, name: []const u8, from_ms: u64, manner: Manner) !Source {
        var file_name: [recordings.max_name + 8]u8 = undefined;
        const wav_name = try std.fmt.bufPrint(&file_name, "{s}.wav", .{name});
        const info = recordings.readInfo(io, folder, wav_name) orelse return error.NotWav;
        const first: usize = @intCast(@min(from_ms * info.rate / 1000, info.frames()));
        return .{
            .io = io,
            .file = try folder.openFile(io, wav_name, .{}),
            .info = info,
            .gain = manner.gain,
            .frame = first,
            .stretch = if (manner.percent == 100) null else .init(info.rate, manner.percent, first),
        };
    }

    fn close(self: *Source) void {
        self.file.close(self.io);
    }

    /// Samples from a frame on. Silence follows the end, also of a file cut short while it plays.
    pub fn read(self: *const Source, first: usize, out: []i16) void {
        const frame_size = 2 * @as(usize, self.info.channels);
        const frames = self.info.frames();
        var bytes: [4096]u8 = undefined;
        var done: usize = 0;
        while (done < out.len) {
            const count = @min(out.len - done, bytes.len / frame_size);
            const wanted = bytes[0 .. count * frame_size];
            const inside = @min(count, frames -| (first + done)) * frame_size;
            const got = self.file.readPositionalAll(self.io, wanted[0..inside], self.info.data_start + (first + done) * frame_size) catch 0;
            @memset(wanted[got..], 0);
            const piece: wav.Info = .{ .rate = self.info.rate, .channels = self.info.channels, .data_start = 0, .data_size = wanted.len };
            for (out[done..][0..count], 0..) |*sample, index| {
                const louder = @as(f32, @floatFromInt(piece.sample(wanted, index))) * self.gain;
                sample.* = @intFromFloat(std.math.clamp(@round(louder), -32768, 32767));
            }
            done += count;
        }
    }

    /// The next samples to play, or none after the end.
    fn next(self: *Source, out: *[stretching.max_hop]i16) []const i16 {
        if (self.stretch) |*stretch| return out[0..stretch.next(self, self.info.frames(), out)];
        const count = @min(out.len, self.info.frames() - self.frame);
        self.read(self.frame, out[0..count]);
        self.frame += count;
        return out[0..count];
    }
};

/// Writes what is to be played from a time on into the clip file.
fn writeClip(io: std.Io, folder: Dir, name: []const u8, from_ms: u64, manner: Manner) !void {
    var source: Source = try .open(io, folder, name, from_ms, manner);
    defer source.close();
    const clip = try folder.createFile(io, clip_name, .{});
    defer clip.close(io);
    var samples: [stretching.max_hop]i16 = undefined;
    var bytes: [2 * stretching.max_hop]u8 = undefined;
    var size: usize = 0;
    while (true) {
        const piece = source.next(&samples);
        if (piece.len == 0) break;
        try clip.writePositionalAll(io, wav.encode(piece, &bytes), wav.header_size + size);
        size += 2 * piece.len;
    }
    try clip.writePositionalAll(io, &wav.header(source.info.rate, @intCast(size)), 0);
}

pub const Player = struct {
    output: kit.audio.Output,
    /// The folder of the clip being played.
    folder_buffer: [Dir.max_path_bytes]u8 = undefined,
    folder_len: usize = 0,
    /// The recording that is streamed.
    source: ?Source = null,
    /// Every sample has gone to the player, which still plays the last ones.
    all_sent: bool = false,
    /// For the next play.
    manner: Manner = .{},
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
        if (self.source) |*source| source.close();
        self.source = null;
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
        self.source = try .open(self.output.io, folder, name, from_ms, self.manner);
        self.all_sent = false;
    }

    /// Hands a streaming player what its pipe has room for. The app calls this on each tick.
    pub fn feed(self: *Player) void {
        const source = if (self.source) |*playing| playing else return;
        const command = if (self.output.command) |*running| running else return;
        // Room for one page at least, so a write of half a page never waits.
        var samples: [stretching.max_hop]i16 = undefined;
        while (true) {
            switch (command.room()) {
                .full => return,
                .ready => {},
                .closed => {
                    self.problem = "The sound ended. Is an app using it?";
                    self.output.close();
                    return self.closeFile();
                },
            }
            // The pipe stays open: its other end tells whether the player still runs.
            if (self.all_sent) return;
            const piece = source.next(&samples);
            self.all_sent = piece.len == 0;
            self.output.write(piece);
        }
    }

    /// The recording has ended: the player plays what it still has, lets go of the sound and ends.
    pub fn finish(self: *Player) void {
        if (self.source == null) return;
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
            self.problem = "The recording can't be read.";
            return;
        };
        self.output.rate = self.source.?.info.rate;
        self.output.open();
        self.problem = self.output.problem;
        if (self.output.kind() == .stream) return self.feed();
        self.closeFile();
        if (self.output.kind() != .clip) return;
        writeClip(io, folder, name, from_ms, self.manner) catch {
            self.problem = "The clip to play can't be saved.";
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
        if (player.all_sent) player.finish();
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
    try std.testing.expect(!stuck.all_sent);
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
    try writeClip(io, directory.dir, "count", 1500, .{});
    const info = recordings.readInfo(io, directory.dir, clip_name).?;
    try std.testing.expectEqual(recordings.rate / 2, info.frames());
    var first: [2]u8 = undefined;
    const clip = try directory.dir.openFile(io, clip_name, .{});
    defer clip.close(io);
    _ = try clip.readPositionalAll(io, &first, info.data_start);
    try std.testing.expectEqual(24, std.mem.readInt(i16, &first, .little));
    // Past the end, the clip is empty but valid.
    try writeClip(io, directory.dir, "count", 60_000, .{});
    try std.testing.expectEqual(0, recordings.readInfo(io, directory.dir, clip_name).?.frames());
    // Twice as fast takes half as long, and louder stops at full scale.
    try writeClip(io, directory.dir, "count", 0, .{ .percent = 200, .gain = 2000 });
    const faster = recordings.readInfo(io, directory.dir, clip_name).?;
    try std.testing.expectEqual(recordings.rate, faster.frames());
    var last: [2]u8 = undefined;
    const loud = try directory.dir.openFile(io, clip_name, .{});
    defer loud.close(io);
    _ = try loud.readPositionalAll(io, &last, faster.data_start + faster.data_size - 2 * 400);
    try std.testing.expectEqual(32767, std.mem.readInt(i16, &last, .little));
    // The recording is as it was.
    try std.testing.expectEqual(2 * recordings.rate, recordings.readInfo(io, directory.dir, "count.wav").?.frames());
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
