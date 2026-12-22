//! The voice recorder's screens: Timed Notes for the open recording, the recording screen, and
//! the list of recordings. R or Space starts a take and saves it; the transcript then lets you
//! play the recording from any sentence.

const std = @import("std");
const kit = @import("kit");
const recordings = @import("recordings.zig");
const transcripts = @import("transcript.zig");
const wav = kit.wav;
const Player = @import("player.zig").Player;
const speeches = @import("speech.zig");

const Dir = std.Io.Dir;

const Screen = enum { notes, recording, list };

/// What the open recording's transcript is doing.
const Transcription = enum { none, running, done, empty, missing_program, missing_model, failed, cancelled };

/// The longest take. It is saved when it gets there: 30 minutes are 58 MB.
const max_take_ms = 30 * 60 * 1000;
/// Each bar of the recording screen is this long.
const live_bar_ms = 100;
const live_bars = recordings.outline_bars;
/// The microphone starts with a loud click, which would be the highest bar of a quiet take.
const click_samples = recordings.rate / 10;
const seek_ms = 5000;
const message_ms = 3000;
const visible_lines = 3;
const visible_entries = 5;
/// Bars below this level are drawn as a dashed line: silence.
const quiet_level = 40;
/// The heights of the recording's outline and of the take's bars: what is left beside the
/// transcript, and the most that leaves room for two lines under the take.
const outline_height = 21;
const live_height = 64;
/// The question before a take is discarded. Keep starts selected, so a stray Enter never loses
/// a take. Esc again discards, as the first Esc asked.
const discard_question: kit.Confirmation = .init(.{
    .message = "Discard this take?",
    .confirm_label = "Discard",
    .cancel_label = "Keep",
    .default_choice = .cancel,
    .escape = .confirm,
});

/// The documentation's pictures: the two sketches of the design.
pub const SampleView = enum { recording, notes };

/// Where the first bar goes, so that a whole outline sits in the middle of its box.
fn barsLeft(box: kit.Rect) i32 {
    return box.x + @divTrunc(box.w - live_bars * 3 + 1, 2);
}

/// Draws the bars of a recording or a take: one every three pixels, centred, a dashed line where
/// it is quiet. Bars before split are in the highlight colour.
fn drawBars(canvas: *kit.Canvas, box: kit.Rect, bars: []const u8, split: usize, theme: *const kit.Theme) void {
    const middle = box.y + @divTrunc(box.h, 2);
    for (bars, 0..) |bar, index| {
        const x = barsLeft(box) + @as(i32, @intCast(index)) * 3;
        const color = if (index < split) theme.highlight else theme.main;
        if (bar < quiet_level) {
            canvas.fill(.{ .x = x, .y = middle, .w = 2, .h = 1 }, color);
            continue;
        }
        const height = @max(2, @divTrunc(@as(i32, bar) * (box.h - 4), 255));
        canvas.fill(.{ .x = x, .y = middle - @divTrunc(height, 2), .w = 2, .h = height }, color);
    }
}

/// A time as m:ss, kept for the frame.
fn clockText(ui: *kit.Ui, ms: u64) []const u8 {
    var buffer: [16]u8 = undefined;
    return ui.keepBytes(recordings.writeClock(ms, &buffer));
}

/// A recording's name as it reads, kept for the frame.
fn titleText(ui: *kit.Ui, recording: []const u8) []const u8 {
    var buffer: [recordings.max_name]u8 = undefined;
    return ui.keepBytes(recordings.title(recording, &buffer));
}

/// A name on the left and a time on the right, above a recording's bars. Its text lines up
/// with that of the rows below.
fn heading(ui: *kit.Ui, label: []const u8, time: []const u8, time_role: kit.Role) *kit.ui.Element {
    return ui.row().paddingX(.medium).children(.{ ui.text(label).color(.name).ellipsis().grow(), ui.text(time).color(time_role) });
}

fn isKey(event: kit.KeyEvent, character: u8, named: ?kit.NamedKey) bool {
    if (event.key == .character and std.ascii.toLower(event.key.character) == character) return true;
    return if (named) |key| event.is(key) else false;
}

/// Whether a key moves a selection, a focus or the place in a recording, so that holding it
/// may repeat.
fn moves(event: kit.KeyEvent) bool {
    return isKey(event, 'f', .up) or isKey(event, 'x', .down) or isKey(event, 'z', .left) or isKey(event, 'c', .right);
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
    input: ?kit.audio.Input = null,
    /// The time zone that names the takes.
    zone: kit.time.Zone = .utc,
    player: Player,
    speech: speeches.Speech,
    list: recordings.List = .{},
    screen: Screen = .notes,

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
    /// Samples of the microphone's click that are still to be dropped.
    click_left: usize = 0,

    /// The selection of the list of recordings, which stays in view as it moves.
    browse: kit.ListState = .{ .rows = visible_entries, .scroll = .as_needed },
    /// The question while a discard is asked.
    question: kit.Confirmation = discard_question,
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
        self.screen = .notes;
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
        const kept = .{ self.input_spec, self.device_name, self.file_buffer, self.zone, self.speech.places };
        const output = self.player.output;
        self.init(self.io, folder_path, .init(.{ .io = self.io, .rate = output.rate, .choice = output.choice }));
        self.input_spec, self.device_name, self.file_buffer, self.zone, const places = kept;
        self.speech.configure(places);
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
        recordings.saveTranscript(self.io, self.folder(), done_name, target, &self.text_buffer) catch self.say("The transcript can't be saved.");
        self.list.read(self.io, self.folder());
        if (is_open) {
            self.transcription = if (target.count > 0) .done else .empty;
            self.selected = 0;
        }
    }

    fn startRecording(self: *Recorder) void {
        self.stopPlaying();
        var input = kit.audio.openSpec(self.io, self.input_spec, self.device_name, recordings.rate, self.file_buffer);
        if (input.problem) |problem| {
            input.close();
            return self.say(problem);
        }
        var wanted: [recordings.max_name]u8 = undefined;
        const now = @divTrunc(std.Io.Clock.real.now(self.io).toMilliseconds(), 1000);
        self.take = recordings.Take.begin(self.io, self.folder(), recordings.nameAt(self.zone.local(now), &wanted)) catch {
            input.close();
            return self.say("Recorder can't write to ~/recordings.");
        };
        self.input = input;
        self.click_left = if (input.source == .device) click_samples else 0;
        self.screen = .recording;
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

    /// What the microphone has sent, without the click it starts with.
    fn hear(self: *Recorder, elapsed_ms: u32) []const i16 {
        const input = if (self.input) |*input| input else return &.{};
        const heard = self.samples[0..input.read(elapsed_ms, &self.samples)];
        const dropped = @min(self.click_left, heard.len);
        self.click_left -= dropped;
        return heard[dropped..];
    }

    /// Saves the take, opens it in Timed Notes and starts its transcript.
    fn saveTake(self: *Recorder) void {
        const running = if (self.take) |*take| take else return;
        // What was said since the last tick has arrived, but is not in the file yet.
        running.append(self.hear(0)) catch {};
        if (running.samples == 0) {
            self.discardTake();
            return self.say("Nothing was recorded.");
        }
        var take = running.*;
        self.take = null;
        self.asking = false;
        self.endInput();
        var saved_name: [recordings.max_name]u8 = undefined;
        const saved = take.save(&saved_name) catch {
            self.screen = .notes;
            return self.say("The take can't be saved.");
        };
        self.saved += 1;
        self.list.read(self.io, self.folder());
        self.open(saved);
        self.say("The take is saved.");
        self.startTranscription();
    }

    fn discardTake(self: *Recorder) void {
        var take = self.take orelse return;
        self.take = null;
        self.asking = false;
        self.endInput();
        take.discard();
        self.discarded += 1;
        self.screen = if (self.name() != null) .notes else .list;
        self.say("The take is discarded.");
    }

    /// Saves a take that ends by itself, and says why rather than only that it is saved.
    fn endTake(self: *Recorder, reason: []const u8) void {
        const saved = self.saved;
        self.saveTake();
        if (self.saved > saved) self.say(reason);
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
        const selected = if (self.name()) |current| self.list.find(current) orelse 0 else 0;
        self.browse = .{ .rows = visible_entries, .scroll = .as_needed, .selected = selected, .top = selected -| (visible_entries - 1) };
        self.screen = .list;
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
        // Shift doesn't change what a letter does.
        var plain = event;
        if (event.key == .character) plain.key = .{ .character = std.ascii.toLower(event.key.character) };
        switch (self.browse.handleKey(plain, self.list.count) orelse return .none) {
            .select => {},
            .confirm => |index| self.open(self.list.entries[index].name()),
            .cancel => {
                if (self.name() == null) return .quit;
                self.screen = .notes;
            },
        }
        return .none;
    }

    /// While the question shows, the take goes on: Enter gives the selected answer, and Z/C
    /// move between them. A fresh Esc discards, as the first one asked; the Esc held from
    /// before repeats into the question, which drops it.
    fn handleAskingKey(self: *Recorder, event: kit.KeyEvent) void {
        switch (self.question.handleKey(event)) {
            .pending => {},
            .cancelled => self.asking = false,
            .confirmed => self.discardTake(),
        }
    }

    pub fn handleKey(self: *Recorder, event: kit.KeyEvent) kit.Action {
        // The question has every key, its repeats and releases too.
        if (self.screen == .recording and self.asking) {
            self.handleAskingKey(event);
            return .none;
        }
        // A held key moves, but starts, saves, plays, answers and leaves only once. A press
        // always counts, even when the release of the one before never came.
        switch (event.phase()) {
            .release => return .none,
            .repeat => if (!moves(event)) return .none,
            .press => {},
        }
        if (isKey(event, ' ', .space) or isKey(event, 'r', null)) {
            if (self.screen == .recording) self.saveTake() else self.startRecording();
            return .none;
        }
        switch (self.screen) {
            .recording => {
                if (event.is(.esc)) {
                    self.asking = true;
                    self.question = discard_question;
                }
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
            const heard = self.hear(elapsed_ms);
            take.append(heard) catch {
                return self.endTake("The card is full: the take was saved.");
            };
            self.addToBars(heard);
            self.recorded_ms = take.durationMs();
            if (self.input.?.problem) |problem| {
                // A microphone that failed at once leaves nothing worth keeping.
                if (take.samples > 0) return self.endTake(problem);
                self.discardTake();
                return self.say(problem);
            }
            if (self.recorded_ms >= max_take_ms) self.endTake("A take is saved after 30 minutes.");
        }
        if (self.playing) {
            const had_sound = self.player.problem == null;
            self.player.feed();
            if (self.player.problem) |problem| if (had_sound) self.say(problem);
            self.position_ms = @min(self.position_ms + elapsed_ms, self.duration_ms);
            if (self.hasLines()) self.selected = self.transcript.sentenceAt(self.position_ms) orelse 0;
            if (self.position_ms >= self.duration_ms) {
                self.playing = false;
                self.player.finish();
            }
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
    pub fn showSample(self: *Recorder, io: std.Io, sample: SampleView) void {
        self.* = .{ .io = io, .player = .silent(io), .speech = .{ .io = io } };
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
        if (sample == .notes) return;
        self.screen = .recording;
        self.recorded_ms = 7000;
        self.live_count = 70;
        for (self.live[live_bars - 70 ..], 0..) |*bar, index| {
            noise = noise *% 1103515245 +% 12345;
            bar.* = if (index % 26 < 10) @intCast(150 + (noise >> 16) % 100) else 0;
        }
    }

    fn drawOutline(self: *const Recorder, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        const played: usize = if (self.duration_ms == 0) 0 else @intCast(self.position_ms * recordings.outline_bars / self.duration_ms);
        drawBars(canvas, box, &self.outline, played, theme);
        const span: u64 = @intCast(live_bars * 3 - 1);
        const cursor: i32 = if (self.duration_ms == 0) 0 else @intCast(self.position_ms * span / self.duration_ms);
        canvas.fill(.{ .x = barsLeft(box) - 1 + cursor, .y = box.y, .w = 1, .h = box.h }, theme.name);
    }

    fn drawTake(self: *const Recorder, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        const shown = @min(self.live_count, live_bars);
        drawBars(canvas, box, self.live[live_bars - shown ..], shown, theme);
        const cursor = barsLeft(box) + @as(i32, @intCast(shown)) * 3;
        canvas.fill(.{ .x = @min(cursor, box.x + box.w - 1), .y = box.y, .w = 1, .h = box.h }, theme.name);
    }

    /// The sentences, each with the time it starts. The selected one follows playback.
    fn lines(self: *const Recorder, ui: *kit.Ui) *kit.ui.Element {
        const state: kit.ListState = .{ .selected = self.selected, .rows = visible_lines };
        const count = self.transcript.count;
        const first = state.first(count);
        const column = ui.column();
        for (first..@min(first + visible_lines, count)) |index| {
            const selected = index == self.selected;
            const row = ui.listRow(.{ .label = clockText(ui, self.transcript.sentences[index].start_ms) }, selected);
            // The time is quieter than the sentence, except on a filled row, which has its own colour.
            var parts = row.iterator();
            _ = parts.next().?.color(ui.selectedRole(selected, .text));
            _ = column.child(row.child(ui.text(ui.keepBytes(self.transcript.sentenceText(index))).ellipsis().grow()));
        }
        return column;
    }

    /// Why there are no sentences, and what to do about it. Work in progress shows a spinner.
    fn transcriptState(self: *const Recorder, ui: *kit.Ui) *kit.ui.Element {
        // Before the first try too, it says what is missing rather than to try.
        const missing: ?Transcription = if (self.speech.missing()) |outcome| switch (outcome) {
            .missing_program => .missing_program,
            .missing_model => .missing_model,
            else => null,
        } else null;
        const now = if (self.transcription == .none) missing orelse .none else self.transcription;
        const message: [2][]const u8 = switch (now) {
            .none => .{ "There is no transcript yet.", "Press T to transcribe." },
            .running => .{ ui.print("Transcribing {s}", .{clockText(ui, self.speech.elapsed_ms)}), "Esc cancels it. The audio plays meanwhile." },
            .done, .empty => .{ "There is no speech in this recording.", "" },
            .missing_program => .{ "There is no speech-to-text program.", "Install whisper-cli from whisper.cpp, then press T to transcribe." },
            .missing_model => .{ "There is no speech model.", "Put ggml-base.en.bin in ~/.local/share/whisper, then press T." },
            .failed => .{ "The transcription failed.", "Press T to try again." },
            .cancelled => .{ "The transcription is cancelled.", "Press T to start it again." },
        };
        const state = ui.emptyState(message[0], .{ .detail = message[1] }).grow();
        if (self.transcription != .running) return state;
        const turn = @as(f32, @floatFromInt(self.speech.elapsed_ms / 250 % 8)) * std.math.tau / 8;
        return ui.row().alignment(.center).children(.{ ui.spinner(turn, true), state });
    }

    fn notesScreen(self: *const Recorder, ui: *kit.Ui) void {
        const current = self.name() orelse return ui.add(ui.emptyState("There are no recordings yet.", .{ .detail = "Press R or Space to record." }));
        const times = ui.print("{s} / {s}", .{ clockText(ui, self.position_ms), clockText(ui, self.duration_ms) });
        ui.add(.{
            heading(ui, titleText(ui, current), times, .text),
            ui.paint(self, drawOutline).height(outline_height).fillWidth().background(.tile),
            if (self.hasLines()) self.lines(ui) else self.transcriptState(ui),
        });
    }

    fn recordingScreen(self: *const Recorder, ui: *kit.Ui) void {
        ui.add(.{
            heading(ui, "New Recording", clockText(ui, self.recorded_ms), .highlight),
            ui.paint(self, drawTake).height(live_height).fillWidth().background(.tile),
            ui.column().paddingX(.medium).gap(.small).children(.{
                ui.text("Recording Audio").color(.highlight),
                ui.text(if (self.speech.missing()) |outcome| switch (outcome) {
                    .missing_program => "Audio Only: No Speech-to-Text Program",
                    else => "Audio Only: No Speech Model",
                } else "Transcribe After Saving"),
            }),
        });
        if (self.asking) ui.confirmation(&self.question);
    }

    fn listScreen(self: *const Recorder, ui: *kit.Ui) void {
        if (self.list.count == 0) return ui.add(ui.emptyState("There are no recordings yet.", .{ .detail = "Press R or Space to record." }));
        const first = self.browse.first(self.list.count);
        var rows: [visible_entries]kit.ui.ListItem = undefined;
        const shown = @min(visible_entries, self.list.count - first);
        for (rows[0..shown], self.list.entries[first..][0..shown]) |*row, *entry| {
            const duration = clockText(ui, entry.duration_ms);
            row.* = .{ .label = titleText(ui, entry.name()), .value = if (entry.has_transcript) ui.print("Notes {s}", .{duration}) else duration };
        }
        ui.add(ui.listWindow(&self.browse, rows[0..shown], self.list.count, .{ .scroll_bar = true }));
    }

    /// The hints go to the Ui here: some name what Enter does now, so they can't be constant.
    fn hints(self: *const Recorder, ui: *kit.Ui) void {
        const play = if (self.playing) "Pause" else "Play";
        ui.hints(switch (self.screen) {
            // The question gives its own.
            .recording => if (self.asking)
                &.{}
            else
                &.{ .{ .key = "R/Spc", .action = "Save" }, .{ .key = "Esc", .action = "Cancel" } },
            .list => &.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "R/Spc", .action = "Rec" } },
            .notes => if (self.name() == null)
                &.{ .{ .key = "R/Spc", .action = "Rec" }, .{ .key = "B", .action = "List" }, .{ .key = "Esc", .action = "Back" } }
            else if (self.hasLines())
                &.{ .{ .key = "F/X", .action = "Line" }, .{ .key = "Ent", .action = play }, .{ .key = "R/Spc", .action = "Rec" }, .{ .key = "B", .action = "List" } }
            else
                // The message on the screen names T, and the help has it.
                &.{ .{ .key = "Z/C", .action = "Seek" }, .{ .key = "Ent", .action = play }, .{ .key = "R", .action = "Rec" }, .{ .key = "B", .action = "List" } },
        });
    }

    /// The keys that the hint bar doesn't show, for the help.
    fn help(self: *const Recorder, ui: *kit.Ui) void {
        if (self.screen != .notes or self.name() == null) return;
        if (self.transcription != .running) ui.help(&.{.{ .key = "T", .action = "Transcribe" }});
        ui.help(if (self.hasLines()) &.{.{ .key = "Z/C", .action = "Seek" }} else &.{.{ .key = "Spc", .action = "Record" }});
    }

    pub fn view(self: *const Recorder, ui: *kit.Ui) void {
        ui.title(switch (self.screen) {
            .notes => "Recorder",
            .recording => "Recorder / Rec",
            .list => "Recorder / List",
        });
        self.hints(ui);
        switch (self.screen) {
            .notes => self.notesScreen(ui),
            .recording => self.recordingScreen(ui),
            .list => self.listScreen(ui),
        }
        self.help(ui);
        // A short message, such as "The take is saved.", shows over the top for a few seconds.
        if (self.message) |message| ui.notification(message);
    }

    /// The whole frame, for the snapshots, which draw the recorder outside the runtime.
    pub fn render(self: *const Recorder, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

var test_recorder: Recorder = undefined;
var test_canvas: kit.Canvas = .{};
var test_frame: kit.Ui = undefined;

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

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
}

/// A recorder on an empty folder, recording a tone that comes and goes, silent, and with no
/// speech model.
fn startEmpty(directory: *const std.testing.TmpDir, buffer: []u8) !*Recorder {
    const folder = try std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}/recordings", .{directory.sub_path});
    test_recorder.init(std.testing.io, folder, .silent(std.testing.io));
    test_recorder.input_spec = "tone:220:bursts";
    test_recorder.speech.configure(.{ .program = "qubix-no-whisper", .model = "/no/such/model.bin" });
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
    try std.testing.expectEqual(Screen.recording, recorder.screen);
    ticks(recorder, 90, 100);
    try std.testing.expectEqual(9000, recorder.recorded_ms);
    try std.testing.expectEqual(90, recorder.live_count);
    tap(recorder, ' ');
    try std.testing.expectEqual(Screen.notes, recorder.screen);
    try std.testing.expectEqual(1, try expectWholeRecordings(recorder));
    try std.testing.expectEqual(9000, recorder.duration_ms);
    // The tone comes and goes, and so do the bars.
    try std.testing.expect(recorder.outline[5] > quiet_level and recorder.outline[25] < quiet_level);
    try std.testing.expectEqual(Transcription.missing_model, recorder.transcription);
    // The bar still says how to record the next one, and all of it fits.
    const theme = kit.BuiltInTheme.default.load();
    test_frame = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&test_frame, recorder);
    test_frame.end();
    const hints_shown = test_frame.fittingHints();
    try std.testing.expectEqual(4, hints_shown.len);
    try std.testing.expectEqualStrings("Rec", hints_shown[2].action);
    try expectHelp(recorder, "T");
    try expectHelp(recorder, "Spc");

    // A transcript arrives: here, written by hand.
    recorder.transcript.parse(transcripts.sample);
    try recordings.saveTranscript(std.testing.io, recorder.folder(), recorder.name().?, &recorder.transcript, &recorder.text_buffer);
    _ = press(recorder, .{ .character = 'b' });
    try std.testing.expectEqual(Screen.list, recorder.screen);
    try std.testing.expect(recorder.list.entries[0].has_transcript);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(recorder.hasLines());
    try expectHelp(recorder, "Z/C");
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
    _ = press(recorder, .{ .character = 'r' });
    for (0..4) |_| _ = recorder.handleKey(.{ .key = .{ .character = 'r' }, .down = true, .repeat = true });
    try std.testing.expectEqual(Screen.recording, recorder.screen);
    ticks(recorder, 10, 100);
    release(recorder, .{ .character = 'r' });
    try std.testing.expectEqual(Screen.recording, recorder.screen);
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expect(recorder.asking);
    ticks(recorder, 10, 100);
    try std.testing.expectEqual(2000, recorder.recorded_ms);
    // Keep has the focus first: Enter goes on recording.
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(!recorder.asking);
    try std.testing.expect(recorder.take != null);
    // C moves the focus to Discard, and Enter discards.
    _ = press(recorder, .{ .named = .esc });
    _ = press(recorder, .{ .character = 'c' });
    try std.testing.expectEqual(.confirm, recorder.question.selected);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(null, recorder.take);
    try std.testing.expectEqual(1, recorder.discarded);
    // A second take: the second Esc discards, as the first one asked.
    tap(recorder, 'r');
    ticks(recorder, 5, 100);
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expectEqual(.cancel, recorder.question.selected);
    try std.testing.expectEqualStrings("Discard", recorder.question.hints().slice()[2].action);
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expectEqual(null, recorder.take);
    try std.testing.expectEqual(0, try expectWholeRecordings(recorder));
    try std.testing.expectEqual(2, recorder.discarded);
    // Nothing is open, so the list shows; Esc leaves.
    try std.testing.expectEqual(kit.Action.quit, press(recorder, .{ .named = .esc }));
}

test "the Esc that asks discards nothing while held, and the question keeps every other key" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    tap(recorder, 'r');
    ticks(recorder, 5, 100);
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expect(recorder.asking);
    try std.testing.expectEqual(.cancel, recorder.question.selected);
    for (0..3) |_| _ = recorder.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true });
    release(recorder, .{ .named = .esc });
    // R and Space save nothing while it asks, and B opens no list.
    tap(recorder, 'r');
    tap(recorder, 'b');
    _ = press(recorder, .{ .named = .space });
    try std.testing.expect(recorder.asking);
    try std.testing.expect(recorder.take != null);
    try std.testing.expectEqual(0, recorder.saved);
    try std.testing.expectEqual(0, recorder.discarded);
    // Keep goes on recording, and R then saves.
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(!recorder.asking);
    release(recorder, .{ .named = .space });
    tap(recorder, 'r');
    try std.testing.expectEqual(1, recorder.saved);
}

test "a press counts even when the release of the one before never came" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    _ = press(recorder, .{ .character = 'r' });
    try std.testing.expectEqual(Screen.recording, recorder.screen);
    ticks(recorder, 10, 100);
    // The release of R was lost, such as while another program was in front.
    _ = press(recorder, .{ .character = 'r' });
    try std.testing.expectEqual(null, recorder.take);
    try std.testing.expectEqual(1, recorder.saved);
    try std.testing.expectEqual(Screen.notes, recorder.screen);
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
    try std.testing.expectEqual(Screen.notes, recorder.screen);
    try std.testing.expect(recorder.message != null);
}

test "a take that ends by itself is saved and says why" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    // The card fills up after two and a half ticks.
    tap(recorder, 'r');
    recorder.take.?.room = recordings.rate / 4;
    ticks(recorder, 3, 100);
    try std.testing.expectEqual(1, try expectWholeRecordings(recorder));
    try std.testing.expectEqual(200, recorder.duration_ms);
    try std.testing.expectEqualStrings("The card is full: the take was saved.", recorder.message.?);
    // The longest take.
    tap(recorder, 'r');
    recorder.take.?.samples = @as(u64, max_take_ms / 1000) * recordings.rate - 1;
    recorder.tick(100);
    try std.testing.expectEqual(2, recorder.saved);
    try std.testing.expect(std.mem.endsWith(u8, recorder.message.?, "30 minutes."));
}

test "a take without a sample leaves no recording" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    // R twice, before the microphone has sent anything.
    tap(recorder, 'r');
    tap(recorder, 'r');
    try std.testing.expectEqual(0, try expectWholeRecordings(recorder));
    try std.testing.expectEqual(null, recorder.name());
    try std.testing.expectEqualStrings("Nothing was recorded.", recorder.message.?);
}

test "the click that the microphone starts with is not in the recording" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    tap(recorder, 'r');
    // 50 ms of a loud click, then 250 ms of silence.
    const script = "head -c 1600 /dev/zero | tr '\\0' '\\100'; head -c 8000 /dev/zero; sleep 5";
    recorder.input.?.source = .{ .device = .{ .command = try .start(io, &.{ "sh", "-c", script }, .{}) } };
    recorder.click_left = click_samples;
    for (0..1000) |_| {
        recorder.tick(0);
        if (recorder.recorded_ms >= 200) break;
        io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
    try std.testing.expectEqual(200, recorder.recorded_ms);
    tap(recorder, 'r');
    try std.testing.expectEqual(200, recorder.duration_ms);
    for (recorder.outline) |bar| try std.testing.expectEqual(0, bar);
}

test "a recording without a transcript says what is missing, also from the list" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    tap(recorder, 'r');
    ticks(recorder, 5, 100);
    tap(recorder, 'r');
    recorder.message = null;
    const theme = kit.BuiltInTheme.default.load();
    recorder.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    const after_saving = test_canvas.pixels;
    tap(recorder, 'b');
    _ = press(recorder, .{ .named = .enter });
    recorder.message = null;
    recorder.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    try std.testing.expect(std.mem.eql(u8, std.mem.sliceAsBytes(&after_saving), std.mem.sliceAsBytes(&test_canvas.pixels)));
}

test "the last words before R are in the recording" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    tap(recorder, 'r');
    recorder.tick(100);
    // A stand-in for arecord, which has sent another 100 ms since the last tick.
    var script: [256]u8 = undefined;
    const text = try std.fmt.bufPrint(&script, "head -c 3200 /dev/zero; : > .zig-cache/tmp/{s}/sent; sleep 5", .{directory.sub_path});
    recorder.input.?.source = .{ .device = .{ .command = try .start(io, &.{ "sh", "-c", text }, .{}) } };
    for (0..1000) |_| {
        if (directory.dir.access(io, "sent", .{})) break else |_| {}
        io.sleep(.fromMilliseconds(5), .awake) catch {};
    } else return error.NothingSent;
    tap(recorder, 'r');
    try std.testing.expectEqual(200, recorder.duration_ms);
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
    recorder.speech.configure(.{ .program = try std.fmt.bufPrint(&program, ".zig-cache/tmp/{s}/whisper", .{directory.sub_path}), .model = "build.zig" });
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
        for (std.enums.values(SampleView)) |sample| {
            test_recorder.showSample(std.testing.io, sample);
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
        if (recorder.list.count > 0) try std.testing.expect(recorder.browse.selected < recorder.list.count);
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
