//! The voice recorder's screens: Timed Notes for the open recording, the recording screen, and
//! the list of recordings. R or Space starts a take and saves it; the transcript then lets you
//! play the recording from any sentence. Enter pauses a take, N renames a recording, D deletes
//! one, S plays faster and Ctrl+C copies the text.

const std = @import("std");
const kit = @import("kit");
const recordings = @import("recordings.zig");
const transcripts = @import("transcript.zig");
const wav = kit.wav;
const Player = @import("player.zig").Player;
const speeches = @import("speech.zig");
const Transcriber = @import("transcriber.zig").Transcriber;

const Dir = std.Io.Dir;

const Screen = enum { notes, recording, list, rename, audio };

/// What the open recording's transcript is doing.
const Transcription = enum {
    none,
    running,
    done,
    /// It was stopped, and T goes on from there.
    unfinished,
    /// It is whole, and nobody speaks.
    empty,
    /// The .txt file of this name is a text of the user.
    other_text,
    /// That file is longer than Recorder reads.
    large_text,
    /// Such a text came while this one was written, so the new one is in another file.
    kept_both,
    /// Another recording got the name while this one was written down, so its text is in another file.
    replaced,
    /// The text can't be saved, and is only in the memory.
    unsaved,
    cancelled,
    // Why it didn't start or didn't end, as speech.zig says.
    missing_program,
    missing_model,
    low_memory,
    bad_model,
    stopped,
    failed,
    incomplete,
    unreadable,

    fn of(outcome: speeches.Outcome) Transcription {
        return switch (outcome) {
            .done => .done,
            .missing_program => .missing_program,
            .missing_model => .missing_model,
            .low_memory => .low_memory,
            .bad_model => .bad_model,
            .stopped => .stopped,
            .failed => .failed,
            .incomplete, .too_long => .incomplete,
            .unreadable => .unreadable,
            .silent => .empty,
        };
    }
};

/// The question that is open. Its first answer changes nothing.
const Asked = enum { discard, delete, transcribe_again };

/// How fast a recording is played, in percent.
const speeds = [_]u32{ 100, 150, 200 };

/// The longest take. It is saved when it gets there: 30 minutes are 58 MB.
const max_take_ms = 30 * 60 * 1000;
/// Each bar of the recording screen is this long.
const live_bar_ms = 100;
const live_bars = recordings.outline_bars;
/// The microphone starts with a loud click, which would be the highest bar of a quiet take.
const click_samples = recordings.rate / 10;
const seek_ms = 5000;
const message_ms = 3000;
/// Characters of a recording's name in a message.
const message_name_room = 13;
const visible_entries = 5;
/// Bars below this level are drawn as a dashed line: silence.
const quiet_level = 40;
/// The heights of the recording's outline and of the take's bars: what is left beside the
/// transcript, and the most that leaves room for two lines under the take.
const ui_width = kit.width - 2 * 4;
const outline_height = 21;
const live_height = 64;
/// What the transcript has below them, and the rows of it.
const lines_height = 91;
const line_height = 13;
/// The most lines of a sentence that fit.
const max_wrapped = 6;
/// Characters of a recording's name in a question.
const question_name_room = 24;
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

/// A name on the left and a time on the right, above a recording's bars, and between them what
/// happens to its text. The name lines up with the rows below.
fn heading(ui: *kit.Ui, label: []const u8, status: ?[]const u8, time: []const u8, time_role: kit.Role) *kit.ui.Element {
    return ui.row().paddingX(.medium).gap(.medium).children(.{
        ui.text(label).color(.name).ellipsis().grow(),
        if (status) |text| ui.text(text).color(.highlight) else null,
        ui.text(time).color(time_role),
    });
}

/// Breaks a sentence into lines of this many cells, at spaces where there are some.
fn wrapText(text: []const u8, columns: usize, lines: *[max_wrapped][]const u8) [][]const u8 {
    var count: usize = 0;
    var rest = text;
    while (rest.len > 0 and count < lines.len) : (count += 1) {
        var end: usize = 0;
        var used: usize = 0;
        var space: usize = 0;
        while (end < rest.len) {
            const next = kit.utf8.next(rest, end);
            used += kit.cells(rest[end..next]);
            if (rest[end] == ' ') space = end;
            if (used > columns) break;
            end = next;
        } else space = 0;
        // At least one character, so that a narrow row can't stop the text.
        const cut = if (space > 0) space else @max(end, kit.utf8.next(rest, 0));
        lines[count] = rest[0..cut];
        rest = std.mem.trimStart(u8, rest[cut..], " ");
    }
    return lines[0..count];
}

/// Which sentences show around the selected one: it is in the middle where there is room for a row
/// on each side.
fn linesInView(selected: usize, count: usize, others: usize) [2]usize {
    const before = if (others < 2) @intFromBool(selected + 1 == count and selected > 0 and others > 0) else @min(selected, @max(1, others -| (count - 1 - selected)));
    const first = selected - @min(before, selected);
    return .{ first, @min(count, first + others + 1) };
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
    /// Which microphone and which output the user has chosen for this app, and the page that changes them.
    choices: kit.audio.Choices,
    audio: kit.AudioPage = .{},
    /// Whether the devices here may be asked for.
    may_look: bool = false,
    /// The time zone that names the takes.
    zone: kit.time.Zone = .utc,
    player: Player,
    /// Writes down one recording at a time, which may not be the open one.
    transcriber: Transcriber,
    /// Where the clipboard is. Without it nothing is copied.
    environment: ?*const std.process.Environ.Map = null,
    list: recordings.List = .{},
    screen: Screen = .notes,

    // The open recording.
    name_buffer: [recordings.max_name]u8 = undefined,
    name_len: usize = 0,
    duration_ms: u64 = 0,
    outline: [recordings.outline_bars]u8 = @splat(0),
    transcript: transcripts.Transcript = .{},
    transcription: Transcription = .none,
    /// Which text the file had when it was last read. Only this one may be replaced.
    version: ?recordings.Version = null,
    /// Where the new text is when both are kept.
    beside: [recordings.max_name]u8 = undefined,
    beside_len: usize = 0,
    selected: usize = 0,
    position_ms: u64 = 0,
    playing: bool = false,
    /// The last try said that the memory is short.
    may_insist: bool = false,
    /// Which of the speeds. It stays for the next recording.
    speed: usize = 0,

    // The take.
    take: ?recordings.Take = null,
    recorded_ms: u64 = 0,
    live: [live_bars]u8 = @splat(0),
    /// Bars recorded: the last live_bars of them are in live, the newest at the end.
    live_count: usize = 0,
    bar_peak: u16 = 0,
    bar_samples: usize = 0,
    /// The take waits, and the microphone is off.
    paused: bool = false,
    /// Samples of the microphone's click that are still to be dropped.
    click_left: usize = 0,

    /// The selection of the list of recordings, which stays in view as it moves.
    browse: kit.ListState = .{ .rows = visible_entries, .scroll = .as_needed },
    asked: ?Asked = null,
    question: kit.Confirmation = discard_question,
    question_text: [160]u8 = undefined,
    /// The recording that is renamed or may be deleted, and where that began.
    target: [recordings.max_name]u8 = undefined,
    target_len: usize = 0,
    /// What it was when that began. Something else that has its name since is left alone.
    target_seen: recordings.Seen = undefined,
    came_from: Screen = .notes,
    name_field: kit.TextField = .init(recordings.max_new_name),
    /// Why the typed name can't be used.
    name_problem: ?[]const u8 = null,
    message: ?[]const u8 = null,
    message_left_ms: u32 = 0,
    message_buffer: [160]u8 = undefined,
    /// The message said that a text isn't saved.
    told_unsaved: bool = false,
    /// The last Esc said so too, and the next one leaves without it.
    may_lose_text: bool = false,

    /// Counted for the tests: every take ends saved or discarded.
    saved: usize = 0,
    discarded: usize = 0,
    deleted: usize = 0,

    samples: [16000]i16 = undefined,
    text_buffer: recordings.TextRoom = undefined,
    /// How much of it the text of the open recording has, just after that was read.
    text_len: usize = 0,

    pub fn folder(self: *const Recorder) []const u8 {
        return self.folder_buffer[0..self.folder_len];
    }

    pub fn name(self: *const Recorder) ?[]const u8 {
        return if (self.name_len == 0) null else self.name_buffer[0..self.name_len];
    }

    fn targetName(self: *const Recorder) []const u8 {
        return self.target[0..self.target_len];
    }

    /// The text to show: what has come so far while the open recording is written down, and what
    /// couldn't be saved.
    fn shownText(self: *const Recorder) *const transcripts.Transcript {
        return switch (self.transcription) {
            .running, .unsaved => &self.transcriber.transcript,
            else => &self.transcript,
        };
    }

    fn say(self: *Recorder, text: []const u8) void {
        self.message = text;
        self.message_left_ms = kit.readingMs(text, message_ms);
    }

    fn stopPlaying(self: *Recorder) void {
        self.player.stop();
        self.playing = false;
    }

    /// Reads the text of the open recording, and says what it is.
    fn loadText(self: *Recorder) void {
        const current = self.name() orelse return;
        self.transcript = .{};
        const loaded = recordings.loadText(self.io, self.folder(), current, &self.transcript, &self.text_buffer);
        self.version = loaded.version;
        self.text_len = loaded.text.len;
        self.transcription = switch (loaded.kind) {
            .none => .none,
            .other => .other_text,
            .too_large => .large_text,
            .transcript => if (self.transcript.unfinished_ms != null)
                .unfinished
            else if (self.transcript.count > 0) .done else .empty,
        };
        self.selected = @min(self.selected, self.transcript.count -| 1);
    }

    /// Whether a file that Recorder leaves alone has the name of the open recording's text.
    fn hasOtherText(self: *const Recorder) bool {
        return self.transcription == .other_text or self.transcription == .large_text;
    }

    /// Reads the text again, as another app may have changed it since. False when it has: then the
    /// user sees it first, and nothing is done to it yet.
    fn refreshText(self: *Recorder) bool {
        const seen = self.version;
        self.loadText();
        if (std.meta.eql(seen, self.version)) return true;
        self.say("The text has changed.");
        return false;
    }

    /// Says that a text is only in the memory, and of which recording if that isn't the open one.
    fn sayUnsaved(self: *Recorder) void {
        self.told_unsaved = true;
        const current = self.name() orelse "";
        if (!self.transcriber.hasUnsaved(current)) {
            var title_buffer: [recordings.max_name]u8 = undefined;
            var fitted: [4 * message_name_room]u8 = undefined;
            const label = kit.fit(recordings.title(self.transcriber.lastName(), &title_buffer), message_name_room, .{}, &fitted);
            return self.say(std.fmt.bufPrint(&self.message_buffer, "Not saved: the text of {s}.", .{label}) catch unreachable);
        }
        self.say(if (self.transcription == .running) "The text so far can't be saved." else "The text isn't saved. T tries again.");
    }

    /// Says that the new text got a file of its own, as another text or another recording has the
    /// name. False when it didn't.
    fn tellMoved(self: *Recorder) bool {
        if (!self.transcriber.moved) return false;
        self.transcriber.moved = false;
        const current = self.name() orelse "";
        if (!std.mem.eql(u8, current, self.transcriber.lastName())) {
            self.say(if (self.transcriber.is_replaced) "Take replaced. Its text is kept." else "Another text is there. Both are kept.");
            return true;
        }
        if (self.transcriber.is_replaced) {
            // The length and the waveform are those of the one before.
            const screen = self.screen;
            self.open(current);
            self.screen = screen;
        } else self.loadText();
        const place = self.transcriber.textName();
        @memcpy(self.beside[0..place.len], place);
        self.beside_len = place.len;
        self.transcription = if (self.transcriber.is_replaced) .replaced else .kept_both;
        return true;
    }

    /// Opens a recording in Timed Notes.
    fn open(self: *Recorder, wanted: []const u8) void {
        self.stopPlaying();
        std.mem.copyForwards(u8, self.name_buffer[0..wanted.len], wanted);
        self.name_len = wanted.len;
        const info = recordings.readOutline(self.io, self.folder(), wanted, &self.outline);
        self.duration_ms = if (info) |found| found.durationMs() else 0;
        self.may_insist = false;
        self.position_ms = 0;
        self.selected = 0;
        self.loadText();
        if (self.transcriber.isBusyWith(wanted)) {
            self.transcription = .running;
        } else if (self.transcriber.hasUnsaved(wanted)) self.transcription = .unsaved;
        self.screen = .notes;
    }

    /// Sets up the app on a folder of recordings, and opens the newest.
    pub fn init(self: *Recorder, io: std.Io, folder_path: []const u8, player: Player) void {
        self.* = .{ .io = io, .choices = .{ .io = io, .app = .recorder }, .player = player, .transcriber = .init(io) };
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
        const kept = .{ self.input_spec, self.device_name, self.file_buffer, self.zone, self.environment, self.transcriber.speech.places, self.choices, self.may_look };
        const output = self.player.output;
        self.init(self.io, folder_path, .init(.{ .io = self.io, .rate = output.rate, .choice = output.choice }));
        self.input_spec, self.device_name, self.file_buffer, self.zone, self.environment, const places, self.choices, self.may_look = kept;
        self.transcriber.speech.configure(places);
    }

    /// Writes down the open recording. One at a time: it takes over from one still being written
    /// down, whose text so far is kept.
    fn startTranscription(self: *Recorder) void {
        const current = self.name() orelse return;
        if (!self.refreshText() or self.hasOtherText()) return;
        // Its text would be lost if the next work took its place.
        self.transcriber.stop();
        if (self.transcriber.unsaved) return self.sayUnsaved();
        if (self.tellMoved() and (self.transcription == .kept_both or self.transcription == .replaced)) return;
        // The memory is an estimate, so a second T tries anyway.
        const insist = self.may_insist;
        self.may_insist = false;
        const outcome = self.transcriber.start(self.folder(), current, .{
            .insist = insist,
            .unfinished = if (self.transcription == .unfinished) &self.transcript else null,
            .text = if (self.transcription == .unfinished) self.text_buffer[0..self.text_len] else "",
            .keeps_old = self.transcription == .done or self.transcription == .empty,
            .seen = self.version,
        }) orelse {
            self.transcription = .running;
            self.selected = @min(self.selected, self.transcriber.transcript.count -| 1);
            return;
        };
        if (outcome == .done) {
            self.transcription = .running;
            return self.finishTranscription(.done);
        }
        self.may_insist = outcome == .low_memory;
        self.failTranscription(outcome);
    }

    /// Shows the text that there is and why there isn't more, or only why there is none.
    fn failTranscription(self: *Recorder, outcome: speeches.Outcome) void {
        self.loadText();
        if (self.transcription == .none) {
            self.transcription = .of(outcome);
            return;
        }
        const keeps_old = self.transcription == .done;
        self.say(switch (outcome) {
            .done => unreachable,
            // The screen says it already of an empty one.
            .silent => if (keeps_old) "No speech found: the old text stays." else return,
            .incomplete => if (keeps_old) "Cut short: the old text stays." else "The text is cut short. T goes on.",
            .too_long => if (keeps_old) "Too long: the old text stays." else "The end is left out: it is too long.",
            .unreadable => "The recording can't be read.",
            .missing_program => "There is no speech-to-text program.",
            .missing_model => "There is no speech model.",
            .low_memory => "Memory is short. T tries anyway.",
            .bad_model => "The speech model can't be read.",
            .stopped => "The speech program was stopped.",
            .failed => "The transcription failed.",
        });
    }

    fn cancelTranscription(self: *Recorder) void {
        self.transcriber.stop();
        if (self.transcriber.unsaved) {
            self.transcription = .unsaved;
            return self.sayUnsaved();
        }
        if (self.tellMoved()) return;
        self.loadText();
        if (self.transcription == .none) self.transcription = .cancelled;
    }

    /// The work has ended, and its text is saved if that was possible. Shows it if its recording is
    /// open.
    fn finishTranscription(self: *Recorder, outcome: speeches.Outcome) void {
        self.list.read(self.io, self.folder());
        self.browse.selected = @min(self.browse.selected, self.list.count -| 1);
        // Only the open recording runs on the screen, and it is the one that has ended.
        const is_open = self.transcription == .running;
        if (self.transcriber.unsaved) {
            if (is_open) self.transcription = .unsaved;
            return self.sayUnsaved();
        }
        if (self.tellMoved()) return;
        if (!is_open) {
            if (outcome == .too_long) self.say("The end is left out: it is too long.");
            return;
        }
        if (outcome != .done) return self.failTranscription(outcome);
        self.transcript = self.transcriber.transcript;
        self.version = self.transcriber.seen;
        self.transcription = if (self.transcript.count > 0) .done else .empty;
    }

    /// Tries again to save a text that is only in the memory.
    fn saveAgain(self: *Recorder) void {
        self.transcriber.stop();
        if (self.transcriber.unsaved) return self.sayUnsaved();
        self.list.read(self.io, self.folder());
        if (self.tellMoved()) return;
        self.loadText();
        self.say("The text is saved.");
    }

    /// Ends the app, and the work with it. A text that can't be saved then holds it back once, as
    /// nobody would see a message after the end.
    fn leave(self: *Recorder) kit.Action {
        self.transcriber.stop();
        if (self.tellMoved()) return .none;
        if (!self.transcriber.unsaved or self.may_lose_text) return .quit;
        self.may_lose_text = true;
        self.told_unsaved = true;
        self.say("The text isn't saved. Esc leaves.");
        return .none;
    }

    /// Turns the microphone on. False, with a message, when it can't.
    fn openInput(self: *Recorder) bool {
        var input = kit.audio.openFrom(self.io, self.input_spec, .{ .alsa_device = self.device_name, .picked = self.choices.picked(.input) }, recordings.rate, self.file_buffer);
        if (input.problem) |problem| {
            input.close();
            self.say(problem);
            return false;
        }
        self.input = input;
        self.click_left = if (input.source == .device) click_samples else 0;
        return true;
    }

    fn endInput(self: *Recorder) void {
        if (self.input) |*input| input.close();
        self.input = null;
    }

    fn startRecording(self: *Recorder) void {
        self.stopPlaying();
        if (!self.openInput()) return;
        var wanted: [recordings.max_name]u8 = undefined;
        const now = @divTrunc(std.Io.Clock.real.now(self.io).toMilliseconds(), 1000);
        self.take = recordings.Take.begin(self.io, self.folder(), recordings.nameAt(self.zone.local(now), &wanted)) catch {
            self.endInput();
            return self.say("Recorder can't write to ~/recordings.");
        };
        self.screen = .recording;
        self.recorded_ms = 0;
        self.live = @splat(0);
        self.live_count = 0;
        self.bar_peak = 0;
        self.bar_samples = 0;
        self.paused = false;
        self.asked = null;
    }

    /// What the microphone has sent, without the click it starts with.
    fn hear(self: *Recorder, elapsed_ms: u32) []const i16 {
        const input = if (self.input) |*input| input else return &.{};
        const heard = self.samples[0..input.read(elapsed_ms, &self.samples)];
        const dropped = @min(self.click_left, heard.len);
        self.click_left -= dropped;
        return heard[dropped..];
    }

    /// Pauses the take, or goes on with it. A paused one leaves the microphone off, which saves the
    /// battery and shows that nobody listens.
    fn togglePause(self: *Recorder) void {
        const take = if (self.take) |*running| running else return;
        if (self.paused) {
            // A microphone that is gone leaves the take paused, and R still saves it.
            self.paused = !self.openInput();
            return;
        }
        take.append(self.hear(0)) catch return self.endTake("The card is full: the take was saved.");
        self.recorded_ms = take.durationMs();
        self.endInput();
        self.paused = true;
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
        self.asked = null;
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
        self.asked = null;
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
        self.player.manner = .{ .percent = speeds[self.speed], .gain = recordings.gainOf(&self.outline) };
        self.player.output.picked = self.choices.picked(.output);
        self.player.play(self.folder(), current, self.position_ms);
        if (self.player.problem) |problem| self.say(problem);
        self.playing = true;
    }

    fn hasLines(self: *const Recorder) bool {
        const has_text = switch (self.transcription) {
            .running, .done, .unfinished, .unsaved => true,
            else => false,
        };
        return has_text and self.shownText().count > 0;
    }

    /// Where Enter plays from: the selected sentence, or the paused position inside it.
    fn playStart(self: *const Recorder) u64 {
        if (!self.hasLines()) return self.position_ms;
        const text = self.shownText();
        const sentence = text.sentences[self.selected];
        const next_start = if (self.selected + 1 < text.count) text.sentences[self.selected + 1].start_ms else self.duration_ms;
        if (self.position_ms > sentence.start_ms and self.position_ms < next_start) return self.position_ms;
        return sentence.start_ms;
    }

    fn selectLine(self: *Recorder, down: bool) void {
        if (!self.hasLines()) return;
        const last = self.shownText().count - 1;
        self.selected = if (down) @min(self.selected + 1, last) else self.selected -| 1;
        if (self.playing) self.playFrom(self.shownText().sentences[self.selected].start_ms);
    }

    fn nextSpeed(self: *Recorder) void {
        self.speed = (self.speed + 1) % speeds.len;
        if (self.playing) self.playFrom(self.position_ms);
    }

    fn seek(self: *Recorder, forward: bool) void {
        if (self.name() == null) return;
        const target = if (forward) @min(self.position_ms + seek_ms, self.duration_ms) else self.position_ms -| seek_ms;
        self.position_ms = target;
        if (self.hasLines()) self.selected = self.shownText().sentenceAt(target) orelse 0;
        if (self.playing) self.playFrom(target);
    }

    /// Shows the list with this entry selected, or the nearest.
    fn showList(self: *Recorder, wanted: usize) void {
        const selected = @min(wanted, self.list.count -| 1);
        self.browse = .{ .rows = visible_entries, .scroll = .as_needed, .selected = selected, .top = selected -| (visible_entries - 1) };
        self.screen = .list;
    }

    fn openList(self: *Recorder) void {
        self.stopPlaying();
        self.list.read(self.io, self.folder());
        self.showList(if (self.name()) |current| self.list.find(current) orelse 0 else 0);
    }

    /// Chooses the output and the microphone. A choice counts for the next note that is recorded or played.
    fn openAudio(self: *Recorder) void {
        self.stopPlaying();
        self.came_from = self.screen;
        self.audio.open(.of(self.choices, self.may_look), .output);
        self.screen = .audio;
    }

    fn handleAudioKey(self: *Recorder, event: kit.KeyEvent) void {
        if (self.audio.handleKey(event) != .back) return;
        self.audio.close();
        self.screen = self.came_from;
    }

    /// Another app may have changed the folder meanwhile. The selection stays on its recording.
    pub fn focused(self: *Recorder, in_front: bool) void {
        if (!in_front or self.screen != .list) return;
        const selected = self.browse.selected;
        const before: ?recordings.Entry = if (selected < self.list.count) self.list.entries[selected] else null;
        self.list.read(self.io, self.folder());
        self.showList((if (before) |entry| self.list.find(entry.name()) else null) orelse selected);
    }

    /// Puts the text on the clipboard that all apps share, without the times.
    fn copyText(self: *Recorder) void {
        if (!self.hasLines()) return self.say("There is no text to copy.");
        const environment = self.environment orelse return;
        var writer: std.Io.Writer = .fixed(&self.text_buffer);
        self.shownText().formatPlain(&writer) catch return self.say("The text can't be copied.");
        kit.clipboard.write(self.io, environment, writer.buffered()) catch return self.say("The text can't be copied.");
        self.say("The text is copied.");
    }

    fn ask(self: *Recorder, asked: Asked, message: []const u8, confirm: []const u8) void {
        self.asked = asked;
        self.question = .init(.{ .message = message, .confirm_label = confirm, .cancel_label = "Keep", .default_choice = .cancel });
    }

    /// Reads the folder again after the target has changed or gone. The recording after it opens in
    /// place of an open one that has gone.
    fn showChange(self: *Recorder) void {
        const wanted = self.targetName();
        const old_place = self.list.find(wanted) orelse 0;
        self.list.read(self.io, self.folder());
        const new_place = self.list.find(wanted);
        const is_open = if (self.name()) |current| std.mem.eql(u8, current, wanted) else false;
        if (is_open) {
            self.stopPlaying();
            self.name_len = 0;
            if (new_place != null) {
                self.open(wanted);
            } else if (self.list.count > 0) self.open(self.list.entries[@min(old_place, self.list.count - 1)].name());
        }
        if (self.came_from == .list or self.name() == null) self.showList(new_place orelse old_place);
    }

    /// Takes a recording to delete or rename as it is now. False, with a message, when that isn't
    /// what the user sees: then it shows first.
    fn setTarget(self: *Recorder, wanted: []const u8) bool {
        @memcpy(self.target[0..wanted.len], wanted);
        self.target_len = wanted.len;
        self.came_from = self.screen;
        if ((self.transcriber.isBusyWith(wanted) or self.transcriber.hasUnsaved(wanted)) and self.transcriber.hasOtherSound()) {
            // The work is on the one before, whose text must not go or get a name with this one.
            self.transcriber.stop();
            if (self.transcriber.unsaved) {
                self.sayUnsaved();
                return false;
            }
            self.showChange();
            _ = self.tellMoved();
            self.say("The recording has changed.");
            return false;
        }
        const shown = if (self.list.find(wanted)) |place| self.list.entries[place].sound else null;
        const seen = recordings.look(self.io, self.folder(), wanted) catch |err| {
            if (err == error.FileNotFound) self.showChange();
            self.say(if (err == error.FileNotFound) "The recording has gone." else "The recording can't be read.");
            return false;
        };
        if (shown != null and !std.meta.eql(shown.?, seen.sound)) {
            self.showChange();
            self.say("The recording has changed.");
            return false;
        }
        const is_open = if (self.name()) |current| std.mem.eql(u8, current, wanted) else false;
        // The text of the work that goes on is newer than its file.
        const has_own = self.transcription == .running or self.transcription == .unsaved;
        const known = if (has_own) self.transcriber.savedText(wanted) else self.version;
        if (is_open and !std.meta.eql(known, seen.version)) {
            // The new text gets a file of its own beside that one, and then both can be seen.
            if (!has_own) self.loadText();
            self.say(if (has_own) "Another text is there." else "The text has changed.");
            return false;
        }
        self.target_seen = seen;
        return true;
    }

    fn askDelete(self: *Recorder, wanted: []const u8) void {
        if (!self.setTarget(wanted)) return;
        var title_buffer: [recordings.max_name]u8 = undefined;
        var fitted: [4 * question_name_room]u8 = undefined;
        const label = kit.fit(recordings.title(wanted, &title_buffer), question_name_room, .{}, &fitted);
        const has_other = self.target_seen.text == .other or self.target_seen.text == .too_large;
        // The text has room for the longest name that the question shows.
        self.ask(.delete, (if (has_other)
            std.fmt.bufPrint(&self.question_text, "Delete {s}? The text file with its name stays.", .{label})
        else
            std.fmt.bufPrint(&self.question_text, "Delete {s} and its text? It can't be undone.", .{label})) catch unreachable, "Delete");
    }

    /// Deletes the recording that was asked about, and opens the one after it in the list.
    fn deleteTarget(self: *Recorder) void {
        const wanted = self.targetName();
        const is_open = if (self.name()) |current| std.mem.eql(u8, current, wanted) else false;
        if (is_open) self.stopPlaying();
        recordings.delete(self.io, self.folder(), wanted, self.target_seen, self.transcriber.savedText(wanted)) catch |err| {
            if (err != error.Changed) return self.say("The recording can't be deleted.");
            self.showChange();
            return self.say("It has changed. Nothing is deleted.");
        };
        if (self.transcriber.isBusyWith(wanted) or self.transcriber.hasUnsaved(wanted)) self.transcriber.abandon();
        self.deleted += 1;
        self.showChange();
        self.say(if (self.target_seen.text == .too_large) "Deleted. The large text file stays." else "The recording is deleted.");
    }

    fn openRename(self: *Recorder, wanted: []const u8) void {
        if (!self.setTarget(wanted)) return;
        self.name_problem = null;
        // A name from the time says nothing that one would keep.
        self.name_field.setText(if (recordings.isTimeName(wanted)) "" else wanted);
        self.screen = .rename;
    }

    fn closeRename(self: *Recorder) void {
        self.name_field.leave();
        self.screen = self.came_from;
    }

    fn submitName(self: *Recorder) void {
        const wanted = recordings.cleanName(self.name_field.text());
        self.name_problem = recordings.nameProblem(wanted);
        if (self.name_problem != null) return;
        const old = self.targetName();
        if (std.mem.eql(u8, wanted, old)) return self.closeRename();
        recordings.rename(self.io, self.folder(), old, wanted, self.target_seen, self.transcriber.savedText(old)) catch |err| {
            if (err == error.Changed) {
                self.closeRename();
                self.showChange();
                return self.say("It has changed. It keeps its name.");
            }
            self.name_problem = if (err == error.PathAlreadyExists) "That name is taken." else "The recording can't be renamed.";
            return;
        };
        if (self.transcriber.isBusyWith(old) or self.transcriber.hasUnsaved(old)) self.transcriber.rename(wanted);
        if (self.name()) |current| if (std.mem.eql(u8, current, old)) {
            @memcpy(self.name_buffer[0..wanted.len], wanted);
            self.name_len = wanted.len;
            // A text of the user may have had the old name.
            if (self.hasOtherText() or self.transcription == .kept_both) self.loadText();
        };
        self.list.read(self.io, self.folder());
        const place = self.list.find(wanted) orelse 0;
        self.closeRename();
        if (self.screen == .list) self.showList(place);
        if (self.target_seen.text == .too_large) self.say("The large text file keeps its name.");
    }

    /// The form has every key, its releases too, as the field's input method follows held keys.
    fn handleRenameKey(self: *Recorder, event: kit.KeyEvent) void {
        const outcome = self.name_field.handleKey(event);
        if (outcome == .changed) self.name_problem = null;
        if (outcome != .ignored or event.phase() != .press) return;
        if (event.is(.esc)) self.closeRename();
        if (event.is(.enter)) self.submitName();
    }

    fn handleNotesKey(self: *Recorder, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc)) {
            if (self.transcription != .running) return self.leave();
            self.cancelTranscription();
            return .none;
        }
        if (isKey(event, 'b', null)) {
            self.openList();
            return .none;
        }
        const current = self.name() orelse return .none;
        if (isKey(event, 'f', .up)) self.selectLine(false);
        if (isKey(event, 'x', .down)) self.selectLine(true);
        if (isKey(event, 'z', .left)) self.seek(false);
        if (isKey(event, 'c', .right)) self.seek(true);
        if (isKey(event, 's', null)) self.nextSpeed();
        if (isKey(event, 'n', null)) self.openRename(current);
        if (isKey(event, 'd', null)) self.askDelete(current);
        if (isKey(event, 't', null)) switch (self.transcription) {
            .running => {},
            .unsaved => self.saveAgain(),
            else => if (self.refreshText()) {
                // It takes long, and the user may have corrected the text.
                if (self.transcription == .done and !self.may_insist) {
                    self.ask(.transcribe_again, "Write the text again? The new one replaces it.", "Again");
                } else self.startTranscription();
            },
        };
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
        if (self.list.count > 0) {
            const selected = self.list.entries[self.browse.selected].name();
            if (isKey(event, 'n', null)) self.openRename(selected);
            if (isKey(event, 'd', null)) self.askDelete(selected);
        }
        switch (self.browse.handleKey(plain, self.list.count) orelse return .none) {
            .select => {},
            .confirm => |index| self.open(self.list.entries[index].name()),
            .cancel => {
                if (self.name() == null) return self.leave();
                self.screen = .notes;
            },
        }
        return .none;
    }

    /// While a question shows, a take goes on: Enter gives the selected answer, and Z/C move
    /// between them. For a take a fresh Esc discards, as the first one asked; the Esc held from
    /// before repeats into the question, which drops it.
    fn handleAskedKey(self: *Recorder, asked: Asked, event: kit.KeyEvent) void {
        const outcome = self.question.handleKey(event);
        if (outcome == .pending) return;
        self.asked = null;
        if (outcome == .confirmed) switch (asked) {
            .discard => self.discardTake(),
            .delete => self.deleteTarget(),
            .transcribe_again => self.startTranscription(),
        };
    }

    pub fn handleKey(self: *Recorder, event: kit.KeyEvent) kit.Action {
        // The question has every key, its repeats and releases too.
        if (self.asked) |asked| {
            self.handleAskedKey(asked, event);
            return .none;
        }
        if (self.screen == .rename) {
            self.handleRenameKey(event);
            return .none;
        }
        if (self.screen == .audio) {
            self.handleAudioKey(event);
            return .none;
        }
        // A held key moves, but starts, saves, plays, answers and leaves only once. A press
        // always counts, even when the release of the one before never came.
        switch (event.phase()) {
            .release => return .none,
            .repeat => if (!moves(event)) return .none,
            .press => {},
        }
        if (!event.is(.esc)) self.may_lose_text = false;
        // Ctrl+C copies, and C alone goes forward.
        if (event.ctrl or event.alt) {
            if (event.ctrl and !event.alt and isKey(event, 'c', null) and self.screen == .notes) self.copyText();
            return .none;
        }
        if (isKey(event, ' ', .space) or isKey(event, 'r', null)) {
            if (self.screen == .recording) self.saveTake() else self.startRecording();
            return .none;
        }
        if (isKey(event, 'a', null) and self.screen != .recording) {
            self.openAudio();
            return .none;
        }
        switch (self.screen) {
            .recording => {
                if (event.is(.enter)) self.togglePause();
                if (event.is(.esc)) {
                    self.asked = .discard;
                    self.question = discard_question;
                }
                return .none;
            },
            .rename, .audio => unreachable,
            .notes => return self.handleNotesKey(event),
            .list => return self.handleListKey(event),
        }
    }

    pub fn tickInterval(self: *const Recorder) ?u32 {
        // Five minutes of sound go through a pipe that holds two seconds.
        if (self.transcriber.speech.isFeeding()) return 50;
        if (self.screen == .audio) if (self.audio.tickInterval()) |interval| return interval;
        if ((self.take != null and !self.paused) or self.playing) return live_bar_ms;
        if (self.transcriber.speech.isRunning() or self.message != null) return 250;
        return null;
    }

    pub fn tick(self: *Recorder, elapsed_ms: u32) void {
        if (self.message != null) {
            self.message_left_ms -|= elapsed_ms;
            if (self.message_left_ms == 0) self.message = null;
        }
        if (self.screen == .audio) self.audio.tick(elapsed_ms);
        if (self.input) |*input| {
            const take = &self.take.?;
            const heard = self.hear(elapsed_ms);
            take.append(heard) catch {
                return self.endTake("The card is full: the take was saved.");
            };
            self.addToBars(heard);
            self.recorded_ms = take.durationMs();
            if (input.problem) |problem| {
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
            self.position_ms = @min(self.position_ms + elapsed_ms * speeds[self.speed] / 100, self.duration_ms);
            if (self.hasLines()) self.selected = self.shownText().sentenceAt(self.position_ms) orelse 0;
            if (self.position_ms >= self.duration_ms) {
                self.playing = false;
                self.player.finish();
            }
        }
        if (self.transcriber.poll(elapsed_ms)) |outcome| self.finishTranscription(outcome);
        // Also while the work goes on, as each piece is saved.
        if (!self.transcriber.unsaved) self.told_unsaved = false else if (!self.told_unsaved) self.sayUnsaved();
    }

    /// Saves a take that is running and stops the programs, when the app ends.
    pub fn close(self: *Recorder) void {
        self.saveTake();
        self.stopPlaying();
        self.audio.close();
        self.transcriber.stop();
    }

    /// Puts the app in the state of a sketch of the design, without files: the packing list
    /// with its second sentence selected at 0:03, or seven seconds into a new recording.
    pub fn showSample(self: *Recorder, io: std.Io, sample: SampleView) void {
        self.* = .{ .io = io, .choices = .{ .io = io, .app = .recorder }, .player = .silent(io), .transcriber = .init(io) };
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
        @memcpy(self.transcriber.speech.model_buffer[0..sample_model.len], sample_model);
        self.transcriber.speech.model_len = sample_model.len;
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

    /// The sentences, each with the time it starts. The selected one follows playback, and shows all
    /// of its text over several lines, with fewer others beside it.
    fn lines(self: *const Recorder, ui: *kit.Ui) *kit.ui.Element {
        const text = self.shownText();
        const selected = @min(self.selected, text.count - 1);
        const time = clockText(ui, text.sentences[selected].start_ms);
        // What the row leaves beside its time.
        const probe = ui.listRow(.{ .label = "" }, false).style;
        const room = ui_width - probe.padding.left - probe.padding.right - probe.gap - kit.mono.measure(time);
        var wrapped: [max_wrapped][]const u8 = undefined;
        const parts = wrapText(ui.keepBytes(text.sentenceText(selected)), @intCast(@divTrunc(room, kit.mono.advance)), &wrapped);
        const own_height = @max(kit.ui.row_height, @as(i32, @intCast(parts.len)) * line_height + 6);
        const others: usize = @intCast(@divTrunc(lines_height - own_height, kit.ui.row_height));
        const first, const end = linesInView(selected, text.count, others);
        const column = ui.column();
        for (first..end) |index| {
            const is_selected = index == selected;
            const row = ui.listRow(.{ .label = clockText(ui, text.sentences[index].start_ms) }, is_selected);
            // The time is quieter than the sentence, except on a filled row, which has its own colour.
            var children = row.iterator();
            _ = children.next().?.color(ui.selectedRole(is_selected, .text));
            if (is_selected and parts.len > 1) {
                const own = ui.column().grow();
                for (parts) |part| _ = own.child(ui.text(part));
                _ = row.height(own_height).child(own);
            } else _ = row.child(ui.text(ui.keepBytes(text.sentenceText(index))).ellipsis().grow());
            _ = column.child(row);
        }
        return column;
    }

    /// Why there are no sentences, and what to do about it. Work in progress shows a spinner.
    fn transcriptState(self: *const Recorder, ui: *kit.Ui) *kit.ui.Element {
        const speech = &self.transcriber.speech;
        // Before the first try too, it says what is missing rather than to try.
        const missing: ?Transcription = if (speech.missing()) |outcome| .of(outcome) else null;
        const now = if (self.transcription == .none) missing orelse .none else self.transcription;
        const mb = 1000 * 1000;
        const message: [2][]const u8 = switch (now) {
            .none => .{ "There is no transcript yet.", "Press T to transcribe." },
            .running => .{ ui.print("Transcribing {s}", .{clockText(ui, speech.elapsed_ms)}), "Esc stops it. The audio plays meanwhile." },
            .unfinished => .{ "The transcript isn't finished.", ui.print("Nobody speaks up to {s}. Press T to go on.", .{clockText(ui, self.transcript.unfinished_ms orelse 0)}) },
            .done, .empty => .{ "There is no speech in this recording.", "" },
            .other_text => .{ "Another text has this name.", "It stays as it is. Press N to rename the recording, then T." },
            .large_text => .{ "The text file is too large.", "It stays as it is. Press N to rename the recording, then T." },
            .missing_program => .{ "There is no speech-to-text program.", "Install whisper-cli from whisper.cpp, then press T to transcribe." },
            .missing_model => if (speech.needsManyLanguages())
                .{ "There is no speech model.", "Your language needs one without .en, such as ggml-tiny.bin." }
            else
                .{ "There is no speech model.", "Put ggml-tiny.en.bin in ~/.local/share/whisper, then press T." },
            .low_memory => .{ "Memory is short for this model.", ui.print("It needs about {d} MB, and {d} MB are free. Close other apps. T tries anyway.", .{ speech.neededMemory() / mb, (speech.free_memory orelse 0) / mb }) },
            .bad_model => .{ "The speech model can't be read.", "Its download may be cut short. Copy it again, then press T." },
            .stopped => .{ "The speech program was stopped.", "Maybe the memory was full. Take a smaller model, or press T." },
            .failed => .{ "The transcription failed.", "Press T to try again." },
            .incomplete => .{ "The transcription was cut short.", "Part of the text is missing. Press T to try again." },
            .unreadable => .{ "The recording can't be read.", "Press T to try again." },
            .kept_both => .{ "Another text has this name.", ui.print("It stays as it is. The new one is in {s}.txt.", .{self.beside[0..self.beside_len]}) },
            .replaced => .{ "This is another recording now.", ui.print("The text of the one before is in {s}.txt.", .{self.beside[0..self.beside_len]}) },
            .unsaved => .{ "The text isn't saved.", "Press T to try again." },
            .cancelled => .{ "The transcription is cancelled.", "Press T to start it again." },
        };
        const state = ui.emptyState(message[0], .{ .detail = message[1] }).grow();
        if (self.transcription != .running) return state;
        const turn = @as(f32, @floatFromInt(speech.elapsed_ms / 250 % 8)) * std.math.tau / 8;
        return ui.row().alignment(.center).children(.{ ui.spinner(turn, true), state });
    }

    fn notesScreen(self: *const Recorder, ui: *kit.Ui) void {
        const current = self.name() orelse return ui.add(ui.emptyState("There are no recordings yet.", .{ .detail = "Press R or Space to record." }));
        const speed = switch (speeds[self.speed]) {
            100 => "",
            150 => "1.5x ",
            else => "2x ",
        };
        const times = ui.print("{s}{s} / {s}", .{ speed, clockText(ui, self.position_ms), clockText(ui, self.duration_ms) });
        // How much of the recording has its text.
        const part: ?u64 = switch (self.transcription) {
            .running => self.transcriber.percent(),
            .unfinished => @min(99, @as(u64, self.transcript.unfinished_ms orelse 0) * 100 / @max(1, self.duration_ms)),
            else => null,
        };
        const status: ?[]const u8 = if (part) |percent| ui.print("Text {d}%", .{percent}) else if (self.transcription == .unsaved) "Not Saved" else null;
        ui.add(.{
            heading(ui, titleText(ui, current), status, times, .text),
            ui.paint(self, drawOutline).height(outline_height).fillWidth().background(.tile),
            if (self.hasLines()) self.lines(ui) else self.transcriptState(ui),
        });
    }

    fn recordingScreen(self: *const Recorder, ui: *kit.Ui) void {
        ui.add(.{
            heading(ui, "New Recording", null, clockText(ui, self.recorded_ms), .highlight),
            ui.paint(self, drawTake).height(live_height).fillWidth().background(.tile),
            ui.column().paddingX(.medium).gap(.small).children(.{
                ui.text(if (self.paused) "Paused" else "Recording Audio").color(.highlight),
                ui.text(if (self.paused) "The microphone is off." else if (self.transcriber.speech.missing()) |outcome| switch (outcome) {
                    .missing_program => "Audio Only: No Speech-to-Text Program",
                    else => "Audio Only: No Speech Model",
                } else "Transcribe After Saving"),
            }),
        });
    }

    /// The form for a new name, with why it can't be used below it.
    fn renameScreen(self: *const Recorder, ui: *kit.Ui) void {
        ui.add(.{
            ui.column().paddingX(.small).paddingY(.medium).gap(.medium).children(.{
                ui.text("Rename Recording").color(.name),
                ui.pair("Now", titleText(ui, self.targetName()), .{}),
            }),
            ui.input(&self.name_field, "Name"),
            if (self.name_problem) |problem| ui.text(problem).color(.highlight).paddingX(.small).paddingY(.small) else null,
        });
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
        // A question gives its own.
        if (self.asked != null or self.screen == .audio) return;
        const play = if (self.playing) "Pause" else "Play";
        ui.hints(switch (self.screen) {
            .recording => &.{ .{ .key = "R/Spc", .action = "Save" }, .{ .key = "Ent", .action = if (self.paused) "Go On" else "Pause" }, .{ .key = "Esc", .action = "Cancel" } },
            .audio => unreachable,
            .rename => &.{ .{ .key = "Ent", .action = "Rename" }, .{ .key = "Esc", .action = "Back" } },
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
        if (self.screen == .rename) return ui.help(&.{.{ .key = "Ctrl+Spc", .action = "Input Language" }});
        const change: []const kit.widgets.Hint = &.{ .{ .key = "N", .action = "Rename" }, .{ .key = "D", .action = "Delete" } };
        if (self.screen == .list and self.list.count > 0) ui.help(change);
        if (self.screen != .recording) ui.help(&.{.{ .key = "A", .action = "Audio" }});
        if (self.screen != .notes or self.name() == null) return;
        if (self.transcription != .running and !self.hasOtherText()) ui.help(&.{.{ .key = "T", .action = switch (self.transcription) {
            .unfinished => "Go On Transcribing",
            .done => "Transcribe Again",
            .unsaved => "Save the Text",
            else => "Transcribe",
        } }});
        ui.help(if (self.hasLines())
            &.{ .{ .key = "Z/C", .action = "Seek" }, .{ .key = "Ctrl+C", .action = "Copy the Text" } }
        else
            &.{.{ .key = "Spc", .action = "Record" }});
        ui.help(&.{.{ .key = "S", .action = "Speed" }});
        ui.help(change);
    }

    pub fn view(self: *const Recorder, ui: *kit.Ui) void {
        // The page brings its title and its hints.
        if (self.screen == .audio) return ui.submit(self.audio.view(ui.builder(), "Recorder / Audio", self.message));
        var title_buffer: [32]u8 = undefined;
        ui.title(switch (self.screen) {
            .notes => "Recorder",
            .recording => "Recorder / Rec",
            .list => "Recorder / List",
            .audio => unreachable,
            .rename => ui.keepBytes(self.name_field.title("Recorder / Name", &title_buffer)),
        });
        self.hints(ui);
        switch (self.screen) {
            .notes => self.notesScreen(ui),
            .recording => self.recordingScreen(ui),
            .list => self.listScreen(ui),
            .rename => self.renameScreen(ui),
            .audio => unreachable,
        }
        self.help(ui);
        if (self.asked != null) ui.confirmation(&self.question);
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
    test_recorder.transcriber.speech.configure(.{ .program = "qubix-no-whisper", .model = "/no/such/model.bin" });
    return &test_recorder;
}

test "A chooses the output and the microphone for Recorder alone, but not during a take" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    var path_buffer: [128]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    defer recorder.close();
    recorder.choices.path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    try expectHelp(recorder, "A");
    tap(recorder, 'b');
    try expectHelp(recorder, "A");
    for ([_]kit.BuiltInTheme{ .default, .orange }, [_]u8{ 1, 2 }) |built_in, down| {
        const theme = built_in.load();
        tap(recorder, 'a');
        try std.testing.expectEqual(Screen.audio, recorder.screen);
        for (0..down) |_| tap(recorder, 'x');
        _ = press(recorder, .{ .named = .enter });
        ticks(recorder, 3, 100);
        recorder.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        // R and Space belong to the page, and record nothing.
        tap(recorder, 'r');
        tap(recorder, 'c');
        recorder.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        try std.testing.expect(recorder.take == null and recorder.audio.side == .input);
        try std.testing.expectEqual(.none, press(recorder, .{ .named = .esc }));
        try std.testing.expectEqual(Screen.list, recorder.screen);
    }
    try std.testing.expect(recorder.choices.picked(.output).app == .device and recorder.choices.picked(.input).app == .system);
    // What is played from now on goes there.
    _ = press(recorder, .{ .named = .esc });
    tap(recorder, 'r');
    ticks(recorder, 5, 100);
    tap(recorder, 'a');
    try std.testing.expectEqual(Screen.recording, recorder.screen);
    tap(recorder, 'r');
    recorder.stopPlaying();
    recorder.playFrom(0);
    try std.testing.expectEqualStrings("alsa_output.platform-3f902000.hdmi.hdmi-stereo", recorder.player.output.picked.target(.output).?);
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
    try recordings.saveSample(recorder.folder(), recorder.name().?);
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
    try std.testing.expectEqual(.discard, recorder.asked.?);
    ticks(recorder, 10, 100);
    try std.testing.expectEqual(2000, recorder.recorded_ms);
    // Keep has the focus first: Enter goes on recording.
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(null, recorder.asked);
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
    try std.testing.expectEqual(.discard, recorder.asked.?);
    try std.testing.expectEqual(.cancel, recorder.question.selected);
    for (0..3) |_| _ = recorder.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true });
    release(recorder, .{ .named = .esc });
    // R and Space save nothing while it asks, and B opens no list.
    tap(recorder, 'r');
    tap(recorder, 'b');
    _ = press(recorder, .{ .named = .space });
    try std.testing.expectEqual(.discard, recorder.asked.?);
    try std.testing.expect(recorder.take != null);
    try std.testing.expectEqual(0, recorder.saved);
    try std.testing.expectEqual(0, recorder.discarded);
    // Keep goes on recording, and R then saves.
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(null, recorder.asked);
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
        .data = "#!/bin/sh\ncat > /dev/null\nprintf '[00:00:00.000 --> 00:00:03.000]  Pack the camera. Bring the spare\\n[00:00:03.000 --> 00:00:06.000]  battery.\\n'\n",
        .flags = .{ .permissions = .executable_file },
    });
    var program: [256]u8 = undefined;
    recorder.transcriber.speech.configure(.{ .program = try std.fmt.bufPrint(&program, ".zig-cache/tmp/{s}/whisper", .{directory.sub_path}), .model = "build.zig", .memory = "/no/such/file" });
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

/// Puts recordings with a transcript into the folder, and opens it again.
fn addRecordings(recorder: *Recorder, names: []const []const u8) !void {
    for (names) |each| {
        var take = try recordings.Take.begin(std.testing.io, recorder.folder(), each);
        const second: [recordings.rate]i16 = @splat(500);
        for (0..9) |_| try take.append(&second);
        var saved: [recordings.max_name]u8 = undefined;
        _ = try take.save(&saved);
        try recordings.saveSample(recorder.folder(), each);
    }
    recorder.reopen();
}

fn typeText(recorder: *Recorder, text: []const u8) void {
    for (text) |character| tap(recorder, character);
}

test "a paused take has the microphone off, and goes on in the same recording" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    tap(recorder, 'r');
    ticks(recorder, 10, 100);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(recorder.paused and recorder.input == null);
    // Nothing needs the processor meanwhile.
    recorder.message = null;
    try std.testing.expectEqual(null, recorder.tickInterval());
    ticks(recorder, 50, 100);
    try std.testing.expectEqual(1000, recorder.recorded_ms);
    // A microphone that is gone leaves it paused.
    recorder.input_spec = "/no/such/sound.wav";
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(recorder.paused and recorder.message != null and recorder.take != null);
    recorder.input_spec = "tone:220:bursts";
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(!recorder.paused);
    ticks(recorder, 5, 100);
    // Saved from a pause too, and the next take isn't paused.
    _ = press(recorder, .{ .named = .enter });
    tap(recorder, 'r');
    try std.testing.expectEqual(1500, recorder.duration_ms);
    tap(recorder, 'r');
    try std.testing.expect(!recorder.paused and recorder.input != null);
    // The question comes over a pause as well.
    _ = press(recorder, .{ .named = .enter });
    _ = press(recorder, .{ .named = .esc });
    ticks(recorder, 3, 100);
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expectEqual(null, recorder.take);
    try std.testing.expectEqual(1, try expectWholeRecordings(recorder));
}

test "N renames a recording with its transcript, from the notes and from the list" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try addRecordings(recorder, &.{ "2026-12-20-140700", "b" });
    recorder.open("2026-12-20-140700");
    tap(recorder, 'n');
    try std.testing.expectEqual(Screen.rename, recorder.screen);
    // Nobody keeps a name made of the time, so the field starts empty.
    try std.testing.expectEqualStrings("", recorder.name_field.text());
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqualStrings("Type a name.", recorder.name_problem.?);
    typeText(recorder, "b");
    try std.testing.expectEqual(null, recorder.name_problem);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqualStrings("That name is taken.", recorder.name_problem.?);
    // R and Space are letters here, not a new take.
    typeText(recorder, "ird r");
    try std.testing.expectEqual(null, recorder.take);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(Screen.notes, recorder.screen);
    try std.testing.expectEqualStrings("bird r", recorder.name().?);
    try std.testing.expect(recorder.hasLines());
    // Esc changes nothing, and the list keeps its place.
    tap(recorder, 'b');
    const place = recorder.list.find("b").?;
    recorder.showList(place);
    tap(recorder, 'n');
    try std.testing.expectEqualStrings("b", recorder.name_field.text());
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expectEqual(Screen.list, recorder.screen);
    tap(recorder, 'n');
    typeText(recorder, "2");
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(Screen.list, recorder.screen);
    try std.testing.expectEqualStrings("b2", recorder.list.entries[recorder.browse.selected].name());
    try std.testing.expect(recorder.list.entries[recorder.browse.selected].has_transcript);
    try std.testing.expectEqualStrings("bird r", recorder.name().?);
    try std.testing.expectEqual(2, try expectWholeRecordings(recorder));
}

test "D asks before it deletes, and opens the next recording" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try addRecordings(recorder, &.{ "a", "b", "c" });
    recorder.open("b");
    const next = if (recorder.list.find("b").? == 2) recorder.list.entries[1].name() else recorder.list.entries[recorder.list.find("b").? + 1].name();
    var copy: [1]u8 = next[0..1].*;
    tap(recorder, 'd');
    // Keep has the focus.
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(3, try expectWholeRecordings(recorder));
    tap(recorder, 'd');
    _ = press(recorder, .{ .character = 'c' });
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(2, try expectWholeRecordings(recorder));
    try std.testing.expectEqualStrings(&copy, recorder.name().?);
    try std.testing.expectEqual(.none, recordings.textFileIn(std.testing.io, recorder.folder(), "b"));
    // From the list, down to none.
    tap(recorder, 'b');
    for (0..2) |_| {
        try std.testing.expectEqual(Screen.list, recorder.screen);
        tap(recorder, 'd');
        _ = press(recorder, .{ .character = 'c' });
        _ = press(recorder, .{ .named = .enter });
    }
    try std.testing.expectEqual(0, try expectWholeRecordings(recorder));
    try std.testing.expectEqual(null, recorder.name());
    try std.testing.expectEqual(Screen.list, recorder.screen);
    // Nothing is left to delete or to rename.
    tap(recorder, 'd');
    tap(recorder, 'n');
    try std.testing.expect(recorder.asked == null and recorder.screen == .list);
}

test "back in front the list follows the folder, and stays on its recording" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try addRecordings(recorder, &.{ "a", "b", "c" });
    recorder.openList();
    recorder.showList(recorder.list.find("b").?);
    var folder = try Dir.cwd().openDir(io, recorder.folder(), .{});
    defer folder.close(io);
    for ([_][]const u8{ "c.wav", "a.wav" }) |gone| {
        try folder.deleteFile(io, gone);
        recorder.focused(false);
        recorder.focused(true);
        try std.testing.expectEqualStrings("b", recorder.list.entries[recorder.browse.selected].name());
    }
    try std.testing.expectEqual(1, recorder.list.count);
    // The last one goes while its question waits.
    tap(recorder, 'd');
    try folder.deleteFile(io, "b.wav");
    recorder.focused(true);
    _ = press(recorder, .{ .named = .esc });
    tap(recorder, 'n');
    try std.testing.expect(recorder.asked == null and recorder.screen == .list and recorder.list.count == 0);
    // Another app brings one.
    try addRecordings(recorder, &.{"d"});
    recorder.focused(true);
    try std.testing.expectEqualStrings("d", recorder.list.entries[recorder.browse.selected].name());
}

test "only the recording and the text that were asked about are deleted or renamed" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    const other_text = "[00:00:00.000 --> 00:00:02.000]  Another take.\n";
    const Change = enum { both, text, no_text, gone };
    for ([_]u8{ 'd', 'n' }) |key| for ([_]Screen{ .notes, .list }) |from| for (std.enums.values(Change)) |change| {
        try addRecordings(recorder, &.{ "a", "b" });
        var folder = try Dir.cwd().openDir(io, recorder.folder(), .{});
        defer folder.close(io);
        recorder.open("b");
        if (from == .list) recorder.openList();
        tap(recorder, key);
        // Another program gives the name to another take, or writes a text, before the answer.
        switch (change) {
            .both => {
                try folder.rename("a.wav", folder, "b.wav", io);
                try folder.writeFile(io, .{ .sub_path = "b.txt", .data = other_text });
            },
            .text => try folder.writeFile(io, .{ .sub_path = "b.txt", .data = other_text }),
            .no_text => try folder.deleteFile(io, "b.txt"),
            .gone => for ([_][]const u8{ "b.wav", "b.txt" }) |file_name| try folder.deleteFile(io, file_name),
        }
        if (key == 'd') _ = press(recorder, .{ .character = 'c' }) else typeText(recorder, "2");
        _ = press(recorder, .{ .named = .enter });
        try std.testing.expectEqualStrings(if (key == 'd') "It has changed. Nothing is deleted." else "It has changed. It keeps its name.", recorder.message.?);
        try std.testing.expectEqual(from, recorder.screen);
        if (folder.statFile(io, "b2.wav", .{})) |_| return error.Renamed else |_| {}
        if (change == .gone) {
            try std.testing.expectEqualStrings("a", recorder.name().?);
        } else {
            _ = try folder.statFile(io, "b.wav", .{});
            // The screen has what is there now.
            try std.testing.expectEqualStrings("b", recorder.name().?);
            var read: [128]u8 = undefined;
            if (change != .no_text) {
                try std.testing.expectEqualStrings(other_text, try folder.readFile(io, "b.txt", &read));
                try std.testing.expectEqualStrings("Another take.", recorder.transcript.sentenceText(0));
            } else try std.testing.expect(!recorder.hasLines());
        }
        // Asked again, it is about that one.
        if (change != .gone) {
            tap(recorder, key);
            if (key == 'd') _ = press(recorder, .{ .character = 'c' }) else typeText(recorder, "2");
            _ = press(recorder, .{ .named = .enter });
            if (folder.statFile(io, "b.wav", .{})) |_| return error.Kept else |_| {}
        }
        for ([_][]const u8{ "a.wav", "a.txt", "b2.wav", "b2.txt" }) |file_name| folder.deleteFile(io, file_name) catch {};
    };
    // What changed before the question shows first.
    try addRecordings(recorder, &.{ "a", "b" });
    recorder.open("b");
    try directory.dir.writeFile(io, .{ .sub_path = "recordings/b.txt", .data = other_text });
    tap(recorder, 'd');
    try std.testing.expectEqual(null, recorder.asked);
    try std.testing.expectEqualStrings("The text has changed.", recorder.message.?);
    try std.testing.expectEqualStrings("Another take.", recorder.transcript.sentenceText(0));
    try directory.dir.rename("recordings/a.wav", directory.dir, "recordings/b.wav", io);
    tap(recorder, 'n');
    try std.testing.expectEqual(Screen.notes, recorder.screen);
    try std.testing.expectEqualStrings("The recording has changed.", recorder.message.?);
    tap(recorder, 'n');
    try std.testing.expectEqual(Screen.rename, recorder.screen);
}

test "long notes follow their recording, and a text file that is too large stays and is told" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    const Static = struct {
        var text: recordings.TextRoom = undefined;
    };
    @memset(&Static.text, 'n');
    const line = "\n[00:00:00.000 --> 00:00:02.000]  Late.\n";
    try addRecordings(recorder, &.{"a"});
    var folder = try Dir.cwd().openDir(io, recorder.folder(), .{});
    defer folder.close(io);
    // The first sentence comes after 6,600 bytes.
    @memcpy(Static.text[6600..][0..line.len], line);
    try folder.writeFile(io, .{ .sub_path = "a.txt", .data = Static.text[0 .. 6600 + line.len] });
    recorder.open("a");
    try std.testing.expectEqual(Transcription.done, recorder.transcription);
    try std.testing.expectEqualStrings("Late.", recorder.shownText().sentenceText(0));
    tap(recorder, 'n');
    typeText(recorder, "2");
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqualStrings("a2", recorder.name().?);
    try std.testing.expectEqual(6600 + line.len, (try folder.statFile(io, "a2.txt", .{})).size);
    // It gets too large while it is open. That is a change, but only once.
    try folder.writeFile(io, .{ .sub_path = "a2.txt", .data = &Static.text });
    tap(recorder, 'n');
    try expectMessage(recorder, "The text has changed.");
    try std.testing.expectEqual(Transcription.large_text, recorder.transcription);
    // T has nothing to go on with.
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.large_text, recorder.transcription);
    tap(recorder, 'n');
    try std.testing.expectEqual(Screen.rename, recorder.screen);
    typeText(recorder, "3");
    _ = press(recorder, .{ .named = .enter });
    try expectMessage(recorder, "The large text file keeps its name.");
    try std.testing.expectEqualStrings("a23", recorder.name().?);
    try std.testing.expectEqual(Transcription.none, recorder.transcription);
    try std.testing.expectEqual(Static.text.len, (try folder.statFile(io, "a2.txt", .{})).size);
    // The same for D.
    try folder.rename("a2.txt", folder, "a23.txt", io);
    recorder.open("a23");
    tap(recorder, 'd');
    try std.testing.expectEqualStrings("Delete A23? The text file with its name stays.", recorder.question.message);
    _ = press(recorder, .{ .character = 'c' });
    _ = press(recorder, .{ .named = .enter });
    try expectMessage(recorder, "Deleted. The large text file stays.");
    try std.testing.expectEqual(1, recorder.deleted);
    try std.testing.expectError(error.FileNotFound, folder.statFile(io, "a23.wav", .{}));
    try std.testing.expectEqual(Static.text.len, (try folder.statFile(io, "a23.txt", .{})).size);
}

test "a pipe in the folder doesn't hold up the start, and the newest recording opens" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try addRecordings(recorder, &.{"a"});
    var paths: [2][300]u8 = undefined;
    try directory.dir.deleteFile(io, "recordings/a.txt");
    var pipes: kit.paths.TestPipes = try .make(io, &.{
        try std.fmt.bufPrint(&paths[0], "{s}/feed.wav", .{recorder.folder()}),
        try std.fmt.bufPrint(&paths[1], "{s}/a.txt", .{recorder.folder()}),
    });
    recorder.reopen();
    // Something else can get the name of a recording that is open.
    recorder.player.play(recorder.folder(), "feed", 0);
    try pipes.expectNoWait();
    try std.testing.expectEqualStrings("a", recorder.name().?);
    try std.testing.expectEqual(Transcription.other_text, recorder.transcription);
}

test "S plays faster, and Ctrl+C copies the text without its times" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try addRecordings(recorder, &.{"a"});
    _ = press(recorder, .{ .named = .enter });
    ticks(recorder, 10, 100);
    try std.testing.expectEqual(1000, recorder.position_ms);
    tap(recorder, 's');
    try std.testing.expect(recorder.playing);
    try std.testing.expectEqual(150, recorder.player.manner.percent);
    // A quiet recording is louder, and the file isn't changed.
    try std.testing.expect(recorder.player.manner.gain > 7);
    ticks(recorder, 10, 100);
    try std.testing.expectEqual(2500, recorder.position_ms);
    tap(recorder, 's');
    ticks(recorder, 10, 100);
    try std.testing.expectEqual(4500, recorder.position_ms);
    tap(recorder, 's');
    try std.testing.expectEqual(100, recorder.player.manner.percent);
    // C alone goes forward, and Ctrl+C only copies.
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var home: [128]u8 = undefined;
    try environment.put("QUBIX_HOME", try std.fmt.bufPrint(&home, ".zig-cache/tmp/{s}", .{directory.sub_path}));
    recorder.environment = &environment;
    const before = recorder.position_ms;
    _ = recorder.handleKey(.{ .key = .{ .character = 'c' }, .down = true, .ctrl = true });
    try std.testing.expectEqual(before, recorder.position_ms);
    try std.testing.expectEqualStrings("The text is copied.", recorder.message.?);
    var copied: [512]u8 = undefined;
    const text = try kit.clipboard.read(io, &environment, &copied);
    try std.testing.expect(std.mem.indexOf(u8, text, "[") == null);
    try std.testing.expectEqual(2, std.mem.count(u8, std.mem.trimEnd(u8, text, "\n"), "\n"));
    // Another key with Ctrl does nothing.
    _ = recorder.handleKey(.{ .key = .{ .character = 'd' }, .down = true, .ctrl = true });
    try std.testing.expectEqual(null, recorder.asked);
}

test "a stopped transcription keeps its text, and T goes on or asks" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try directory.dir.writeFile(io, .{
        .sub_path = "whisper",
        .data = "#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  First words.'\n[ -e \"$0.go\" ] || exec sleep 20\n",
        .flags = .{ .permissions = .executable_file },
    });
    var program: [256]u8 = undefined;
    recorder.transcriber.speech.configure(.{ .program = try std.fmt.bufPrint(&program, ".zig-cache/tmp/{s}/whisper", .{directory.sub_path}), .model = "build.zig", .memory = "/no/such/file" });
    tap(recorder, 'r');
    ticks(recorder, 60, 100);
    tap(recorder, 'r');
    // The first sentence can be read while the program still works.
    for (0..1000) |_| {
        recorder.tick(10);
        if (recorder.hasLines()) break;
        io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
    try std.testing.expect(recorder.transcription == .running and recorder.hasLines());
    try std.testing.expectEqualStrings("First words.", recorder.shownText().sentenceText(0));
    try std.testing.expectEqual(33, recorder.transcriber.percent());
    // T does nothing while it runs, and Esc stops it but doesn't leave.
    tap(recorder, 't');
    try std.testing.expectEqual(kit.Action.none, press(recorder, .{ .named = .esc }));
    try std.testing.expectEqual(Transcription.unfinished, recorder.transcription);
    try std.testing.expectEqual(2000, recorder.transcript.unfinished_ms.?);
    try expectHelp(recorder, "T");
    // It goes on from two seconds.
    try directory.dir.writeFile(io, .{ .sub_path = "whisper.go", .data = "" });
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    for (0..1000) |_| {
        recorder.tick(10);
        if (recorder.transcription != .running) break;
        io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
    try std.testing.expectEqual(Transcription.done, recorder.transcription);
    try std.testing.expectEqual(2, recorder.transcript.count);
    try std.testing.expectEqual(2000, recorder.transcript.sentences[1].start_ms);
    // A whole text is only replaced after a question.
    tap(recorder, 't');
    try std.testing.expectEqual(.transcribe_again, recorder.asked.?);
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(Transcription.done, recorder.transcription);
    // A recording deleted while it is written down leaves nothing behind.
    tap(recorder, 't');
    _ = press(recorder, .{ .character = 'c' });
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    tap(recorder, 'd');
    _ = press(recorder, .{ .character = 'c' });
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expect(!recorder.transcriber.speech.isRunning());
    try std.testing.expectEqual(0, try expectWholeRecordings(recorder));
}

test "short memory is told, a second T tries anyway, and a text of the user stays" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const recorder = try startEmpty(&directory, &buffer);
    try addRecordings(recorder, &.{"a"});
    var paths: [2][128]u8 = undefined;
    const folder = recorder.folder();
    const text_path = try std.fmt.bufPrint(&paths[0], "{s}/a.txt", .{folder});
    try Dir.cwd().deleteFile(io, text_path);
    try directory.dir.writeFile(io, .{ .sub_path = "meminfo", .data = "MemAvailable:   100000 kB\n" });
    recorder.reopen();
    recorder.transcriber.speech.configure(.{ .program = "sh", .model = "build.zig", .memory = try std.fmt.bufPrint(&paths[1], ".zig-cache/tmp/{s}/meminfo", .{directory.sub_path}) });
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.low_memory, recorder.transcription);
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    _ = press(recorder, .{ .named = .esc });
    try std.testing.expectEqual(Transcription.cancelled, recorder.transcription);
    // The user's own notes with the same name.
    try Dir.cwd().writeFile(io, .{ .sub_path = text_path, .data = "Milk, bread.\n" });
    recorder.open("a");
    try std.testing.expectEqual(Transcription.other_text, recorder.transcription);
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.other_text, recorder.transcription);
    var read: [32]u8 = undefined;
    try std.testing.expectEqualStrings("Milk, bread.\n", try Dir.cwd().readFile(io, text_path, &read));
}

/// A recorder with a stand-in for the speech program, which writes one sentence.
fn startSpeaking(directory: *const std.testing.TmpDir, buffer: []u8, program: []u8, script: []const u8) !*Recorder {
    const recorder = try startEmpty(directory, buffer);
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = "whisper", .data = script, .flags = .{ .permissions = .executable_file } });
    recorder.transcriber.speech.configure(.{ .program = try std.fmt.bufPrint(program, ".zig-cache/tmp/{s}/whisper", .{directory.sub_path}), .model = "build.zig", .memory = "/no/such/file" });
    return recorder;
}

fn waitForText(recorder: *Recorder) !void {
    for (0..2000) |_| {
        recorder.tick(10);
        if (recorder.transcriber.name() == null) return;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    return error.NeverEnded;
}

const says_whole = "#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  Whole.'\nsleep 0.2\n";

/// Checks the message, and that it fits in the line over the screen.
fn expectMessage(recorder: *const Recorder, wanted: []const u8) !void {
    try std.testing.expectEqualStrings(wanted, recorder.message orelse return error.NoMessage);
    try std.testing.expect(kit.cells(wanted) <= 37);
}

test "the text that Recorder writes meanwhile is no change, and a delete that fails doesn't stop it" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    var program: [256]u8 = undefined;
    const recorder = try startSpeaking(&directory, &buffer, &program, says_whole);
    for ([_]u8{ 'n', 'd' }) |key| {
        tap(recorder, 'r');
        ticks(recorder, 30, 100);
        tap(recorder, 'r');
        try std.testing.expectEqual(Transcription.running, recorder.transcription);
        tap(recorder, key);
        try waitForText(recorder);
        try std.testing.expectEqual(Transcription.done, recorder.transcription);
        if (key == 'd') _ = press(recorder, .{ .character = 'c' }) else typeText(recorder, "talk");
        _ = press(recorder, .{ .named = .enter });
        try std.testing.expectEqual(1, try expectWholeRecordings(recorder));
        if (recorder.list.count == 1) try std.testing.expectEqualStrings("talk", recorder.list.entries[0].name());
        try std.testing.expectEqual(.transcript, recordings.textFileIn(io, recorder.folder(), "talk"));
    }
    // Written down again, while another app writes a text that nobody has seen.
    tap(recorder, 'r');
    ticks(recorder, 30, 100);
    tap(recorder, 'r');
    var file_name: [recordings.max_name + 32]u8 = undefined;
    const text_name = try std.fmt.bufPrint(&file_name, "recordings/{s}.txt", .{recorder.name().?});
    try directory.dir.writeFile(io, .{ .sub_path = text_name, .data = transcripts.sample });
    tap(recorder, 'd');
    try std.testing.expectEqual(null, recorder.asked);
    try std.testing.expectEqualStrings("Another text is there.", recorder.message.?);
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    try directory.dir.deleteFile(io, text_name);
    // And while the recording becomes another one.
    tap(recorder, 'd');
    try directory.dir.copyFile("recordings/talk.wav", directory.dir, try std.fmt.bufPrint(&file_name, "recordings/{s}.wav", .{recorder.name().?}), io, .{});
    _ = press(recorder, .{ .character = 'c' });
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqualStrings("It has changed. Nothing is deleted.", recorder.message.?);
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    try waitForText(recorder);
    try std.testing.expectEqual(2, try expectWholeRecordings(recorder));
    // The new one doesn't get the text, and shows its own length.
    try std.testing.expectEqual(Transcription.replaced, recorder.transcription);
    try std.testing.expect(std.mem.endsWith(u8, recorder.beside[0..recorder.beside_len], "-2"));
    try std.testing.expectEqual(.none, recordings.textFileIn(io, recorder.folder(), recorder.name().?));
    try std.testing.expectEqual(.transcript, recordings.textFileIn(io, recorder.folder(), recorder.beside[0..recorder.beside_len]));
    try std.testing.expectEqual(null, recorder.version);
    // T writes down the new one, and D while the work is on the one before ends that first.
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    try directory.dir.copyFile("recordings/talk.wav", directory.dir, "recordings/new", io, .{});
    try directory.dir.rename("recordings/new", directory.dir, try std.fmt.bufPrint(&file_name, "recordings/{s}.wav", .{recorder.name().?}), io);
    tap(recorder, 'd');
    try std.testing.expectEqual(null, recorder.asked);
    try expectMessage(recorder, "The recording has changed.");
    try std.testing.expectEqual(null, recorder.transcriber.name());
    tap(recorder, 'd');
    try std.testing.expectEqual(.delete, recorder.asked.?);
    // Another recording is open when the work ends.
    _ = press(recorder, .{ .named = .enter });
    tap(recorder, 't');
    try directory.dir.copyFile("recordings/talk.wav", directory.dir, "recordings/new", io, .{});
    try directory.dir.rename("recordings/new", directory.dir, try std.fmt.bufPrint(&file_name, "recordings/{s}.wav", .{recorder.name().?}), io);
    recorder.open("talk");
    try waitForText(recorder);
    try expectMessage(recorder, "Take replaced. Its text is kept.");
}

test "notes of the user beside a recording stay, before T and after it" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    var program: [256]u8 = undefined;
    const recorder = try startSpeaking(&directory, &buffer, &program, says_whole);
    try addRecordings(recorder, &.{"a"});
    try directory.dir.deleteFile(io, "recordings/a.txt");
    recorder.open("a");
    try std.testing.expectEqual(Transcription.none, recorder.transcription);
    // Another app writes them while the recording is open.
    try directory.dir.writeFile(io, .{ .sub_path = "recordings/a.txt", .data = "Personal notes.\n" });
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.other_text, recorder.transcription);
    try std.testing.expect(!recorder.transcriber.speech.isRunning());
    // Or while the program works.
    try directory.dir.deleteFile(io, "recordings/a.txt");
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    try directory.dir.writeFile(io, .{ .sub_path = "recordings/a.txt", .data = "Personal notes.\n" });
    try waitForText(recorder);
    try std.testing.expectEqual(Transcription.kept_both, recorder.transcription);
    try std.testing.expectEqualStrings("a-2", recorder.beside[0..recorder.beside_len]);
    var read: [128]u8 = undefined;
    try std.testing.expectEqualStrings("Personal notes.\n", try directory.dir.readFile(io, "recordings/a.txt", &read));
    try std.testing.expectEqualStrings("[00:00:00.000 --> 00:00:02.000]  Whole.\n", try directory.dir.readFile(io, "recordings/a-2.txt", &read));
    // The list doesn't call them a transcript.
    try std.testing.expect(!recorder.list.entries[0].has_transcript);
    tap(recorder, 't');
    try std.testing.expectEqual(Transcription.other_text, recorder.transcription);
    // A text that changed since it was shown is shown first, and T then asks.
    try directory.dir.writeFile(io, .{ .sub_path = "recordings/a.txt", .data = transcripts.sample });
    recorder.open("a");
    try directory.dir.writeFile(io, .{ .sub_path = "recordings/a.txt", .data = "[00:00:00.000 --> 00:00:02.000]  Corrected.\n" });
    tap(recorder, 't');
    try std.testing.expectEqual(null, recorder.asked);
    try expectMessage(recorder, "The text has changed.");
    try std.testing.expectEqualStrings("Corrected.", recorder.shownText().sentenceText(0));
    tap(recorder, 't');
    try std.testing.expectEqual(.transcribe_again, recorder.asked.?);
}

test "a text that can't be saved says so on Esc, for another recording and at the end" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    var program: [256]u8 = undefined;
    const recorder = try startSpeaking(&directory, &buffer, &program, "#!/bin/sh\ncat > /dev/null\necho '[00:00:00.000 --> 00:00:02.000]  First words.'\nexec sleep 20\n");
    try addRecordings(recorder, &.{ "2026-12-20-140700", "b" });
    try directory.dir.deleteFile(io, "recordings/2026-12-20-140700.txt");
    try directory.dir.deleteFile(io, "recordings/b.txt");
    recorder.open("2026-12-20-140700");
    tap(recorder, 't');
    for (0..2000) |_| {
        if (recorder.hasLines()) break;
        recorder.tick(10);
        io.sleep(.fromMilliseconds(2), .awake) catch {};
    } else return error.NoText;
    try directory.dir.rename("recordings", directory.dir, "away", io);
    try std.testing.expectEqual(kit.Action.none, press(recorder, .{ .named = .esc }));
    try std.testing.expectEqual(Transcription.unsaved, recorder.transcription);
    try expectMessage(recorder, "The text isn't saved. T tries again.");
    // It still shows, and T tries again.
    try std.testing.expectEqualStrings("First words.", recorder.shownText().sentenceText(0));
    recorder.message = null;
    tap(recorder, 't');
    try expectMessage(recorder, "The text isn't saved. T tries again.");
    // Another recording can't take its place.
    recorder.open("b");
    tap(recorder, 't');
    try expectMessage(recorder, "Not saved: the text of Dec 20, 14:07.");
    try std.testing.expect(!recorder.transcriber.speech.isRunning());
    // Leaving takes a second Esc, and another key takes the first one back.
    try std.testing.expectEqual(kit.Action.none, press(recorder, .{ .named = .esc }));
    try expectMessage(recorder, "The text isn't saved. Esc leaves.");
    tap(recorder, 's');
    try std.testing.expectEqual(kit.Action.none, press(recorder, .{ .named = .esc }));
    // The folder is back.
    try directory.dir.rename("away", directory.dir, "recordings", io);
    recorder.open("2026-12-20-140700");
    try std.testing.expectEqual(Transcription.unsaved, recorder.transcription);
    tap(recorder, 't');
    try expectMessage(recorder, "The text is saved.");
    try std.testing.expectEqual(Transcription.unfinished, recorder.transcription);
    try std.testing.expectEqual(2000, recorder.transcript.unfinished_ms.?);
    try std.testing.expectEqual(kit.Action.quit, press(recorder, .{ .named = .esc }));
}

test "a text that is cut short never replaces a whole one, and says so" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    var program: [256]u8 = undefined;
    const recorder = try startSpeaking(&directory, &buffer, &program, "#!/bin/sh\ncat > /dev/null\nprintf '[00:00:00.000 --> 00:00:02.000]  One.\\n[00:00'\n");
    try addRecordings(recorder, &.{"a"});
    tap(recorder, 't');
    _ = press(recorder, .{ .character = 'c' });
    _ = press(recorder, .{ .named = .enter });
    try std.testing.expectEqual(Transcription.running, recorder.transcription);
    try waitForText(recorder);
    try std.testing.expectEqual(Transcription.done, recorder.transcription);
    try expectMessage(recorder, "Cut short: the old text stays.");
    try std.testing.expectEqual(3, recorder.transcript.count);
    // Without an old one, what came is kept and T goes on from there.
    try directory.dir.deleteFile(io, "recordings/a.txt");
    recorder.open("a");
    tap(recorder, 't');
    try waitForText(recorder);
    try std.testing.expectEqual(Transcription.unfinished, recorder.transcription);
    try expectMessage(recorder, "The text is cut short. T goes on.");
}

test "all of a long sentence shows, and its neighbours where there is room" {
    var parts: [max_wrapped][]const u8 = undefined;
    const wrapped = wrapText("Bring the spare battery and theverylongwordthatfitsnowhere now", 16, &parts);
    for ([_][]const u8{ "Bring the spare", "battery and", "theverylongwordt", "hatfitsnowhere", "now" }, wrapped) |wanted, part| try std.testing.expectEqualStrings(wanted, part);
    try std.testing.expectEqualStrings("你好", wrapText("你好世界", 5, &parts)[0]);
    try std.testing.expectEqual([2]usize{ 0, 3 }, linesInView(0, 9, 2));
    try std.testing.expectEqual([2]usize{ 3, 6 }, linesInView(4, 9, 2));
    try std.testing.expectEqual([2]usize{ 6, 9 }, linesInView(8, 9, 2));
    try std.testing.expectEqual([2]usize{ 4, 6 }, linesInView(4, 9, 1));
    try std.testing.expectEqual([2]usize{ 7, 9 }, linesInView(8, 9, 1));
    try std.testing.expectEqual([2]usize{ 4, 5 }, linesInView(4, 9, 0));
    try std.testing.expectEqual([2]usize{ 0, 1 }, linesInView(0, 1, 2));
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
            tap(recorder, 'n');
            recorder.render(&test_canvas, context);
            _ = press(recorder, .{ .named = .esc });
            tap(recorder, 'd');
            recorder.render(&test_canvas, context);
            _ = press(recorder, .{ .named = .enter });
            tap(recorder, 'r');
            _ = press(recorder, .{ .named = .enter });
            recorder.render(&test_canvas, context);
            _ = press(recorder, .{ .named = .esc });
            _ = press(recorder, .{ .named = .esc });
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
        .{ .character = 's' }, .{ .character = 'n' }, .{ .character = 'd' },
    };
    var prng: std.Random.DefaultPrng = .init(0x7ec0);
    const random = prng.random();
    var quits: usize = 0;
    var files: usize = 0;
    // Takes saved and discarded, and recordings deleted, before the app was opened again.
    var saved_before: usize = 0;
    var deleted_before: usize = 0;
    var discarded_before: usize = 0;
    for (0..4000) |step| {
        const key = keys[random.uintLessThan(usize, keys.len)];
        const down = random.uintLessThan(u8, 4) != 0;
        if (recorder.handleKey(.{ .key = key, .down = down }) == .quit) {
            quits += 1;
            recorder.close();
            saved_before += recorder.saved;
            discarded_before += recorder.discarded;
            deleted_before += recorder.deleted;
            recorder.reopen();
        }
        if (random.boolean()) recorder.tick(random.uintLessThan(u32, 400));
        // A recording is never lost: only a take saved and a delete that was confirmed change their
        // number.
        files = try expectWholeRecordings(recorder);
        try std.testing.expectEqual(saved_before + recorder.saved - deleted_before - recorder.deleted, files);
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
            deleted_before += recorder.deleted;
            recorder.reopen();
        }
    }
    try std.testing.expect(quits > 0 and discarded_before + recorder.discarded > 0 and saved_before > 10 and deleted_before > 0);
}
