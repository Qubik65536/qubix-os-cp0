//! Writes down a recording, however long it is: a piece of up to five minutes at a time, so that
//! whisper-cli needs the same memory for a talk as for a note. A piece ends where it is quiet, not
//! inside a word. After each piece the text so far is saved, and what has come of the piece itself
//! when the work is stopped. So nothing is lost, and the work can be continued from there.

const std = @import("std");
const kit = @import("kit");
const recordings = @import("recordings.zig");
const speeches = @import("speech.zig");
const transcripts = @import("transcript.zig");

const Dir = std.Io.Dir;
const wav = kit.wav;

const piece_ms = 5 * 60 * 1000;
/// A piece may end this much earlier, where it is quietest.
const search_ms = 15 * 1000;
/// Loudness is compared in blocks of this length, three at a time.
const block_ms = 100;

/// Where a piece that starts at `first` ends: with the recording, or in the quietest moment before
/// the piece gets too long.
fn pieceEnd(io: std.Io, file: std.Io.File, info: wav.Info, first: usize, longest_ms: u64) usize {
    const frames = info.frames();
    const longest: usize = @intCast(longest_ms * info.rate / 1000);
    // A short rest goes along.
    if (frames - first <= longest + longest / 10) return frames;
    const block = @max(1, info.rate * block_ms / 1000);
    const count = @min(search_ms / block_ms, longest / 2 / block);
    const start = first + longest - count * block;
    const frame_size = 2 * @as(usize, info.channels);
    var loudness: [search_ms / block_ms]u64 = @splat(0);
    var bytes: [4096]u8 = undefined;
    for (loudness[0..count], 0..) |*sum, number| {
        var done: usize = 0;
        while (done < block) {
            const wanted = bytes[0 .. @min(block - done, bytes.len / frame_size) * frame_size];
            const got = file.readPositionalAll(io, wanted, info.data_start + (start + number * block + done) * frame_size) catch 0;
            @memset(wanted[got..], 0);
            for (0..wanted.len / 2) |index| sum.* += @abs(std.mem.readInt(i16, wanted[index * 2 ..][0..2], .little));
            done += wanted.len / frame_size;
        }
    }
    if (count < 3) return first + longest;
    var quietest: usize = 0;
    var least: u64 = std.math.maxInt(u64);
    for (0..count - 2) |index| {
        const sum = loudness[index] + loudness[index + 1] + loudness[index + 2];
        // Of moments that are as quiet as each other the last one makes the longest piece.
        if (sum <= least) {
            least = sum;
            quietest = index;
        }
    }
    return start + quietest * block + block * 3 / 2;
}

pub const Transcriber = struct {
    io: std.Io,
    speech: speeches.Speech,
    /// Shorter in tests.
    longest_ms: u64 = piece_ms,
    folder_buffer: [Dir.max_path_bytes]u8 = undefined,
    folder_len: usize = 0,
    name_buffer: [recordings.max_name]u8 = undefined,
    name_len: usize = 0,
    /// The recording, open while the work goes on.
    file: ?std.Io.File = null,
    info: wav.Info = undefined,
    /// The text so far.
    transcript: transcripts.Transcript = .{},
    /// The piece that the program works on, in frames.
    piece_first: usize = 0,
    piece_end: usize = 0,
    /// How much of the program's output has been read into the transcript.
    parsed: usize = 0,
    /// The text goes up to here, and where this run has started.
    done_ms: u64 = 0,
    started_ms: u64 = 0,
    /// A whole transcript is there already. It stays until the new one is whole too.
    keeps_old: bool = false,
    /// The text couldn't be saved.
    save_failed: bool = false,
    file_text: [transcripts.max_file]u8 = undefined,

    pub fn init(io: std.Io) Transcriber {
        return .{ .io = io, .speech = .{ .io = io } };
    }

    fn folder(self: *const Transcriber) []const u8 {
        return self.folder_buffer[0..self.folder_len];
    }

    /// The recording being written down, or null.
    pub fn name(self: *const Transcriber) ?[]const u8 {
        return if (self.file == null) null else self.name_buffer[0..self.name_len];
    }

    pub fn isBusyWith(self: *const Transcriber, wanted: []const u8) bool {
        return std.mem.eql(u8, self.name() orelse return false, wanted);
    }

    /// The recording got a new name: its text goes there.
    pub fn rename(self: *Transcriber, new: []const u8) void {
        @memcpy(self.name_buffer[0..new.len], new);
        self.name_len = new.len;
    }

    fn msOf(self: *const Transcriber, frame: usize) u64 {
        return @as(u64, frame) * 1000 / self.info.rate;
    }

    pub fn percent(self: *const Transcriber) u8 {
        return @intCast(@min(99, self.done_ms * 100 / @max(1, self.info.durationMs())));
    }

    fn save(self: *Transcriber) void {
        recordings.saveTranscript(self.io, self.folder(), self.name_buffer[0..self.name_len], &self.transcript, &self.file_text) catch {
            self.save_failed = true;
        };
    }

    /// Saves how far the work has come, unless a whole transcript is there or nothing is new.
    fn savePart(self: *Transcriber) void {
        self.transcript.unfinished_ms = @intCast(self.done_ms);
        if (!self.keeps_old and self.done_ms > self.started_ms) self.save();
    }

    fn close(self: *Transcriber) void {
        self.speech.cancel();
        if (self.file) |file| file.close(self.io);
        self.file = null;
    }

    /// Stops the work and keeps what has come of it.
    pub fn stop(self: *Transcriber) void {
        if (self.file == null) return;
        self.transcript.finish(@intCast(self.done_ms));
        self.savePart();
        self.close();
    }

    /// Stops the work and saves nothing, as for a recording that is deleted.
    pub fn abandon(self: *Transcriber) void {
        self.close();
    }

    fn startPiece(self: *Transcriber, first: usize) ?speeches.Outcome {
        self.piece_first = first;
        self.piece_end = pieceEnd(self.io, self.file.?, self.info, first, self.longest_ms);
        self.parsed = 0;
        const outcome = self.speech.start(.{ .file = self.file.?, .info = self.info, .first = first, .frames = self.piece_end - first }) orelse return null;
        self.stop();
        return outcome;
    }

    pub const Options = struct {
        /// Try although the memory is probably too small.
        insist: bool = false,
        /// An unfinished transcript to go on with.
        unfinished: ?*const transcripts.Transcript = null,
        /// A whole transcript is there, which only a whole one may replace.
        keeps_old: bool = false,
    };

    /// Starts the work on a recording, in place of any other. Returns an outcome at once when it
    /// can't start.
    pub fn start(self: *Transcriber, folder_path: []const u8, wanted: []const u8, options: Options) ?speeches.Outcome {
        self.stop();
        self.save_failed = false;
        if (self.speech.prepare(options.insist)) |outcome| return outcome;
        var path: [Dir.max_path_bytes]u8 = undefined;
        const file = Dir.cwd().openFile(self.io, recordings.pathOf(folder_path, wanted, ".wav", &path) catch return .failed, .{}) catch return .failed;
        var head: [4096]u8 = undefined;
        self.info = info: {
            const size = file.length(self.io) catch 0;
            const got = file.readPositionalAll(self.io, &head, 0) catch 0;
            break :info wav.parse(head[0..got], size) catch {
                file.close(self.io);
                return .failed;
            };
        };
        self.file = file;
        @memcpy(self.folder_buffer[0..folder_path.len], folder_path);
        self.folder_len = folder_path.len;
        self.rename(wanted);
        self.keeps_old = options.keeps_old;
        self.speech.elapsed_ms = 0;
        self.transcript = .{};
        self.done_ms = 0;
        if (options.unfinished) |text| {
            self.transcript = text.*;
            self.done_ms = @min(text.unfinished_ms orelse 0, self.info.durationMs());
        }
        self.started_ms = self.done_ms;
        return self.startPiece(@min(self.info.frames(), @as(usize, @intCast(self.done_ms * self.info.rate / 1000))));
    }

    /// Reads the segments that the program has written since the last time. Its times count from the
    /// start of the piece.
    fn readSegments(self: *Transcriber) void {
        const start_ms: u32 = @intCast(self.msOf(self.piece_first));
        const end_ms: u32 = @intCast(self.msOf(self.piece_end));
        while (std.mem.indexOfScalarPos(u8, self.speech.text(), self.parsed, '\n')) |line_end| {
            const line = self.speech.text()[self.parsed..line_end];
            self.parsed = line_end + 1;
            var segment = transcripts.parseSegment(line) orelse continue;
            // The program fills a short piece up with silence, so a time can lie past its end.
            segment.start_ms = @min(segment.start_ms +| start_ms, end_ms);
            segment.end_ms = @min(segment.end_ms +| start_ms, end_ms);
            self.transcript.addSegment(segment);
            self.done_ms = @max(self.done_ms, segment.end_ms);
        }
    }

    /// Goes on with the work. Returns an outcome once it has ended.
    pub fn poll(self: *Transcriber, elapsed_ms: u32) ?speeches.Outcome {
        const outcome = self.speech.poll(elapsed_ms);
        if (self.file == null) return outcome;
        self.readSegments();
        const ended = outcome orelse return null;
        if (ended != .done) {
            self.stop();
            return ended;
        }
        self.done_ms = self.msOf(self.piece_end);
        self.transcript.finish(@intCast(self.done_ms));
        if (self.piece_end < self.info.frames()) {
            self.savePart();
            return self.startPiece(self.piece_end);
        }
        self.transcript.unfinished_ms = null;
        self.save();
        self.close();
        return .done;
    }
};

var test_transcriber: Transcriber = undefined;
var test_transcript: transcripts.Transcript = .{};
var test_text: [transcripts.max_file]u8 = undefined;

/// A folder with a recording of ten seconds, "talk", that is loud but for a quiet moment around
/// 2.8 s, and with a stand-in for whisper-cli that writes a sentence for each piece.
const TestTalk = struct {
    directory: std.testing.TmpDir,
    buffer: [128]u8 = undefined,
    len: usize = 0,
    program: [160]u8 = undefined,
    model: [160]u8 = undefined,

    fn folder(self: *const TestTalk) []const u8 {
        return self.buffer[0..self.len];
    }

    fn setScript(self: *TestTalk, script: []const u8) !void {
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = "whisper", .data = script, .flags = .{ .permissions = .executable_file } });
    }

    fn init(self: *TestTalk, script: []const u8) !void {
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        self.len = (try recordings.testFolder(&self.directory, &self.buffer)).len;
        try self.setScript(script);
        try self.directory.dir.writeFile(io, .{ .sub_path = "model", .data = &speeches.testModel(false) });
        var take = try recordings.Take.begin(io, self.folder(), "talk");
        var samples: [recordings.rate / 10]i16 = undefined;
        for (0..100) |tenth| {
            @memset(&samples, if (tenth >= 26 and tenth < 30) 3 else 9000);
            try take.append(&samples);
        }
        var saved: [recordings.max_name]u8 = undefined;
        _ = try take.save(&saved);
        test_transcriber = .init(io);
        test_transcriber.longest_ms = 3000;
        test_transcriber.speech.configure(.{
            .program = try std.fmt.bufPrint(&self.program, "{s}/whisper", .{self.folder()}),
            .model = try std.fmt.bufPrint(&self.model, "{s}/model", .{self.folder()}),
            .path = "",
            .memory = "/no/such/file",
        });
    }

    fn load(self: *const TestTalk) bool {
        return recordings.loadTranscript(std.testing.io, self.folder(), "talk", &test_transcript, &test_text);
    }
};

fn waitForEnd() !speeches.Outcome {
    for (0..4000) |_| {
        if (test_transcriber.poll(5)) |outcome| return outcome;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    return error.NeverEnded;
}

/// Says how long its sound is, from the number of bytes.
const says_length =
    \\#!/bin/sh
    \\n=$(cat | wc -c)
    \\echo "[00:00:00.000 --> 00:00:01.000]  It has $((n / 32)) ms."
    \\echo "[00:00:01.000 --> 00:00:09.000]  And"
    \\
;

test "a long recording goes in pieces that end where it is quiet, and the times add up" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    try talk.init(says_length);
    defer talk.directory.cleanup();
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    try std.testing.expect(test_transcriber.isBusyWith("talk") and !test_transcriber.isBusyWith("other"));
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    try std.testing.expectEqual(null, test_transcriber.name());
    try std.testing.expect(talk.load());
    // The text is whole, so nothing says how far it goes.
    try std.testing.expectEqual(null, test_transcript.unfinished_ms);
    // The first piece ends in the quiet moment, and 44 bytes of header are 1 ms.
    try std.testing.expectEqualStrings("It has 2851 ms.", test_transcript.sentenceText(0));
    try std.testing.expectEqual(0, test_transcript.sentences[0].start_ms);
    var pieces: usize = 0;
    var last_start: u32 = 0;
    for (test_transcript.sentences[0..test_transcript.count], 0..) |sentence, index| {
        if (std.mem.indexOf(u8, test_transcript.sentenceText(index), "It has") != null) pieces += 1;
        try std.testing.expect(sentence.start_ms >= last_start and sentence.end_ms <= 10_000);
        last_start = sentence.start_ms;
    }
    try std.testing.expectEqual(4, pieces);
}

test "work that is stopped keeps its text, and goes on from there" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    // The first piece is written down, and the second only starts.
    try talk.init(
        \\#!/bin/sh
        \\cat > /dev/null
        \\if [ -e "$0.second" ]; then
        \\  echo '[00:00:00.000 --> 00:00:01.500]  Two and'
        \\  exec sleep 20
        \\fi
        \\: > "$0.second"
        \\echo '[00:00:00.000 --> 00:00:02.000]  One.'
        \\
    );
    defer talk.directory.cleanup();
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    for (0..4000) |_| {
        try std.testing.expectEqual(null, test_transcriber.poll(5));
        if (test_transcriber.done_ms > 4000) break;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    try std.testing.expectEqual(2850 + 1500, test_transcriber.done_ms);
    try std.testing.expectEqual(43, test_transcriber.percent());
    // After each piece the text is on the card, as the battery may run out.
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(2850, test_transcript.unfinished_ms.?);
    try std.testing.expectEqual(1, test_transcript.count);
    test_transcriber.stop();
    try std.testing.expect(!test_transcriber.speech.isRunning());
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(4350, test_transcript.unfinished_ms.?);
    try std.testing.expectEqualStrings("Two and", test_transcript.sentenceText(1));
    // The rest comes after it.
    try talk.setScript(says_length);
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{ .unfinished = &test_transcript }));
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(null, test_transcript.unfinished_ms);
    try std.testing.expectEqualStrings("One.", test_transcript.sentenceText(0));
    try std.testing.expect(std.mem.startsWith(u8, test_transcript.sentenceText(1), "Two and It has "));
    try std.testing.expectEqual(2850, test_transcript.sentences[1].start_ms);
}

test "a failure keeps what was there, and a whole transcript is only replaced by a whole one" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    const fails_later =
        \\#!/bin/sh
        \\cat > /dev/null
        \\echo '[00:00:00.000 --> 00:00:02.000]  New.'
        \\[ -e "$0.second" ] && kill -9 $$
        \\: > "$0.second"
        \\
    ;
    try talk.init(fails_later);
    defer talk.directory.cleanup();
    test_transcript.parse(transcripts.sample);
    try recordings.saveTranscript(std.testing.io, talk.folder(), "talk", &test_transcript, &test_text);
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{ .keeps_old = true }));
    try std.testing.expectEqual(speeches.Outcome.stopped, try waitForEnd());
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(3, test_transcript.count);
    try std.testing.expectEqual(null, test_transcript.unfinished_ms);
    // Without one, the pieces before the failure are kept.
    try talk.directory.dir.deleteFile(std.testing.io, "talk.txt");
    try talk.directory.dir.deleteFile(std.testing.io, "whisper.second");
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    try std.testing.expectEqual(speeches.Outcome.stopped, try waitForEnd());
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(4850, test_transcript.unfinished_ms.?);
    // One that is abandoned leaves nothing.
    try talk.directory.dir.deleteFile(std.testing.io, "talk.txt");
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    test_transcriber.abandon();
    try std.testing.expect(!talk.load());
    try std.testing.expectEqual(speeches.Outcome.failed, test_transcriber.start(talk.folder(), "gone", .{}).?);
}

test "a piece ends in the quietest moment, and a short rest goes along" {
    const io = std.testing.io;
    var talk: TestTalk = undefined;
    try talk.init("");
    defer talk.directory.cleanup();
    const file = try talk.directory.dir.openFile(io, "talk.wav", .{});
    defer file.close(io);
    const info = recordings.readInfo(io, talk.directory.dir, "talk.wav").?;
    try std.testing.expectEqual(2850 * 16, pieceEnd(io, file, info, 0, 3000));
    try std.testing.expectEqual(info.frames(), pieceEnd(io, file, info, 0, 10_000));
    try std.testing.expectEqual(info.frames(), pieceEnd(io, file, info, 0, 9_500));
    // Always further, also where nothing is quiet and where a piece is shorter than a block.
    var at: usize = 0;
    while (at < info.frames()) {
        const end = pieceEnd(io, file, info, at, 150);
        try std.testing.expect(end > at);
        at = end;
    }
}
