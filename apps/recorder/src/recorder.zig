//! The voice recorder's screens: Timed Notes for the open recording, the recording screen, and
//! the list of recordings. R or Space starts a take and saves it; the transcript then lets you
//! play the recording from any sentence.

const std = @import("std");
const kit = @import("kit");
const inputs = @import("input.zig");
const recordings = @import("recordings.zig");
const transcripts = @import("transcript.zig");
const wav = @import("wav.zig");
const Player = @import("player.zig").Player;
const speeches = @import("speech.zig");

const Dir = std.Io.Dir;

const View = enum { notes, recording, list };

/// What the open recording's transcript is doing.
const Transcription = enum { none, running, done, empty, missing_program, missing_model, failed, cancelled };

/// The longest take. It is saved when it gets there: 30 minutes are 58 MB.
const max_take_ms = 30 * 60 * 1000;
/// Each bar of the recording screen is this long.
const live_bar_ms = 100;
const live_bars = recordings.outline_bars;
const seek_ms = 5000;
const message_ms = 3000;
const visible_lines = 3;
const visible_entries = 5;
/// Bars below this level are drawn as a dashed line: silence.
const quiet_level = 40;

const outline_box: kit.Rect = .{ .x = 8, .y = 45, .w = 304, .h = 21 };
const live_box: kit.Rect = .{ .x = 8, .y = 45, .w = 304, .h = 64 };

/// The documentation's pictures: the two sketches of the design.
pub const SampleView = enum { recording, notes };

/// Draws the bars of a recording or a take: one every three pixels, centred, a dashed line where
/// it is quiet. Bars before split are in the highlight colour.
fn drawBars(canvas: *kit.Canvas, box: kit.Rect, bars: []const u8, split: usize, theme: *const kit.Theme) void {
    const middle = box.y + @divTrunc(box.h, 2);
    for (bars, 0..) |bar, index| {
        const x = box.x + 2 + @as(i32, @intCast(index)) * 3;
        const color = if (index < split) theme.highlight else theme.main;
        if (bar < quiet_level) {
            canvas.fill(.{ .x = x, .y = middle, .w = 2, .h = 1 }, color);
            continue;
        }
        const height = @max(2, @divTrunc(@as(i32, bar) * (box.h - 4), 255));
        canvas.fill(.{ .x = x, .y = middle - @divTrunc(height, 2), .w = 2, .h = height }, color);
    }
}

/// A text that fits so many characters, cut with ~ at the end.
fn fitted(text: []const u8, room: usize, buffer: []u8) []const u8 {
    if (text.len <= room) return text;
    const kept = @min(room - 1, buffer.len - 1);
    @memcpy(buffer[0..kept], text[0..kept]);
    buffer[kept] = '~';
    return buffer[0 .. kept + 1];
}

/// A line of a list: selected or not, as the theme draws selection.
fn drawRow(canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, is_selected: bool) struct { name: kit.Color, text: kit.Color } {
    if (!is_selected) {
        canvas.fill(rect, theme.tile);
        canvas.strokeCorners(rect, 4, theme.main);
        return .{ .name = theme.name, .text = theme.text };
    }
    canvas.fill(rect, theme.selected_tile);
    if (theme.selected == .fill) {
        canvas.strokeCorners(rect, 4, theme.highlight);
        return .{ .name = theme.text_on_main, .text = theme.text_on_main };
    }
    canvas.stroke(rect, 2, theme.main);
    return .{ .name = theme.name, .text = theme.text };
}

fn isKey(event: kit.KeyEvent, character: u8, named: ?kit.NamedKey) bool {
    if (event.key == .character and std.ascii.toLower(event.key.character) == character) return true;
    return if (named) |key| event.is(key) else false;
}

pub const Recorder = struct {
    io: std.Io,
    folder_buffer: [Dir.max_path_bytes]u8 = undefined,
    folder_len: usize = 0,
    /// QUBIX_AUDIO_IN and QUBIX_AUDIO_DEVICE: the input opens for each take only, so that the
    /// microphone is off between takes.
    input_spec: ?[]const u8 = null,
    device_name: ?[]const u8 = null,
    file_buffer: []u8 = &.{},
    input: ?inputs.Input = null,
    player: Player,
    speech: speeches.Speech,
    list: recordings.List = .{},
    view: View = .notes,

    // The open recording.
    name_buffer: [recordings.max_name]u8 = undefined,
    name_len: usize = 0,
    duration_ms: u64 = 0,
    outline: [recordings.outline_bars]u8 = @splat(0),
    transcript: transcripts.Transcript = .{},
    transcription: Transcription = .none,
    selected: usize = 0,
    position_ms: u64 = 0,
    playing: bool = false,

    // The recording being transcribed, which may not be the open one.
    speech_name: [recordings.max_name]u8 = undefined,
    speech_name_len: usize = 0,

    // The take.
    take: ?recordings.Take = null,
    recorded_ms: u64 = 0,
    live: [live_bars]u8 = @splat(0),
    /// Bars recorded: the last live_bars of them are in live, the newest at the end.
    live_count: usize = 0,
    bar_peak: u16 = 0,
    bar_samples: usize = 0,
    asking: bool = false,
    /// R or Space while it is held: its repeats are one press.
    held: ?u8 = null,

    list_selected: usize = 0,
    list_top: usize = 0,
    message: ?[]const u8 = null,
    message_left_ms: u32 = 0,

    /// Counted for the tests: every take ends saved or discarded.
    saved: usize = 0,
    discarded: usize = 0,

    samples: [16000]i16 = undefined,
    text_buffer: [transcripts.max_text * 2]u8 = undefined,

    pub fn folder(self: *const Recorder) []const u8 {
        return self.folder_buffer[0..self.folder_len];
    }

    pub fn name(self: *const Recorder) ?[]const u8 {
        return if (self.name_len == 0) null else self.name_buffer[0..self.name_len];
    }

    fn speechName(self: *const Recorder) ?[]const u8 {
        return if (self.speech.isRunning()) self.speech_name[0..self.speech_name_len] else null;
    }

    fn say(self: *Recorder, text: []const u8) void {
        self.message = text;
        self.message_left_ms = message_ms;
    }

    fn stopPlaying(self: *Recorder) void {
        self.player.stop();
        self.playing = false;
    }

    /// Opens a recording in Timed Notes.
    fn open(self: *Recorder, wanted: []const u8) void {
        self.stopPlaying();
        @memcpy(self.name_buffer[0..wanted.len], wanted);
        self.name_len = wanted.len;
        const info = recordings.readOutline(self.io, self.folder(), wanted, &self.outline);
        self.duration_ms = if (info) |found| found.durationMs() else 0;
        self.position_ms = 0;
        self.selected = 0;
        self.transcript = .{};
        if (recordings.loadTranscript(self.io, self.folder(), wanted, &self.transcript, &self.text_buffer)) {
            self.transcription = if (self.transcript.count > 0) .done else .empty;
        } else if (self.speechName()) |busy| {
            self.transcription = if (std.mem.eql(u8, busy, wanted)) .running else .none;
        } else self.transcription = .none;
        self.view = .notes;
    }

    /// Sets up the app on a folder of recordings, and opens the newest.
    pub fn init(self: *Recorder, io: std.Io, folder_path: []const u8, player: Player) void {
        self.* = .{ .io = io, .player = player, .speech = .{ .io = io } };
        @memcpy(self.folder_buffer[0..folder_path.len], folder_path);
        self.folder_len = folder_path.len;
        if (recordings.recover(io, folder_path) > 0) self.say("A take cut short was saved.");
        self.list.read(io, folder_path);
        if (self.list.count > 0) self.open(self.list.entries[0].name());
    }

    /// Starts again on the same folder, input and programs, as when the app is opened again.
    pub fn reopen(self: *Recorder) void {
        var folder_copy: [Dir.max_path_bytes]u8 = undefined;
        const folder_path = folder_copy[0..self.folder_len];
        @memcpy(folder_path, self.folder());
        const kept = .{ self.input_spec, self.device_name, self.file_buffer, self.speech.program, self.speech.model_buffer, self.speech.model_len };
        self.init(self.io, folder_path, .init(self.io, if (self.player.program == null) "none" else self.player.program));
        self.input_spec, self.device_name, self.file_buffer, self.speech.program, self.speech.model_buffer, self.speech.model_len = kept;
    }

    fn startTranscription(self: *Recorder) void {
        const current = self.name() orelse return;
        // One at a time: a new one takes over from one still running.
        self.speech.cancel();
        var path: [Dir.max_path_bytes]u8 = undefined;
        const wav_path = recordings.pathOf(self.folder(), current, ".wav", &path) catch return;
        @memcpy(self.speech_name[0..current.len], current);
        self.speech_name_len = current.len;
        self.transcription = if (self.speech.start(wav_path)) |outcome| switch (outcome) {
            .missing_program => .missing_program,
            .missing_model => .missing_model,
            else => .failed,
        } else .running;
    }

    /// Takes the program's result, saves it, and shows it if its recording is open.
    fn finishTranscription(self: *Recorder, outcome: speeches.Outcome) void {
        const done_name = self.speech_name[0..self.speech_name_len];
        const is_open = if (self.name()) |current| std.mem.eql(u8, current, done_name) else false;
        if (outcome != .done) {
            if (is_open) self.transcription = .failed;
            return;
        }
        // Parsed into the open transcript only when it is the same recording.
        const Static = struct {
            var other: transcripts.Transcript = .{};
        };
        const target = if (is_open) &self.transcript else &Static.other;
        target.parse(self.speech.text());
        recordings.saveTranscript(self.io, self.folder(), done_name, target, &self.text_buffer) catch self.say("Can't save the transcript.");
        self.list.read(self.io, self.folder());
        if (is_open) {
            self.transcription = if (target.count > 0) .done else .empty;
            self.selected = 0;
        }
    }

    fn startRecording(self: *Recorder) void {
        self.stopPlaying();
        var input = inputs.open(self.io, self.input_spec, self.device_name, recordings.rate, self.file_buffer);
        if (input.problem) |problem| {
            input.close();
            return self.say(problem);
        }
        var wanted: [recordings.max_name]u8 = undefined;
        const now: u64 = @intCast(@max(0, @divTrunc(std.Io.Clock.real.now(self.io).toMilliseconds(), 1000)));
        self.take = recordings.Take.begin(self.io, self.folder(), recordings.nameAt(now, &wanted)) catch {
            input.close();
            return self.say("Can't write to the recordings folder.");
        };
        self.input = input;
        self.view = .recording;
        self.recorded_ms = 0;
        self.live = @splat(0);
        self.live_count = 0;
        self.bar_peak = 0;
        self.bar_samples = 0;
        self.asking = false;
    }

    fn endInput(self: *Recorder) void {
        if (self.input) |*input| input.close();
        self.input = null;
    }

    /// Saves the take, opens it in Timed Notes and starts its transcript.
    fn saveTake(self: *Recorder) void {
        var take = self.take orelse return;
        self.take = null;
        self.endInput();
        var saved_name: [recordings.max_name]u8 = undefined;
        const saved = take.save(&saved_name) catch {
            self.view = .notes;
            return self.say("Can't save the take.");
        };
        self.saved += 1;
        self.list.read(self.io, self.folder());
        self.open(saved);
        self.say("Saved.");
        self.startTranscription();
    }

    fn discardTake(self: *Recorder) void {
        var take = self.take orelse return;
        self.take = null;
        self.endInput();
        take.discard();
        self.discarded += 1;
        self.view = if (self.name() != null) .notes else .list;
        self.say("Take discarded.");
    }

    /// Adds samples of the take to its bars.
    fn addToBars(self: *Recorder, samples: []const i16) void {
        const per_bar = recordings.rate * live_bar_ms / 1000;
        for (samples) |value| {
            self.bar_peak = @max(self.bar_peak, @abs(value));
            self.bar_samples += 1;
            if (self.bar_samples < per_bar) continue;
            std.mem.copyForwards(u8, self.live[0 .. live_bars - 1], self.live[1..]);
            self.live[live_bars - 1] = recordings.level(self.bar_peak);
            self.live_count += 1;
            self.bar_peak = 0;
            self.bar_samples = 0;
        }
    }

    fn playFrom(self: *Recorder, ms: u64) void {
        const current = self.name() orelse return;
        self.position_ms = if (ms >= self.duration_ms) 0 else ms;
        self.player.play(self.folder(), current, self.position_ms);
        if (self.player.problem) |problem| self.say(problem);
        self.playing = true;
    }

    fn hasLines(self: *const Recorder) bool {
        return self.transcription == .done and self.transcript.count > 0;
    }

    /// Where Enter plays from: the selected sentence, or the paused position inside it.
    fn playStart(self: *const Recorder) u64 {
        if (!self.hasLines()) return self.position_ms;
        const sentence = self.transcript.sentences[self.selected];
        const next_start = if (self.selected + 1 < self.transcript.count) self.transcript.sentences[self.selected + 1].start_ms else self.duration_ms;
        if (self.position_ms > sentence.start_ms and self.position_ms < next_start) return self.position_ms;
        return sentence.start_ms;
    }

    fn selectLine(self: *Recorder, down: bool) void {
        if (!self.hasLines()) return;
        const last = self.transcript.count - 1;
        self.selected = if (down) @min(self.selected + 1, last) else self.selected -| 1;
        if (self.playing) self.playFrom(self.transcript.sentences[self.selected].start_ms);
    }

    fn seek(self: *Recorder, forward: bool) void {
        if (self.name() == null) return;
        const target = if (forward) @min(self.position_ms + seek_ms, self.duration_ms) else self.position_ms -| seek_ms;
        self.position_ms = target;
        if (self.hasLines()) self.selected = self.transcript.sentenceAt(target) orelse 0;
        if (self.playing) self.playFrom(target);
    }

    fn openList(self: *Recorder) void {
        self.stopPlaying();
        self.list.read(self.io, self.folder());
        self.list_selected = if (self.name()) |current| self.list.find(current) orelse 0 else 0;
        self.list_top = self.list_selected -| (visible_entries - 1);
        self.view = .list;
    }

    fn moveInList(self: *Recorder, down: bool) void {
        if (self.list.count == 0) return;
        self.list_selected = if (down) @min(self.list_selected + 1, self.list.count - 1) else self.list_selected -| 1;
        if (self.list_selected < self.list_top) self.list_top = self.list_selected;
        if (self.list_selected >= self.list_top + visible_entries) self.list_top = self.list_selected + 1 - visible_entries;
    }

    fn handleNotesKey(self: *Recorder, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc)) {
            if (self.speechName() != null and self.transcription == .running) {
                self.speech.cancel();
                self.transcription = .cancelled;
                return .none;
            }
            return .quit;
        }
        if (isKey(event, 'b', null)) {
            self.openList();
            return .none;
        }
        if (self.name() == null) return .none;
        if (isKey(event, 'f', .up)) self.selectLine(false);
        if (isKey(event, 'x', .down)) self.selectLine(true);
        if (isKey(event, 'z', .left)) self.seek(false);
        if (isKey(event, 'c', .right)) self.seek(true);
        if (isKey(event, 't', null) and self.transcription != .running) self.startTranscription();
        if (event.is(.enter)) {
            if (self.playing) {
                self.stopPlaying();
            } else self.playFrom(self.playStart());
        }
        return .none;
    }

    fn handleListKey(self: *Recorder, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc)) {
            if (self.name() == null) return .quit;
            self.view = .notes;
            return .none;
        }
        if (isKey(event, 'f', .up)) self.moveInList(false);
        if (isKey(event, 'x', .down)) self.moveInList(true);
        if (event.is(.enter) and self.list.count > 0) self.open(self.list.entries[self.list_selected].name());
        return .none;
    }

    pub fn handleKey(self: *Recorder, event: kit.KeyEvent) kit.Action {
        const record_key: ?u8 = if (isKey(event, ' ', .space)) ' ' else if (isKey(event, 'r', null)) 'r' else null;
        if (!event.down) {
            if (record_key != null and record_key == self.held) self.held = null;
            return .none;
        }
        if (record_key) |key| {
            // A held key repeats: only its first press counts.
            if (self.held == key) return .none;
            self.held = key;
            if (self.view == .recording) self.saveTake() else self.startRecording();
            return .none;
        }
        switch (self.view) {
            .recording => {
                if (event.is(.esc)) {
                    if (self.asking) self.discardTake() else self.asking = true;
                } else if (event.is(.enter)) self.asking = false;
                return .none;
            },
            .notes => return self.handleNotesKey(event),
            .list => return self.handleListKey(event),
        }
    }

    pub fn tickInterval(self: *const Recorder) ?u32 {
        if (self.take != null or self.playing) return live_bar_ms;
        if (self.speech.isRunning() or self.message != null) return 250;
        return null;
    }

    pub fn tick(self: *Recorder, elapsed_ms: u32) void {
        if (self.message != null) {
            self.message_left_ms -|= elapsed_ms;
            if (self.message_left_ms == 0) self.message = null;
        }
        if (self.take) |*take| {
            const input = &self.input.?;
            const count = input.read(elapsed_ms, &self.samples);
            take.append(self.samples[0..count]) catch {
                self.say("The card is full: the take was saved.");
                return self.saveTake();
            };
            self.addToBars(self.samples[0..count]);
            self.recorded_ms = take.durationMs();
            if (input.problem) |problem| {
                // A microphone that failed at once leaves nothing worth keeping.
                if (take.samples == 0) self.discardTake() else self.saveTake();
                return self.say(problem);
            }
            if (self.recorded_ms >= max_take_ms) self.saveTake();
        }
        if (self.playing) {
            self.position_ms = @min(self.position_ms + elapsed_ms, self.duration_ms);
            if (self.hasLines()) self.selected = self.transcript.sentenceAt(self.position_ms) orelse 0;
            // The player keeps what it has buffered: it ends by itself and is ended at the next play.
            if (self.position_ms >= self.duration_ms) self.playing = false;
        }
        if (self.speech.poll(elapsed_ms)) |outcome| self.finishTranscription(outcome);
    }

    /// Saves a take that is running and stops the programs, when the app ends.
    pub fn close(self: *Recorder) void {
        self.saveTake();
        self.stopPlaying();
        self.speech.cancel();
    }

    /// Puts the app in the state of a sketch of the design, without files: the packing list
    /// with its second sentence selected at 0:03, or seven seconds into a new recording.
    pub fn showSample(self: *Recorder, io: std.Io, view: SampleView) void {
        self.* = .{ .io = io, .player = .init(io, "none"), .speech = .{ .io = io } };
        const sample_name = "packing-list";
        @memcpy(self.name_buffer[0..sample_name.len], sample_name);
        self.name_len = sample_name.len;
        self.duration_ms = 9000;
        self.transcript.parse(transcripts.sample);
        self.transcription = .done;
        // Three spoken sentences with pauses, as in the sketch.
        var noise: u32 = 7;
        for (&self.outline, 0..) |*bar, index| {
            noise = noise *% 1103515245 +% 12345;
            const at = index * 9000 / recordings.outline_bars % 3000;
            bar.* = if (at < 1300) @intCast(150 + (noise >> 16) % 100) else 0;
        }
        self.selected = 1;
        self.position_ms = 3000;
        // As if a speech model were installed, so that the take will be transcribed.
        const sample_model = "ggml-base.en.bin";
        @memcpy(self.speech.model_buffer[0..sample_model.len], sample_model);
        self.speech.model_len = sample_model.len;
        if (view == .notes) return;
        self.view = .recording;
        self.recorded_ms = 7000;
        self.live_count = 70;
        for (self.live[live_bars - 70 ..], 0..) |*bar, index| {
            noise = noise *% 1103515245 +% 12345;
            bar.* = if (index % 26 < 10) @intCast(150 + (noise >> 16) % 100) else 0;
        }
    }

    fn renderOutline(self: *const Recorder, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        canvas.fill(outline_box, theme.tile);
        const played: usize = if (self.duration_ms == 0) 0 else @intCast(self.position_ms * recordings.outline_bars / self.duration_ms);
        drawBars(canvas, outline_box, &self.outline, played, theme);
        const cursor: i32 = if (self.duration_ms == 0) 0 else @intCast(self.position_ms * @as(u64, @intCast(outline_box.w - 4)) / self.duration_ms);
        canvas.fill(.{ .x = outline_box.x + 1 + cursor, .y = outline_box.y, .w = 1, .h = outline_box.h }, theme.name);
    }

    fn renderLines(self: *const Recorder, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const count = self.transcript.count;
        const first = @min(self.selected -| 1, count -| visible_lines);
        for (first..@min(first + visible_lines, count)) |index| {
            const row: i32 = @intCast(index - first);
            const rect: kit.Rect = .{ .x = 6, .y = 71 + row * 26, .w = 308, .h = 23 };
            const colors = drawRow(canvas, theme, rect, index == self.selected);
            const top = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
            var time: [16]u8 = undefined;
            kit.mono.draw(canvas, rect.x + 6, top, recordings.writeClock(self.transcript.sentences[index].start_ms, &time), colors.text);
            var cut: [64]u8 = undefined;
            kit.mono.draw(canvas, rect.x + 56, top, fitted(self.transcript.sentenceText(index), 30, &cut), colors.name);
        }
    }

    fn renderTranscriptState(self: *const Recorder, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        var clock: [16]u8 = undefined;
        var running: [40]u8 = undefined;
        const lines: [3][]const u8 = switch (self.transcription) {
            .none => .{ "No transcript yet.", "Press T to transcribe.", "" },
            .running => .{ std.fmt.bufPrint(&running, "Transcribing... {s}", .{recordings.writeClock(self.speech.elapsed_ms, &clock)}) catch "Transcribing...", "Esc cancels it. The audio plays", "meanwhile." },
            .done, .empty => .{ "No speech found in this recording.", "", "" },
            .missing_program => .{ "No speech-to-text program.", "Install whisper-cli from whisper.cpp,", "then press T to transcribe." },
            .missing_model => .{ "No speech model found.", "Put ggml-base.en.bin in", "~/.local/share/whisper, then press T." },
            .failed => .{ "Transcription failed.", "Press T to try again.", "" },
            .cancelled => .{ "Transcription cancelled.", "Press T to start it again.", "" },
        };
        for (lines, 0..) |line, index| {
            const color = if (index == 0) theme.name else theme.text;
            kit.mono.draw(canvas, 8, 80 + @as(i32, @intCast(index)) * 18, line, color);
        }
    }

    fn renderNotes(self: *const Recorder, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const current = self.name() orelse {
            kit.mono.draw(canvas, 8, 40, "No recordings yet.", theme.name);
            kit.mono.draw(canvas, 8, 60, "Press R or Space to record.", theme.text);
            if (self.message) |message| kit.mono.draw(canvas, 8, 96, message, theme.highlight);
            return;
        };
        var shown: [recordings.max_name]u8 = undefined;
        if (self.message) |message| {
            kit.mono.draw(canvas, 8, 27, message, theme.highlight);
        } else kit.mono.draw(canvas, 8, 27, recordings.title(current, &shown), theme.name);
        var position: [16]u8 = undefined;
        var duration: [16]u8 = undefined;
        var times: [40]u8 = undefined;
        const time_text = std.fmt.bufPrint(&times, "{s} / {s}", .{ recordings.writeClock(self.position_ms, &position), recordings.writeClock(self.duration_ms, &duration) }) catch unreachable;
        if (self.message == null or self.message.?.len < 24) kit.mono.drawRightAligned(canvas, 312, 27, time_text, theme.text);
        self.renderOutline(canvas, theme);
        if (self.hasLines()) self.renderLines(canvas, theme) else self.renderTranscriptState(canvas, theme);
    }

    fn renderRecording(self: *const Recorder, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        kit.mono.draw(canvas, 8, 27, "New recording", theme.name);
        var elapsed: [16]u8 = undefined;
        kit.mono.drawRightAligned(canvas, 312, 27, recordings.writeClock(self.recorded_ms, &elapsed), theme.highlight);
        canvas.fill(live_box, theme.tile);
        const shown = @min(self.live_count, live_bars);
        drawBars(canvas, live_box, self.live[live_bars - shown ..], shown, theme);
        const cursor = live_box.x + 2 + @as(i32, @intCast(shown)) * 3;
        canvas.fill(.{ .x = @min(cursor, live_box.x + live_box.w - 1), .y = live_box.y, .w = 1, .h = live_box.h }, theme.name);
        if (self.asking) {
            kit.mono.draw(canvas, 8, 117, "Discard this take?", theme.highlight);
            kit.mono.draw(canvas, 8, 135, "Esc discards, Enter keeps going.", theme.text);
            return;
        }
        kit.mono.draw(canvas, 8, 117, "Recording audio", theme.highlight);
        const after = if (self.speech.model() == null) "Audio only: no speech model" else "Transcribe after saving";
        kit.mono.draw(canvas, 8, 135, after, theme.text);
    }

    fn renderList(self: *const Recorder, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        if (self.list.count == 0) {
            kit.mono.draw(canvas, 8, 40, "No recordings yet.", theme.name);
            kit.mono.draw(canvas, 8, 60, "Press R or Space to record.", theme.text);
            return;
        }
        const last = @min(self.list_top + visible_entries, self.list.count);
        for (self.list_top..last) |index| {
            const entry = &self.list.entries[index];
            const row: i32 = @intCast(index - self.list_top);
            const rect: kit.Rect = .{ .x = 6, .y = 24 + row * 26, .w = 308, .h = 22 };
            const colors = drawRow(canvas, theme, rect, index == self.list_selected);
            const top = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
            var shown: [recordings.max_name]u8 = undefined;
            var cut: [64]u8 = undefined;
            kit.mono.draw(canvas, rect.x + 8, top, fitted(recordings.title(entry.name(), &shown), 24, &cut), colors.name);
            var duration: [16]u8 = undefined;
            var right: [24]u8 = undefined;
            const text = std.fmt.bufPrint(&right, "{s}{s}", .{ if (entry.has_transcript) "notes " else "", recordings.writeClock(entry.duration_ms, &duration) }) catch unreachable;
            kit.mono.drawRightAligned(canvas, rect.x + rect.w - 8, top, text, colors.text);
        }
    }

    pub fn render(self: *const Recorder, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        switch (self.view) {
            .notes => self.renderNotes(canvas, theme),
            .recording => self.renderRecording(canvas, theme),
            .list => self.renderList(canvas, theme),
        }
        kit.widgets.drawTitleBar(canvas, theme, switch (self.view) {
            .notes => "recorder",
            .recording => "recorder / rec",
            .list => "recorder / list",
        }, context.status);
        const hints: []const kit.widgets.Hint = switch (self.view) {
            .recording => if (self.asking)
                &.{ .{ .key = "esc", .action = "discard" }, .{ .key = "ent", .action = "keep" }, .{ .key = "r/spc", .action = "save" } }
            else
                &.{ .{ .key = "r/spc", .action = "save" }, .{ .key = "esc", .action = "cancel" } },
            .list => &.{ .{ .key = "f/x", .action = "select" }, .{ .key = "ent", .action = "open" }, .{ .key = "r/spc", .action = "rec" } },
            .notes => if (self.name() == null)
                &.{ .{ .key = "r/spc", .action = "rec" }, .{ .key = "b", .action = "list" }, .{ .key = "esc", .action = "back" } }
            else if (self.hasLines())
                &.{ .{ .key = "f/x", .action = "line" }, .{ .key = "ent", .action = if (self.playing) "pause" else "play" }, .{ .key = "r/spc", .action = "rec" }, .{ .key = "b", .action = "list" } }
            else
                &.{ .{ .key = "z/c", .action = "seek" }, .{ .key = "ent", .action = if (self.playing) "pause" else "play" }, .{ .key = "t", .action = "text" }, .{ .key = "b", .action = "list" } },
        };
        kit.widgets.drawHintBar(canvas, theme, hints, null);
    }
};

var test_recorder: Recorder = undefined;
var test_canvas: kit.Canvas = .{};

fn press(recorder: *Recorder, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return recorder.handleKey(.{ .key = key, .down = true });
}

fn release(recorder: *Recorder, key: @FieldType(kit.KeyEvent, "key")) void {
    _ = recorder.handleKey(.{ .key = key, .down = false });
}

/// R pressed and let go.
fn tap(recorder: *Recorder, character: u8) void {
    _ = press(recorder, .{ .character = character });
    release(recorder, .{ .character = character });
}

fn ticks(recorder: *Recorder, count: usize, ms: u32) void {
    for (0..count) |_| recorder.tick(ms);
}

/// A recorder on an empty folder, recording a tone that comes and goes, silent, and with no
/// speech model.
fn startEmpty(directory: *const std.testing.TmpDir, buffer: []u8) !*Recorder {
    const folder = try std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}/recordings", .{directory.sub_path});
    test_recorder.init(std.testing.io, folder, .init(std.testing.io, "none"));
    test_recorder.input_spec = "tone:220:bursts";
    test_recorder.speech.configure("qubix-no-whisper", "/no/such/model.bin", null, null);
    return &test_recorder;
}

/// Checks the folder: every recording is whole, and a part file exists only while recording.
fn expectWholeRecordings(recorder: *const Recorder) !usize {
    const io = std.testing.io;
    var folder = Dir.cwd().openDir(io, recorder.folder(), .{ .iterate = true }) catch return 0;
    defer folder.close(io);
    var count: usize = 0;
    var parts: usize = 0;
    var iterator = folder.iterate();
    while (try iterator.next(io)) |found| {
        if (std.mem.endsWith(u8, found.name, ".wav.part")) parts += 1;
        if (found.name[0] == '.' or !std.mem.endsWith(u8, found.name, ".wav")) continue;
        const info = recordings.readInfo(io, folder, found.name) orelse return error.BrokenRecording;
        const stat = try folder.statFile(io, found.name, .{});
        // The header says exactly what the file holds.
        try std.testing.expectEqual(stat.size, wav.header_size + info.data_size);
        try std.testing.expectEqual(recordings.rate, info.rate);
        count += 1;
    }
    try std.testing.expectEqual(@as(usize, if (recorder.take != null) 1 else 0), parts);
    return count;
}

test "a take is recorded, saved and played by sentence" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try std.testing.expectEqual(null, recorder.name());
    tap(recorder, 'r');
    try std.testing.expectEqual(View.recording, recorder.view);
    ticks(recorder, 90, 100);
    try std.testing.expectEqual(9000, recorder.recorded_ms);
    try std.testing.expectEqual(90, recorder.live_count);
    tap(recorder, ' ');
    try std.testing.expectEqual(View.notes, recorder.view);
    try std.testing.expectEqual(1, try expectWholeRecordings(recorder));
    try std.testing.expectEqual(9000, recorder.duration_ms);
    // The tone comes and goes, and so do the bars.
    try std.testing.expect(recorder.outline[5] > quiet_level and recorder.outline[25] < quiet_level);
    try std.testing.expectEqual(Transcription.missing_model, recorder.transcription);

    // A transcript arrives: here, written by hand.
    recorder.transcript.parse(transcripts.sample);
    try recordings.saveTranscript(std.testing.io, recorder.folder(), recorder.name().?, &recorder.transcript, &recorder.text_buffer);
    _ = press(recorder, .{ .character = 'b' });
    try std.testing.expectEqual(View.list, recorder.view);
    try std.testing.expect(recorder.list.entries[0].has_transcript);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(recorder.hasLines());
    _ = press(recorder, .{ .character = 'x' });
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(recorder.playing);
    try std.testing.expectEqual(3000, recorder.position_ms);
    ticks(recorder, 5, 100);
    try std.testing.expectEqual(3500, recorder.position_ms);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(!recorder.playing);
    // Inside the same sentence, Enter goes on from where it paused.
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(3500, recorder.position_ms);
    // Another line while playing skips to it.
    _ = press(recorder, .{ .character = 'x' });
    try std.testing.expectEqual(6000, recorder.position_ms);
    ticks(recorder, 40, 100);
    try std.testing.expect(!recorder.playing);
    try std.testing.expectEqual(9000, recorder.position_ms);
    try std.testing.expectEqual(2, recorder.selected);
    // Seeking moves by five seconds and selects the sentence there.
    _ = press(recorder, .{ .character = 'z' });
    try std.testing.expectEqual(4000, recorder.position_ms);
    try std.testing.expectEqual(1, recorder.selected);
}

test "a held key counts once, and Esc asks before discarding" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    // Held down: the key repeats, and it is still one press.
    for (0..5) |_| _ = press(recorder, .{ .character = 'r' });
    try std.testing.expectEqual(View.recording, recorder.view);
    ticks(recorder, 10, 100);
    release(recorder, .{ .character = 'r' });
    try std.testing.expectEqual(View.recording, recorder.view);
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expect(recorder.asking);
    ticks(recorder, 10, 100);
    try std.testing.expectEqual(2000, recorder.recorded_ms);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(!recorder.asking);
    _ = press(recorder, .{ .named = .esc });
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expectEqual(null, recorder.take);
    try std.testing.expectEqual(0, try expectWholeRecordings(recorder));
    try std.testing.expectEqual(1, recorder.discarded);
    // Nothing is open, so the list shows; Esc leaves.
    try std.testing.expectEqual(kit.Action.quit, press(recorder, .{ .named = .esc }));
}

test "a take still running when the app ends is saved, and a missing microphone is told" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    tap(recorder, 'r');
    ticks(recorder, 3, 100);
    recorder.close();
    try std.testing.expectEqual(1, try expectWholeRecordings(recorder));
    recorder.input_spec = "/no/such/sound.wav";
    tap(recorder, 'r');
    try std.testing.expectEqual(View.notes, recorder.view);
    try std.testing.expect(recorder.message != null);
}

test "transcription runs the program, and its sentences appear" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try directory.dir.writeFile(io, .{
        .sub_path = "whisper",
        .data = "#!/bin/sh\nprintf '[00:00:00.000 --> 00:00:03.000]  Pack the camera. Bring the spare\\n[00:00:03.000 --> 00:00:06.000]  battery.\\n'\n",
        .flags = .{ .permissions = .executable_file },
    });
    var program: [256]u8 = undefined;
    recorder.speech.configure(try std.fmt.bufPrint(&program, ".zig-cache/tmp/{s}/whisper", .{directory.sub_path}), "build.zig", null, null);
    tap(recorder, 'r');
    ticks(recorder, 60, 100);
    tap(recorder, 'r');
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    for (0..400) |_| {
        recorder.tick(10);
        if (recorder.transcription != .running) break;
        std.Io.sleep(io, .fromMilliseconds(5), .awake) catch {};
    }
    try std.testing.expectEqual(Transcription.done, recorder.transcription);
    try std.testing.expectEqual(2, recorder.transcript.count);
    try std.testing.expectEqualStrings("Bring the spare battery.", recorder.transcript.sentenceText(1));
    // Saved beside the recording: it is there when the app starts again.
    const saved_name = recorder.name().?;
    var copy: [recordings.max_name]u8 = undefined;
    @memcpy(copy[0..saved_name.len], saved_name);
    recorder.reopen();
    try std.testing.expectEqualStrings(copy[0..saved_name.len], test_recorder.name().?);
    try std.testing.expectEqual(Transcription.done, test_recorder.transcription);
}

test "every screen renders in both themes" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    for ([_]kit.BuiltInTheme{ .default, .orange }) |theme_name| {
        const theme = theme_name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for (std.enums.values(SampleView)) |view| {
            test_recorder.showSample(std.testing.io, view);
            test_recorder.render(&test_canvas, context);
        }
        const recorder = try startEmpty(&directory, &buffer);
        recorder.render(&test_canvas, context);
        for (std.enums.values(Transcription)) |state| {
            tap(recorder, 'r');
            ticks(recorder, 3, 100);
            recorder.render(&test_canvas, context);
            _ = press(recorder, .{ .named = .esc });
            recorder.render(&test_canvas, context);
            tap(recorder, 'r');
            recorder.transcription = state;
            recorder.render(&test_canvas, context);
            _ = press(recorder, .{ .character = 'b' });
            recorder.render(&test_canvas, context);
            _ = press(recorder, .{ .named = .esc });
        }
    }
}

/// Esc, pressed often enough, leads out of any state.
fn expectEscapeQuits(recorder: *Recorder) !void {
    for (0..8) |_| if (press(recorder, .{ .named = .esc }) == .quit) return;
    return error.EscapeNeverQuits;
}

test "thousands of random keys while audio flows keep every recording whole" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'r' }, .{ .named = .space },  .{ .named = .esc },    .{ .named = .enter },
        .{ .character = 'f' }, .{ .character = 'x' }, .{ .character = 'z' }, .{ .character = 'c' },
        .{ .character = 'b' }, .{ .character = 't' }, .{ .named = .up },     .{ .named = .down },
        .{ .character = 'q' }, .{ .named = .tab },    .{ .named = .left },   .{ .named = .right },
    };
    var prng: std.Random.DefaultPrng = .init(0x7ec0);
    const random = prng.random();
    var quits: usize = 0;
    var files: usize = 0;
    // Takes saved and discarded before the app was opened again.
    var saved_before: usize = 0;
    var discarded_before: usize = 0;
    for (0..4000) |step| {
        const key = keys[random.uintLessThan(usize, keys.len)];
        const down = random.uintLessThan(u8, 4) != 0;
        if (recorder.handleKey(.{ .key = key, .down = down }) == .quit) {
            quits += 1;
            recorder.close();
            saved_before += recorder.saved;
            discarded_before += recorder.discarded;
            recorder.reopen();
        }
        if (random.boolean()) recorder.tick(random.uintLessThan(u32, 400));
        // A recording is never lost: their number only grows, by the takes saved.
        const now = try expectWholeRecordings(recorder);
        try std.testing.expect(now >= files);
        files = now;
        try std.testing.expectEqual(saved_before + recorder.saved, files);
        try std.testing.expect(recorder.selected <= recorder.transcript.count);
        try std.testing.expect(recorder.position_ms <= @max(recorder.duration_ms, 0));
        if (recorder.list.count > 0) try std.testing.expect(recorder.list_selected < recorder.list.count);
        recorder.render(&test_canvas, context);
        if (step % 500 == 499) {
            try expectEscapeQuits(recorder);
            quits += 1;
            recorder.close();
            saved_before += recorder.saved;
            discarded_before += recorder.discarded;
            recorder.reopen();
        }
    }
    try std.testing.expect(quits > 0 and files > 3 and discarded_before + recorder.discarded > 0);
}
