//! The GPS screen: the recording state above, the trail and its distance on the left, and one of
//! four pages of readings on the right. Enter starts and stops recording, Z/C turn the page.
//! A recording that stops, by Enter or Esc, is saved as a GPX file in ~/tracks. Esc while
//! recording stays on the screen, so its notification shows; the next Esc quits.
//!
//! A track that can't be saved stays: Enter tries again, and only D and a question discard it.
//! Meanwhile, and every few minutes while it records, a draft keeps it for the next start.

const std = @import("std");
const kit = @import("kit");
const nmea = @import("nmea.zig");
const Track = @import("track.zig").Track;
const gpx = @import("gpx.zig");

const Page = enum {
    motion,
    position,
    trip,
    receiver,

    fn title(self: Page) []const u8 {
        return switch (self) {
            .motion => "GPS / Motion",
            .position => "GPS / Position",
            .trip => "GPS / Trip",
            .receiver => "GPS / Receiver",
        };
    }
};

/// Why there is no receiver: what is missing, what to do, and last a detail for who wants to look further.
pub const Problem = struct {
    title: []const u8 = "There is no GPS.",
    advice: []const u8,
    detail: []const u8 = "",
};

/// The two receivers that fit, for a port without one.
const connect_one = "Turn the device off, then put on the LoRa Cap (Cap-LoRa-1262) with its antenna. A GPS unit in the Grove port works too, but not both at once.";

/// Where the sentences come from.
pub const Source = union(enum) {
    none,
    /// A file of sentences, played back a second at a time, as a receiver sends them.
    replay: struct { text: []const u8, at: usize = 0 },
    /// A device, such as the cap's serial port, read as sentences arrive.
    device: std.Io.File,
};

/// A receiver sends every second. After this long without a sentence it is gone, off or at
/// another speed, and what it last said no longer holds.
const silent_after_ms = 5000;
const silent_text = "No data. Is it on?";

/// The oldest that a position may be. A receiver gives one every second, and a loose cable costs
/// one or two of them, but after five the device can be somewhere else.
const old_after_ms = 5000;

/// A port without a receiver may give a few stray bytes. A receiver sends hundreds each second,
/// so more than this without a sentence is something that can't be read.
const stray_bytes = 64;

/// The most reads from a device in one tick. A tick's worth of sentences takes far fewer.
const max_reads = 64;

/// How long the line about a saved track shows.
const notice_ms = 3000;

/// How often a recording is kept as a draft: seldom enough not to wear out the card, as a long
/// track has half a megabyte.
const draft_every_ms = 5 * 60 * 1000;

/// The trail's tile: about half the width, as the readings need the rest.
const trail_width = 152;

/// Draws a line two pixels wide, from one point to another.
fn drawLine(canvas: *kit.Canvas, from: [2]i32, to: [2]i32, color: kit.Color) void {
    const dx: i32 = @intCast(@abs(to[0] - from[0]));
    const dy: i32 = -@as(i32, @intCast(@abs(to[1] - from[1])));
    const step_x: i32 = if (from[0] < to[0]) 1 else -1;
    const step_y: i32 = if (from[1] < to[1]) 1 else -1;
    var x = from[0];
    var y = from[1];
    var err = dx + dy;
    while (true) {
        canvas.fill(.{ .x = x, .y = y, .w = 2, .h = 2 }, color);
        if (x == to[0] and y == to[1]) return;
        const twice = 2 * err;
        if (twice >= dy) {
            err += dy;
            x += step_x;
        }
        if (twice <= dx) {
            err += dx;
            y += step_y;
        }
    }
}

fn writeDistance(metres: f64, buffer: []u8) []const u8 {
    if (metres < 1000) return std.fmt.bufPrint(buffer, "{d:.0} m", .{metres}) catch unreachable;
    return std.fmt.bufPrint(buffer, "{d:.2} km", .{metres / 1000}) catch unreachable;
}

fn writeSpeed(kmh: ?f64, buffer: []u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.1} km/h", .{kmh orelse return "--"}) catch unreachable;
}

fn writeMetres(metres: ?f64, buffer: []u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.0} m", .{metres orelse return "--"}) catch unreachable;
}

/// PDOP, HDOP and VDOP: how well the satellites are spread, and lower is better.
fn writeSpread(value: ?f64, buffer: []u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.1}", .{value orelse return "--"}) catch unreachable;
}

fn writeAngle(value: f64, positive: u8, negative: u8, buffer: []u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.5}{c}", .{ @abs(value), if (value < 0) negative else positive }) catch unreachable;
}

/// A round length for the scale bar that is at most `most` metres.
fn scaleLength(most: f64) f64 {
    const lengths = [_]f64{ 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 5000, 10000 };
    var chosen = lengths[0];
    for (lengths) |length| if (length <= most) {
        chosen = length;
    };
    return chosen;
}

pub const Gps = struct {
    io: std.Io,
    source: Source = .none,
    /// Why there is no receiver, for the screen, when more is known than that.
    problem: ?Problem = null,
    /// Opens the receiver and sets the source or the problem. Enter calls it again when there is
    /// no receiver. Null where no receiver is looked for.
    connect: ?*const fn (gps: *Gps) void = null,
    /// Closes the port and puts back what `connect` has set. Null for one that only has to be closed.
    let_go: ?*const fn (io: std.Io, port: std.Io.File) void = null,
    /// The port that is read, for the message when nothing arrives on it.
    port: []const u8 = "",
    /// The system writes its own messages to the port.
    is_console: bool = false,
    /// A sentence has arrived from the device.
    was_heard: bool = false,
    /// Bytes from the device, whether they can be read or not.
    received: usize = 0,
    /// Sentences that could be read, and lines after the first of them that couldn't.
    sentences: u32 = 0,
    damaged: u32 = 0,
    reading: nmea.Reading = .{},
    track: Track = .{},
    recording: bool = false,
    elapsed_ms: u64 = 0,
    page: Page = .motion,
    /// Sentences from a device that have arrived only in part.
    pending: [1024]u8 = undefined,
    pending_len: usize = 0,
    /// Time since the device last sent a whole sentence.
    silent_ms: u32 = 0,
    /// Time since the last RMC, the last GGA, and the last position that had both. Other sentences
    /// go on when these stay away, so silence doesn't tell how old a position is.
    rmc_ms: u32 = 0,
    gga_ms: u32 = 0,
    position_ms: u32 = 0,
    /// The home folder, where tracks are saved.
    home: []const u8 = "",
    /// Where drafts are kept, or "" to keep none.
    drafts: []const u8 = "",
    /// The recording has ended, and its track isn't saved.
    unsaved: bool = false,
    draft: gpx.Draft = .{},
    /// The draft has the whole track.
    is_kept: bool = false,
    /// Time since the running recording was last kept as a draft.
    since_draft_ms: u64 = 0,
    /// The question before the unsaved track is discarded, if it is open.
    question: ?kit.Confirmation = null,
    /// The question came from Esc, so that discarding also leaves.
    leaves: bool = false,
    /// Keeps the last fix for other apps. Without a path it keeps nothing.
    fixes: kit.place.FixKeeper = .{},
    /// The time zone that names the tracks.
    zone: kit.time.Zone = .utc,
    /// The time in seconds since 1970, for the tests; else the real clock.
    fixed_now_s: ?i64 = null,
    /// When the recording started, which names its file.
    started_s: i64 = 0,
    notice: [64]u8 = undefined,
    notice_len: usize = 0,
    notice_left_ms: u32 = 0,

    /// Keeps where the device is for other apps, such as Satellites, which can't read the port
    /// while this app does. A played file isn't where the device is.
    fn keepFix(self: *Gps) void {
        const reading = self.reading;
        if (self.source != .device or !reading.has_fix) return;
        self.fixes.offer(self.io, .{ .at = self.now(), .place = .{
            .latitude = reading.latitude orelse return,
            .longitude = reading.longitude orelse return,
            .altitude_km = (reading.altitude orelse 0) / 1000,
        } });
    }

    /// One sentence. The point goes into the track once both RMC and GGA of its moment are there.
    fn take(self: *Gps, line: []const u8) void {
        if (std.mem.trim(u8, line, " \r").len == 0) return;
        const kind = nmea.apply(line, &self.reading);
        if (kind == .invalid) {
            // The first line was cut in two when the port was opened, and is no damage.
            if (self.was_heard) self.damaged +|= 1;
            return;
        }
        self.silent_ms = 0;
        self.was_heard = true;
        self.sentences +|= 1;
        switch (kind) {
            .rmc => self.rmc_ms = 0,
            .gga => self.gga_ms = 0,
            else => return,
        }
        const reading = self.reading;
        if (!reading.has_fix and self.recording) self.track.lose();
        if (!reading.isWhole()) return;
        // After a pause of the app itself, nothing has noticed yet that the last position is old.
        if (self.position_ms >= old_after_ms) self.track.lose();
        self.position_ms = 0;
        self.keepFix();
        if (!self.recording) return;
        const time = reading.time orelse .{ 0, 0, 0 };
        const seconds = @as(f64, @floatFromInt(time[0])) * 3600 + @as(f64, @floatFromInt(time[1])) * 60 + @as(f64, @floatFromInt(time[2]));
        const utc_s: ?i64 = if (reading.date != null and reading.time != null) gpx.utcSeconds(reading.date.?, reading.time.?) else null;
        self.track.add(reading.latitude.?, reading.longitude.?, reading.altitude, reading.speed_kmh, seconds, utc_s);
    }

    /// Plays the next second of a file: the lines up to the next RMC. At the end it starts over,
    /// after a gap.
    fn replaySecond(self: *Gps) void {
        const replay = &self.source.replay;
        var seen_rmc = false;
        while (true) {
            if (replay.at >= replay.text.len) {
                replay.at = 0;
                if (self.recording) self.track.lose();
                return;
            }
            const end = std.mem.indexOfScalarPos(u8, replay.text, replay.at, '\n') orelse replay.text.len;
            const line = replay.text[replay.at..end];
            const is_rmc = line.len > 6 and std.mem.eql(u8, line[3..6], "RMC");
            if (is_rmc and seen_rmc) return;
            seen_rmc = seen_rmc or is_rmc;
            self.take(line);
            replay.at = @min(end + 1, replay.text.len);
        }
    }

    /// Reads what a device has sent so far, without waiting for more. A serial port gives a line
    /// or a few bytes at a time, so one read isn't enough; the limit keeps the keys working when
    /// a device never stops sending.
    fn readDevice(self: *Gps, file: std.Io.File) void {
        const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(1), .clock = .awake } };
        for (0..max_reads) |_| {
            if (self.pending_len == self.pending.len) self.pending_len = 0; // a line this long is no sentence
            const result = self.io.operateTimeout(.{ .file_read_streaming = .{ .file = file, .data = &.{self.pending[self.pending_len..]} } }, timeout) catch return;
            const length = result.file_read_streaming catch return;
            if (length == 0) return;
            self.received +|= length;
            self.pending_len += length;
            while (std.mem.indexOfScalar(u8, self.pending[0..self.pending_len], '\n')) |end| {
                self.take(self.pending[0..end]);
                std.mem.copyForwards(u8, &self.pending, self.pending[end + 1 .. self.pending_len]);
                self.pending_len -= end + 1;
            }
        }
    }

    /// Lets go of what the receiver hasn't renewed: the values on the screen, and the way there.
    fn dropOld(self: *Gps) void {
        if (self.rmc_ms >= old_after_ms) {
            self.reading = .{ .views = self.reading.views };
        } else if (self.gga_ms >= old_after_ms) self.reading.loseGga();
        if (self.recording and self.position_ms >= old_after_ms) self.track.lose();
    }

    fn isSilent(self: *const Gps) bool {
        return self.source == .device and self.silent_ms >= silent_after_ms;
    }

    /// Nothing has come from the port since the app opened it, so there may be no receiver.
    fn hearsNothing(self: *const Gps) bool {
        return self.port.len > 0 and self.isSilent() and !self.was_heard and !self.recording and !self.unsaved;
    }

    /// Nothing has a receiver, so Enter looks for one instead of recording.
    fn needsReceiver(self: *const Gps) bool {
        return self.source == .none or self.hearsNothing();
    }

    fn closePort(self: *Gps) void {
        if (self.source != .device) return;
        const port = self.source.device;
        self.source = .none;
        if (self.let_go) |let_go| let_go(self.io, port) else port.close(self.io);
    }

    /// Looks for the receiver again, such as once its power is on.
    fn tryAgain(self: *Gps) void {
        const connect = self.connect orelse return;
        self.closePort();
        self.source = .none;
        self.problem = null;
        self.reading = .{};
        self.received = 0;
        self.pending_len = 0;
        self.silent_ms = 0;
        connect(self);
    }

    /// One tick of a device: what it sent, or the end of the fix once it has been silent.
    fn listen(self: *Gps, file: std.Io.File, elapsed_ms: u32) void {
        self.silent_ms +|= elapsed_ms;
        self.readDevice(file);
        if (!self.isSilent()) return;
        self.reading = .{};
    }

    fn now(self: *const Gps) i64 {
        return self.fixed_now_s orelse std.Io.Clock.real.now(self.io).toSeconds();
    }

    pub fn say(self: *Gps, comptime format: []const u8, arguments: anytype) void {
        self.notice_len = (std.fmt.bufPrint(&self.notice, format, arguments) catch return).len;
        self.notice_left_ms = kit.readingMs(self.notice[0..self.notice_len], notice_ms);
    }

    /// Writes the track so far to its draft.
    fn keepDraft(self: *Gps) void {
        self.since_draft_ms = 0;
        self.is_kept = false;
        if (self.drafts.len == 0 or self.track.count == 0) return;
        self.draft.keep(self.io, self.drafts, self.zone.local(self.started_s), &self.track) catch |err| return std.log.info("no draft of the track: {t}", .{err});
        self.is_kept = true;
    }

    fn deleteDraft(self: *Gps) void {
        self.draft.delete(self.io, self.drafts);
    }

    /// Saves the track. One that can't be saved stays, here and in its draft.
    fn save(self: *Gps) void {
        var name: [48]u8 = undefined;
        const saved = gpx.save(self.io, self.home, self.zone.local(self.started_s), &self.track, &name) catch |err| {
            std.log.info("track not saved: {t}", .{err});
            self.unsaved = true;
            if (!self.is_kept) self.keepDraft();
            return self.say("Not saved. {s}", .{gpx.reason(err)});
        };
        self.unsaved = false;
        self.deleteDraft();
        self.say("Saved {s}.", .{saved});
    }

    /// Ends the recording and saves its track. A track without a point isn't saved.
    fn stopRecording(self: *Gps) void {
        self.recording = false;
        self.is_kept = false;
        if (self.track.count == 0) return self.say("There are no points to save.", .{});
        self.save();
    }

    fn startRecording(self: *Gps) void {
        self.track = .{};
        self.elapsed_ms = 0;
        self.since_draft_ms = 0;
        self.draft.letGo(self.io);
        self.draft = .{};
        self.started_s = self.now();
        self.recording = true;
    }

    /// Asks before the unsaved track is discarded.
    fn ask(self: *Gps, leaves: bool) void {
        self.leaves = leaves;
        self.question = .init(.{
            .message = if (leaves) "This track can't be kept. Discard it and leave?" else "Discard this track?",
            .confirm_label = "Discard",
            .cancel_label = "Keep",
            .default_choice = .cancel,
        });
    }

    fn answer(self: *Gps, event: kit.KeyEvent) kit.Action {
        switch (self.question.?.handleKey(event)) {
            .pending => return .none,
            .cancelled => self.question = null,
            .confirmed => {
                self.question = null;
                self.unsaved = false;
                self.deleteDraft();
                self.track = .{};
                self.elapsed_ms = 0;
                self.say("The track is discarded.", .{});
                if (self.leaves) return .quit;
            },
        }
        return .none;
    }

    /// Moves what an earlier run couldn't save to ~/tracks, and says so.
    pub fn recoverDrafts(self: *Gps) void {
        if (self.drafts.len == 0) return;
        var name: [48]u8 = undefined;
        const recovered = gpx.recover(self.io, self.drafts, self.home, &name);
        if (recovered.problem) |err| return self.say("A track waits. {s}", .{gpx.reason(err)});
        if (recovered.saved == 1) self.say("A track cut short was saved.", .{});
        if (recovered.saved > 1) self.say("{d} tracks cut short were saved.", .{recovered.saved});
    }

    /// Before the app ends, whoever ends it: a track that isn't saved is, or stays as a draft.
    pub fn close(self: *Gps) void {
        if (self.recording) self.stopRecording() else if (self.unsaved) self.save();
        // From here on the next start may move the draft.
        self.draft.letGo(self.io);
        self.closePort();
    }

    pub fn handleKey(self: *Gps, event: kit.KeyEvent) kit.Action {
        // The question has every key, its repeats and releases too.
        if (self.question != null) return self.answer(event);
        if (!event.down) return .none;
        if (event.is(.esc)) {
            if (self.recording) {
                self.stopRecording();
                return .none;
            }
            // A held Esc stops the recording, and doesn't go on to leave an unsaved track.
            if (self.unsaved and event.repeat) return .none;
            if (!self.unsaved or self.is_kept) return .quit;
            self.ask(true);
            return .none;
        }
        if (event.is(.enter) and self.needsReceiver()) {
            if (!event.repeat) self.tryAgain();
            return .none;
        }
        // Held, Enter would start and stop again and again, and save a file each time.
        if (event.is(.enter) and !event.repeat) {
            if (self.recording) self.stopRecording() else if (self.unsaved) self.save() else self.startRecording();
        }
        if (self.unsaved and !event.repeat and event.key == .character and std.ascii.toLower(event.key.character) == 'd') self.ask(false);
        const left = event.is(.left) or (event.key == .character and event.key.character == 'z');
        const right = event.is(.right) or (event.key == .character and event.key.character == 'c');
        const pages = std.enums.values(Page).len;
        const page: usize = @backingInt(self.page);
        if (left) self.page = @fromBackingInt(@intCast((page + pages - 1) % pages));
        if (right) self.page = @fromBackingInt(@intCast((page + 1) % pages));
        return .none;
    }

    pub fn tickInterval(self: *const Gps) ?u32 {
        return switch (self.source) {
            // Only the notification about an earlier track passes.
            .none => if (self.notice_left_ms > 0) 250 else null,
            .replay => 1000,
            .device => 250,
        };
    }

    pub fn tick(self: *Gps, elapsed_ms: u32) void {
        if (self.recording) {
            self.elapsed_ms += elapsed_ms;
            self.since_draft_ms += elapsed_ms;
            if (self.since_draft_ms >= draft_every_ms) self.keepDraft();
        }
        self.notice_left_ms -|= elapsed_ms;
        self.rmc_ms +|= elapsed_ms;
        self.gga_ms +|= elapsed_ms;
        self.position_ms +|= elapsed_ms;
        switch (self.source) {
            .none => {},
            .replay => self.replaySecond(),
            .device => |file| self.listen(file, elapsed_ms),
        }
        self.dropOld();
    }

    fn elapsedText(self: *const Gps, ui: *kit.Ui) []const u8 {
        const seconds = self.elapsed_ms / 1000;
        if (seconds >= 3600) return ui.print("{d}:{d:0>2}:{d:0>2}", .{ seconds / 3600, seconds / 60 % 60, seconds % 60 });
        return ui.print("{d:0>2}:{d:0>2}", .{ seconds / 60, seconds % 60 });
    }

    /// A fix with only two dimensions has no height that can be relied on.
    fn fixName(self: *const Gps) []const u8 {
        return switch (self.reading.dimensions orelse 0) {
            2 => "2D Fix",
            3 => "3D Fix",
            else => "Fix",
        };
    }

    /// The recording state, elapsed time, fix and satellites, on one line above the rest.
    fn statusRow(self: *const Gps, ui: *kit.Ui) *kit.ui.Element {
        const fix = self.reading.has_fix;
        const satellites = if (self.reading.inView()) |in_view| ui.print("Sat {d}/{d}", .{ self.reading.used orelse 0, in_view }) else "Sat --";
        const state = if (self.recording) "Rec" else if (self.unsaved) "Unsaved" else "Ready";
        const state_width = kit.mono.measure(if (self.unsaved) state else "Ready");
        return ui.row().gap(.large).paddingX(.small).children(.{
            ui.text(state).width(state_width).color(if (self.recording or self.unsaved) .highlight else .text),
            ui.text(self.elapsedText(ui)).width(kit.mono.measure("00:00:00")).color(.name),
            ui.text(if (fix) self.fixName() else if (self.isSilent()) "No Data" else "No Fix").color(if (fix) .name else .highlight),
            ui.spacer(),
            ui.text(satellites),
        });
    }

    fn readingRows(self: *const Gps, ui: *kit.Ui) [6][2][]const u8 {
        const reading = self.reading;
        const track = &self.track;
        var buffers: [6][24]u8 = undefined;
        const rows: [6][2][]const u8 = switch (self.page) {
            .motion => .{
                .{ "Speed", writeSpeed(reading.speed_kmh, &buffers[0]) },
                .{ "Alt", writeMetres(reading.altitude, &buffers[1]) },
                .{ "Course", if (reading.course) |course| std.fmt.bufPrint(&buffers[2], "{d:.0} deg", .{course}) catch unreachable else "--" },
                .{ "Avg", writeSpeed(track.averageKmh(), &buffers[3]) },
                .{ "Peak", writeSpeed(if (track.count > 0) track.peak_kmh else null, &buffers[4]) },
                .{ "Gain", writeMetres(if (track.count > 0) track.gain else null, &buffers[5]) },
            },
            .position => .{
                .{ "Lat", if (reading.latitude) |value| writeAngle(value, 'N', 'S', &buffers[0]) else "--" },
                .{ "Lon", if (reading.longitude) |value| writeAngle(value, 'E', 'W', &buffers[1]) else "--" },
                .{ "Alt", writeMetres(reading.altitude, &buffers[2]) },
                .{ "Course", if (reading.course) |course| std.fmt.bufPrint(&buffers[3], "{d:.0} deg", .{course}) catch unreachable else "--" },
                .{ "HDOP", writeSpread(reading.hdop, &buffers[4]) },
                .{ "UTC", if (reading.time) |time| std.fmt.bufPrint(&buffers[5], "{d:0>2}:{d:0>2}:{d:0>2}", .{ time[0], time[1], time[2] }) catch unreachable else "--" },
            },
            .trip => .{
                .{ "Avg", writeSpeed(track.averageKmh(), &buffers[0]) },
                .{ "Peak", writeSpeed(if (track.count > 0) track.peak_kmh else null, &buffers[1]) },
                .{ "Gain", writeMetres(if (track.count > 0) track.gain else null, &buffers[2]) },
                .{ "Loss", writeMetres(if (track.count > 0) track.loss else null, &buffers[3]) },
                .{ "Points", std.fmt.bufPrint(&buffers[4], "{d}", .{track.count}) catch unreachable },
                .{ "Gaps", std.fmt.bufPrint(&buffers[5], "{d}", .{track.gaps}) catch unreachable },
            },
            .receiver => .{
                .{ "PDOP", writeSpread(reading.pdop, &buffers[0]) },
                .{ "HDOP", writeSpread(reading.hdop, &buffers[1]) },
                .{ "VDOP", writeSpread(reading.vdop, &buffers[2]) },
                .{ "Date", if (reading.date) |date| (kit.Date{ .year = date[0], .month = @intCast(date[1]), .day = @intCast(date[2]) }).print(buffers[3][0..12]) else "--" },
                .{ "Sentences", std.fmt.bufPrint(&buffers[4], "{d}", .{self.sentences}) catch unreachable },
                .{ "Damaged", std.fmt.bufPrint(&buffers[5], "{d}", .{self.damaged}) catch unreachable },
            },
        };
        // The buffers end with this call: the values the frame shows are copies.
        var kept: [6][2][]const u8 = undefined;
        for (rows, &kept) |row, *copy| copy.* = .{ row[0], ui.keepBytes(row[1]) };
        return kept;
    }

    /// Six readings, a label on the left and its value on the right, spread down the height.
    fn readings(self: *const Gps, ui: *kit.Ui) *kit.ui.Element {
        const column = ui.column().grow().fillHeight().justify(.between).paddingX(.small).paddingY(.small);
        for (self.readingRows(ui)) |row| _ = column.child(ui.row().children(.{ ui.text(row[0]), ui.spacer(), ui.text(row[1]).color(.name) }));
        return column;
    }

    fn trouble(ui: *kit.Ui, problem: Problem) *kit.ui.Element {
        const screen = ui.emptyState(problem.title, .{ .detail = problem.advice });
        return if (problem.detail.len > 0) screen.child(ui.text(problem.detail).font(.small).wrap()) else screen;
    }

    /// What is wrong with a port that gives no sentence, and what to do.
    fn silence(self: *const Gps, ui: *kit.Ui) *kit.ui.Element {
        if (self.is_console) return trouble(ui, .{
            .title = "The port isn't free.",
            .advice = "Turn off the login shell of the serial port in sudo raspi-config, but keep the port on.",
            .detail = ui.print("The system writes to {s}.", .{self.port}),
        });
        if (self.received > stray_bytes) return trouble(ui, .{
            .title = "The GPS can't be read.",
            .advice = "Use the LoRa Cap (Cap-LoRa-1262) or a GPS unit in the Grove port, not both. The unit has to send at 115200 baud.",
            .detail = ui.print("What comes from {s} is no GPS data.", .{self.port}),
        });
        return trouble(ui, .{ .advice = connect_one, .detail = ui.print("Nothing comes from {s}.", .{self.port}) });
    }

    pub fn view(self: *const Gps, ui: *kit.Ui) void {
        ui.title(self.page.title());
        if (self.notice_left_ms > 0) ui.notification(self.notice[0..self.notice_len]);
        if (self.needsReceiver()) {
            if (self.connect != null) ui.hint("Ent", "Try Again");
            ui.hint("Esc", "Back");
            if (self.source != .none) return ui.add(self.silence(ui));
            return ui.add(trouble(ui, self.problem orelse .{ .advice = connect_one }));
        }
        if (self.question) |*question| {
            ui.confirmation(question);
        } else if (self.unsaved) {
            ui.hint("Ent", "Save");
            ui.hint("D", "Discard");
            ui.hint("Esc", "Back");
            ui.help(&.{.{ .key = "Z/C", .action = "Page" }});
        } else {
            ui.hint("Ent", if (self.recording) "Stop" else "Record");
            ui.hint("Z/C", "Page");
            ui.hint("Esc", if (self.recording) "Stop" else "Back");
        }
        ui.pages(std.enums.values(Page).len, @backingInt(self.page));
        ui.add(.{
            self.statusRow(ui),
            ui.row().grow().gap(.medium).children(.{
                ui.paint(self, drawTrail).width(trail_width).fillHeight(),
                self.readings(ui),
            }),
        });
    }

    /// The whole frame, for the snapshots and the switcher's preview, which draw GPS outside
    /// the runtime.
    pub fn render(self: *const Gps, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

/// The trail, north up, with its distance, a north mark and a scale bar, on a tile.
fn drawTrail(self: *const Gps, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
    canvas.fill(box, theme.tile);
    var x = box.x + 8;
    while (x < box.x + box.w) : (x += 18) {
        var y = box.y + 22;
        while (y < box.y + box.h - 18) : (y += 18) canvas.fill(.{ .x = x, .y = y, .w = 1, .h = 1 }, theme.wallpaper);
    }
    var distance: [16]u8 = undefined;
    kit.mono.draw(canvas, box.x + 6, box.y + 6, writeDistance(self.track.distance, &distance), theme.name);
    kit.mono.drawRightAligned(canvas, box.x + box.w - 6, box.y + 6, "N ^", theme.text);
    const points = self.track.points[0..self.track.count];
    if (points.len == 0) {
        const line = if (self.isSilent()) silent_text else if (self.recording) "Waiting for a Fix" else "Enter records a way.";
        kit.small.draw(canvas, box.x + 6, box.y + @divTrunc(box.h, 2), line, theme.text);
        return;
    }
    // North up, the whole track in view, at least 40 m across.
    var low: [2]f32 = .{ points[0].east, points[0].north };
    var high = low;
    for (points) |point| {
        low = .{ @min(low[0], point.east), @min(low[1], point.north) };
        high = .{ @max(high[0], point.east), @max(high[1], point.north) };
    }
    const area: kit.Rect = .{ .x = box.x + 10, .y = box.y + 22, .w = box.w - 20, .h = box.h - 44 };
    const span = @max(40, @max(high[0] - low[0], high[1] - low[1]));
    const scale = @min(@as(f32, @floatFromInt(area.w)), @as(f32, @floatFromInt(area.h))) / span;
    const centre: [2]f32 = .{ (low[0] + high[0]) / 2, (low[1] + high[1]) / 2 };
    const at = struct {
        fn place(point: anytype, middle: [2]f32, factor: f32, inside: kit.Rect) [2]i32 {
            return .{
                inside.x + @divTrunc(inside.w, 2) + @as(i32, @intFromFloat((point.east - middle[0]) * factor)),
                inside.y + @divTrunc(inside.h, 2) - @as(i32, @intFromFloat((point.north - middle[1]) * factor)),
            };
        }
    }.place;
    for (points[1..], 1..) |point, index| {
        if (point.starts_segment) continue;
        drawLine(canvas, at(points[index - 1], centre, scale, area), at(point, centre, scale, area), theme.name);
    }
    const start = at(points[0], centre, scale, area);
    canvas.fill(.{ .x = start[0] - 2, .y = start[1] - 2, .w = 5, .h = 5 }, theme.icon);
    const end = at(points[points.len - 1], centre, scale, area);
    canvas.fill(.{ .x = end[0] - 3, .y = end[1] - 3, .w = 7, .h = 7 }, theme.highlight);
    // A bar of a round length, at most a quarter of the box.
    const length = scaleLength(@as(f64, @floatFromInt(box.w)) / 4 / scale);
    const bar: i32 = @intFromFloat(length * scale);
    const bar_y = box.y + box.h - 10;
    canvas.fill(.{ .x = box.x + 6, .y = bar_y, .w = bar, .h = 1 }, theme.text);
    canvas.fill(.{ .x = box.x + 6, .y = bar_y - 3, .w = 1, .h = 3 }, theme.text);
    canvas.fill(.{ .x = box.x + 6 + bar - 1, .y = bar_y - 3, .w = 1, .h = 3 }, theme.text);
    var label: [16]u8 = undefined;
    kit.small.draw(canvas, box.x + 12 + bar, bar_y - 6, writeDistance(length, &label), theme.text);
}

/// A recorded walk around 0° N 0° E, with five seconds without a fix in the middle. The tests and
/// the pictures of the documents play it back.
pub const sample = @embedFile("walk.nmea");
var test_canvas: kit.Canvas = .{};
var test_gps: Gps = undefined;

fn press(gps: *Gps, key: @FieldType(kit.KeyEvent, "key")) void {
    _ = gps.handleKey(.{ .key = key, .down = true });
}

fn noticeOf(gps: *const Gps) []const u8 {
    return if (gps.notice_left_ms > 0) gps.notice[0..gps.notice_len] else "";
}

fn renderBoth(gps: *const Gps) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        gps.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

test "a recorded walk has its distance, gap and statistics" {
    test_gps = .{ .io = std.testing.io, .source = .{ .replay = .{ .text = sample } } };
    const gps = &test_gps;
    gps.tick(1000);
    try std.testing.expect(gps.reading.has_fix);
    press(gps, .{ .named = .enter });
    for (0..118) |_| gps.tick(1000);
    try std.testing.expectEqual(1, gps.track.gaps);
    // Fix for 114 of the 119 seconds recorded, at about 1.35 m/s.
    try std.testing.expect(gps.track.count > 100 and gps.track.count < 119);
    try std.testing.expectApproxEqAbs(4.9, gps.track.averageKmh().?, 0.3);
    try std.testing.expectApproxEqAbs(118, @as(f64, @floatFromInt(gps.elapsed_ms / 1000)), 0.5);
    press(gps, .{ .named = .enter });
    try std.testing.expect(!gps.recording);
    gps.tick(1000);
    try std.testing.expectEqual(118, gps.elapsed_ms / 1000); // stopped: the time holds
}

test "a device is read until nothing is left, however much waits" {
    // The serial port of a receiver is only read on Linux, and a plain file in its place gives
    // nothing to a read with a time limit on Windows.
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // The whole walk at once, many times what one read holds, and then a sentence cut short.
    try directory.dir.writeFile(io, .{ .sub_path = "port", .data = sample ++ "$GPRMC,1" });
    const port = try directory.dir.openFile(io, "port", .{});
    defer port.close(io);
    var home: [std.Io.Dir.max_path_bytes]u8 = undefined;
    var fix_path: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = home[0..try directory.dir.realPath(io, &home)];
    test_gps = .{ .io = io, .source = .{ .device = port }, .fixed_now_s = 1766361600 };
    const gps = &test_gps;
    gps.fixes.path = try std.fmt.bufPrint(&fix_path, "{s}/state/last-fix", .{folder});
    gps.tick(250);
    // Other apps find the fix.
    var fix: [96]u8 = undefined;
    try std.testing.expectStringStartsWith(try directory.dir.readFile(io, "state/last-fix", &fix), "1766361600 ");
    var last: nmea.Reading = .{};
    var lines = std.mem.splitScalar(u8, sample, '\n');
    while (lines.next()) |line| _ = nmea.apply(line, &last);
    try std.testing.expectEqual(last, gps.reading);
    try std.testing.expectEqual(8, gps.pending_len);
}

test "a port without a receiver says so, until a sentence comes" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "port", .data = "" });
    const port = try directory.dir.openFile(io, "port", .{});
    defer port.close(io);
    test_gps = .{ .io = io, .source = .{ .device = port }, .port = "/dev/serial0" };
    const gps = &test_gps;
    gps.tick(silent_after_ms - 1);
    try std.testing.expect(!gps.hearsNothing());
    gps.tick(1);
    try std.testing.expect(gps.hearsNothing());
    gps.take(sample[0..std.mem.indexOfScalar(u8, sample, '\n').?]);
    gps.silent_ms = silent_after_ms;
    try std.testing.expect(!gps.hearsNothing());
}

test "a receiver that falls silent loses its fix, and the track gets a gap" {
    // The serial port of a receiver is only read on Linux, and a plain file in its place gives
    // nothing to a read with a time limit on Windows.
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const first_second = sample[0..std.mem.indexOf(u8, sample, "$GPGSV").?];
    try directory.dir.writeFile(io, .{ .sub_path = "port", .data = first_second });
    const port = try directory.dir.openFile(io, "port", .{});
    defer port.close(io);
    test_gps = .{ .io = io, .source = .{ .device = port }, .recording = true };
    const gps = &test_gps;
    gps.tick(250);
    try std.testing.expect(gps.reading.has_fix);
    try std.testing.expectEqual(1, gps.track.count);
    // A late second is no silence.
    for (0..8) |_| gps.tick(250);
    try std.testing.expect(gps.reading.has_fix);
    try std.testing.expectEqual(0, gps.track.gaps);
    for (0..40) |_| gps.tick(250);
    try std.testing.expectEqual(nmea.Reading{}, gps.reading);
    try std.testing.expectEqual(1, gps.track.gaps);
    try std.testing.expect(gps.isSilent());
    try std.testing.expect(kit.small.measure(silent_text) <= trail_width - 12);
    // It is heard again with its next sentence.
    try directory.dir.writeFile(io, .{ .sub_path = "again", .data = first_second });
    const again = try directory.dir.openFile(io, "again", .{});
    defer again.close(io);
    gps.source = .{ .device = again };
    gps.tick(250);
    try std.testing.expect(!gps.isSilent() and gps.reading.has_fix);
    try std.testing.expectEqual(2, gps.track.count);
}

/// A folder with a file in place of the serial port, and what the receiver sent in it.
const Port = struct {
    directory: std.testing.TmpDir,
    name: [8]u8 = undefined,
    count: u8 = 0,

    fn start(self: *Port, gps: *Gps, text: []const u8) !void {
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        gps.* = .{ .io = std.testing.io, .port = "/dev/serial0", .connect = connectTest };
        try self.send(gps, text);
    }

    /// Puts what comes next in place of what was read.
    fn send(self: *Port, gps: *Gps, text: []const u8) !void {
        self.end(gps);
        self.count += 1;
        const name = try std.fmt.bufPrint(&self.name, "port-{d}", .{self.count});
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = text });
        gps.source = .{ .device = try self.directory.dir.openFile(std.testing.io, name, .{}) };
    }

    fn end(_: *Port, gps: *Gps) void {
        if (gps.source == .device) gps.source.device.close(std.testing.io);
        gps.source = .none;
    }
};

var test_connections: usize = 0;

/// The receiver is there at the second try.
fn connectTest(gps: *Gps) void {
    test_connections += 1;
    if (test_connections < 2) gps.problem = .{ .title = "The receiver has no power.", .advice = "There is no permission for ext_5v_out." } else gps.source = .{ .replay = .{ .text = sample } };
}

test "a receiver that sends GGA before RMC gives points of one moment" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const gps = &test_gps;
    var port: Port = undefined;
    try port.start(gps, "$GPGGA,120000.00,0000.0060,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,,*5D\r\n" ++
        "$GPRMC,120000.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A*52\r\n" ++
        "$GPGGA,120002.00,0000.0066,N,00000.0073,E,1,08,0.9,120.1,M,0.0,M,,*5A\r\n" ++
        "$GPRMC,120002.00,A,0000.0066,N,00000.0073,E,2.68,65.3,191226,,,A*58\r\n");
    defer port.directory.cleanup();
    defer port.end(gps);
    gps.recording = true;
    gps.tick(250);
    try std.testing.expectEqual(2, gps.track.count);
    const last = gps.track.fixes[1];
    try std.testing.expectEqual(120.1, last.altitude.?);
    try std.testing.expectApproxEqAbs(0.0066 / 60.0, last.latitude, 1e-12);
    try std.testing.expectEqual(gpx.utcSeconds(.{ 2026, 12, 19 }, .{ 12, 0, 2 }), last.utc_s.?);
    // The fix is lost before a third point, and the second one stays.
    try port.send(gps, "$GPRMC,120100.00,V,,,,,,,191226,,,N*70\r\n");
    gps.tick(250);
    try std.testing.expectEqual(2, gps.track.count);
    try std.testing.expectEqual(1, gps.track.gaps);
}

test "a position that isn't renewed goes, whatever else the receiver sends" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const gps = &test_gps;
    const rmc = "$GPRMC,120000.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A*52\r\n";
    const gga = "$GPGGA,120000.00,0000.0060,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,,*5D\r\n";
    const satellites = "$GPGSV,1,1,12*7A\r\n";
    var port: Port = undefined;
    try port.start(gps, rmc ++ gga);
    defer port.directory.cleanup();
    defer port.end(gps);
    gps.recording = true;
    gps.tick(1000);
    try std.testing.expectEqual(1, gps.track.count);
    for (1..old_after_ms / 1000) |_| {
        try port.send(gps, satellites);
        gps.tick(1000);
        try std.testing.expect(gps.reading.has_fix and gps.track.gaps == 0);
    }
    for (0..3) |_| {
        try port.send(gps, satellites);
        gps.tick(1000);
        try std.testing.expect(!gps.isSilent() and !gps.reading.has_fix);
        try std.testing.expectEqual(null, gps.reading.speed_kmh);
        try std.testing.expectEqual(null, gps.reading.time);
        try std.testing.expectEqual(12, gps.reading.inView().?);
        try std.testing.expectEqual(1, gps.track.gaps);
    }
    renderBoth(gps);
    // The next position is another stretch, 111 m away.
    try port.send(gps, "$GPRMC,120012.00,A,0000.0660,N,00000.0060,E,2.62,60.0,191226,,,A*57\r\n$GPGGA,120012.00,0000.0660,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,,*58\r\n");
    gps.tick(1000);
    try std.testing.expectEqual(2, gps.track.count);
    try std.testing.expectEqual(0, gps.track.distance);
    try std.testing.expect(gps.track.points[1].starts_segment);
    // Without GGA there is still a position, but no altitude and no point of the track.
    for (0..old_after_ms / 1000) |_| {
        try port.send(gps, rmc);
        gps.tick(1000);
    }
    try std.testing.expect(gps.reading.has_fix and gps.reading.altitude == null);
    try std.testing.expectEqual(2, gps.track.count);
    try std.testing.expectEqual(2, gps.track.gaps);
    // After a pause of the app the way isn't joined either, though both came at once.
    try port.send(gps, gga);
    gps.tick(1000);
    try port.send(gps, rmc ++ gga);
    gps.tick(60_000);
    try std.testing.expect(gps.reading.has_fix);
    try std.testing.expectEqual(3, gps.track.gaps);
}

/// RMC and GGA of one moment, in either order, with a date or without.
fn testMoment(gps: *Gps, time: []const u8, date: []const u8, gga_first: bool) !void {
    var buffers: [2][128]u8 = undefined;
    const bodies = [2][]const u8{
        try std.fmt.bufPrint(&buffers[0], "$GNRMC,{s}.00,A,0000.0060,N,00000.0060,E,2.62,60.0,{s},,,A", .{ time, date }),
        try std.fmt.bufPrint(&buffers[1], "$GNGGA,{s}.00,0000.0060,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,,", .{time}),
    };
    for (if (gga_first) [2]usize{ 1, 0 } else .{ 0, 1 }) |index| {
        var sum: u8 = 0;
        for (bodies[index][1..]) |character| sum ^= character;
        var line: [140]u8 = undefined;
        gps.take(try std.fmt.bufPrint(&line, "{s}*{X:0>2}", .{ bodies[index], sum }));
    }
}

test "the moving time and the times in the file agree over a correction and over midnight" {
    const evening = gpx.utcSeconds(.{ 2028, 2, 28 }, .{ 23, 59, 58 });
    for ([_]bool{ false, true }) |gga_first| {
        test_gps = .{ .io = std.testing.io, .recording = true };
        const track = &test_gps.track;
        try testMoment(&test_gps, "235958", "280228", gga_first);
        try testMoment(&test_gps, "235959", "280228", gga_first);
        // No date, into a leap day.
        try testMoment(&test_gps, "000000", "", gga_first);
        try testMoment(&test_gps, "000001", "290228", gga_first);
        try std.testing.expectEqual(3, track.moving);
        try std.testing.expectEqual(0, track.gaps);
        for (track.fixes[0..track.count], 0..) |fix, second| try std.testing.expectEqual(evening + @as(i64, @intCast(second)), fix.utc_s.?);
        // The receiver puts its clock back by a second.
        try testMoment(&test_gps, "000000", "290228", gga_first);
        try testMoment(&test_gps, "000001", "290228", gga_first);
        try std.testing.expectEqual(4, track.moving);
        try std.testing.expectEqual(1, track.gaps);
        try std.testing.expect(track.points[4].starts_segment and !track.points[5].starts_segment);
        try std.testing.expectEqual(evening + 3, track.fixes[5].utc_s.?);
    }
}

test "one satellite system without a fix doesn't end the fix of the others" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const gps = &test_gps;
    var port: Port = undefined;
    try port.start(gps, "$GPRMC,120000.00,A,0000.0060,N,00000.0060,E,2.62,60.0,191226,,,A*52\r\n" ++
        "$GPGGA,120000.00,0000.0060,N,00000.0060,E,1,08,0.9,120.0,M,0.0,M,,*5D\r\n$GLGSA,A,1*2E\r\n");
    defer port.directory.cleanup();
    defer port.end(gps);
    gps.recording = true;
    gps.tick(1000);
    try std.testing.expectEqual(3, gps.sentences);
    try std.testing.expect(gps.reading.has_fix);
    try std.testing.expectEqual(0, gps.track.gaps);
}

test "lines that can't be read are counted after the first good one" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const gps = &test_gps;
    var port: Port = undefined;
    try port.start(gps, "08,0.9,120.0*00\r\n\r\n$GPGSV,1,1,12*7A\r\n$GPGSV,1,1,12*7B\r\n$GPGSV,1,1,12*7A\r\n");
    defer port.directory.cleanup();
    defer port.end(gps);
    gps.tick(250);
    try std.testing.expectEqual(2, gps.sentences);
    try std.testing.expectEqual(1, gps.damaged);
    gps.page = .receiver;
    renderBoth(gps);
}

test "data that can't be read isn't silence, and a few stray bytes are" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const gps = &test_gps;
    var port: Port = undefined;
    try port.start(gps, "\x00\xFF");
    defer port.directory.cleanup();
    defer port.end(gps);
    gps.tick(silent_after_ms);
    try std.testing.expect(gps.hearsNothing() and gps.received <= stray_bytes);
    renderBoth(gps);
    var noise: [400]u8 = @splat(0xF8);
    noise[100] = '\n';
    try port.send(gps, &noise);
    gps.tick(250);
    try std.testing.expect(gps.hearsNothing() and gps.received > stray_bytes);
    renderBoth(gps);
    gps.is_console = true;
    renderBoth(gps);
}

test "Enter looks for a missing receiver again, and records nothing" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const gps = &test_gps;
    test_connections = 0;
    var port: Port = undefined;
    try port.start(gps, "");
    defer port.directory.cleanup();
    defer port.end(gps);
    gps.tick(silent_after_ms);
    press(gps, .{ .named = .enter });
    try std.testing.expect(gps.source == .none and !gps.recording);
    try std.testing.expectEqualStrings("The receiver has no power.", gps.problem.?.title);
    renderBoth(gps);
    // Held, it tries only once.
    _ = gps.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    try std.testing.expectEqual(1, test_connections);
    press(gps, .{ .named = .enter });
    try std.testing.expect(gps.source == .replay and gps.problem == null and !gps.recording);
    press(gps, .{ .named = .enter });
    try std.testing.expect(gps.recording);
}

test "a stopped recording of the walk is saved as GPX, and an empty one isn't" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    test_gps = .{ .io = io, .source = .{ .replay = .{ .text = sample } }, .fixed_now_s = gpx.utcSeconds(.{ 2026, 12, 19 }, .{ 12, 0, 0 }) };
    const gps = &test_gps;
    gps.home = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    press(gps, .{ .named = .enter });
    press(gps, .{ .named = .enter });
    try std.testing.expectEqualStrings("There are no points to save.", gps.notice[0..gps.notice_len]);
    press(gps, .{ .named = .enter });
    for (0..20) |_| gps.tick(1000);
    const count = gps.track.count;
    press(gps, .{ .named = .enter });
    try std.testing.expectEqualStrings("Saved track-20261219-120000.gpx.", gps.notice[0..gps.notice_len]);
    var text_buffer: [16 * 1024]u8 = undefined;
    const text = try home.dir.readFile(io, "tracks/track-20261219-120000.gpx", &text_buffer);
    try std.testing.expectEqual(count, std.mem.count(u8, text, "<trkpt "));
    try std.testing.expectEqual(count, std.mem.count(u8, text, "<time>2026-12-19T12:00:"));
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        gps.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
    // A long sentence stays longer than a short one, and then it goes.
    try std.testing.expect(gps.notice_left_ms >= notice_ms);
    gps.tick(gps.notice_left_ms);
    try std.testing.expectEqual(0, gps.notice_left_ms);
    // Esc while recording saves too, and stays so that the notification shows.
    press(gps, .{ .named = .enter });
    gps.tick(1000);
    gps.home = "";
    try std.testing.expectEqual(kit.Action.none, gps.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    try std.testing.expect(!gps.recording);
    try std.testing.expect(gps.notice_left_ms > 0);
    try std.testing.expectEqualStrings("Not saved. There is no home folder.", gps.notice[0..gps.notice_len]);
}

/// GPS in a home folder where ~/tracks is a file, so that no track can be saved.
const Blocked = struct {
    directory: std.testing.TmpDir,
    home: [1024]u8 = undefined,
    drafts: [1100]u8 = undefined,

    fn start(self: *Blocked) !*Gps {
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        try self.directory.dir.writeFile(io, .{ .sub_path = gpx.folder_name, .data = "mine" });
        const home = self.home[0..try self.directory.dir.realPathFile(io, ".", &self.home)];
        test_gps = .{
            .io = io,
            .source = .{ .replay = .{ .text = sample } },
            .fixed_now_s = gpx.utcSeconds(.{ 2026, 12, 19 }, .{ 12, 0, 0 }),
            .home = home,
            .drafts = try std.fmt.bufPrint(&self.drafts, "{s}/state/gps", .{home}),
        };
        return &test_gps;
    }

    fn unblock(self: *Blocked) !void {
        try self.directory.dir.deleteFile(std.testing.io, gpx.folder_name);
    }

    /// The points of a track in a file of the home folder, or null when there is none.
    fn pointsIn(self: *Blocked, path: []const u8) ?usize {
        var text: [32 * 1024]u8 = undefined;
        return std.mem.count(u8, self.directory.dir.readFile(std.testing.io, path, &text) catch return null, "<trkpt ");
    }
};

const test_track_name = "track-20261219-120000.gpx";
const test_draft = "state/gps/" ++ test_track_name;

test "a track that can't be saved stays, and Enter saves it once it can be" {
    var blocked: Blocked = undefined;
    const gps = try blocked.start();
    defer blocked.directory.cleanup();
    press(gps, .{ .named = .enter });
    for (0..20) |_| gps.tick(1000);
    const count = gps.track.count;
    const distance = gps.track.distance;
    // Held, Esc stops the recording and nothing else.
    press(gps, .{ .named = .esc });
    try std.testing.expectEqualStrings("Not saved. ~/tracks is no folder.", noticeOf(gps));
    for (0..3) |_| try std.testing.expectEqual(kit.Action.none, gps.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true }));
    renderBoth(gps);
    // Time passes and pages turn, and the track is still the same.
    for (0..10) |_| gps.tick(1000);
    press(gps, .{ .character = 'c' });
    press(gps, .{ .named = .enter });
    try std.testing.expect(gps.unsaved and !gps.recording);
    try std.testing.expectEqual(count, gps.track.count);
    try std.testing.expectEqual(distance, gps.track.distance);
    try std.testing.expectEqual(count, blocked.pointsIn(test_draft).?);
    try blocked.unblock();
    press(gps, .{ .named = .enter });
    try std.testing.expectEqualStrings("Saved " ++ test_track_name ++ ".", noticeOf(gps));
    try std.testing.expectEqual(count, blocked.pointsIn("tracks/" ++ test_track_name).?);
    try std.testing.expectEqual(null, blocked.pointsIn(test_draft));
    // Now Enter records again.
    press(gps, .{ .named = .enter });
    try std.testing.expect(gps.recording);
}

test "a recording that starts in the second of a waiting draft leaves it alone" {
    var blocked: Blocked = undefined;
    const gps = try blocked.start();
    defer blocked.directory.cleanup();
    press(gps, .{ .named = .enter });
    for (0..2) |_| gps.tick(1000);
    press(gps, .{ .named = .enter });
    gps.close();
    // The clock of the next run stands at the same second.
    const again: Gps = .{ .io = gps.io, .source = .{ .replay = .{ .text = sample } }, .fixed_now_s = gps.fixed_now_s, .home = gps.home, .drafts = gps.drafts };
    gps.* = again;
    gps.recoverDrafts();
    press(gps, .{ .named = .enter });
    gps.tick(1000);
    press(gps, .{ .named = .enter });
    const second_draft = "state/gps/track-20261219-120000-2.gpx";
    try std.testing.expectEqual(2, blocked.pointsIn(test_draft).?);
    try std.testing.expectEqual(1, blocked.pointsIn(second_draft).?);
    // The second one can be saved, and the first still waits for the next start.
    try blocked.unblock();
    press(gps, .{ .named = .enter });
    try std.testing.expectEqual(1, blocked.pointsIn("tracks/" ++ test_track_name).?);
    try std.testing.expectEqual(null, blocked.pointsIn(second_draft));
    try std.testing.expectEqual(2, blocked.pointsIn(test_draft).?);
    gps.recoverDrafts();
    try std.testing.expectEqual(2, blocked.pointsIn("tracks/track-20261219-120000-2.gpx").?);
    try std.testing.expectEqual(null, blocked.pointsIn(test_draft));
}

test "only D and the answer Discard lose an unsaved track" {
    var blocked: Blocked = undefined;
    const gps = try blocked.start();
    defer blocked.directory.cleanup();
    press(gps, .{ .named = .enter });
    gps.tick(1000);
    press(gps, .{ .named = .enter });
    press(gps, .{ .character = 'd' });
    renderBoth(gps);
    // Keep is selected, and Esc keeps too.
    press(gps, .{ .named = .enter });
    try std.testing.expect(gps.unsaved and gps.question == null);
    press(gps, .{ .character = 'd' });
    press(gps, .{ .named = .esc });
    try std.testing.expect(gps.unsaved and gps.question == null);
    try std.testing.expect(blocked.pointsIn(test_draft) != null);
    press(gps, .{ .character = 'd' });
    press(gps, .{ .character = 'c' });
    press(gps, .{ .named = .enter });
    try std.testing.expect(!gps.unsaved);
    try std.testing.expectEqual(null, blocked.pointsIn(test_draft));
    try std.testing.expectEqual(kit.Action.quit, gps.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    gps.close();
    try std.testing.expectEqual(null, blocked.pointsIn(test_draft));
}

test "leaving with an unsaved track keeps its draft, and asks where there is none" {
    var blocked: Blocked = undefined;
    const gps = try blocked.start();
    defer blocked.directory.cleanup();
    press(gps, .{ .named = .enter });
    gps.tick(1000);
    press(gps, .{ .named = .enter });
    try std.testing.expectEqual(kit.Action.quit, gps.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    gps.close();
    try std.testing.expectEqual(1, blocked.pointsIn(test_draft).?);
    // The next start can't save it either, and the one after that does.
    gps.* = .{ .io = gps.io, .home = gps.home, .drafts = gps.drafts };
    gps.recoverDrafts();
    try std.testing.expectEqualStrings("A track waits. ~/tracks is no folder.", noticeOf(gps));
    renderBoth(gps);
    try std.testing.expectEqual(250, gps.tickInterval().?);
    try blocked.unblock();
    gps.recoverDrafts();
    try std.testing.expectEqualStrings("A track cut short was saved.", noticeOf(gps));
    try std.testing.expectEqual(1, blocked.pointsIn("tracks/" ++ test_track_name).?);
    try std.testing.expectEqual(null, blocked.pointsIn(test_draft));

    // Without a draft Esc asks, and stays unless Discard is chosen.
    gps.* = .{ .io = gps.io, .source = .{ .replay = .{ .text = sample } } };
    press(gps, .{ .named = .enter });
    gps.tick(1000);
    press(gps, .{ .named = .enter });
    press(gps, .{ .named = .esc });
    renderBoth(gps);
    try std.testing.expectEqual(kit.Action.none, gps.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    try std.testing.expect(gps.unsaved);
    press(gps, .{ .named = .esc });
    press(gps, .{ .character = 'c' });
    try std.testing.expectEqual(kit.Action.quit, gps.handleKey(.{ .key = .{ .named = .enter }, .down = true }));
}

test "a recording that the app ends with is saved, and one is kept as a draft while it runs" {
    var blocked: Blocked = undefined;
    const gps = try blocked.start();
    defer blocked.directory.cleanup();
    try blocked.unblock();
    press(gps, .{ .named = .enter });
    for (0..draft_every_ms / 1000 - 1) |_| gps.tick(1000);
    try std.testing.expectEqual(null, blocked.pointsIn(test_draft));
    gps.tick(1000);
    try std.testing.expect(blocked.pointsIn(test_draft).? > 0);
    const count = gps.track.count;
    gps.close();
    try std.testing.expectEqual(count, blocked.pointsIn("tracks/" ++ test_track_name).?);
    try std.testing.expectEqual(null, blocked.pointsIn(test_draft));
}

test "a held Enter starts one recording" {
    test_gps = .{ .io = std.testing.io, .source = .{ .replay = .{ .text = sample } } };
    const gps = &test_gps;
    press(gps, .{ .named = .enter });
    gps.tick(1000);
    for (0..3) |_| _ = gps.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    try std.testing.expect(gps.recording);
    try std.testing.expectEqual(1, gps.track.count);
}

test "a tracks folder that can't be written is named in plain words" {
    // Windows has no Unix modes, and Zig's library can't set its permissions yet.
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.createDir(io, gpx.folder_name, .default_dir);
    try home.dir.setFilePermissions(io, gpx.folder_name, @fromBackingInt(0o555), .{});
    defer home.dir.setFilePermissions(io, gpx.folder_name, .default_dir, .{}) catch {};
    // Root writes anyway, so the test means nothing there.
    if (home.dir.createFile(io, "tracks/probe", .{})) |probe| {
        probe.close(io);
        return error.SkipZigTest;
    } else |_| {}
    var path_buffer: [1024]u8 = undefined;
    test_gps = .{ .io = io, .source = .{ .replay = .{ .text = sample } }, .fixed_now_s = gpx.utcSeconds(.{ 2026, 12, 19 }, .{ 12, 0, 0 }) };
    const gps = &test_gps;
    gps.home = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    press(gps, .{ .named = .enter });
    for (0..5) |_| gps.tick(1000);
    try std.testing.expectEqual(kit.Action.none, gps.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    try std.testing.expectEqualStrings("Not saved. ~/tracks is read-only.", gps.notice[0..gps.notice_len]);
}

test "pages turn both ways, and every screen renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        test_gps = .{ .io = std.testing.io, .source = .{ .replay = .{ .text = sample } } };
        const gps = &test_gps;
        gps.render(&test_canvas, context);
        press(gps, .{ .named = .enter });
        for (0..70) |step| {
            gps.tick(1000);
            if (step % 7 == 0) press(gps, .{ .character = 'c' });
            gps.render(&test_canvas, context);
        }
        gps.source = .none;
        gps.render(&test_canvas, context);
    }
    var pages: Gps = .{ .io = std.testing.io };
    press(&pages, .{ .character = 'z' });
    try std.testing.expectEqual(Page.receiver, pages.page);
    press(&pages, .{ .character = 'c' });
    try std.testing.expectEqual(Page.motion, pages.page);
    try std.testing.expectEqual(null, pages.tickInterval());
}
