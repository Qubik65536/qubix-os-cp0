//! Plays songs: ffmpeg decodes each to samples, and the kit's audio output plays them.
//!
//! The samples go through a ring here, one long stream in which a song follows the last one without
//! a gap. The ring also keeps what was sent last, because the player's pipe holds a third of a
//! second that nobody has heard yet: a pause ends the player at once, and going on starts from what
//! was really heard. Nothing here waits: work does what can be done now, on each tick.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const library = @import("library.zig");
const Tune = @import("sample_tune.zig").Tune;

const rate = 48000;
const frame_size = 4;
/// Bytes of sound in a millisecond.
const per_ms = rate / 1000 * frame_size;
/// What the ring holds, and how much of it is kept after it was sent: a full pipe and the delay of
/// the slowest player.
const ring_size = 384 << 10;
const kept_size = 160 << 10;
/// What a pipe holds, where the system doesn't tell how much is in it.
const pipe_size = 64 << 10;
/// What a write that doesn't wait may hold. See kit.Command.room.
const piece_size = if (builtin.os.tag == .linux) 4096 else 512;
/// Silence before the first sound: the amplifier of the device needs a moment to wake up, and would
/// swallow the start of a song.
const lead_ms = 200;
/// The next song gets ready so long before the end of this one: ffmpeg can take seconds to start.
const ready_ms = 15_000;
/// A song that gives nothing for so long can't be read.
const patience_ms = 20_000;

/// Where the samples of a song come from.
pub const Source = union(enum) {
    /// The path of a file.
    file: []const u8,
    /// A sample song.
    tune: Tune,
};

const Decoder = union(enum) {
    program: kit.Command,
    tune: Tune,

    fn read(self: *Decoder, out: []u8) error{EndOfStream}!usize {
        switch (self.*) {
            .program => |*command| return command.read(out),
            .tune => |*tune| {
                var count: usize = 0;
                while (count + frame_size <= out.len) : (count += frame_size) {
                    const frame = tune.next(rate) orelse break;
                    std.mem.writeInt(i16, out[count..][0..2], frame[0], .little);
                    std.mem.writeInt(i16, out[count + 2 ..][0..2], frame[1], .little);
                }
                return if (count == 0 and out.len >= frame_size) error.EndOfStream else count;
            },
        }
    }

    fn stop(self: *Decoder) void {
        if (self.* == .program) self.program.stop();
    }
};

/// What has happened since the last tick.
pub const Event = enum {
    none,
    /// The song that was queued is the one that plays now.
    next,
    /// The last song has ended.
    ended,
    /// The song can't be played. Nothing plays now.
    broken,
    /// The queued song can't be played. Another one can be queued.
    next_broken,
    /// The sound has stopped, and problem says why. The song is paused.
    stopped,
};

// Large, and there is only one player.
var ring: [ring_size]u8 align(2) = undefined;

pub const Playback = struct {
    output: kit.audio.Output,
    ffmpeg: []const u8 = "ffmpeg",
    decoder: ?Decoder = null,
    /// The song after this one, already being decoded.
    queued: ?Decoder = null,
    has_queued: bool = false,
    is_playing: bool = false,
    /// There is a song, playing or paused.
    is_loaded: bool = false,
    /// Bytes of the stream: read from the decoders, sent to the player, and heard.
    read: u64 = 0,
    sent: u64 = 0,
    /// Where in the stream this song starts, and where the queued one does, once it is known.
    song_start: u64 = 0,
    next_start: ?u64 = null,
    /// How long the song should be, 0 when it isn't known.
    seconds: u32 = 0,
    /// What this player got, with the silence before, and where in the stream it began.
    given: u64 = 0,
    began: u64 = 0,
    /// How much of what it got was heard, by the clock.
    heard: u64 = 0,
    /// How long a decoder has given nothing.
    waited_ms: u32 = 0,
    /// Why there is no sound, for the screen.
    problem: ?[]const u8 = null,

    pub fn init(output: kit.audio.Output) Playback {
        var stereo = output;
        stereo.rate = rate;
        stereo.channels = 2;
        stereo.stream_only = true;
        return .{ .output = stereo };
    }

    /// Where in the stream the listener is.
    fn heardAt(self: *const Playback) u64 {
        if (self.output.command == null and self.output.kind() != .discard) return self.sent;
        const lead = lead_ms * per_ms;
        return @min(self.sent, self.began + (self.heard -| lead) / frame_size * frame_size);
    }

    pub fn positionMs(self: *const Playback) u64 {
        return (self.heardAt() -| self.song_start) / per_ms;
    }

    fn open(self: *Playback, source: Source) ?Decoder {
        const path = switch (source) {
            .tune => |tune| return .{ .tune = tune },
            .file => |path| path,
        };
        var buffer: [std.Io.Dir.max_path_bytes + 8]u8 = undefined;
        // With "file:" no name can be taken for an option or an address.
        const name = std.fmt.bufPrint(&buffer, "file:{s}", .{path}) catch return null;
        const rate_text = std.fmt.comptimePrint("{d}", .{rate});
        return .{ .program = kit.Command.start(self.output.io, &.{
            self.ffmpeg, "-nostdin", "-v", "quiet", "-protocol_whitelist", "file",    "-format_whitelist", library.safe_formats, "-i",     name,
            "-map",      "0:a:0",    "-f", "s16le", "-ar",                 rate_text, "-ac",               "2",                  "pipe:1",
        }, .{}) catch |err| {
            std.log.info("can't start {s}: {t}", .{ self.ffmpeg, err });
            self.problem = if (err == error.FileNotFound) "Install ffmpeg to play music." else "The program ffmpeg can't start.";
            return null;
        } };
    }

    fn startPlayer(self: *Playback) void {
        self.output.open();
        self.given = 0;
        self.heard = 0;
        self.began = self.sent;
        if (self.output.kind() == .none) {
            self.problem = "There is no sound. Install pulseaudio-utils.";
            self.is_playing = false;
        }
    }

    pub fn dropQueued(self: *Playback) void {
        if (self.queued) |*decoder| decoder.stop();
        self.queued = null;
        self.has_queued = false;
        // It is in the stream already: what was read of it is read again.
        if (self.next_start) |start| {
            if (self.decoder) |*decoder| decoder.stop();
            self.decoder = null;
            self.read = @max(start, self.sent);
            self.next_start = null;
        }
    }

    /// Ends the sound and forgets the song.
    pub fn stop(self: *Playback) void {
        self.output.close();
        self.dropQueued();
        if (self.decoder) |*decoder| decoder.stop();
        self.decoder = null;
        self.is_playing = false;
        self.is_loaded = false;
        self.read = 0;
        self.sent = 0;
        self.song_start = 0;
        self.waited_ms = 0;
        self.heard = 0;
        self.began = 0;
    }

    /// Plays a song from its start, instead of what plays. False when it can't: see problem.
    pub fn play(self: *Playback, source: Source, seconds: u32) bool {
        self.stop();
        self.problem = null;
        self.decoder = self.open(source) orelse return false;
        self.seconds = seconds;
        self.is_loaded = true;
        self.is_playing = true;
        self.startPlayer();
        return self.is_playing;
    }

    /// Whether it is time to queue the next song.
    pub fn wantsNext(self: *const Playback) bool {
        if (!self.is_loaded or !self.is_playing or self.has_queued) return false;
        return self.decoder == null or self.seconds > 0 and self.positionMs() + ready_ms > @as(u64, self.seconds) * 1000;
    }

    /// Gets the song after this one ready. False when it can't start.
    pub fn queue(self: *Playback, source: Source) bool {
        self.dropQueued();
        self.queued = self.open(source) orelse return false;
        self.has_queued = true;
        return true;
    }

    /// Ends the sound at once, and keeps the place.
    pub fn pause(self: *Playback) void {
        if (!self.is_playing) return;
        const at = self.heardAt();
        self.output.close();
        self.is_playing = false;
        self.sent = @max(at, self.read -| ring_size);
    }

    pub fn goOn(self: *Playback) void {
        if (!self.is_loaded or self.is_playing) return;
        self.problem = null;
        self.is_playing = true;
        self.startPlayer();
    }

    /// As if so much of the song had played, for pictures.
    pub fn placeAt(self: *Playback, position_ms: u64) void {
        self.sent = position_ms * per_ms;
        self.read = self.sent;
        self.began = 0;
        self.given = self.sent + lead_ms * per_ms;
        self.heard = self.given;
    }

    /// Reads what the decoder has. Its end hands over to the queued one.
    fn fill(self: *Playback, elapsed_ms: u32) Event {
        while (true) {
            // Without one there is nothing to come, or the app has yet to queue the next.
            if (self.decoder == null) {
                self.decoder = self.queued orelse return .none;
                self.queued = null;
                self.next_start = self.read;
                self.waited_ms = 0;
            }
            // After a pause what was sent is less than before, so the ring can be more than full.
            const room = ring_size -| (self.read - (self.sent -| kept_size));
            if (room == 0) return .none;
            const at: usize = @intCast(self.read % ring_size);
            const count = self.decoder.?.read(ring[at..][0..@intCast(@min(room, ring_size - at))]) catch {
                const start = self.next_start orelse self.song_start;
                self.decoder.?.stop();
                self.decoder = null;
                self.read = self.read / frame_size * frame_size;
                if (self.read > start) return .none;
                if (self.next_start == null) return .broken;
                self.next_start = null;
                self.has_queued = false;
                return .next_broken;
            };
            if (count > 0) {
                self.read += count;
                self.waited_ms = 0;
                continue;
            }
            self.waited_ms += elapsed_ms;
            if (self.waited_ms < patience_ms) return .none;
            // As if it had ended here.
            self.decoder.?.stop();
            self.decoder = null;
            self.waited_ms = 0;
            if (self.next_start == null) return if (self.read > self.song_start) .none else .broken;
            if (self.read > self.next_start.?) return .none;
            self.next_start = null;
            self.has_queued = false;
            return .next_broken;
        }
    }

    /// Gives the player what it takes. False when it has ended.
    fn feed(self: *Playback, elapsed_ms: u32) bool {
        const is_silent = self.output.kind() == .discard;
        // Without a player the clock takes the samples.
        const limit = if (is_silent) self.heard + @as(u64, elapsed_ms) * per_ms else std.math.maxInt(u64);
        while (true) {
            if (!is_silent) switch ((self.output.command orelse return false).room()) {
                .full => return true,
                .ready => {},
                .closed => return false,
            };
            const lead = lead_ms * per_ms;
            if (self.given < lead) {
                const silence: [piece_size / 2]i16 = @splat(0);
                const count = @min(piece_size, lead - self.given, limit - self.given);
                if (count < frame_size) return true;
                self.output.write(silence[0..@intCast(count / 2)]);
                self.given += count;
                continue;
            }
            const at: usize = @intCast(self.sent % ring_size);
            const count: usize = @intCast(@min(piece_size, self.read - self.sent, limit - self.given, ring_size - at) / frame_size * frame_size);
            if (count == 0) return true;
            self.output.write(@alignCast(std.mem.bytesAsSlice(i16, ring[at..][0..count])));
            self.sent += count;
            self.given += count;
        }
    }

    /// Moves the clock of what is heard, within what the player can have played by now.
    fn listen(self: *Playback, elapsed_ms: u32) void {
        var most = self.given;
        var least: u64 = 0;
        if (self.output.command) |*command| {
            const delay = self.output.latencyMs() * per_ms;
            if (command.unread()) |count| {
                most -|= count;
                least = most -| delay;
            } else least = most -| (pipe_size + delay);
        }
        self.heard = std.math.clamp(self.heard + @as(u64, elapsed_ms) * per_ms, least, most);
    }

    /// Does what can be done now. The app calls it on each tick while it plays.
    pub fn work(self: *Playback, elapsed_ms: u32) Event {
        if (!self.is_playing) return .none;
        const news = self.fill(elapsed_ms);
        if (news == .broken) {
            self.stop();
            return .broken;
        }
        const is_open = self.feed(elapsed_ms);
        self.listen(elapsed_ms);
        if (!is_open) {
            self.pause();
            self.problem = "The sound stopped. Is there an audio device?";
            return .stopped;
        }
        if (news != .none) return news;
        const at = self.heardAt();
        if (self.next_start) |start| if (at >= start and self.read > start) {
            self.song_start = start;
            self.next_start = null;
            self.has_queued = false;
            return .next;
        };
        if (self.decoder == null and !self.has_queued and at >= self.read and self.heard >= self.given) {
            self.stop();
            return .ended;
        }
        return .none;
    }
};

const test_io = std.testing.io;

fn silent() Playback {
    return .init(.{ .io = test_io, .rate = rate, .choice = .off });
}

fn sample(number: u32, seconds: u32) Source {
    return .{ .tune = .{ .number = number, .seconds = seconds } };
}

/// Ticks until something happens or so much time has passed. Returns the time.
fn until(playback: *Playback, event: Event, limit_ms: u32) !u32 {
    var passed: u32 = 0;
    while (passed < limit_ms) {
        passed += 100;
        const news = playback.work(100);
        if (news == .none) continue;
        if (news == event) return passed;
        std.debug.print("got {t}\n", .{news});
        return error.TestUnexpectedResult;
    }
    return if (event == .none) passed else error.TestExpectedEvent;
}

test "a song plays, pauses, goes on and ends" {
    var playback = silent();
    defer playback.stop();
    try std.testing.expect(playback.play(sample(1, 3), 3));
    _ = try until(&playback, .none, 1200);
    // The silence before the first sound isn't part of the song.
    try std.testing.expectEqual(1000, playback.positionMs());
    playback.pause();
    try std.testing.expectEqual(1000, playback.positionMs());
    try std.testing.expectEqual(Event.none, playback.work(5000));
    try std.testing.expectEqual(1000, playback.positionMs());
    playback.goOn();
    _ = try until(&playback, .none, 700);
    try std.testing.expectEqual(1500, playback.positionMs());
    _ = try until(&playback, .ended, 2000);
    try std.testing.expect(!playback.is_loaded and !playback.is_playing);
}

test "a pause goes back to what was heard while the ring is full" {
    var playback = silent();
    defer playback.stop();
    try std.testing.expect(playback.play(sample(1, 60), 60));
    _ = try until(&playback, .none, 3000);
    // As a player does that had most of a pipe left to play.
    playback.pause();
    playback.sent -= pipe_size;
    const position = playback.positionMs();
    playback.goOn();
    _ = try until(&playback, .none, 200);
    try std.testing.expectEqual(position, playback.positionMs());
    _ = try until(&playback, .none, 5000);
    try std.testing.expectEqual(position + 5000, playback.positionMs());
}

test "the next song follows without a gap" {
    var playback = silent();
    defer playback.stop();
    try std.testing.expect(playback.play(sample(1, 2), 2));
    // A short song wants the next one at once.
    try std.testing.expect(playback.wantsNext());
    try std.testing.expect(playback.queue(sample(2, 2)));
    try std.testing.expect(!playback.wantsNext());
    const passed = try until(&playback, .next, 5000);
    try std.testing.expectEqual(2200, passed);
    try std.testing.expectEqual(0, playback.positionMs());
    playback.seconds = 2;
    try std.testing.expect(playback.wantsNext());
    // Without another one the list ends.
    try std.testing.expectEqual(2000, try until(&playback, .ended, 5000));
}

test "a queued song that was already read can be dropped" {
    var playback = silent();
    defer playback.stop();
    try std.testing.expect(playback.play(sample(1, 1), 1));
    try std.testing.expect(playback.queue(sample(2, 9)));
    _ = try until(&playback, .none, 500);
    try std.testing.expect(playback.next_start != null);
    playback.dropQueued();
    _ = try until(&playback, .ended, 1000);
}

/// A program in place of ffmpeg, which gets the path as its tenth argument.
fn writeProgram(directory: *std.testing.TmpDir, buffer: []u8, script: []const u8) ![]const u8 {
    try directory.dir.writeFile(test_io, .{ .sub_path = "decoder", .data = script, .flags = .{ .permissions = .executable_file } });
    const folder = buffer[0..try directory.dir.realPathFile(test_io, ".", buffer)];
    const name = "/decoder";
    @memcpy(buffer[folder.len..][0..name.len], name);
    return buffer[0 .. folder.len + name.len];
}

test "a decoder's samples are played, and broken files are told apart" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    var playback = silent();
    defer playback.stop();
    // Half a second of sound and a stray byte, or nothing.
    playback.ffmpeg = try writeProgram(&directory, &buffer,
        \\#!/bin/sh
        \\case "$*" in *broken*) exit 1 ;; esac
        \\head -c 96001 /dev/zero
        \\
    );
    try std.testing.expect(playback.play(.{ .file = "/songs/good.mp3" }, 0));
    // The program runs beside the test, so the time here is real.
    var news: Event = .none;
    for (0..2000) |_| {
        test_io.sleep(.fromMilliseconds(5), .awake) catch {};
        news = playback.work(5);
        if (news != .none) break;
    }
    try std.testing.expectEqual(Event.ended, news);
    try std.testing.expect(playback.play(.{ .file = "/songs/broken.mp3" }, 0));
    for (0..2000) |_| {
        test_io.sleep(.fromMilliseconds(5), .awake) catch {};
        news = playback.work(5);
        if (news != .none) break;
    }
    try std.testing.expectEqual(Event.broken, news);
    try std.testing.expect(!playback.is_loaded);

    playback.ffmpeg = "/no/such/ffmpeg";
    try std.testing.expect(!playback.play(.{ .file = "/songs/good.mp3" }, 0));
    try std.testing.expectEqualStrings("Install ffmpeg to play music.", playback.problem.?);
}

test "a decoder that says nothing is given up" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    var playback = silent();
    defer playback.stop();
    playback.ffmpeg = try writeProgram(&directory, &buffer, "#!/bin/sh\nexec sleep 60\n");
    try std.testing.expect(playback.play(.{ .file = "/songs/slow.mp3" }, 0));
    _ = try until(&playback, .broken, patience_ms + 1000);
}

test "a player gets the samples, and one that ends pauses the song" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var playback = silent();
    defer playback.stop();
    try std.testing.expect(playback.play(sample(1, 60), 60));
    // As a player: it reads two seconds at once, and then ends.
    playback.output.choice = .auto;
    playback.output.running = .aplay;
    playback.output.command = try .start(test_io, &.{ "sh", "-c", "head -c 384000 >/dev/null" }, .{ .input = true });
    var news: Event = .none;
    for (0..2000) |_| {
        test_io.sleep(.fromMilliseconds(2), .awake) catch {};
        news = playback.work(2);
        if (news != .none) break;
    }
    try std.testing.expectEqual(Event.stopped, news);
    try std.testing.expect(playback.is_loaded and !playback.is_playing);
    try std.testing.expect(playback.problem != null);
    const position = playback.positionMs();
    try std.testing.expect(position > 1000 and position < 2600);
}
