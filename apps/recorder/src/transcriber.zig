//! Writes down a recording, however long it is: a piece of about five minutes at a time, so that
//! whisper-cli needs the same memory for a talk as for a note. A piece ends where it is quietest,
//! which is seldom inside a word, and a short rest goes with the last one. After each piece the text so far is saved, and what has come of the piece itself
//! when the work is stopped. So nothing is lost, and the work can be continued from there.
//!
//! A text that changed meanwhile isn't replaced: the new one then gets a name of its own. One that
//! can't be saved stays in memory, and stop tries again.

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
    const block = @max(1, @as(usize, info.rate) * block_ms / 1000);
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
    /// What that file was at the start. Another one can get its name meanwhile.
    sound: ?recordings.Sound = null,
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
    /// How many timed lines the program has written about the piece.
    heard: usize = 0,
    /// One of its lines can't be read, so words may be missing from there on.
    is_damaged: bool = false,
    /// A whole transcript is there already. It stays until the new one is whole too.
    keeps_old: bool = false,
    /// The text is only here, as it couldn't be saved. It then stays after the end of the work.
    unsaved: bool = false,
    /// Another text has the name of the recording, so this one got a name of its own.
    moved: bool = false,
    /// It moved because the recording was replaced.
    is_replaced: bool = false,
    /// This work has saved a text under the name of the recording.
    has_saved: bool = false,
    text_name_buffer: [recordings.max_name]u8 = undefined,
    text_name_len: usize = 0,
    /// Which text the next save may replace: the one that the user saw, and then the last one saved.
    seen: ?recordings.Version = null,
    /// What an unfinished file had, which stays as it is, and how many sentences that is. It is at the
    /// start of the file's text.
    kept_len: usize = 0,
    kept_count: usize = 0,
    /// The text of the file. It never gets longer than Recorder can read again.
    file_text: recordings.TextRoom = undefined,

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

    /// The recording of the last work, also after its end.
    pub fn lastName(self: *const Transcriber) []const u8 {
        return self.name_buffer[0..self.name_len];
    }

    pub fn isBusyWith(self: *const Transcriber, wanted: []const u8) bool {
        return std.mem.eql(u8, self.name() orelse return false, wanted);
    }

    /// Whether a text of this recording is only here.
    pub fn hasUnsaved(self: *const Transcriber, wanted: []const u8) bool {
        return self.unsaved and std.mem.eql(u8, self.lastName(), wanted);
    }

    /// The version that the text of a recording has from this work, or null.
    pub fn savedText(self: *const Transcriber, wanted: []const u8) ?recordings.Version {
        return if (std.mem.eql(u8, self.lastName(), wanted) and std.mem.eql(u8, self.textName(), wanted)) self.seen else null;
    }

    /// The name of the text's file, without its ending.
    pub fn textName(self: *const Transcriber) []const u8 {
        return self.text_name_buffer[0..self.text_name_len];
    }

    fn setTextName(self: *Transcriber, new: []const u8) void {
        @memcpy(self.text_name_buffer[0..new.len], new);
        self.text_name_len = new.len;
    }

    fn setName(self: *Transcriber, new: []const u8) void {
        @memcpy(self.name_buffer[0..new.len], new);
        self.name_len = new.len;
    }

    /// The recording got a new name: its text goes there, unless that has a name of its own.
    pub fn rename(self: *Transcriber, new: []const u8) void {
        if (std.mem.eql(u8, self.textName(), self.lastName())) self.setTextName(new);
        self.setName(new);
        // The new name is a change of the file, which an open one shows by itself.
        if (self.file == null) self.sound = recordings.soundIn(self.io, self.folder(), new) catch self.sound;
    }

    /// Whether another recording has the name now, or the same one has other sound. One that can't
    /// be looked at may be another. When the recording has gone, nothing else has the name.
    pub fn hasOtherSound(self: *const Transcriber) bool {
        const known = self.sound orelse return true;
        const now = recordings.soundIn(self.io, self.folder(), self.lastName()) catch |err| return err != error.FileNotFound;
        if (now.size != known.size or now.modified != known.modified) return true;
        // While it is open, no other file can get its number, and new rights or a link are no change.
        const same = if (self.file) |file| recordings.soundOfFile(self.io, file) catch return true else known;
        return !std.meta.eql(now, same);
    }

    fn msOf(self: *const Transcriber, frame: usize) u64 {
        return @as(u64, frame) * 1000 / self.info.rate;
    }

    pub fn percent(self: *const Transcriber) u8 {
        return @intCast(@min(99, self.done_ms * 100 / @max(1, self.info.durationMs())));
    }

    /// What the file gets: what was there when the work went on, and the sentences since then.
    fn fileText(self: *Transcriber) ![]const u8 {
        var writer: std.Io.Writer = .fixed(self.file_text[self.kept_len..transcripts.max_file]);
        try self.transcript.formatFrom(self.kept_count, &writer);
        return self.file_text[0 .. self.kept_len + writer.end];
    }

    /// Saves a text under a free name, as the one of the recording belongs to something else.
    fn saveBeside(self: *Transcriber, text: []const u8) void {
        var buffer: [recordings.max_name]u8 = undefined;
        self.setTextName(recordings.saveTextBeside(self.io, self.folder(), self.lastName(), text, &buffer) catch return);
        self.seen = recordings.versionOf(text);
        self.moved = true;
        self.unsaved = false;
    }

    fn save(self: *Transcriber) void {
        self.unsaved = true;
        const text = self.fileText() catch return;
        if (std.mem.eql(u8, self.textName(), self.lastName()) and self.hasOtherSound()) {
            const part = if (self.has_saved) self.seen else null;
            self.saveBeside(text);
            if (self.unsaved) return;
            self.is_replaced = true;
            // The other recording would seem to have the text so far, and T would go on with it.
            if (part) |version| recordings.dropText(self.io, self.folder(), self.lastName(), version);
            return;
        }
        const saved = recordings.saveText(self.io, self.folder(), self.textName(), text, self.seen) catch |err| {
            if (err == error.TextChanged) self.saveBeside(text);
            return;
        };
        self.seen = saved;
        self.has_saved = true;
        self.unsaved = false;
    }

    /// Saves how far the work has come, unless a whole transcript is there or nothing is new.
    fn savePart(self: *Transcriber) void {
        self.transcript.unfinished_ms = @intCast(self.done_ms);
        if (!self.keeps_old and self.done_ms > self.started_ms) self.save();
    }

    fn close(self: *Transcriber) void {
        self.speech.cancel();
        if (self.file) |file| {
            // Its number can go to another file from now on, so this time counts too.
            if (recordings.soundOfFile(self.io, file)) |last| {
                if (self.sound) |*sound| sound.changed = last.changed;
            } else |_| {}
            file.close(self.io);
        }
        self.file = null;
    }

    /// Stops the work and keeps what has come of it. Tries again to save a text that is only here.
    pub fn stop(self: *Transcriber) void {
        if (self.file == null) {
            if (self.unsaved) self.save();
            return;
        }
        self.transcript.finish(@intCast(self.done_ms));
        self.savePart();
        self.close();
    }

    /// Stops the work and saves nothing, as for a recording that is deleted.
    pub fn abandon(self: *Transcriber) void {
        self.close();
        self.unsaved = false;
        self.moved = false;
    }

    /// The text goes to the end of the recording.
    fn finishWhole(self: *Transcriber) speeches.Outcome {
        self.transcript.unfinished_ms = null;
        self.save();
        self.close();
        return .done;
    }

    fn startPiece(self: *Transcriber, first: usize) ?speeches.Outcome {
        self.piece_first = first;
        self.piece_end = pieceEnd(self.io, self.file.?, self.info, first, self.longest_ms);
        self.parsed = 0;
        self.heard = 0;
        self.is_damaged = false;
        const outcome = self.speech.start(.{ .file = self.file.?, .info = self.info, .first = first, .frames = self.piece_end - first }) orelse return null;
        self.stop();
        return outcome;
    }

    pub const Options = struct {
        /// Try although the memory is probably too small.
        insist: bool = false,
        /// An unfinished transcript to go on with, and the text of its file.
        unfinished: ?*const transcripts.Transcript = null,
        text: []const u8 = "",
        /// A whole transcript is there, which only a whole one may replace.
        keeps_old: bool = false,
        /// Which text the user saw. Another one isn't replaced.
        seen: ?recordings.Version = null,
    };

    /// Starts the work on a recording, in place of any other. Returns an outcome at once when it
    /// can't start, or when nothing is left to do. A text of the work before that is only here is
    /// lost, so stop that first and look.
    pub fn start(self: *Transcriber, folder_path: []const u8, wanted: []const u8, options: Options) ?speeches.Outcome {
        self.stop();
        self.unsaved = false;
        self.moved = false;
        self.is_replaced = false;
        if (self.speech.prepare(options.insist)) |outcome| return outcome;
        var path: [Dir.max_path_bytes]u8 = undefined;
        const file = kit.paths.openFile(self.io, .cwd(), recordings.pathOf(folder_path, wanted, ".wav", &path) catch return .failed, .{}) catch return .failed;
        var head: [4096]u8 = undefined;
        // Before the first read, so that a change since then shows.
        const sound = recordings.soundOfFile(self.io, file) catch {
            file.close(self.io);
            return .failed;
        };
        self.info = info: {
            const size = file.length(self.io) catch 0;
            const got = file.readPositionalAll(self.io, &head, 0) catch 0;
            break :info wav.parse(head[0..got], size) catch {
                file.close(self.io);
                return .unreadable;
            };
        };
        // The times of a text have 32 bits, which is 49 days. A longer recording has a damaged rate.
        if (self.info.durationMs() > std.math.maxInt(u32)) {
            file.close(self.io);
            return .unreadable;
        }
        self.file = file;
        self.sound = sound;
        self.has_saved = false;
        @memcpy(self.folder_buffer[0..folder_path.len], folder_path);
        self.folder_len = folder_path.len;
        self.setName(wanted);
        self.setTextName(wanted);
        self.keeps_old = options.keeps_old;
        self.seen = options.seen;
        self.kept_len = 0;
        self.kept_count = 0;
        self.speech.elapsed_ms = 0;
        self.transcript = .{};
        self.done_ms = 0;
        if (options.unfinished) |text| {
            self.transcript = text.*;
            self.done_ms = @min(text.unfinished_ms orelse 0, self.info.durationMs());
            self.kept_len = transcripts.withoutMark(options.text, &self.file_text).len;
            self.kept_count = text.count;
        }
        self.started_ms = self.done_ms;
        // It was stopped just before its end, and the program can't read a piece without sound.
        if (options.unfinished != null and self.done_ms >= self.info.durationMs()) return self.finishWhole();
        return self.startPiece(@min(self.info.frames(), @as(usize, @intCast(self.done_ms * self.info.rate / 1000))));
    }

    /// Adds a line of the program to the text. Its times count from the start of the piece. Nothing
    /// follows a line that can't be read, so that the work can go on from there.
    fn addLine(self: *Transcriber, line: []const u8) void {
        if (self.is_damaged) return;
        var segment = transcripts.parseSegment(line) orelse {
            self.is_damaged = !transcripts.isRemark(line);
            return;
        };
        const start_ms: u32 = @intCast(self.msOf(self.piece_first));
        const end_ms: u32 = @intCast(self.msOf(self.piece_end));
        // The program fills a short piece up with silence, so a time can lie past its end.
        segment.start_ms = @min(segment.start_ms +| start_ms, end_ms);
        segment.end_ms = @min(segment.end_ms +| start_ms, end_ms);
        self.transcript.addSegment(segment);
        self.done_ms = @max(self.done_ms, segment.end_ms);
        self.heard += 1;
    }

    /// Reads the lines that the program has written since the last time.
    fn readLines(self: *Transcriber) void {
        while (std.mem.indexOfScalarPos(u8, self.speech.text(), self.parsed, '\n')) |line_end| {
            const line = self.speech.text()[self.parsed..line_end];
            self.parsed = line_end + 1;
            self.addLine(line);
        }
    }

    /// Reads the last line of a program that has ended, which may have no end, and says what is
    /// missing of the piece.
    fn lastProblem(self: *Transcriber) ?speeches.Outcome {
        if (self.speech.is_cut) return .incomplete;
        self.addLine(self.speech.text()[self.parsed..]);
        self.parsed = self.speech.text().len;
        if (self.is_damaged) return .incomplete;
        // It ended before it had all of the sound, so nobody wrote down the rest.
        if (self.heard > 0) return if (self.speech.has_all) null else .incomplete;
        // For silence the program writes a timed line that says so, or nothing at all. Other words, or
        // an end before all of the sound, are a failure that it didn't report.
        const said = std.mem.trim(u8, self.speech.text(), " \t\r\n");
        return if (said.len > 0 or !self.speech.has_all) .failed else null;
    }

    /// Whether the file has room for the sentences so far, after what was there and what the user added.
    fn fitsFile(self: *const Transcriber) bool {
        return self.kept_len + self.transcript.sizeFrom(self.kept_count) <= transcripts.max_file;
    }

    fn isFull(self: *const Transcriber) bool {
        return self.transcript.is_full or !self.fitsFile();
    }

    /// Ends the work where the transcript or its file has no more room. It goes up to the last whole
    /// sentence that fits.
    fn endFull(self: *Transcriber) speeches.Outcome {
        self.transcript.open_from = null;
        while (self.transcript.count > self.kept_count and !self.fitsFile()) self.transcript.count -= 1;
        const count = self.transcript.count;
        self.done_ms = if (count > self.kept_count) self.transcript.sentences[count - 1].end_ms else self.started_ms;
        self.stop();
        return .too_long;
    }

    /// Goes on with the work. Returns an outcome once it has ended.
    pub fn poll(self: *Transcriber, elapsed_ms: u32) ?speeches.Outcome {
        const outcome = self.speech.poll(elapsed_ms);
        if (self.file == null) return outcome;
        self.readLines();
        const problem = if (outcome == .done) self.lastProblem() else if (outcome == null and self.is_damaged) .incomplete else outcome;
        if (self.isFull()) return self.endFull();
        if (problem) |reason| {
            self.stop();
            return reason;
        }
        if (outcome == null) return null;
        self.done_ms = self.msOf(self.piece_end);
        self.transcript.finish(@intCast(self.done_ms));
        if (self.isFull()) return self.endFull();
        if (self.piece_end < self.info.frames()) {
            self.savePart();
            return self.startPiece(self.piece_end);
        }
        // Words are worth more than nothing, whatever the program says now.
        if (self.keeps_old and self.transcript.count == 0) {
            self.close();
            return .silent;
        }
        return self.finishWhole();
    }
};

var test_transcriber: Transcriber = undefined;
var test_transcript: transcripts.Transcript = .{};
var test_version: ?recordings.Version = null;
var test_text: recordings.TextRoom = undefined;
var test_text_len: usize = 0;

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

    /// Reads the transcript, as the app does before it goes on with one. False when there is none.
    fn load(self: *const TestTalk) bool {
        const loaded = recordings.loadText(std.testing.io, self.folder(), "talk", &test_transcript, &test_text);
        test_version = loaded.version;
        test_text_len = loaded.text.len;
        return loaded.kind == .transcript;
    }

    fn goOn(self: *const TestTalk) ?speeches.Outcome {
        return test_transcriber.start(self.folder(), "talk", .{ .unfinished = &test_transcript, .text = test_text[0..test_text_len], .seen = test_version });
    }

    fn writeText(self: *const TestTalk, name: []const u8, text: []const u8) !void {
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = text });
    }

    fn expectText(self: *const TestTalk, name: []const u8, wanted: []const u8) !void {
        var read: [512]u8 = undefined;
        try std.testing.expectEqualStrings(wanted, try self.directory.dir.readFile(std.testing.io, name, &read));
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
    try std.testing.expectEqual(null, talk.goOn());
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
    try recordings.saveSample(talk.folder(), "talk");
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{ .keeps_old = true, .seen = test_version }));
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

test "a text that comes or changes while the work goes on stays, and the new one goes beside it" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    try talk.init("#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  Whole.'\n");
    defer talk.directory.cleanup();
    // One recording is one piece here.
    test_transcriber.longest_ms = 10_000;
    const whole = "[00:00:00.000 --> 00:00:02.000]  Whole.\n";
    // It came before the first save.
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    try talk.writeText("talk.txt", "Personal notes.\n");
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    try std.testing.expect(test_transcriber.moved and !test_transcriber.unsaved);
    try std.testing.expectEqualStrings("talk-2", test_transcriber.textName());
    try talk.expectText("talk.txt", "Personal notes.\n");
    try talk.expectText("talk-2.txt", whole);
    // It is a transcript that the user corrects after choosing to write it again.
    try talk.writeText("talk.txt", transcripts.sample);
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{ .keeps_old = true, .seen = test_version }));
    try talk.writeText("talk.txt", transcripts.sample ++ "Corrected.\n");
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    try talk.expectText("talk.txt", transcripts.sample ++ "Corrected.\n");
    try talk.expectText("talk-3.txt", whole);
    // The version that was seen is replaced.
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{ .keeps_old = true, .seen = test_version }));
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    try std.testing.expect(!test_transcriber.moved);
    try talk.expectText("talk.txt", whole);
}

test "a recording that is replaced while the work goes on doesn't get the text of the one before" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const whole = "[00:00:00.000 --> 00:00:02.000]  Whole.\n";
    const Case = enum { before_a_save, between_pieces, own_text, gone, renamed };
    for (std.enums.values(Case)) |case| {
        var talk: TestTalk = undefined;
        try talk.init(if (case == .between_pieces or case == .own_text) says_length else "#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  Whole.'\n");
        defer talk.directory.cleanup();
        const folder = talk.directory.dir;
        if (case != .between_pieces and case != .own_text) test_transcriber.longest_ms = 10_000;
        // The same size and the same time, in another file.
        try folder.copyFile("talk.wav", folder, "new.wav", io, .{});
        try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
        if (case == .between_pieces or case == .own_text) while (!talk.load()) {
            try std.testing.expectEqual(null, test_transcriber.poll(5));
            io.sleep(.fromMilliseconds(2), .awake) catch {};
        };
        switch (case) {
            .gone => try folder.deleteFile(io, "talk.wav"),
            .renamed => {
                try folder.rename("talk.wav", folder, "b.wav", io);
                test_transcriber.rename("b");
            },
            .own_text => {
                try folder.rename("new.wav", folder, "talk.wav", io);
                try talk.writeText("talk.txt", "Personal notes.\n");
            },
            else => try folder.rename("new.wav", folder, "talk.wav", io),
        }
        try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
        try std.testing.expect(!test_transcriber.unsaved);
        switch (case) {
            // Nothing else has the name.
            .gone => try talk.expectText("talk.txt", whole),
            // Its new name is no change.
            .renamed => try talk.expectText("b.txt", whole),
            .before_a_save => {
                try std.testing.expect(!talk.load());
                try talk.expectText("talk-2.txt", whole);
            },
            // The part that was saved before goes with the rest, and a text of the user stays.
            .between_pieces, .own_text => {
                if (case == .own_text) try talk.expectText("talk.txt", "Personal notes.\n") else try std.testing.expectEqual(.none, recordings.textFileIn(io, talk.folder(), "talk"));
                const loaded = recordings.loadText(io, talk.folder(), "talk-2", &test_transcript, &test_text);
                try std.testing.expectEqual(.transcript, loaded.kind);
                try std.testing.expectEqualStrings("It has 2851 ms.", test_transcript.sentenceText(0));
                try std.testing.expectEqual(null, test_transcript.unfinished_ms);
            },
        }
        try std.testing.expectEqual(case == .before_a_save or case == .between_pieces or case == .own_text, test_transcriber.moved);
    }
}

test "a text that changes between two pieces stays too" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    try talk.init(says_length);
    defer talk.directory.cleanup();
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    while (!talk.load()) {
        try std.testing.expectEqual(null, test_transcriber.poll(5));
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    try talk.writeText("talk.txt", "Personal notes.\n");
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    try talk.expectText("talk.txt", "Personal notes.\n");
    try std.testing.expect(recordings.loadText(std.testing.io, talk.folder(), "talk-2", &test_transcript, &test_text).kind == .transcript);
    try std.testing.expectEqualStrings("It has 2851 ms.", test_transcript.sentenceText(0));
    try std.testing.expectEqual(null, test_transcript.unfinished_ms);
}

test "work that goes on keeps the lines of the user" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    try talk.init("#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  End.'\n");
    defer talk.directory.cleanup();
    test_transcriber.longest_ms = 10_000;
    const start = "At the river\n[00:00:00.000 --> 00:00:02.000]  One, corrected.\nIt was loud here.\n[00:00:02.000 --> 00:00:04.000]  Two.\n";
    try talk.writeText("talk.txt", start ++ "[Unfinished] The text goes up to 00:00:04.000.\nAsk Ada");
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(null, talk.goOn());
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    try talk.expectText("talk.txt", start ++ "Ask Ada\n[00:00:04.000 --> 00:00:06.000]  End.\n");
    // One that was stopped just before its end needs no program.
    try talk.setScript("#!/bin/sh\nexit 9\n");
    try talk.writeText("talk.txt", start ++ "[Unfinished] The text goes up to 00:00:10.000.\n");
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(speeches.Outcome.done, talk.goOn().?);
    try talk.expectText("talk.txt", start);
}

test "an incomplete text never replaces a whole one, and silence is told from a failure" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var talk: TestTalk = undefined;
    try talk.init("");
    defer talk.directory.cleanup();
    test_transcriber.longest_ms = 10_000;
    const reads = "#!/bin/sh\ncat > /dev/null\n";
    const Case = struct {
        script: []const u8,
        outcome: speeches.Outcome,
        /// What a first transcript has then. Null without a file.
        first: ?[]const u8,
    };
    for ([_]Case{
        // A last line without its end counts.
        .{ .script = reads ++ "printf '[00:00:00.000 --> 00:00:02.000]  Whole.'\n", .outcome = .done, .first = "[00:00:00.000 --> 00:00:02.000]  Whole.\n" },
        // Cut inside a line. What came before it is kept.
        .{ .script = reads ++ "printf '[00:00:00.000 --> 00:00:02.000]  One.\\n[00:00:02.000 --> 00'\n", .outcome = .incomplete, .first = "[00:00:00.000 --> 00:00:02.000]  One.\n[Unfinished] The text goes up to 00:00:02.000.\n" },
        // More than the memory for the output.
        .{ .script = reads ++ "echo '[00:00:00.000 --> 00:00:02.000]  One.'\nhead -c 70000 /dev/zero | tr '\\0' '\\n'\necho '[00:00:02.000 --> 00:00:04.000]  Two.'\n", .outcome = .incomplete, .first = "[00:00:00.000 --> 00:00:02.000]  One.\n[Unfinished] The text goes up to 00:00:02.000.\n" },
        // A damaged line counts too when another follows, or only its own end. T goes on before it.
        .{ .script = reads ++ "printf '[00:00:00.000 --> 00:00:02.000]  One.\\n[00:00:02.000 --> 00\\n'\n", .outcome = .incomplete, .first = "[00:00:00.000 --> 00:00:02.000]  One.\n[Unfinished] The text goes up to 00:00:02.000.\n" },
        .{ .script = reads ++ "printf '[00:00:00.000 --> 00:00:02.000]  One.\\n:04.000]  Two.\\n[00:00:04.000 --> 00:00:06.000]  Three.\\n'\n", .outcome = .incomplete, .first = "[00:00:00.000 --> 00:00:02.000]  One.\n[Unfinished] The text goes up to 00:00:02.000.\n" },
        // It says what it does, which isn't a part of the text.
        .{ .script = reads ++ "printf '\\nmain: processing\\n[00:00:00.000 --> 00:00:02.000]  Whole.\\n  \\n'\n", .outcome = .done, .first = "[00:00:00.000 --> 00:00:02.000]  Whole.\n" },
        // Words, but the program didn't read all of the sound.
        .{ .script = "#!/bin/sh\nhead -c 100 > /dev/null\nexec 0<&-\necho '[00:00:00.000 --> 00:00:02.000]  One.'\nsleep 0.1\n", .outcome = .incomplete, .first = "[00:00:00.000 --> 00:00:02.000]  One.\n[Unfinished] The text goes up to 00:00:02.000.\n" },
        // Other words than a transcript, and an end before the sound was read.
        .{ .script = reads ++ "echo 'usage: whisper-cli'\n", .outcome = .failed, .first = null },
        .{ .script = "#!/bin/sh\nexec 0<&-\nsleep 0.1\n", .outcome = .failed, .first = null },
        // Silence is an empty text, and no reason to drop words.
        .{ .script = reads ++ "echo '[00:00:00.000 --> 00:00:10.000]  [BLANK_AUDIO]'\n", .outcome = .done, .first = "" },
        .{ .script = reads, .outcome = .done, .first = "" },
    }) |case| {
        try talk.setScript(case.script);
        talk.directory.dir.deleteFile(io, "talk.txt") catch {};
        try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
        try std.testing.expectEqual(case.outcome, try waitForEnd());
        if (case.first) |wanted| try talk.expectText("talk.txt", wanted) else try std.testing.expect(!talk.load());
        // The same over a text that the user has corrected.
        try talk.writeText("talk.txt", transcripts.sample);
        try std.testing.expect(talk.load());
        try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{ .keeps_old = true, .seen = test_version }));
        const is_empty = if (case.first) |wanted| wanted.len == 0 else false;
        try std.testing.expectEqual(if (is_empty) speeches.Outcome.silent else case.outcome, try waitForEnd());
        try talk.expectText("talk.txt", if (case.outcome == .done and !is_empty) case.first.? else transcripts.sample);
    }
}

test "a damaged line in a later piece keeps the pieces before it, and the work goes on from there" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    // The second piece ends in a damaged line, and is whole at the next try.
    try talk.init(
        \\#!/bin/sh
        \\cat > /dev/null
        \\echo '[00:00:00.000 --> 00:00:01.000]  One.'
        \\if [ -e "$0.first" ] && [ ! -e "$0.second" ]; then : > "$0.second"; echo '[00:00:01.000 -'; fi
        \\: > "$0.first"
        \\
    );
    defer talk.directory.cleanup();
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    try std.testing.expectEqual(speeches.Outcome.incomplete, try waitForEnd());
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(2, test_transcript.count);
    try std.testing.expectEqual(3850, test_transcript.unfinished_ms.?);
    try std.testing.expectEqual(null, talk.goOn());
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(null, test_transcript.unfinished_ms);
}

test "a transcript that is full keeps its whole sentences, and says where it ends" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    try talk.init("#!/bin/sh\ncat > /dev/null\nyes '[00:00:01.000 --> 00:00:02.000]  Yes.' | head -n 1026\n");
    defer talk.directory.cleanup();
    test_transcriber.longest_ms = 10_000;
    try talk.writeText("talk.txt", transcripts.sample);
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{ .keeps_old = true, .seen = test_version }));
    try std.testing.expectEqual(speeches.Outcome.too_long, try waitForEnd());
    try talk.expectText("talk.txt", transcripts.sample);
    try talk.directory.dir.deleteFile(std.testing.io, "talk.txt");
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    try std.testing.expectEqual(speeches.Outcome.too_long, try waitForEnd());
    try std.testing.expect(talk.load());
    try std.testing.expectEqual(transcripts.max_sentences, test_transcript.count);
    try std.testing.expectEqual(2000, test_transcript.unfinished_ms.?);
}

test "a text that goes on never gets longer than Recorder can read again" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    // Three sentences for each piece, and the last one has no end.
    try talk.init("#!/bin/sh\ncat > /dev/null\nfor n in 1 2; do echo \"[00:00:0$n.000 --> 00:00:0$n.500]  New.\"; done\necho '[00:00:03.000 --> 00:00:03.500]  Open'\n");
    defer talk.directory.cleanup();
    test_transcriber.longest_ms = 10_000;
    const start = "[00:00:00.000 --> 00:00:01.000]  Old.\n";
    const mark = "[Unfinished] The text goes up to 00:00:01.000.\n";
    const added = "[00:00:02.000 --> 00:00:02.500]  New.\n";
    // It ends with the recording.
    const last = "[00:00:04.000 --> 00:00:10.000]  Open\n";
    const Static = struct {
        var text: recordings.TextRoom = undefined;
    };
    const Case = struct { room: usize, outcome: speeches.Outcome, end: []const u8 };
    for ([_]Case{
        // What there is room for beside the notes and the line of the mark.
        .{ .room = 2 * added.len + last.len, .outcome = .done, .end = "[00:00:03.000 --> 00:00:03.500]  New.\n" ++ last },
        .{ .room = 2 * added.len + last.len - 1, .outcome = .too_long, .end = "[Unfinished] The text goes up to 00:00:03.500.\n" },
        .{ .room = added.len, .outcome = .too_long, .end = "[Unfinished] The text goes up to 00:00:02.500.\n" },
        .{ .room = added.len - 1, .outcome = .too_long, .end = mark },
        .{ .room = 0, .outcome = .too_long, .end = mark },
    }) |case| {
        const size = transcripts.max_file - case.room;
        @memset(Static.text[0..size], 'n');
        @memcpy(Static.text[0..start.len], start);
        Static.text[size - mark.len - 1] = '\n';
        @memcpy(Static.text[size - mark.len ..][0..mark.len], mark);
        try talk.writeText("talk.txt", Static.text[0..size]);
        try std.testing.expect(talk.load());
        try std.testing.expectEqual(null, talk.goOn());
        try std.testing.expectEqual(case.outcome, try waitForEnd());
        try std.testing.expect(!test_transcriber.moved and !test_transcriber.unsaved);
        // Everything that was there stays, and the file opens again.
        try std.testing.expect(talk.load());
        const now = test_text[0..test_text_len];
        try std.testing.expectEqualStrings(Static.text[0 .. size - mark.len], now[0 .. size - mark.len]);
        try std.testing.expect(std.mem.endsWith(u8, now, case.end));
        if (case.outcome == .done) continue;
        // T again finds no more room, and changes nothing.
        const before = test_version;
        try std.testing.expectEqual(null, talk.goOn());
        try std.testing.expectEqual(speeches.Outcome.too_long, try waitForEnd());
        try std.testing.expect(talk.load());
        try std.testing.expectEqual(before, test_version);
    }
}

test "a recording that is a pipe ends the work at once" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var talk: TestTalk = undefined;
    try talk.init(says_length);
    defer talk.directory.cleanup();
    var path: [160]u8 = undefined;
    var pipes: kit.paths.TestPipes = try .make(std.testing.io, &.{try std.fmt.bufPrint(&path, "{s}/feed.wav", .{talk.folder()})});
    const outcome = test_transcriber.start(talk.folder(), "feed", .{});
    try pipes.expectNoWait();
    try std.testing.expectEqual(speeches.Outcome.failed, outcome.?);
}

test "a recording with a damaged rate can't be read, and the program doesn't start" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var talk: TestTalk = undefined;
    try talk.init("#!/bin/sh\n: > \"$0.started\"\ncat > /dev/null\n");
    defer talk.directory.cleanup();
    const file = try talk.directory.dir.openFile(io, "talk.wav", .{ .mode = .read_write });
    defer file.close(io);
    // One that is too high for the header, and one that makes the times of the recording too long.
    for ([_]struct { u32, u64 }{ .{ recordings.rate | 1 << 31, 320_044 }, .{ 1, 9_000_044 } }) |case| {
        var bytes: [4]u8 = undefined;
        std.mem.writeInt(u32, &bytes, case[0], .little);
        try file.writePositionalAll(io, &bytes, 24);
        // Without a size in the header the samples go to the end.
        try file.writePositionalAll(io, &@as([4]u8, @splat(0)), 40);
        try file.setLength(io, case[1]);
        try std.testing.expectEqual(speeches.Outcome.unreadable, test_transcriber.start(talk.folder(), "talk", .{}).?);
        try std.testing.expectEqual(null, test_transcriber.name());
        try std.testing.expectError(error.FileNotFound, talk.directory.dir.access(io, "whisper.started", .{}));
        try std.testing.expect(!talk.load());
    }
}

test "a recording that gets shorter ends the work, and isn't taken for silence" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var talk: TestTalk = undefined;
    try talk.init("#!/bin/sh\ncat > /dev/null\n");
    defer talk.directory.cleanup();
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    const file = try talk.directory.dir.openFile(io, "talk.wav", .{ .mode = .read_write });
    try file.setLength(io, 2000);
    file.close(io);
    try std.testing.expectEqual(speeches.Outcome.unreadable, try waitForEnd());
    try std.testing.expect(!test_transcriber.speech.isRunning() and !talk.load());
}

test "a text that can't be saved stays in memory, and stop tries again" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var talk: TestTalk = undefined;
    try talk.init("#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  Whole.'\nsleep 0.3\n");
    defer talk.directory.cleanup();
    test_transcriber.longest_ms = 10_000;
    try std.testing.expectEqual(null, test_transcriber.start(talk.folder(), "talk", .{}));
    while (test_transcriber.done_ms == 0) try std.testing.expectEqual(null, test_transcriber.poll(5));
    var moved: [160]u8 = undefined;
    const away = try std.fmt.bufPrint(&moved, "{s}-away", .{talk.folder()});
    try Dir.cwd().rename(talk.folder(), Dir.cwd(), away, io);
    try std.testing.expectEqual(speeches.Outcome.done, try waitForEnd());
    test_transcriber.stop();
    try std.testing.expect(test_transcriber.hasUnsaved("talk") and !test_transcriber.hasUnsaved("other"));
    try Dir.cwd().rename(away, Dir.cwd(), talk.folder(), io);
    test_transcriber.stop();
    try std.testing.expect(!test_transcriber.unsaved);
    try talk.expectText("talk.txt", "[00:00:00.000 --> 00:00:02.000]  Whole.\n");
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
    // No real recording has this rate, but its header can say so.
    var fast = info;
    fast.rate = 100_000_000;
    try std.testing.expectEqual(100_000, pieceEnd(io, file, fast, 0, 1));
    // Always further, also where nothing is quiet and where a piece is shorter than a block.
    var at: usize = 0;
    while (at < info.frames()) {
        const end = pieceEnd(io, file, info, at, 150);
        try std.testing.expect(end > at);
        at = end;
    }
}
