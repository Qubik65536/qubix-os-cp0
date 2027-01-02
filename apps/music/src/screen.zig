//! The app itself: the player in one of its three looks, the list of songs, the sources, and the
//! question whether a new device may play. It joins the parts that do the work: the library, the
//! covers, the playback of local songs and the receiver for Bluetooth.
//!
//! On each tick every part does a little, and none waits. A frame is drawn only when something on
//! the screen has changed: see changed.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const cassette = @import("cassette.zig");
const covers_module = @import("cover.zig");
const Headphones = @import("headphones.zig").Headphones;
const library_module = @import("library.zig");
const look = @import("look.zig");
const minimal = @import("minimal.zig");
const phone_cover = @import("phone_cover.zig");
const playback_module = @import("playback.zig");
const receiver_module = @import("receiver.zig");
const record = @import("record.zig");
const samples = @import("sample_songs.zig");
const sample_device = @import("sample_device.zig");
const StreamMute = @import("stream_mute.zig").StreamMute;
const Text = @import("tags.zig").Text;

const Covers = covers_module.Covers;
const Entry = library_module.Entry;
const Library = library_module.Library;
const Playback = playback_module.Playback;
const Receiver = receiver_module.Receiver;

/// How often the moving parts move, and how often the player gets samples out of the front.
const moving_ms = 100;
const hidden_ms = 200;
/// How often to look at the headphones and at Bluetooth while nothing plays.
const idle_ms = 500;
/// The shortest time between two moves of lines that scroll.
const scroll_ms = 25;
/// Back restarts a song that has played for longer than this.
const restart_ms = 3000;
/// How far a reel or a record turns in a millisecond.
const turn_per_ms = 0.0022;
/// Four rows, so that both lines of a song have room for the letters that reach below theirs.
const visible_rows = 4;
const song_step = 33;
/// After so many songs in a row that can't be played, something else is wrong.
const max_failures = 10;
/// A question that has just come up takes no answer yet: the key was meant for what was there.
const unready_ms = 600;

/// The longest file of the look that is read. Music writes one short line.
const max_look_file = 256;
const notice_ms = 1500;
/// The lines that a notice has room for. Its buffer holds no more.
const notice_lines = 7;
const problem_ms = 5000;

pub const Look = enum {
    cassette,
    record,
    minimal,

    fn label(self: Look) []const u8 {
        return switch (self) {
            .cassette => "Cassette",
            .record => "Record",
            .minimal => "Minimal",
        };
    }

    fn coverSize(self: Look) usize {
        return switch (self) {
            .cassette => cassette.cover_size,
            .record => record.cover_size,
            .minimal => minimal.cover_size,
        };
    }

    fn draw(self: Look, now: *const look.Now, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        switch (self) {
            .cassette => cassette.draw(now, canvas, theme),
            .record => record.draw(now, canvas, theme),
            .minimal => minimal.draw(now, canvas, theme),
        }
    }

    fn after(self: Look) Look {
        return switch (self) {
            .cassette => .record,
            .record => .minimal,
            .minimal => .cassette,
        };
    }
};

const Source = enum { here, bluetooth };

/// The song that plays, with its own texts: the library may drop it, or read them anew.
const Song = struct {
    path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined,
    path_length: usize = 0,
    beside_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined,
    title: Text = .{},
    artist: Text = .{},
    album: Text = .{},
    entry: Entry = undefined,
    /// Its place in the list, unless it is gone from there.
    number: ?usize = null,

    fn set(self: *Song, entry: Entry, number: usize) void {
        self.number = number;
        self.path_length = entry.path.len;
        self.entry = entry;
        @memcpy(self.path_buffer[0..entry.path.len], entry.path);
        @memcpy(self.beside_buffer[0..entry.beside.len], entry.beside);
        self.title.set(entry.title);
        self.artist.set(entry.artist);
        self.album.set(entry.album);
        self.entry.path = self.path_buffer[0..entry.path.len];
        self.entry.beside = self.beside_buffer[0..entry.beside.len];
        self.entry.title = self.title.slice();
        self.entry.artist = self.artist.slice();
        self.entry.album = self.album.slice();
    }

    fn path(self: *const Song) []const u8 {
        return self.path_buffer[0..self.path_length];
    }
};

/// A line over the player for a moment.
const Notice = struct {
    buffer: [120]u8 = undefined,
    length: usize = 0,
    left_ms: u32 = 0,

    fn text(self: *const Notice) []const u8 {
        return self.buffer[0..self.length];
    }
};

/// What a frame depends on, besides the moving parts and the notice.
const Shown = struct {
    generation: u32,
    progress: usize,
    is_reading: bool,
    state: receiver_module.State,
    visible_seconds: u32,
    has_question: bool,
    has_device: bool,
    is_playing: bool,
    song_ms: u64,
};

fn isKey(event: kit.KeyEvent, letter: u8, named: ?kit.NamedKey) bool {
    if (named) |key| if (event.is(key)) return true;
    return event.key == .character and std.ascii.toLower(event.key.character) == letter;
}

fn drawCentred(canvas: *kit.Canvas, y: i32, text: []const u8, color: kit.Color) void {
    var buffer: [200]u8 = undefined;
    const shown = kit.fit(text, 38, .{}, &buffer);
    kit.mono.draw(canvas, 160 - @divTrunc(kit.mono.measure(shown), 2), y, shown, color);
}

/// Text in a box in the middle, on several lines where it must be.
fn drawNotice(canvas: *kit.Canvas, theme: *const kit.Theme, text: []const u8) void {
    const cells = 34;
    var lines: look.Lines = .init(text, cells, notice_lines);
    var widest: i32 = 0;
    var count: i32 = 0;
    var buffer: [200]u8 = undefined;
    while (lines.next()) |line| : (count += 1) widest = @max(widest, kit.mono.measure(kit.fit(line, cells, .{}, &buffer)));
    const h = 20 + (count - 1) * 13;
    const box: kit.Rect = .{ .x = 160 - @divTrunc(widest, 2) - 8, .y = 88 - @divTrunc(h, 2), .w = widest + 16, .h = h };
    canvas.fill(box, theme.main);
    lines = .init(text, cells, notice_lines);
    var y = box.y + 6;
    while (lines.next()) |line| : (y += 13) {
        const shown = kit.fit(line, cells, .{}, &buffer);
        kit.mono.draw(canvas, 160 - @divTrunc(kit.mono.measure(shown), 2), y, shown, theme.text_on_main);
    }
}

pub const Options = struct {
    io: std.Io,
    library: Library,
    covers: Covers,
    playback: Playback,
    receiver: Receiver,
    headphones: Headphones,
    mute: StreamMute,
    /// Where the cover of a phone's song goes, without its number, or null to have none.
    phone_covers_path: ?[]const u8 = null,
    /// Where the look is kept, or null to keep it nowhere.
    config_path: ?[]const u8 = null,
    settings_path: ?[]const u8 = null,
    controls: ?kit.DeviceControls = null,
    /// Show invented songs when the folder has none, as in the emulator.
    may_invent: bool = false,
};

pub const Music = struct {
    io: std.Io,
    library: Library,
    covers: Covers,
    playback: Playback,
    receiver: Receiver,
    /// Gets the covers of the phone that plays here, one at a time.
    phone: phone_cover.PhoneCover = .{},
    phone_covers_path: ?[]const u8,
    /// The file with the last cover of the phone, and its name there.
    phone_file: [std.Io.Dir.max_path_bytes]u8 = undefined,
    phone_file_length: usize = 0,
    phone_cover_name: Text = .{},
    phone_covers: u32 = 0,
    headphones: Headphones,
    mute: StreamMute,
    /// Why the other device is muted: the headphones are out, or a song from here plays.
    mute_reason: enum { headphones, song } = .headphones,
    /// The result of the mute that the user was told.
    mute_told: @FieldType(StreamMute, "result") = .unknown,
    config_path: ?[]const u8,
    settings_path: ?[]const u8,
    controls: ?kit.DeviceControls,
    may_invent: bool,
    /// The songs are invented, and so is their music.
    is_sample: bool = false,

    values: kit.settings.Values = .{},
    /// The values when they were last read or written, with the levels of the device. What differs is a change that isn't saved yet.
    kept: kit.settings.Values = .{},
    look: Look = .cassette,
    screen: enum { player, songs, sources } = .player,
    source: Source = .here,
    song: Song = .{},
    has_song: bool = false,
    /// The song that gets ready to follow.
    queued: ?usize = null,
    /// Songs in a row that couldn't be played.
    failures: usize = 0,
    songs: kit.ListState = .{ .rows = visible_rows, .scroll = .as_needed },
    /// The path of the selected song, to find it in another list.
    selected_path: [std.Io.Dir.max_path_bytes]u8 = undefined,
    selected_length: usize = 0,
    /// The user has moved the selection. Until then it follows the song that plays.
    has_selected: bool = false,
    sources: kit.ListState = .{ .rows = 2 },
    allow: bool = false,
    /// The question was there at the last tick.
    is_asking: bool = false,
    question_ms: u32 = 0,
    notice: Notice = .{},
    turn: f32 = 0,
    /// The lines that are too long.
    scroll: look.Scroll = .{},
    /// The other device played at the last tick.
    was_streaming: bool = false,
    is_front: bool = true,
    generation: u32 = 0,
    said_cut: bool = false,
    is_dirty: bool = true,
    shown: Shown = std.mem.zeroes(Shown),

    pub fn init(self: *Music, options: Options) void {
        self.* = .{
            .io = options.io,
            .library = options.library,
            .covers = options.covers,
            .playback = options.playback,
            .receiver = options.receiver,
            .phone_covers_path = options.phone_covers_path,
            .headphones = options.headphones,
            .mute = options.mute,
            .config_path = options.config_path,
            .settings_path = options.settings_path,
            .controls = options.controls,
            .may_invent = options.may_invent,
        };
        self.readSettings();
        if (self.controls) |*controls| {
            controls.levels = .of(&self.values);
            controls.saved = controls.levels;
            controls.refresh();
        }
        self.showLevels();
        self.readLook();
    }

    /// Shows the volume of the device. Read from there it is no change of the user, so it doesn't go into the file.
    fn showLevels(self: *Music) void {
        const controls = if (self.controls) |*has| has else return;
        controls.levels.put(&self.values);
        controls.levels.put(&self.kept);
    }

    /// Reads the settings of the system. When their file is there and can't be read, the values stay as they are.
    fn readSettings(self: *Music) void {
        const path = self.settings_path orelse return;
        self.kept = kit.settings.read(self.io, path) catch |err| return std.log.info("can't read {s}: {t}", .{ path, err });
        self.values = self.kept;
    }

    /// What the file of the look has, or nothing when it isn't there. One byte more than `max_look_file` says that it is too long.
    fn readLookFile(self: *const Music, path: []const u8, buffer: *[max_look_file + 1]u8) ![]const u8 {
        return kit.paths.readFile(self.io, .cwd(), path, buffer) catch |err| if (err == error.FileNotFound) "" else err;
    }

    /// The file has one line: look = record.
    fn readLook(self: *Music) void {
        const path = self.config_path orelse return;
        var buffer: [max_look_file + 1]u8 = undefined;
        const text = self.readLookFile(path, &buffer) catch |err| return std.log.info("can't read {s}: {t}", .{ path, err });
        var lines = std.mem.tokenizeAny(u8, kit.paths.wholeLines(text, max_look_file), "\r\n");
        while (lines.next()) |line| {
            var parts = std.mem.splitScalar(u8, line, '=');
            if (!std.mem.eql(u8, std.mem.trim(u8, parts.first(), " \t"), "look")) continue;
            self.look = std.meta.stringToEnum(Look, std.mem.trim(u8, parts.rest(), " \t")) orelse continue;
        }
    }

    /// A file that can't be read whole stays as it is, as nobody knows what would be lost.
    fn replaceLook(self: *const Music, path: []const u8) !void {
        var old: [max_look_file + 1]u8 = undefined;
        if ((try self.readLookFile(path, &old)).len > max_look_file) return error.FileTooBig;
        var buffer: [32]u8 = undefined;
        try kit.paths.replaceFile(self.io, path, std.fmt.bufPrint(&buffer, "look = {t}\n", .{self.look}) catch unreachable);
    }

    /// Keeps the look, or says that it failed.
    fn saveLook(self: *Music) void {
        const path = self.config_path orelse return;
        self.replaceLook(path) catch |err| {
            std.log.info("can't save {s}: {t}", .{ path, err });
            self.say(problem_ms, "The look isn't saved.", .{});
        };
    }

    fn say(self: *Music, for_ms: u32, comptime format: []const u8, arguments: anytype) void {
        var buffer: [400]u8 = undefined;
        const text = kit.utf8.cut(std.fmt.bufPrint(&buffer, format, arguments) catch buffer[0..], self.notice.buffer.len);
        @memcpy(self.notice.buffer[0..text.len], text);
        self.notice.length = text.len;
        self.notice.left_ms = kit.readingMs(text, for_ms);
        self.is_dirty = true;
    }

    /// Keeps a change of the volume, and takes over what another program has saved since. Returns false after saying that it failed.
    fn saveSettings(self: *Music) bool {
        const path = self.settings_path orelse return true;
        kit.settings.saveChanges(self.io, path, &self.kept, &self.values) catch |err| {
            std.log.info("can't save {s}: {t}", .{ path, err });
            self.say(problem_ms, "The volume isn't saved.", .{});
            return false;
        };
        if (self.controls) |*controls| controls.takeSaved(&self.values);
        self.showLevels();
        return true;
    }

    /// Whether the keys are for the other device.
    fn isRemote(self: *Music) bool {
        return self.source == .bluetooth and self.receiver.current() != null;
    }

    fn setSong(self: *Music, number: usize) void {
        self.song.set(self.library.entry(number), number);
        self.has_song = true;
        self.is_dirty = true;
        if (!self.has_selected) self.songs.selected = number;
    }

    /// Where the samples of a song come from.
    fn sourceOf(self: *const Music, number: usize, buffer: []u8) ?playback_module.Source {
        const entry = self.library.entry(number);
        if (self.is_sample) return .{ .tune = .{ .number = @intCast(number), .seconds = entry.seconds } };
        return .{ .file = self.library.pathOf(entry.path, buffer) orelse return null };
    }

    /// Mutes the other device. What came of it is told by workMute.
    fn muteDevice(self: *Music, reason: @FieldType(Music, "mute_reason")) void {
        self.mute_reason = reason;
        self.mute_told = .unknown;
        self.mute.set(true);
    }

    /// The songs from here play from now on, and another device stops.
    fn takeOver(self: *Music) void {
        self.source = .here;
        const device = self.receiver.current() orelse return;
        // One without keys can only be muted.
        if (device.isPlaying() and !self.receiver.control(.pause)) self.muteDevice(.song);
    }

    /// Plays a song from its start. One that can't be played is skipped by the next ticks.
    fn play(self: *Music, number: usize) void {
        if (number >= self.library.count()) return;
        self.setSong(number);
        self.takeOver();
        self.queued = null;
        var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const source = self.sourceOf(number, &buffer) orelse return self.skipBroken(number);
        if (!self.playback.play(source, self.song.entry.seconds)) self.say(problem_ms, "{s}", .{self.playback.problem orelse "The song can't be played."});
    }

    /// Says that a song can't be played, and plays the one after it.
    fn skipBroken(self: *Music, number: usize) void {
        self.failures += 1;
        if (self.failures >= max_failures) {
            self.failures = 0;
            self.playback.stop();
            return self.say(problem_ms, "{d} songs in a row can't be played.", .{max_failures});
        }
        self.say(problem_ms, "Music can't play {s}.", .{self.library.entry(number).title});
        if (number + 1 < self.library.count()) self.playAfterBroken(number + 1) else self.playback.stop();
    }

    /// Without the notice about the last one going away.
    fn playAfterBroken(self: *Music, number: usize) void {
        const notice = self.notice;
        self.play(number);
        if (self.playback.problem == null) self.notice = notice;
    }

    /// Gets the song after this one ready in time.
    fn queueNext(self: *Music, after: usize) void {
        const number = after + 1;
        if (number >= self.library.count()) return;
        var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const source = self.sourceOf(number, &buffer) orelse return;
        if (self.playback.queue(source)) self.queued = number;
    }

    fn toggle(self: *Music) void {
        if (self.isRemote()) {
            const device = self.receiver.current().?;
            // After the headphones were pulled out the music goes on from the speaker.
            if (self.mute.isMuted()) {
                self.mute.set(false);
                if (device.isPlaying()) return;
            }
            if (!self.receiver.control(if (device.isPlaying()) .pause else .play)) {
                self.say(problem_ms, "{s} takes no keys: use its own.", .{device.name.slice()});
            }
            return;
        }
        if (self.playback.is_playing) return self.playback.pause();
        if (self.playback.is_loaded) {
            self.takeOver();
            self.playback.goOn();
            if (self.playback.problem) |problem| self.say(problem_ms, "{s}", .{problem});
            return;
        }
        if (self.library.count() > 0) self.play(if (self.has_song) self.song.number orelse 0 else 0);
    }

    fn skip(self: *Music, forward: bool) void {
        if (self.isRemote()) {
            const device = self.receiver.current().?;
            if (!self.receiver.control(if (forward) .next else .previous)) self.say(problem_ms, "{s} takes no keys: use its own.", .{device.name.slice()});
            return;
        }
        if (!self.has_song) return;
        const number = self.song.number orelse return self.play(0);
        self.failures = 0;
        if (forward) {
            if (number + 1 < self.library.count()) self.play(number + 1) else self.say(notice_ms, "This is the last song.", .{});
        } else self.play(if (self.playback.positionMs() > restart_ms) number else number -| 1);
    }

    /// The volume of the system, as in Settings and with the orange keys.
    fn changeVolume(self: *Music, raise: bool) void {
        const before = self.values;
        self.values.change(.volume, raise);
        if (self.controls) |*controls| controls.apply(&before, &self.values);
        const is_saved = self.saveSettings();
        // The other looks show it all the time.
        if (is_saved and self.look == .minimal) self.say(notice_ms, "Volume {d}", .{self.values.volume});
    }

    /// The orange keys for the music, also while another app is in front.
    pub fn mediaKey(self: *Music, key: kit.Media) void {
        self.is_dirty = true;
        switch (key) {
            .play => self.toggle(),
            .next => self.skip(true),
            .previous => self.skip(false),
        }
    }

    fn openSongs(self: *Music) void {
        self.notice.left_ms = 0;
        self.has_selected = false;
        if (self.song.number) |number| self.songs.selected = number;
        self.songs.clamp(self.library.count());
        self.screen = .songs;
        if (self.library.is_cut and !self.said_cut) {
            self.said_cut = true;
            self.say(problem_ms, "There are too many songs. Only the first {d} are here.", .{self.library.count()});
        }
    }

    fn openSources(self: *Music) void {
        self.notice.left_ms = 0;
        self.sources.selected = @backingInt(self.source);
        self.screen = .sources;
    }

    fn handleQuestionKey(self: *Music, event: kit.KeyEvent) void {
        if (event.phase() != .press or self.question_ms < unready_ms) return;
        if (isKey(event, 'z', .left)) self.allow = false;
        if (isKey(event, 'c', .right)) self.allow = true;
        const answer = if (event.is(.esc)) false else if (event.is(.enter)) self.allow else return;
        self.receiver.answer(answer);
    }

    fn handlePlayerKey(self: *Music, event: kit.KeyEvent) kit.Action {
        if (isKey(event, 'f', .up)) self.changeVolume(true);
        if (isKey(event, 'x', .down)) self.changeVolume(false);
        if (event.phase() != .press) return .none;
        if (event.is(.esc)) return .back;
        if (isKey(event, 'z', .left)) self.skip(false);
        if (isKey(event, 'c', .right)) self.skip(true);
        if (event.is(.enter)) self.openSongs();
        if (isKey(event, 's', null)) self.openSources();
        if (isKey(event, 'v', null)) {
            self.look = self.look.after();
            self.say(notice_ms, "{s}", .{self.look.label()});
            self.saveLook();
        }
        return .none;
    }

    fn handleSongsKey(self: *Music, event: kit.KeyEvent) void {
        switch (self.songs.handleKey(event, self.library.count()) orelse return) {
            .select => self.has_selected = true,
            .cancel => self.screen = .player,
            .confirm => |number| {
                self.failures = 0;
                // The same song goes on where it is.
                if (number == self.song.number and self.playback.is_loaded) {
                    self.takeOver();
                    if (!self.playback.is_playing) self.toggle();
                } else self.play(number);
                self.screen = .player;
            },
        }
    }

    fn handleSourcesKey(self: *Music, event: kit.KeyEvent) void {
        switch (self.sources.handleKey(event, 2) orelse return) {
            .select => {},
            .cancel => self.screen = .player,
            .confirm => |row| if (row == 0) {
                self.source = .here;
                self.openSongs();
            } else if (self.receiver.current() != null) {
                self.receiver.disconnect();
            } else if (self.receiver.visible_left_ms != null) {
                self.receiver.stopVisible();
            } else {
                self.receiver.makeVisible();
            },
        }
    }

    pub fn handleKey(self: *Music, event: kit.KeyEvent) kit.Action {
        if (kit.Media.of(event)) |key| {
            self.mediaKey(key);
            return .none;
        }
        if (self.receiver.question != null) {
            self.handleQuestionKey(event);
            return .none;
        }
        if (event.phase() == .release) return .none;
        if (self.screen != .player and event.phase() == .press and isKey(event, ' ', .space)) {
            self.toggle();
            return .none;
        }
        switch (self.screen) {
            .player => {
                if (event.phase() == .press and isKey(event, ' ', .space)) self.toggle() else return self.handlePlayerKey(event);
            },
            .songs => self.handleSongsKey(event),
            .sources => self.handleSourcesKey(event),
        }
        return .none;
    }

    /// The system has changed the volume with the orange keys.
    pub fn levelChanged(self: *Music, level: kit.Level) void {
        var levels: kit.Levels = .of(&self.values);
        levels.follow(level);
        levels.put(&self.values);
        levels.put(&self.kept);
        if (self.controls) |*controls| {
            controls.levels = levels;
            controls.saved.follow(level);
        }
    }

    pub fn focused(self: *Music, on: bool) void {
        self.is_front = on;
        self.is_dirty = true;
        // Nobody could answer the question of a new device.
        if (!on) return self.receiver.stopVisible();
        self.readSettings();
        if (self.controls) |*controls| {
            controls.takeSaved(&self.values);
            controls.refresh();
        }
        self.showLevels();
    }

    /// Another list took the place of the last one: the songs have other numbers.
    fn followLibrary(self: *Music) void {
        self.generation = self.library.generation;
        self.is_dirty = true;
        if (self.has_song) self.song.number = self.library.find(self.song.path());
        if (self.queued != null) {
            self.playback.dropQueued();
            self.queued = null;
        }
        if (self.has_selected) if (self.library.find(self.selected_path[0..self.selected_length])) |number| {
            self.songs.selected = number;
        };
        if (!self.has_selected) if (self.song.number) |number| {
            self.songs.selected = number;
        };
        self.songs.clamp(self.library.count());
        // Before anything has played, the player shows the first song.
        if (!self.playback.is_loaded and self.song.number == null) {
            self.has_song = false;
            if (self.library.count() > 0) self.setSong(0);
        }
    }

    fn inventSongs(self: *Music) void {
        if (!self.may_invent or self.is_sample or self.library.isBusy() or self.library.count() > 0) return;
        self.is_sample = true;
        self.library.showSamples(&samples.songs);
    }

    fn workLibrary(self: *Music) void {
        if (!self.library.isBusy()) return;
        if (self.has_selected and self.songs.selected < self.library.count()) {
            const path = self.library.entry(self.songs.selected).path;
            @memcpy(self.selected_path[0..path.len], path);
            self.selected_length = path.len;
        }
        self.library.work();
        self.inventSongs();
        if (self.library.generation != self.generation) self.followLibrary();
    }

    fn workPlayback(self: *Music, elapsed_ms: u32) void {
        if (!self.playback.is_playing) return;
        const number = self.song.number;
        if (self.playback.wantsNext()) if (number) |at| self.queueNext(self.queued orelse at);
        switch (self.playback.work(elapsed_ms)) {
            .none => if (self.playback.positionMs() > 1000) {
                self.failures = 0;
            },
            .next => if (self.queued) |queued| {
                self.queued = null;
                self.setSong(queued);
                self.playback.seconds = self.song.entry.seconds;
            },
            .ended => self.is_dirty = true,
            .broken => if (number) |at| self.skipBroken(at),
            .next_broken => if (self.queued) |queued| {
                self.failures += 1;
                self.say(problem_ms, "Music can't play {s}.", .{self.library.entry(queued).title});
                // The one after it gets ready with the next tick, until the list ends.
                if (self.failures < max_failures) self.queueNext(queued);
            },
            .stopped => self.say(problem_ms, "{s}", .{self.playback.problem orelse ""}),
        }
    }

    fn workReceiver(self: *Music, elapsed_ms: u32) void {
        self.receiver.work(elapsed_ms);
        if (self.receiver.question == null) {
            self.question_ms = 0;
        } else if (!self.is_asking) {
            self.question_ms = 0;
            // Without a code nobody can tell whose device it is, so a quick Enter lets nobody in.
            self.allow = self.receiver.question.?.code != null;
        } else self.question_ms +|= elapsed_ms;
        self.is_asking = self.receiver.question != null;
        const device = self.receiver.current();
        const is_streaming = if (device) |each| each.isPlaying() else false;
        if (is_streaming and !self.was_streaming) {
            self.playback.pause();
            self.source = .bluetooth;
            // The user has started it over there, so it may be heard.
            self.mute.set(false);
        }
        if (device == null and self.source == .bluetooth) self.source = .here;
        // Without songs here, what the other device has says more than an empty list.
        if (device != null and self.library.count() == 0 and !self.library.isBusy()) self.source = .bluetooth;
        self.was_streaming = is_streaming;
        self.workMute(elapsed_ms);
    }

    /// Music says that it is quiet only once it is known.
    fn workMute(self: *Music, elapsed_ms: u32) void {
        // With the headphones back in, nothing comes from the speaker.
        if (self.mute.hasFailed() and self.mute_reason == .headphones and self.headphones.is_plugged == true) self.mute.set(false);
        self.mute.work(elapsed_ms);
        if (!self.mute.is_wanted or self.mute.result == .unknown or self.mute.result == self.mute_told) return;
        self.mute_told = self.mute.result;
        self.is_dirty = true;
        if (!self.was_streaming) return;
        switch (self.mute_reason) {
            .headphones => if (self.mute.isMuted())
                self.say(problem_ms, "The headphones are out. Press Space to go on.", .{})
            else
                self.say(problem_ms, "The headphones are out, but the sound may go on. Press Space, or pause it there.", .{}),
            .song => if (!self.mute.isMuted()) self.say(problem_ms, "The other device may still be heard. Pause it there.", .{}),
        }
    }

    fn dropPhoneCover(self: *Music) void {
        if (self.phone_file_length == 0) return;
        std.Io.Dir.cwd().deleteFile(self.io, self.phone_file[0..self.phone_file_length]) catch {};
        self.phone_file_length = 0;
    }

    /// Puts the picture that has come into a file of its own, for ffmpeg.
    fn keepPhoneCover(self: *Music) !void {
        self.dropPhoneCover();
        self.phone_covers +%= 1;
        const path = try std.fmt.bufPrint(&self.phone_file, "{s}-{d}.jpg", .{ self.phone_covers_path orelse return, self.phone_covers });
        var file = try std.Io.Dir.cwd().createFileAtomic(self.io, path, .{
            .permissions = if (builtin.os.tag == .windows) .default_file else .fromMode(0o600),
            .make_path = true,
            .replace = true,
        });
        defer file.deinit(self.io);
        try file.file.writeStreamingAll(self.io, self.phone.picture());
        try file.replace(self.io);
        self.phone_file_length = path.len;
        self.phone_cover_name.set(self.phone.name());
        self.is_dirty = true;
    }

    fn workPhoneCover(self: *Music, elapsed_ms: u32) void {
        const device = if (self.isRemote() and !self.receiver.is_sample) self.receiver.current() else null;
        const address = if (device) |each| phone_cover.addressOf(each.path.slice()) else null;
        if (address == null) self.dropPhoneCover();
        switch (self.phone.work(address, if (device) |each| each.cover.slice() else "", elapsed_ms)) {
            .cover => self.keepPhoneCover() catch |err| std.log.info("can't keep a cover: {t}", .{err}),
            .nothing, .no_cover => {},
        }
    }

    /// The song of the other device as one with a cover beside it, or null while there is none.
    fn remoteEntry(self: *Music) ?Entry {
        const device = self.receiver.current() orelse return null;
        const name = device.cover.slice();
        if (name.len == 0 or device.isUnnamed()) return null;
        var entry: Entry = .{ .path = "", .title = "", .artist = "", .album = "", .beside = "", .seconds = 0, .cover = .none, .cover_offset = 0, .cover_length = 0 };
        if (self.receiver.is_sample) {
            entry.cover = .drawn;
            entry.cover_offset = std.fmt.parseInt(u64, name, 10) catch return null;
        } else {
            // That of the song before stays until the next one is here, but isn't shown.
            if (self.phone_file_length == 0 or !std.mem.eql(u8, name, self.phone_cover_name.slice())) return null;
            entry.beside = self.phone_file[0..self.phone_file_length];
        }
        return entry;
    }

    /// The song on the screen, for its cover.
    fn playingEntry(self: *Music) ?Entry {
        if (self.isRemote()) return self.remoteEntry();
        return if (self.has_song) self.song.entry else null;
    }

    fn workHeadphones(self: *Music, elapsed_ms: u32) void {
        if (!self.headphones.work(elapsed_ms)) return;
        if (self.playback.is_playing) {
            self.playback.pause();
            self.say(problem_ms, "The headphones are out, so the music is paused.", .{});
        } else if (self.was_streaming) {
            self.muteDevice(.headphones);
        }
    }

    fn visibleSongs(self: *const Music, buffer: *[visible_rows]Entry) []Entry {
        const count = self.library.count();
        const first = self.songs.first(count);
        const shown = @min(visible_rows, count - first);
        for (buffer[0..shown], first..) |*entry, number| entry.* = self.library.entry(number);
        return buffer[0..shown];
    }

    fn isMoving(self: *const Music) bool {
        return self.playback.is_playing or self.was_streaming;
    }

    fn whatIsShown(self: *Music) Shown {
        const device = self.receiver.current();
        return .{
            .generation = self.library.generation,
            .progress = if (self.library.count() == 0) self.library.progress() else 0,
            .is_reading = self.library.isBusy(),
            .state = self.receiver.state,
            .visible_seconds = if (self.receiver.visible_left_ms) |left| left / 1000 + 1 else 0,
            .has_question = self.receiver.question != null,
            .has_device = device != null,
            .is_playing = self.isMoving(),
            .song_ms = if (device) |each| each.length_ms else 0,
        };
    }

    pub fn tickInterval(self: *const Music) ?u32 {
        var interval: u32 = if (!self.isMoving()) idle_ms else if (self.is_front) moving_ms else hidden_ms;
        if (self.library.interval()) |wanted| interval = @min(interval, wanted);
        interval = @min(interval, self.receiver.interval());
        if (self.controls) |*controls| if (controls.pollInterval()) |wanted| {
            interval = @min(interval, wanted);
        };
        if (self.covers.isBusy() or self.mute.isBusy()) interval = @min(interval, 50);
        if (self.phone.interval()) |wanted| interval = @min(interval, wanted);
        // Lines of different lengths move at moments of their own.
        if (self.is_front) if (self.scroll.tickInterval()) |wanted| {
            interval = @min(interval, @max(wanted, scroll_ms));
        };
        if (self.notice.left_ms > 0) interval = @min(interval, moving_ms);
        return interval;
    }

    pub fn tick(self: *Music, elapsed_ms: u32) void {
        self.workPlayback(elapsed_ms);
        self.workHeadphones(elapsed_ms);
        self.workReceiver(elapsed_ms);
        self.workPhoneCover(elapsed_ms);
        self.workLibrary();
        if (self.controls) |*controls| {
            controls.poll();
            self.showLevels();
            if (controls.recallRefused(&self.kept)) {
                self.say(problem_ms, "The volume couldn't be changed.", .{});
                _ = self.saveSettings();
            }
        }
        if (self.notice.left_ms > 0) {
            self.notice.left_ms -|= elapsed_ms;
            if (self.notice.left_ms == 0) self.is_dirty = true;
        }
        if (self.isMoving()) {
            self.turn = @mod(self.turn + @as(f32, @floatFromInt(elapsed_ms)) * turn_per_ms, std.math.tau);
            self.is_dirty = true;
        }
        // Covers are for the eye only.
        if (self.is_front) {
            if (self.scroll.tick(elapsed_ms)) self.is_dirty = true;
            var rows: [visible_rows]Entry = undefined;
            const playing = self.playingEntry();
            if (self.covers.work(if (playing) |*entry| entry else null, if (self.screen == .songs) self.visibleSongs(&rows) else &.{})) self.is_dirty = true;
        }
    }

    /// Whether the last tick changed what the screen shows. See kit/app.zig.
    pub fn changed(self: *Music) bool {
        const now = self.whatIsShown();
        defer self.shown = now;
        defer self.is_dirty = false;
        return self.is_dirty or !std.meta.eql(now, self.shown);
    }

    /// Starts to read the songs and to listen for other devices.
    pub fn begin(self: *Music, environment: *const std.process.Environ.Map) void {
        self.library.start();
        self.inventSongs();
        self.followLibrary();
        self.receiver.start(environment);
    }

    /// Ends the sound, and puts everything back that was changed.
    pub fn close(self: *Music) void {
        self.playback.stop();
        // Before its sound is turned on again. One without keys plays on.
        if (self.receiver.current()) |device| if (device.isPlaying()) {
            _ = self.receiver.control(.pause);
        };
        self.receiver.close();
        self.phone.close();
        self.dropPhoneCover();
        self.mute.close();
        self.covers.close();
        self.library.close();
        self.headphones.close();
        if (self.controls) |*controls| controls.finish();
    }

    fn nowPlaying(self: *Music) look.Now {
        const size = self.look.coverSize();
        if (self.isRemote()) {
            const device = self.receiver.current().?;
            const remote = self.remoteEntry();
            // What the player tells is about another song then.
            const is_unnamed = device.isUnnamed();
            const title = if (is_unnamed) "Another App" else if (!device.title.isEmpty()) device.title.slice() else if (!device.app.isEmpty()) device.app.slice() else "Music";
            return .{
                .title = title,
                .artist = if (is_unnamed) "" else device.artist.slice(),
                .position_ms = if (is_unnamed) device.unnamed_ms else device.position_ms,
                .seconds = if (is_unnamed) 0 else @intCast(@min(device.length_ms / 1000, std.math.maxInt(u32))),
                .is_playing = device.isPlaying(),
                .turn = self.turn,
                .volume = self.values.volume,
                .is_muted = self.values.mute or self.mute.isMuted(),
                .device = if (device.name.isEmpty()) "Another Device" else device.name.slice(),
                .art = if (remote) |*each| self.covers.ofPlayer(each, size) else .{},
                .scroll = &self.scroll,
            };
        }
        const entry = &self.song.entry;
        const next = if (self.song.number) |number| number + 1 else 0;
        return .{
            .title = entry.title,
            .artist = if (entry.artist.len > 0) entry.artist else "Unknown Artist",
            .position_ms = self.playback.positionMs(),
            .seconds = entry.seconds,
            .is_playing = self.playback.is_playing,
            .turn = self.turn,
            .volume = self.values.volume,
            .is_muted = self.values.mute,
            .next = if (next < self.library.count()) self.library.entry(next).title else "",
            .art = self.covers.ofPlayer(entry, size),
            .scroll = &self.scroll,
        };
    }

    /// Why there is no song to show, on two lines.
    fn drawEmpty(self: *const Music, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        (covers_module.Art{}).draw(canvas, .{ .x = 140, .y = 36, .w = 40, .h = 40 }, theme);
        var buffer: [48]u8 = undefined;
        if (self.library.isBusy()) {
            const count = self.library.progress();
            drawCentred(canvas, 92, "Reading the Songs", theme.name);
            return if (count > 0) drawCentred(canvas, 108, std.fmt.bufPrint(&buffer, "{d} So Far", .{count}) catch "", theme.text);
        }
        drawCentred(canvas, 92, if (self.library.is_missing) "There is no folder of music." else "There are no songs yet.", theme.name);
        drawCentred(canvas, 108, "Put music in the folder Music.", theme.text);
        drawCentred(canvas, 124, "Or press S for Bluetooth.", theme.text);
    }

    fn drawSong(self: *Music, canvas: *kit.Canvas, theme: *const kit.Theme, y: i32, number: usize) void {
        const entry = self.library.entry(number);
        const selected = number == self.songs.selected;
        const ink = if (selected) theme.text_on_main else theme.text;
        look.fill(canvas, 4, y, 308, song_step - 1, if (selected) theme.main else theme.tile);
        self.covers.ofList(&entry).draw(canvas, .{ .x = 4, .y = y, .w = covers_module.small, .h = covers_module.small }, theme);
        const cells = 26;
        const left = 45;
        const artist = if (entry.artist.len > 0) entry.artist else "Unknown Artist";
        if (selected) {
            look.text(canvas, &self.scroll, left, y + 5, cells, entry.title, ink);
            look.text(canvas, &self.scroll, left, y + 19, cells, artist, ink);
        } else for ([_][]const u8{ entry.title, artist }, [_]kit.Color{ theme.name, ink }, [_]i32{ 5, 19 }) |text, color, down| {
            kit.drawMarqueeLine(canvas, left, y + down, cells * kit.mono.advance, text, 0, color);
        }
        var buffer: [16]u8 = undefined;
        if (entry.seconds > 0) kit.mono.drawRightAligned(canvas, 306, y + 12, look.time(&buffer, entry.seconds), ink);
        if (self.source == .here and self.song.number == number) look.mark(canvas, 258, y + 12, self.playback.is_playing, if (selected) theme.text_on_main else theme.highlight);
    }

    fn drawSongs(self: *Music, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const count = self.library.count();
        if (count == 0) return self.drawEmpty(canvas, theme);
        const first = self.songs.first(count);
        for (first..@min(first + visible_rows, count), 0..) |number, row| self.drawSong(canvas, theme, 21 + @as(i32, @intCast(row)) * song_step, number);
        if (count <= visible_rows) return;
        const room: usize = visible_rows * song_step - 1;
        const h = @max(8, room * visible_rows / count);
        look.fill(canvas, 316, @intCast(21 + (room - h) * first / (count - visible_rows)), 2, @intCast(h), theme.main);
    }

    /// What the state of Bluetooth means and what Enter does, on two lines.
    fn bluetoothWords(self: *Music, buffer: *[96]u8) [2][]const u8 {
        if (self.receiver.problem) |problem| return .{ problem, "Enter tries it again." };
        if (self.receiver.current()) |device| {
            var name: [96]u8 = undefined;
            const shown = kit.fit(device.name.slice(), 24, .{}, &name);
            return .{ std.fmt.bufPrint(buffer, "{s} plays here.", .{shown}) catch "A device plays here.", "Enter disconnects it." };
        }
        if (self.receiver.visible_left_ms != null) {
            var name: [96]u8 = undefined;
            const shown = kit.fit(self.receiver.name.slice(), 26, .{}, &name);
            return .{ "On the other device, open Bluetooth", std.fmt.bufPrint(buffer, "and choose {s}.", .{shown}) catch "and choose this one." };
        }
        return switch (self.receiver.state) {
            .ready => .{ "A phone, laptop or tablet can play", "its music here over Bluetooth." },
            .asking => .{ "Looking for Bluetooth", "" },
            .no_service => .{ "Bluetooth isn't there.", "Its service isn't running." },
            .no_access => .{ "You may not use Bluetooth here.", "The group bluetooth may." },
            .no_adapter => .{ "This device has no Bluetooth.", "" },
            .off => .{ "Bluetooth is off.", "Turn it on to receive music." },
            .blocked => .{ "Bluetooth is blocked.", "A switch or rfkill has turned it off." },
            .no_audio => .{ "Bluetooth can't play sound now.", "WirePlumber has to run for that." },
        };
    }

    fn drawSources(self: *Music, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        var count_buffer: [32]u8 = undefined;
        var state_buffer: [96]u8 = undefined;
        const count = self.library.count();
        const songs = std.fmt.bufPrint(&count_buffer, "{d} Song{s}", .{ count, if (count == 1) "" else "s" }) catch "";
        const state: []const u8 = if (self.receiver.current()) |device|
            kit.fit(device.name.slice(), 20, .{}, &state_buffer)
        else if (self.receiver.visible_left_ms) |left| visible: {
            var time_buffer: [16]u8 = undefined;
            break :visible std.fmt.bufPrint(&state_buffer, "Visible {s}", .{look.time(&time_buffer, (left + 999) / 1000)}) catch "Visible";
        } else switch (self.receiver.state) {
            // Nothing plays over it. Whether the radio is on is said below.
            .ready => "Not Connected",
            .off, .blocked => "Off",
            .asking => "",
            else => "Not There",
        };
        for ([_][2][]const u8{ .{ "Songs Here", songs }, .{ "Bluetooth", state } }, 0..) |row, index| {
            const y = 22 + @as(i32, @intCast(index)) * 26;
            const selected = index == self.sources.selected;
            look.fill(canvas, 4, y, 312, 25, if (selected) theme.main else theme.tile);
            const ink = if (selected) theme.text_on_main else theme.name;
            kit.mono.draw(canvas, 28, y + 9, row[0], ink);
            kit.mono.drawRightAligned(canvas, 308, y + 9, row[1], if (selected) ink else theme.text);
            if (index == @backingInt(self.source)) look.mark(canvas, 11, y + 9, self.isMoving(), if (selected) ink else theme.highlight);
        }
        if (self.receiver.question != null) return;
        var buffer: [96]u8 = undefined;
        const words = self.bluetoothWords(&buffer);
        drawCentred(canvas, 96, words[0], theme.name);
        drawCentred(canvas, 112, words[1], if (self.receiver.visible_left_ms != null) theme.highlight else theme.text);
    }

    fn drawQuestion(self: *const Music, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const question = &self.receiver.question.?;
        look.fill(canvas, 4, 80, 312, 72, theme.tile);
        look.fill(canvas, 4, 80, 312, 1, theme.highlight);
        var name_buffer: [96]u8 = undefined;
        var buffer: [160]u8 = undefined;
        // The whole question fits, and what is cut is the name.
        const name = kit.fit(question.name.slice(), 18, .{}, &name_buffer);
        kit.mono.draw(canvas, 12, 88, std.fmt.bufPrint(&buffer, "Let {s} play music here?", .{name}) catch "Let a device play music here?", theme.name);
        var code: [7]u8 = undefined;
        const words = if (question.codeText(&code)) |text| std.fmt.bufPrint(&buffer, "It must show the code {s} too.", .{text}) catch unreachable else "It shows no code. Is it yours?";
        kit.mono.draw(canvas, 12, 103, words, theme.text);
        var x: i32 = 12;
        for ([_][]const u8{ "No", "Allow" }, [_]bool{ false, true }) |answer, is_yes| {
            const w = kit.mono.measure(answer) + 16;
            const selected = is_yes == self.allow;
            look.fill(canvas, x, 124, w, 20, if (selected) theme.main else theme.background);
            kit.mono.draw(canvas, x + 8, 130, answer, if (selected) theme.text_on_main else theme.name);
            x += w + 8;
        }
    }

    /// Draws all that is between the bars.
    fn drawContent(self: *Music, canvas: *kit.Canvas, _: kit.Rect, theme: *const kit.Theme) void {
        switch (self.screen) {
            .player => if (self.isRemote() or self.has_song) {
                const now = self.nowPlaying();
                self.scroll.begin(&.{ @tagName(self.look), now.title, now.artist, now.device orelse "", now.next });
                self.look.draw(&now, canvas, theme);
            } else {
                self.scroll.begin(&.{});
                self.drawEmpty(canvas, theme);
            },
            .songs => {
                const is_there = self.songs.selected < self.library.count();
                self.scroll.begin(&.{ "songs", if (is_there) self.library.entry(self.songs.selected).path else "" });
                self.drawSongs(canvas, theme);
            },
            .sources => {
                self.scroll.begin(&.{});
                self.drawSources(canvas, theme);
            },
        }
        if (self.receiver.question != null) return self.drawQuestion(canvas, theme);
        if (self.notice.left_ms > 0) drawNotice(canvas, theme, self.notice.text());
    }

    fn hints(self: *Music, ui: *kit.Ui) void {
        if (self.receiver.question != null) return ui.hints(&.{ .{ .key = "Z/C", .action = "Move" }, .{ .key = "Ent", .action = "Choose" }, .{ .key = "Esc", .action = "No" } });
        const is_playing = if (self.isRemote()) self.was_streaming and !self.mute.isMuted() else self.playback.is_playing;
        const pause = if (is_playing) "Pause" else "Play";
        switch (self.screen) {
            .player => {
                if (!self.isRemote() and !self.has_song) {
                    ui.hints(&.{ .{ .key = "S", .action = "Source" }, .{ .key = "Esc", .action = "Back" } });
                    return ui.help(&.{.{ .key = "F/X", .action = "Volume" }});
                }
                // The help has the rest.
                ui.tightHints();
                ui.hints(&.{ .{ .key = "Spc", .action = pause }, .{ .key = "Z/C", .action = "Skip" }, .{ .key = "Ent", .action = "Songs" }, .{ .key = "S", .action = "Source" } });
                ui.help(&.{ .{ .key = "F/X", .action = "Volume" }, .{ .key = "V", .action = "Look" }, .{ .key = "Esc", .action = "Back" } });
            },
            .songs => {
                ui.tightHints();
                if (self.library.count() > 0) ui.hints(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Play" }, .{ .key = "Spc", .action = pause } });
                ui.hint("Esc", "Back");
            },
            .sources => {
                const enter: []const u8 = if (self.sources.selected == 0)
                    "Choose"
                else if (self.receiver.current() != null or self.receiver.visible_left_ms != null)
                    "Stop"
                else if (self.receiver.state == .ready) "Receive" else "";
                ui.hint("F/X", "Move");
                if (enter.len > 0) ui.hint("Ent", enter);
                ui.hint("Esc", "Back");
            },
        }
    }

    pub fn view(self: *Music, ui: *kit.Ui) void {
        ui.title(switch (self.screen) {
            .player => "Music",
            .songs => "Music / Songs",
            .sources => "Music / Source",
        });
        self.hints(ui);
        // Every pixel between the bars is drawn here.
        _ = ui.root().padding(.none);
        ui.add(ui.paint(self, drawContent).grow().fillWidth());
    }

    /// The whole frame, for the snapshots and tests, which draw the app outside the runtime.
    pub fn render(self: *Music, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

/// The pictures of the documentation, all with invented songs and an invented device.
pub const Example = enum {
    cassette,
    record,
    minimal,
    paused,
    remote_cassette,
    remote_record,
    remote_minimal,
    /// Long names, a second and a half after the song has started.
    long_cassette,
    long_record,
    long_minimal,
    songs,
    sources,
    visible,
    question,
    empty,
    no_cover,
};

// Large, so not on the stack.
var example_library: library_module.Storage = undefined;
var example_covers: covers_module.Storage = undefined;

/// Puts the app in the state of a picture, without files, sound or a bus.
pub fn showExample(music: *Music, io: std.Io, example: Example) void {
    music.init(.{
        .io = io,
        .library = .{ .io = io, .storage = &example_library, .root = "" },
        .covers = .{ .io = io, .storage = &example_covers, .root = "" },
        .playback = .init(.{ .io = io, .rate = 48000, .choice = .off }),
        .receiver = .{ .io = io, .is_sample = true },
        .headphones = .{ .io = io },
        .mute = .{ .io = io, .wpctl = null, .is_sample = true },
        .may_invent = true,
    });
    music.values.volume = 60;
    music.receiver.work(0);
    if (example == .empty) {
        return music.library.showSamples(&.{});
    }
    music.inventSongs();
    music.followLibrary();
    music.play(if (example == .no_cover) samples.songs.len - 1 else 2);
    music.playback.placeAt(72_000);
    music.look = switch (example) {
        .record, .remote_record, .long_record => .record,
        .minimal, .remote_minimal, .long_minimal, .paused => .minimal,
        else => .cassette,
    };
    switch (example) {
        .paused => music.playback.pause(),
        .remote_cassette, .remote_record, .remote_minimal => {
            sample_device.connect(&music.receiver);
            music.receiver.devices[0].position_ms = 14_000;
            music.workReceiver(0);
        },
        .long_cassette, .long_record, .long_minimal => {
            sample_device.connect(&music.receiver);
            const device = &music.receiver.devices[0];
            device.name.set("Sample Phone with a Long Name");
            device.title.set("A Garden Made of Glass and Afternoon Light (Live)");
            device.artist.set("Nora Vale and the Greenhouse Orchestra");
            device.position_ms = 71_000;
            music.workReceiver(0);
        },
        .songs => music.openSongs(),
        .sources => music.openSources(),
        .visible, .question => {
            music.openSources();
            music.sources.selected = 1;
            music.receiver.makeVisible();
            music.workReceiver(if (example == .visible) 2000 else 3000);
        },
        else => {},
    }
    music.turn = @mod(3.3 * 2.2, std.math.tau);
    var rows: [visible_rows]Entry = undefined;
    const playing = music.playingEntry();
    while (music.covers.work(if (playing) |*entry| entry else null, if (music.screen == .songs) music.visibleSongs(&rows) else &.{})) {}
}

// Large, so not on the stack.
var test_music: Music = undefined;
var test_canvas: kit.Canvas = .{};

fn press(key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    defer _ = test_music.handleKey(.{ .key = key, .down = false });
    return test_music.handleKey(.{ .key = key, .down = true });
}

fn tap(letters: []const u8) void {
    for (letters) |letter| std.debug.assert(press(.{ .character = letter }) == .none);
}

fn passTime(ms: u32) void {
    for (0..ms / 100) |_| test_music.tick(100);
}

fn expectSong(title: []const u8, is_playing: bool) !void {
    const now = test_music.nowPlaying();
    try std.testing.expectEqualStrings(title, now.title);
    try std.testing.expectEqual(is_playing, now.is_playing);
}

/// The sample songs, before anything has played.
fn startSamples() void {
    showExample(&test_music, std.testing.io, .empty);
    test_music.inventSongs();
    test_music.followLibrary();
}

test "the keys of the player" {
    startSamples();
    try expectSong("Paper Lanterns", false);
    try std.testing.expectEqual(idle_ms, test_music.tickInterval());
    tap(" ");
    passTime(2000);
    try expectSong("Paper Lanterns", true);
    try std.testing.expectEqual(moving_ms, test_music.tickInterval());
    // Back at the first song starts it again, and early in the second goes to the first.
    tap("c");
    try expectSong("Low Tide", true);
    passTime(1000);
    tap("z");
    try expectSong("Paper Lanterns", true);
    // After three seconds it starts the same song again.
    tap("c");
    passTime(4000);
    tap("z");
    try expectSong("Low Tide", true);
    try std.testing.expectEqual(0, test_music.playback.positionMs());
    passTime(500);
    tap(" ");
    const position = test_music.playback.positionMs();
    passTime(3000);
    try expectSong("Low Tide", false);
    try std.testing.expectEqual(position, test_music.playback.positionMs());
    tap("vF");
    try std.testing.expectEqual(Look.record, test_music.look);
    try std.testing.expectEqual(70, test_music.values.volume);
    try std.testing.expectEqualStrings("Record", test_music.notice.text());
    tap("vx");
    try std.testing.expectEqualStrings("Volume 60", test_music.notice.text());
    tap("v");
    try std.testing.expectEqual(Look.cassette, test_music.look);
    // The end of the list.
    _ = press(.{ .named = .enter });
    for (0..20) |_| tap("x");
    _ = press(.{ .named = .enter });
    try expectSong("Kitchen Tape", true);
    tap("c");
    try expectSong("Kitchen Tape", true);
    try std.testing.expect(press(.{ .named = .esc }) == .back);
    test_music.close();
}

test "the list of songs plays, and goes on with the one that is paused" {
    startSamples();
    tap(" ");
    passTime(5000);
    tap(" ");
    _ = press(.{ .named = .enter });
    try std.testing.expect(test_music.screen == .songs);
    _ = press(.{ .named = .enter });
    try expectSong("Paper Lanterns", true);
    try std.testing.expect(test_music.screen == .player and test_music.playback.positionMs() > 4000);
    _ = press(.{ .named = .enter });
    tap("xx ");
    try expectSong("Paper Lanterns", false);
    _ = press(.{ .named = .esc });
    // The selection starts at the song that plays each time.
    _ = press(.{ .named = .enter });
    try std.testing.expectEqual(0, test_music.songs.selected);
    tap("xx");
    _ = press(.{ .named = .enter });
    try expectSong("Night Bus", true);
    test_music.close();
}

test "a song follows the last one, and the list ends" {
    startSamples();
    test_music.play(6);
    test_music.playback.stop();
    // A short song in place of the real one, which is minutes long.
    try std.testing.expect(test_music.playback.play(.{ .tune = .{ .number = 1, .seconds = 1 } }, 1));
    passTime(2000);
    try expectSong("Kitchen Tape", true);
    try std.testing.expectEqual(154, test_music.playback.seconds);
    try std.testing.expect(!test_music.playback.has_queued);
    test_music.close();
}

test "nothing is drawn while the music is paused" {
    startSamples();
    passTime(1000);
    while (test_music.covers.isBusy()) test_music.tick(1);
    _ = test_music.changed();
    for (0..5) |_| {
        test_music.tick(idle_ms);
        try std.testing.expect(!test_music.changed());
    }
    tap(" ");
    test_music.tick(100);
    try std.testing.expect(test_music.changed());
    // In the background it ticks less often, as only the sound goes on.
    test_music.focused(false);
    try std.testing.expectEqual(hidden_ms, test_music.tickInterval());
    test_music.close();
}

test "another device takes over, gets the keys, and gives back" {
    startSamples();
    tap(" ");
    passTime(1000);
    sample_device.connect(&test_music.receiver);
    passTime(100);
    try expectSong("Glass Garden", true);
    try std.testing.expect(!test_music.playback.is_playing);
    try std.testing.expectEqualStrings("Sample Laptop", test_music.nowPlaying().device.?);
    tap("c");
    try expectSong("Field Notes", true);
    tap(" ");
    passTime(100);
    try expectSong("Field Notes", false);
    tap(" ");
    passTime(100);
    // A song from the list pauses the other device.
    _ = press(.{ .named = .enter });
    _ = press(.{ .named = .enter });
    passTime(100);
    try expectSong("Paper Lanterns", true);
    try std.testing.expect(!test_music.receiver.current().?.isPlaying());
    // It starts again over there.
    _ = test_music.receiver.control(.play);
    passTime(100);
    try expectSong("Field Notes", true);
    // Enter on its source disconnects it, and the song from here is where it was.
    tap("s");
    try std.testing.expectEqual(1, test_music.sources.selected);
    _ = press(.{ .named = .enter });
    passTime(100);
    try expectSong("Paper Lanterns", false);
    test_music.close();
}

test "a connected device shows without songs here, and sound without a name says so" {
    showExample(&test_music, std.testing.io, .empty);
    sample_device.connect(&test_music.receiver);
    const device = &test_music.receiver.devices[0];
    device.status = .paused;
    device.is_streaming = false;
    passTime(100);
    try expectSong("Glass Garden", false);
    device.is_streaming = true;
    device.began_later = true;
    passTime(3000);
    try expectSong("Another App", true);
    try std.testing.expectEqual(0, test_music.nowPlaying().seconds);
    device.status = .playing;
    device.title.set("");
    device.app.set("Clips");
    passTime(100);
    try expectSong("Clips", true);
    test_music.close();
}

test "the orange keys control what plays, also from the background" {
    startSamples();
    try std.testing.expect(press(.{ .named = .play }) == .none);
    try expectSong("Paper Lanterns", true);
    _ = press(.{ .named = .next });
    try expectSong("Low Tide", true);
    // On every screen.
    _ = press(.{ .named = .enter });
    _ = press(.{ .named = .previous });
    try expectSong("Paper Lanterns", true);
    test_music.focused(false);
    test_music.mediaKey(.play);
    try expectSong("Paper Lanterns", false);
    sample_device.connect(&test_music.receiver);
    passTime(100);
    test_music.mediaKey(.next);
    try expectSong("Field Notes", true);
    test_music.mediaKey(.play);
    passTime(100);
    try expectSong("Field Notes", false);
    test_music.close();
}

test "a long title scrolls also while it is paused, and not in the background" {
    showExample(&test_music, std.testing.io, .long_minimal);
    test_music.toggle();
    test_music.workReceiver(0);
    // Without ffmpeg on this computer it says so, and moves until the notice has gone.
    test_music.notice.left_ms = 0;
    const theme = kit.BuiltInTheme.default.load();
    test_music.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    try std.testing.expect(test_music.scroll.count > 0);
    _ = test_music.changed();
    test_music.tick(100);
    // It rests at its start.
    try std.testing.expect(!test_music.changed());
    test_music.tick(1000);
    try std.testing.expect(test_music.changed());
    try std.testing.expect(test_music.tickInterval().? < moving_ms);
    test_music.focused(false);
    try std.testing.expectEqual(idle_ms, test_music.tickInterval());
    test_music.close();
}

test "the cover of a phone is kept in one file, and gone at the end" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{ .iterate = true });
    defer directory.cleanup();
    var buffer: [128]u8 = undefined;
    startSamples();
    sample_device.connect(&test_music.receiver);
    passTime(100);
    test_music.phone_covers_path = try std.fmt.bufPrint(&buffer, ".zig-cache/tmp/{s}/covers/phone-cover", .{directory.sub_path});
    test_music.receiver.is_sample = false;
    const device = test_music.receiver.current().?;
    for ([_][]const u8{ "1000006", "1000007" }) |name| {
        device.cover.set(name);
        // The one of the song before isn't shown.
        try std.testing.expectEqual(null, test_music.remoteEntry());
        @memcpy(test_music.phone.name_buffer[0..name.len], name);
        test_music.phone.name_length = name.len;
        @memcpy(test_music.phone.picture_buffer[0..4], "jpeg");
        test_music.phone.picture_length = 4;
        try test_music.keepPhoneCover();
        var bytes: [8]u8 = undefined;
        try std.testing.expectEqualStrings("jpeg", try std.Io.Dir.cwd().readFile(io, test_music.remoteEntry().?.beside, &bytes));
    }
    var folder = try directory.dir.openDir(io, "covers", .{ .iterate = true });
    defer folder.close(io);
    var entries = folder.iterate();
    try std.testing.expectEqualStrings("phone-cover-2.jpg", (try entries.next(io)).?.name);
    try std.testing.expectEqual(null, try entries.next(io));
    test_music.receiver.is_sample = true;
    test_music.close();
    entries = folder.iterate();
    try std.testing.expectEqual(null, try entries.next(io));
}

test "a new device is asked about, and no key from before answers" {
    startSamples();
    tap("sx");
    _ = press(.{ .named = .enter });
    try std.testing.expect(test_music.receiver.visible_left_ms != null);
    passTime(3100);
    try std.testing.expect(test_music.receiver.question != null);
    // The question has just come up.
    _ = press(.{ .named = .enter });
    try std.testing.expect(test_music.receiver.question != null);
    passTime(700);
    tap("z");
    _ = press(.{ .named = .enter });
    try std.testing.expect(test_music.receiver.question == null);
    passTime(5000);
    try std.testing.expectEqual(null, test_music.receiver.current());
    // It is stopped, and asked for again: this time it may play.
    _ = press(.{ .named = .enter });
    try std.testing.expectEqual(null, test_music.receiver.visible_left_ms);
    _ = press(.{ .named = .enter });
    passTime(4000);
    _ = press(.{ .named = .enter });
    passTime(1000);
    try expectSong("Glass Garden", true);
    try std.testing.expectEqual(null, test_music.receiver.visible_left_ms);
    test_music.close();
}

test "nobody sees this device once the app is out of the front" {
    startSamples();
    tap("sx");
    _ = press(.{ .named = .enter });
    passTime(3500);
    try std.testing.expect(test_music.receiver.question != null);
    test_music.focused(false);
    try std.testing.expect(test_music.receiver.question == null and test_music.receiver.visible_left_ms == null);
    test_music.close();
}

test "pulling the headphones out pauses a song and mutes another device" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [128]u8 = undefined;
    startSamples();
    test_music.headphones.stand_in = try std.fmt.bufPrint(&buffer, ".zig-cache/tmp/{s}/jack", .{directory.sub_path});
    try directory.dir.writeFile(io, .{ .sub_path = "jack", .data = "1" });
    tap(" ");
    passTime(500);
    try expectSong("Paper Lanterns", true);
    try directory.dir.writeFile(io, .{ .sub_path = "jack", .data = "0" });
    passTime(100);
    try expectSong("Paper Lanterns", false);
    // Going on is from the speaker, as the user asked for it.
    tap(" ");
    passTime(500);
    try expectSong("Paper Lanterns", true);

    try directory.dir.writeFile(io, .{ .sub_path = "jack", .data = "1" });
    sample_device.connect(&test_music.receiver);
    passTime(500);
    try directory.dir.writeFile(io, .{ .sub_path = "jack", .data = "0" });
    passTime(100);
    try std.testing.expect(test_music.mute.isMuted() and test_music.nowPlaying().is_muted);
    try std.testing.expectEqualStrings("The headphones are out. Press Space to go on.", test_music.notice.text());
    tap(" ");
    try std.testing.expect(!test_music.mute.isMuted());
    try expectSong("Glass Garden", true);
    test_music.close();
    // Leaving stops the sound over there too, if that device takes keys.
    try std.testing.expect(!test_music.receiver.current().?.isPlaying());
}

test "without a confirmed mute Music says that the sound may go on" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var wpctl: @import("stream_mute.zig").FakeWpctl = undefined;
    try wpctl.init(" 72. bluez_input.00_00_5E_00_53_01.2\n");
    defer wpctl.directory.cleanup();
    try wpctl.write("broken", "");
    try wpctl.write("jack", "1");
    var buffer: [128]u8 = undefined;
    startSamples();
    test_music.headphones.stand_in = try std.fmt.bufPrint(&buffer, ".zig-cache/tmp/{s}/jack", .{wpctl.directory.sub_path});
    test_music.mute = .{ .io = io, .wpctl = wpctl.path() };
    sample_device.connect(&test_music.receiver);
    passTime(500);
    try wpctl.write("jack", "0");
    const settle = struct {
        fn until(result: @FieldType(StreamMute, "result")) !void {
            for (0..2000) |_| {
                passTime(100);
                if (test_music.mute.is_wanted and test_music.mute.result == result) return;
                std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
            }
            return error.TestUnexpectedResult;
        }
    };
    try settle.until(.failed);
    try std.testing.expectEqualStrings("The headphones are out, but the sound may go on. Press Space, or pause it there.", test_music.notice.text());
    try std.testing.expect(!test_music.nowPlaying().is_muted);
    // It keeps trying, and says so once it is quiet.
    try wpctl.remove("broken");
    try settle.until(.done);
    try std.testing.expect(test_music.nowPlaying().is_muted);
    try std.testing.expectEqualStrings("The headphones are out. Press Space to go on.", test_music.notice.text());
    test_music.close();
    try std.testing.expect(!test_music.mute.may_be_muted);
    try std.testing.expect(std.mem.endsWith(u8, wpctl.directory.dir.readFile(io, "asked", &wpctl.asked_buffer) catch "", "set-mute 72 0\n"));
}

test "a new device without a code starts on No" {
    startSamples();
    var question: receiver_module.Question = .{ .path = .of("/sample"), .name = .{}, .code = 482913, .caller = .{ .serial = 0, .wants_reply = false, .length = 0 } };
    question.name.set("Unnamed Device");
    for ([_]?u32{ 482913, null }) |code| {
        question.code = code;
        test_music.receiver.question = question;
        passTime(700);
        try std.testing.expectEqual(code != null, test_music.allow);
        _ = press(.{ .named = .enter });
        try std.testing.expect(test_music.receiver.question == null);
        try std.testing.expectEqual(@as(usize, if (code == null) 1 else 0), test_music.receiver.refused_count);
        passTime(100);
    }
    test_music.close();
}

test "songs that can't be played are skipped, but not for ever" {
    startSamples();
    // As if they were files, which aren't there.
    test_music.is_sample = false;
    test_music.playback.ffmpeg = "false";
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    test_music.play(5);
    for (0..2000) |_| {
        test_music.tick(5);
        if (!test_music.playback.is_playing) break;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    // The last one is where it ends.
    try expectSong("Kitchen Tape", false);
    try std.testing.expectEqualStrings("Music can't play Kitchen Tape.", test_music.notice.text());
    test_music.playback.ffmpeg = "/no/such/ffmpeg";
    test_music.play(0);
    try std.testing.expectEqualStrings("Install ffmpeg to play music.", test_music.notice.text());
    try expectSong("Paper Lanterns", false);
    test_music.close();
}

test "the look is kept, and the volume is that of the system" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffers: [2][128]u8 = undefined;
    startSamples();
    test_music.config_path = try std.fmt.bufPrint(&buffers[0], ".zig-cache/tmp/{s}/config/music.conf", .{directory.sub_path});
    test_music.settings_path = try std.fmt.bufPrint(&buffers[1], ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    tap("vv");
    test_music.look = .cassette;
    test_music.readLook();
    try std.testing.expectEqual(Look.minimal, test_music.look);
    tap("f");
    try std.testing.expectEqual(70, kit.settings.load(io, test_music.settings_path.?).volume);
    // The orange keys of the system, and what Settings saved while the app was away.
    test_music.levelChanged(.{ .kind = .volume, .percent = 20 });
    try std.testing.expectEqual(20, test_music.nowPlaying().volume);
    try kit.settings.save(io, test_music.settings_path.?, &.{ .volume = 90 });
    test_music.focused(true);
    try std.testing.expectEqual(90, test_music.nowPlaying().volume);
    // What another program has saved since stays, and only the volume is Music's.
    try kit.settings.save(io, test_music.settings_path.?, &.{ .volume = 90, .brightness = 40, .theme = .orange });
    tap("x");
    try std.testing.expectEqual(kit.settings.Values{ .volume = 80, .brightness = 40, .theme = .orange }, kit.settings.load(io, test_music.settings_path.?));
    // A folder where the file should be can't be replaced, and Music says so.
    const settings_path = test_music.settings_path;
    test_music.settings_path = std.fs.path.dirname(settings_path.?);
    tap("x");
    try std.testing.expectEqualStrings("The volume isn't saved.", test_music.notice.text());
    test_music.settings_path = settings_path;
    // A file that makes no sense changes nothing.
    try directory.dir.writeFile(io, .{ .sub_path = "config/music.conf", .data = "look = shiny\n\xff=\n" });
    test_music.readLook();
    try std.testing.expectEqual(Look.minimal, test_music.look);
    test_music.close();
}

test "a file of the look that can't be read whole changes nothing, and stays when V is pressed" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    startSamples();
    defer test_music.close();
    var path: [128]u8 = undefined;
    test_music.config_path = try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/music.conf", .{directory.sub_path});
    var text: [2 * max_look_file]u8 = @splat('#');
    var read: [2 * max_look_file + 1]u8 = undefined;
    // The file just fits, with and without the end of its line, and then the line goes on.
    for ([_]struct { []const u8, usize, Look }{
        .{ "\nlook = record", max_look_file, .record },
        .{ "\nlook = record\n", max_look_file, .record },
        .{ "\nlook = record-player\n", max_look_file + "-player\n".len, .cassette },
    }) |case| {
        const end, const size, const wanted = case;
        @memcpy(text[size - end.len ..][0..end.len], end);
        try dir.writeFile(io, .{ .sub_path = "music.conf", .data = text[0..size] });
        test_music.look = .cassette;
        test_music.readLook();
        try std.testing.expectEqual(wanted, test_music.look);
        tap("v");
        try std.testing.expectEqual(wanted.after(), test_music.look);
        const is_whole = size <= max_look_file;
        try std.testing.expectEqualStrings(if (is_whole) "Minimal" else "The look isn't saved.", test_music.notice.text());
        try std.testing.expectEqualStrings(if (is_whole) "look = minimal\n" else text[0..size], try dir.readFile(io, "music.conf", &read));
    }
    // Neither is a file that nobody may read replaced. Windows has no such permission, and nothing stops root.
    if (builtin.os.tag == .windows) return;
    try dir.writeFile(io, .{ .sub_path = "music.conf", .data = "look = record\n" });
    try dir.setFilePermissions(io, "music.conf", .fromMode(0), .{});
    if (dir.readFile(io, "music.conf", &read)) |_| {} else |_| {
        test_music.readLook();
        tap("v");
        try std.testing.expectEqualStrings("The look isn't saved.", test_music.notice.text());
        try dir.setFilePermissions(io, "music.conf", .fromMode(0o600), .{});
        try std.testing.expectEqualStrings("look = record\n", try dir.readFile(io, "music.conf", &read));
    }
    // A pipe holds nothing up and stays a pipe.
    try dir.deleteFile(io, "music.conf");
    var pipes: kit.paths.TestPipes = try .make(io, &.{test_music.config_path.?});
    test_music.readLook();
    tap("v");
    try pipes.expectNoWait();
    try std.testing.expectEqualStrings("The look isn't saved.", test_music.notice.text());
    try std.testing.expectEqual(.named_pipe, (try dir.statFile(io, "music.conf", .{})).kind);
}

test "every screen draws in both themes, with long names and without a length" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for (std.enums.values(Example)) |example| {
            showExample(&test_music, std.testing.io, example);
            for ([_]u8{ 1, 2 }) |scale| {
                test_canvas.setScale(@min(scale, kit.max_scale));
                test_music.render(&test_canvas, context);
            }
            test_music.song.title.set("A very long title without any end, \u{591c}\u{73ed}\u{8f66}, and Antidisestablishmentarianism");
            test_music.song.entry.title = test_music.song.title.slice();
            test_music.song.entry.artist = "";
            test_music.song.entry.seconds = 0;
            test_music.say(1000, "A long notice that needs a second line, and then perhaps even a third one of them.", .{});
            for (std.enums.values(Look)) |each| {
                test_music.look = each;
                test_music.render(&test_canvas, context);
            }
        }
    }
    test_canvas.setScale(1);
}
