//! The screens of Radio: the frequency over a spectrum and a waterfall, the list of stations and bands,
//! and the places to type a frequency or a name. It also passes the samples on, from the receiver
//! through the chain to the speaker.

const std = @import("std");
const kit = @import("kit");
const chains = @import("chain.zig");
const dsp = @import("dsp.zig");
const samples = @import("samples.zig");
const Seek = @import("seek.zig").Seek;
const Speaker = @import("speaker.zig").Speaker;
const stations = @import("stations.zig");
pub const Tuner = @import("tuner.zig").Tuner;

const Element = kit.Element;
const Hint = kit.widgets.Hint;
const columns = chains.columns;

/// What the antenna has to be for.
pub const antenna_band = "your band";
pub const tick_ms = 50;
/// The most samples of one tick, so that a slow moment can't stop the keys: half a second.
const max_blocks = 100;
const squelch_step = 3;
const list_rows = 6;
const notice_ms = 3000;
const unread_text = "radio.conf can't be read.";
/// The parts of the picture, from top to bottom. The waterfall has what is left, ten rows a second.
const spectrum_height = 38;
const scale_height = 12;
const max_rows = 60;
/// The spectrum ends this far above the noise.
const top_db = 54;

/// Where the samples come from.
pub const Source = union(enum) {
    none,
    tuner: *Tuner,
    /// The invented band.
    sample: samples.Generator,
};

/// What the app needs to keep its file. Without it, as in pictures, nothing is kept.
pub const System = struct {
    io: std.Io,
    /// Where radio.conf is.
    path: []const u8,
};

/// A row of the waterfall, and the frequency in its middle.
const Line = struct { hz: u32, row: chains.Row };

const Naming = struct {
    field: kit.TextField = .init(stations.max_name),
    /// The station that gets another name, or null for a new one.
    index: ?usize,
    is_wrong: bool = false,
};

const Page = union(enum) {
    main,
    typing: struct { field: kit.TextField, is_wrong: bool = false },
    stations,
    naming: Naming,
    deleting: kit.Confirmation,
};

fn modeName(mode: dsp.Mode) []const u8 {
    return switch (mode) {
        .fm => "FM",
        .nfm => "NFM",
        .am => "AM",
    };
}

fn mix(a: kit.Color, b: kit.Color, share: f32) kit.Color {
    var color = a;
    inline for (.{ "r", "g", "b" }) |part| {
        const from: f32 = @floatFromInt(@field(a, part));
        const to: f32 = @floatFromInt(@field(b, part));
        @field(color, part) = @intFromFloat(@round(from + (to - from) * share));
    }
    return color;
}

/// The colours of the waterfall for each decibel above the noise, between colours of the theme.
fn paletteOf(theme: *const kit.Theme) [100]kit.Color {
    const stops = [_]struct { f32, kit.Color }{ .{ 3, theme.background }, .{ 12, theme.wallpaper }, .{ 24, theme.main }, .{ 40, theme.highlight }, .{ 54, theme.name } };
    var palette: [100]kit.Color = @splat(theme.background);
    for (&palette, 0..) |*color, index| {
        const db: f32 = @floatFromInt(index);
        for (stops[0 .. stops.len - 1], stops[1..]) |low, high| {
            if (db >= low[0]) color.* = mix(low[1], high[1], std.math.clamp((db - low[0]) / (high[0] - low[0]), 0, 1));
        }
    }
    return palette;
}

fn fingerprint(text: []const u8) u64 {
    return std.hash.Wyhash.hash(0, text);
}

/// Tells whether settings differ, all of them or only what isn't on the dial: the stations and the correction.
fn markOf(settings: *const stations.Settings, has_dial: bool) u64 {
    var copy = settings.*;
    if (!has_dial) copy.takeDial(&.{});
    var buffer: [stations.max_file]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    copy.write(&writer) catch {};
    return fingerprint(writer.buffered());
}

/// The whole file, or null when there is none.
fn readFile(system: System) !?[]const u8 {
    const text = std.Io.Dir.cwd().readFile(system.io, system.path, &file_text) catch |err| return if (err == error.FileNotFound) null else err;
    return if (text.len < file_text.len) text else error.FileTooBig;
}

/// Writes a text beside the file, under the first free name such as radio-2.conf, and gives that name.
fn writeBeside(system: System, text: []const u8, buffer: []u8) ![]const u8 {
    const dir = std.Io.Dir.cwd();
    const end = std.fs.path.extension(system.path);
    const permissions = (try dir.statFile(system.io, system.path, .{})).permissions;
    for (2..100) |number| {
        const path = try std.fmt.bufPrint(buffer, "{s}-{d}{s}", .{ system.path[0 .. system.path.len - end.len], number, end });
        const copy = dir.createFile(system.io, path, .{ .exclusive = true, .permissions = permissions }) catch |err| if (err == error.PathAlreadyExists) continue else return err;
        errdefer dir.deleteFile(system.io, path) catch {};
        defer copy.close(system.io);
        try copy.writeStreamingAll(system.io, text);
        return std.fs.path.basename(path);
    }
    return error.NoFreeName;
}

// Too large for the stack.
var picture: [columns * max_rows * 3]u8 = undefined;
var file_text: [stations.max_file]u8 = undefined;

pub const Radio = struct {
    system: ?System = null,
    source: Source = .none,
    chain: chains.Chain,
    speaker: Speaker,
    settings: stations.Settings = .{},
    /// Space stops the receiver and the sound.
    is_on: bool = true,
    is_hidden: bool = false,
    /// What the receiver is tuned to: the station is above it.
    tuned_hz: u32 = 0,
    seek: ?Seek = null,

    block: [dsp.block_bytes]u8 = undefined,
    filled: usize = 0,
    /// The connection that the bytes in the block came over.
    connection: u32 = 0,
    rest_ms: u32 = 0,
    /// The waterfall, as a ring with the newest line at last.
    lines: [max_rows]Line = undefined,
    last: usize = 0,
    count: usize = 0,

    page: Page = .main,
    list: kit.ListState = .{ .rows = list_rows, .scroll = .as_needed },
    question: [80]u8 = undefined,
    notice: kit.Text(64) = .{},
    notice_left_ms: u32 = 0,
    /// The app that had the receiver while this one was out of the front.
    taker: kit.Text(32) = .{},
    /// The line of radio.conf with a mistake. The file is then left alone.
    mistake: usize = 0,
    /// The file is there, but couldn't be read. It is left alone too.
    is_unread: bool = false,
    /// The file as it was read or written last. Another one is somebody's change.
    known: ?u64 = null,
    /// The settings at that time, with and without the dial. What differs isn't saved yet.
    saved_all: u64 = 0,
    saved_list: u64 = 0,
    /// Where the stations are that didn't go into a file that somebody had changed. It shows until a key is pressed.
    beside: kit.Text(96) = .{},
    is_changed: bool = true,

    pub fn init(self: *Radio, output: kit.audio.Output, emphasis_us: u32) void {
        self.* = .{ .chain = .init(emphasis_us), .speaker = .init(output) };
        self.applySettings();
    }

    fn say(self: *Radio, comptime format: []const u8, arguments: anytype) void {
        self.notice.print(format, arguments);
        self.notice_left_ms = notice_ms;
        self.is_changed = true;
    }

    fn applySettings(self: *Radio) void {
        self.chain.setMode(self.settings.mode);
        self.chain.squelch = self.settings.squelch[@backingInt(self.settings.mode)];
        self.aim(self.settings.hz - dsp.offset_hz);
    }

    fn remember(self: *Radio) void {
        self.saved_all = markOf(&self.settings, true);
        self.saved_list = markOf(&self.settings, false);
    }

    /// Takes the stations from the file, and its dial unless that was turned here since.
    fn adopt(self: *Radio, text: []const u8, is_start: bool) void {
        self.known = fingerprint(text);
        self.is_unread = false;
        self.mistake = 0;
        var line: usize = 0;
        var found: stations.Settings = .{};
        found.parse(text, &line) catch |err| {
            std.log.info("line {d} of radio.conf: {t}", .{ line, err });
            self.mistake = line;
            // What is there already is worth more than a part of the file.
            if (!is_start) return self.say("Line {d} of radio.conf has a mistake.", .{line});
        };
        const is_turned = !is_start and markOf(&self.settings, true) != self.saved_all;
        if (is_turned) found.takeDial(&self.settings);
        self.settings = found;
        self.remember();
        self.list.clamp(self.settings.count + stations.bands.len);
        // The station that it is about can be another one now.
        if (self.page == .deleting or (self.page == .naming and self.page.naming.index != null)) self.page = .stations;
        if (self.source == .tuner) self.source.tuner.correction = self.settings.correction;
        if (!is_turned) {
            self.seek = null;
            self.applySettings();
        }
        if (!is_start) self.say("radio.conf was read again.", .{});
    }

    /// Reads radio.conf. One with a mistake, or that can't be read whole, is left as it is, and changes then last until the
    /// app quits.
    pub fn load(self: *Radio) void {
        const system = self.system orelse return;
        self.remember();
        const text = readFile(system) catch |err| {
            std.log.info("can't read {s}: {t}", .{ system.path, err });
            self.is_unread = true;
            return self.say("{s}", .{unread_text});
        };
        self.adopt(text orelse return, true);
    }

    /// Reads the file again when somebody changed it, such as in Editor. Not over stations that aren't saved yet: the next
    /// save keeps both.
    fn refresh(self: *Radio) void {
        const system = self.system orelse return;
        if (markOf(&self.settings, false) != self.saved_list) return;
        const text = (readFile(system) catch return) orelse return;
        if (self.known != fingerprint(text)) self.adopt(text, false);
    }

    /// Keeps the stations beside a file that somebody changed, and reads that one.
    fn keepBoth(self: *Radio, system: System) bool {
        var writer: std.Io.Writer = .fixed(&file_text);
        self.settings.write(&writer) catch return false;
        var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const name = writeBeside(system, writer.buffered(), &buffer) catch |err| {
            std.log.info("can't save beside {s}: {t}", .{ system.path, err });
            return false;
        };
        self.beside.print("radio.conf was changed elsewhere. Your stations are in {s}.", .{name});
        if (readFile(system) catch null) |text| self.adopt(text, false);
        // These are in a file now, also when theirs can't be read.
        self.remember();
        return true;
    }

    /// Writes the whole file or nothing, and only when there is something new. A file that somebody changed since it was read
    /// is never written over.
    pub fn save(self: *Radio) bool {
        const system = self.system orelse return true;
        const now = readFile(system) catch |err| {
            std.log.info("can't read {s}: {t}", .{ system.path, err });
            return false;
        };
        const is_theirs = if (now) |text| self.known != fingerprint(text) else false;
        if (now != null and !is_theirs and self.mistake > 0) return false;
        if (markOf(&self.settings, true) == self.saved_all) return true;
        if (is_theirs) {
            if (markOf(&self.settings, false) != self.saved_list) return self.keepBoth(system);
            // Only the dial was turned here, which is no reason to touch their file.
            self.adopt(now.?, false);
            return self.mistake == 0;
        }
        var writer: std.Io.Writer = .fixed(&file_text);
        self.settings.write(&writer) catch return false;
        const written = write: {
            var file = std.Io.Dir.cwd().createFileAtomic(system.io, system.path, .{ .make_path = true, .replace = true }) catch |err| break :write err;
            defer file.deinit(system.io);
            file.file.writeStreamingAll(system.io, writer.buffered()) catch |err| break :write err;
            file.replace(system.io) catch |err| break :write err;
        };
        written catch |err| {
            std.log.info("can't save {s}: {t}", .{ system.path, err });
            return false;
        };
        self.known = fingerprint(writer.buffered());
        self.is_unread = false;
        self.mistake = 0;
        self.remember();
        return true;
    }

    /// Tunes the receiver, which is below the station by an offset.
    fn aim(self: *Radio, hz: u32) void {
        switch (self.source) {
            // Its samples change only when it says so.
            .tuner => |tuner| tuner.wanted_hz = hz,
            else => self.arrive(hz),
        }
    }

    /// The samples from here on are of this frequency.
    fn arrive(self: *Radio, hz: u32) void {
        if (hz == self.tuned_hz) return;
        self.tuned_hz = hz;
        self.filled = 0;
        self.chain.retuned();
    }

    pub fn tune(self: *Radio, hz: u32) void {
        self.seek = null;
        self.settings.hz = hz;
        self.aim(hz - dsp.offset_hz);
    }

    fn setMode(self: *Radio, mode: dsp.Mode) void {
        self.settings.mode = mode;
        self.chain.setMode(mode);
        self.chain.squelch = self.settings.squelch[@backingInt(mode)];
    }

    pub fn listen(self: *Radio) void {
        self.is_on = true;
        if (self.source == .tuner) self.source.tuner.start();
    }

    /// Stops the receiver and the sound. The picture stays.
    pub fn stop(self: *Radio) void {
        self.is_on = false;
        self.seek = null;
        if (self.source == .tuner) self.source.tuner.stop();
        self.speaker.stop();
        self.aim(self.settings.hz - dsp.offset_hz);
    }

    fn problem(self: *const Radio) ?kit.rtl_sdr.Problem {
        return if (self.source == .tuner) self.source.tuner.receiver.problem else null;
    }

    fn startSeek(self: *Radio, is_up: bool) void {
        const settings = &self.settings;
        if (!self.is_on or self.problem() != null) return;
        self.seek = .init(settings.hz, settings.mode, settings.stepSize(), settings.squelch[@backingInt(settings.mode)], is_up);
    }

    /// Goes on with the search after a reading of the band.
    fn goOn(self: *Radio) void {
        const seek = &self.seek.?;
        switch (seek.look(&self.chain.powers, self.tuned_hz)) {
            .tune => |hz| self.aim(hz),
            .found => |hz| self.tune(hz),
            .nothing => {
                self.tune(seek.start);
                self.say("There is no strong station here.", .{});
            },
        }
    }

    /// Takes the 5 ms in the block.
    fn take(self: *Radio) void {
        var sound: [dsp.audio_block]i16 = undefined;
        const is_new = self.chain.run(&self.block, &sound);
        // While it seeks, the station isn't where the sound comes from.
        if (self.seek != null) sound = @splat(0);
        self.speaker.play(&sound);
        if (!is_new) return;
        if (!self.is_hidden) self.is_changed = true;
        if (self.seek != null) return self.goOn();
        if (self.is_hidden) return;
        self.last = (self.last + 1) % max_rows;
        self.lines[self.last] = .{ .hz = self.tuned_hz + dsp.offset_hz, .row = self.chain.row };
        self.count = @min(self.count + 1, max_rows);
    }

    fn receive(self: *Radio, tuner: *Tuner, elapsed_ms: u32) void {
        const before = tuner.receiver.problem;
        tuner.tick(elapsed_ms);
        if (tuner.connections != self.connection) {
            self.connection = tuner.connections;
            self.filled = 0;
            self.chain.retuned();
        }
        for (0..max_blocks) |_| {
            if (tuner.tuned_hz != 0) self.arrive(tuner.tuned_hz);
            while (self.filled < self.block.len) {
                const count = tuner.read(self.block[self.filled..]);
                if (count == 0) break;
                self.filled += count;
            }
            if (self.filled < self.block.len) break;
            self.filled = 0;
            self.take();
        }
        if (tuner.receiver.problem != before) self.is_changed = true;
        if (tuner.receiver.problem == .taken) {
            var title: [32]u8 = undefined;
            self.taker.set(kit.appTitle(tuner.receiver.other() orelse "", &title));
        }
        if (tuner.receiver.problem != null) {
            // Others can have the speaker, too.
            self.speaker.stop();
            self.seek = null;
        } else if (tuner.isConnected()) self.speaker.start();
    }

    pub fn tickInterval(self: *const Radio) ?u32 {
        return if (self.is_on or self.notice_left_ms > 0) tick_ms else null;
    }

    pub fn tick(self: *Radio, elapsed_ms: u32) void {
        if (self.notice_left_ms > 0) {
            self.notice_left_ms -|= elapsed_ms;
            if (self.notice_left_ms == 0) self.is_changed = true;
        }
        if (!self.is_on) return;
        self.speaker.tick(elapsed_ms);
        switch (self.source) {
            .none => {},
            .tuner => |tuner| self.receive(tuner, elapsed_ms),
            .sample => |*generator| {
                self.speaker.start();
                const due = elapsed_ms + self.rest_ms;
                self.rest_ms = due % 5;
                for (0..due / 5) |_| {
                    generator.make(self.tuned_hz, &self.block);
                    self.take();
                }
            },
        }
    }

    pub fn changed(self: *Radio) bool {
        defer self.is_changed = false;
        return self.is_changed;
    }

    /// It plays on behind other apps, without a picture. The app in front can take the receiver, and in
    /// front again this one takes it back.
    pub fn focused(self: *Radio, on: bool) void {
        self.is_hidden = !on;
        self.chain.is_hidden = !on;
        self.is_changed = true;
        if (!on) {
            _ = self.save();
            return;
        }
        // Not under a name or a question about a station.
        if (self.page != .naming and self.page != .deleting) self.refresh();
        if (self.taker.length > 0) self.say("{s} had the receiver.", .{self.taker.get()});
        self.taker.length = 0;
        if (self.is_on) self.listen();
    }

    fn openStations(self: *Radio) void {
        self.refresh();
        self.page = .stations;
        // The station that it is tuned to, or its band.
        self.list.selected = for (self.settings.saved(), 0..) |station, index| {
            if (station.hz == self.settings.hz and station.mode == self.settings.mode) break index;
        } else for (&stations.bands, self.settings.count..) |*band, index| {
            if (band == stations.bandOf(self.settings.hz)) break index;
        } else 0;
        self.list.clamp(self.settings.count + stations.bands.len);
    }

    fn openTyping(self: *Radio, first: u8) void {
        // Digits need no input method.
        self.page = .{ .typing = .{ .field = .initSecret(12) } };
        self.page.typing.field.setText(&.{first});
    }

    fn handleCharacter(self: *Radio, character: u8) void {
        const settings = &self.settings;
        const mode = @backingInt(settings.mode);
        switch (character) {
            '0'...'9' => self.openTyping(character),
            ' ' => if (self.is_on) self.stop() else self.listen(),
            'n' => self.startSeek(true),
            'b' => self.startSeek(false),
            'm' => {
                const modes = std.enums.values(dsp.Mode);
                self.setMode(modes[(mode + 1) % modes.len]);
            },
            's' => settings.step[mode] = if (settings.step[mode] + 1 < stations.steps.len) settings.step[mode] + 1 else 0,
            'w' => {
                self.chain.width = if (self.chain.width == .wide) .narrow else .wide;
                self.chain.narrow.reset();
                // The rows from before have another scale.
                self.count = 0;
            },
            else => {},
        }
    }

    fn handleMain(self: *Radio, event: kit.KeyEvent) kit.Action {
        if (self.seek) |seek| if (!event.repeat) {
            // Every key ends the search, and Esc does nothing else.
            self.tune(seek.start);
            if (event.is(.esc)) return .none;
        };
        if (event.ctrl or event.alt) return .none;
        if (event.is(.space) and !event.repeat) self.handleCharacter(' ');
        const settings = &self.settings;
        const way = kit.nav(event) orelse {
            if (event.key == .character and !event.repeat) self.handleCharacter(std.ascii.toLower(event.key.character));
            return .none;
        };
        switch (way) {
            .left, .right => self.tune(stations.stepped(settings.hz, settings.stepSize(), way == .right)),
            .up, .down => {
                const squelch = &settings.squelch[@backingInt(settings.mode)];
                squelch.* = if (way == .up) @min(squelch.* + squelch_step, stations.max_squelch) else squelch.* -| squelch_step;
                self.chain.squelch = squelch.*;
            },
            .enter => if (!event.repeat) self.openStations(),
            .back => if (!event.repeat) return .quit,
        }
        return .none;
    }

    fn handleTyping(self: *Radio, event: kit.KeyEvent) void {
        const typing = &self.page.typing;
        if (event.down and !event.repeat and event.is(.esc)) {
            self.page = .main;
            return;
        }
        if (event.down and !event.repeat and event.is(.enter)) {
            const hz = stations.parseHz(typing.field.text()) orelse {
                typing.is_wrong = true;
                return;
            };
            self.page = .main;
            // A known band brings its mode, so that a typed frequency can be heard at once.
            if (stations.bandOf(hz)) |band| if (stations.bandOf(self.settings.hz) != band) self.setMode(band.mode);
            return self.tune(hz);
        }
        if (typing.field.handleKey(event) == .changed) typing.is_wrong = false;
        if (typing.field.text().len == 0) self.page = .main;
    }

    fn choose(self: *Radio, index: usize) void {
        self.page = .main;
        if (index < self.settings.count) {
            const station = self.settings.stations[index];
            self.setMode(station.mode);
            return self.tune(station.hz);
        }
        const band = &stations.bands[index - self.settings.count];
        self.settings.step[@backingInt(band.mode)] = stations.stepIndex(band.step_khz).?;
        self.setMode(band.mode);
        self.tune(band.start);
    }

    fn handleStations(self: *Radio, event: kit.KeyEvent) void {
        const selected = self.list.selected;
        const is_saved = selected < self.settings.count;
        if (event.key == .character and !event.repeat and !event.ctrl and !event.alt) switch (std.ascii.toLower(event.key.character)) {
            'n' => {
                self.page = .{ .naming = .{ .index = null } };
                return;
            },
            'r' => if (is_saved) {
                self.page = .{ .naming = .{ .index = selected } };
                return self.page.naming.field.setText(self.settings.stations[selected].name.get());
            },
            'd' => if (is_saved) {
                const message = std.fmt.bufPrint(&self.question, "Delete {s}?", .{self.settings.stations[selected].name.get()}) catch unreachable;
                self.page = .{ .deleting = .init(.{ .message = message, .confirm_label = "Delete", .cancel_label = "Cancel", .default_choice = .cancel }) };
                return;
            },
            else => {},
        };
        switch (self.list.handleKey(event, self.settings.count + stations.bands.len) orelse return) {
            .select => {},
            .confirm => |index| self.choose(index),
            .cancel => self.page = .main,
        }
    }

    fn saved(self: *Radio, what: []const u8) void {
        self.page = .stations;
        if (self.save()) return if (self.beside.length == 0) self.say("{s}", .{what});
        if (self.is_unread) return self.say("Not kept. {s}", .{unread_text});
        if (self.mistake > 0) return self.say("Not kept. See line {d} of radio.conf.", .{self.mistake});
        self.say("{s} It couldn't be kept.", .{what});
    }

    fn handleNaming(self: *Radio, event: kit.KeyEvent) void {
        const naming = &self.page.naming;
        // The field gets every key first, as a word that is being spelled needs Enter and Esc.
        switch (naming.field.handleKey(event)) {
            .changed => {
                naming.is_wrong = false;
                return;
            },
            .used => return,
            .ignored => {},
        }
        if (!event.down or event.repeat) return;
        if (event.is(.esc)) {
            naming.field.leave();
            self.page = .stations;
        } else if (event.is(.enter)) {
            const name = std.mem.trim(u8, naming.field.text(), " ");
            if (name.len == 0) {
                naming.is_wrong = true;
                return;
            }
            const kept: stations.Name = .init(name);
            naming.field.leave();
            if (naming.index) |index| {
                self.settings.stations[index].name = kept;
                return self.saved("Renamed.");
            }
            self.list.selected = self.settings.add(.{ .hz = self.settings.hz, .mode = self.settings.mode, .name = kept }) catch {
                self.page = .stations;
                return self.say("The list is full with {d} stations.", .{stations.max_stations});
            };
            self.list.clamp(self.settings.count + stations.bands.len);
            self.saved("Saved.");
        }
    }

    fn handleDeleting(self: *Radio, event: kit.KeyEvent) void {
        switch (self.page.deleting.handleKey(event)) {
            .pending => {},
            .cancelled => self.page = .stations,
            .confirmed => {
                self.settings.remove(self.list.selected);
                self.list.clamp(self.settings.count + stations.bands.len);
                self.saved("Deleted.");
            },
        }
    }

    pub fn handleKey(self: *Radio, event: kit.KeyEvent) kit.Action {
        self.is_changed = true;
        if (self.beside.length > 0) {
            if (event.down and !event.repeat) self.beside.length = 0;
            return .none;
        }
        switch (self.page) {
            // Text fields and questions also want to know of releases.
            .typing => self.handleTyping(event),
            .naming => self.handleNaming(event),
            .deleting => self.handleDeleting(event),
            .main => if (event.down) return self.handleMain(event),
            .stations => if (event.down) self.handleStations(event),
        }
        return .none;
    }

    fn hzPerColumn(self: *const Radio) f64 {
        return @as(f64, @floatFromInt(self.chain.width.span())) / columns;
    }

    /// How many columns a frequency is to the right of the one that is shown in the middle.
    fn columnsAway(self: *const Radio, hz: i64) i32 {
        return @intFromFloat(@round(@as(f64, @floatFromInt(hz - self.settings.hz)) / self.hzPerColumn()));
    }

    fn drawSpectrum(self: *const Radio, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        canvas.fill(box, theme.tile);
        const middle = box.x + columns / 2;
        const half = @max(self.columnsAway(self.settings.hz + @as(i64, self.settings.mode.halfWidth())), 1);
        canvas.fill(.{ .x = middle - half, .y = box.y, .w = half * 2 + 1, .h = box.h }, theme.wallpaper);
        if (self.count > 0) {
            const line = &self.lines[self.last];
            const shift = self.columnsAway(line.hz);
            for (line.row, 0..) |db, column| {
                const x = @as(i32, @intCast(column)) + shift;
                if (x < 0 or x >= columns) continue;
                const height = @divTrunc(@min(db, top_db) * box.h, top_db);
                const is_heard = @abs(x - columns / 2) <= half;
                canvas.fill(.{ .x = box.x + x, .y = box.y + box.h - height, .w = 1, .h = height }, if (is_heard) theme.highlight else theme.main);
            }
        }
        if (self.chain.squelch == 0) return;
        const y = box.y + box.h - @divTrunc(self.chain.squelch * box.h, top_db);
        var x = box.x;
        while (x < box.x + box.w) : (x += 8) canvas.fill(.{ .x = x, .y = y, .w = 4, .h = 1 }, theme.text);
    }

    fn drawScale(self: *const Radio, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        const middle = box.x + columns / 2;
        canvas.fill(.{ .x = middle - 1, .y = box.y + 2, .w = 3, .h = box.h - 4 }, theme.highlight);
        const away: i64 = if (self.chain.width == .wide) 200_000 else 50_000;
        for ([_]i64{ -away, away }) |offset| {
            var buffer: [16]u8 = undefined;
            const hz = self.settings.hz + offset;
            const text = stations.writeHz(@intCast(hz), &buffer);
            const x = middle + self.columnsAway(hz);
            canvas.fill(.{ .x = x, .y = box.y, .w = 1, .h = 2 }, theme.text);
            kit.small.draw(canvas, x - @divTrunc(kit.small.measure(text), 2), box.y + 3, text, theme.text);
        }
    }

    /// The newest row is at the top. Each row stays at its own frequencies when the station changes.
    fn drawWaterfall(self: *const Radio, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        const palette = paletteOf(theme);
        const rows: usize = @min(@as(usize, @intCast(box.h)), max_rows);
        for (0..rows) |index| {
            const line = if (index < self.count) &self.lines[(self.last + max_rows - index) % max_rows] else null;
            const shift = if (line) |known| self.columnsAway(known.hz) else 0;
            for (0..columns) |x| {
                const column = @as(i32, @intCast(x)) - shift;
                const color = if (line == null or column < 0 or column >= columns) theme.tile else palette[line.?.row[@intCast(column)]];
                picture[(index * columns + x) * 3 ..][0..3].* = .{ color.r, color.g, color.b };
            }
        }
        canvas.image(.{ .x = box.x, .y = box.y, .w = columns, .h = @intCast(rows) }, picture[0 .. rows * columns * 3]);
    }

    fn drawPicture(self: *const Radio, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        const box: kit.Rect = .{ .x = rect.x + @divTrunc(rect.w - columns, 2), .y = rect.y, .w = columns, .h = rect.h };
        self.drawSpectrum(canvas, .{ .x = box.x, .y = box.y, .w = box.w, .h = spectrum_height }, theme);
        self.drawScale(canvas, .{ .x = box.x, .y = box.y + spectrum_height, .w = box.w, .h = scale_height }, theme);
        const above = spectrum_height + scale_height;
        self.drawWaterfall(canvas, .{ .x = box.x, .y = box.y + above, .w = box.w, .h = box.h - above }, theme);
    }

    fn drawFrequency(self: *const Radio, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        var buffer: [16]u8 = undefined;
        const text = stations.writeHz(if (self.seek) |seek| seek.at else self.settings.hz, &buffer);
        const y = rect.y + @divTrunc(rect.h - kit.large.cap_height, 2);
        kit.large.draw(canvas, rect.x, y, text, if (self.is_on) theme.highlight else theme.disabled);
        kit.mono.draw(canvas, rect.x + kit.large.measure(text) + 6, y + kit.large.cap_height - kit.mono.cap_height, "MHz", theme.text);
    }

    /// What it is doing, in a word or two.
    fn stateText(self: *const Radio) struct { []const u8, kit.Role } {
        if (!self.is_on) return .{ "Stopped", .highlight };
        if (self.seek != null) return .{ "Seeking", .highlight };
        if (self.speaker.problem) |text| return .{ text, .highlight };
        if (self.source == .tuner and !self.source.tuner.isConnected()) return .{ "Starting", .text };
        if (!self.chain.is_open and self.chain.readings > 0) return .{ "Silent", .text };
        return .{ if (self.source == .sample) "Sample" else "Live", .text };
    }

    fn header(self: *const Radio, b: kit.Builder) Element {
        const settings = &self.settings;
        var buffer: [16]u8 = undefined;
        const step = b.format("{s}, Step {s} kHz", .{ modeName(settings.mode), stations.writeStep(settings.stepSize(), &buffer) });
        const strength = if (self.chain.signal()) |db| b.format("{d:.0} dB", .{db}) else "-- dB";
        const squelch = if (self.chain.squelch > 0) b.format("{d}", .{self.chain.squelch}) else "Off";
        const state, const role = self.stateText();
        const is_emergency = stations.isEmergency(settings.hz);
        const own = if (settings.current()) |station| station.name.get() else "";
        const name = if (is_emergency) b.format("Emergency Channel{s}{s}", .{ if (own.len > 0) ", " else "", own }) else if (own.len > 0) own else if (stations.bandOf(settings.hz)) |band| band.name else "";
        return b.column(.{
            b.row(.{
                b.paint(self, drawFrequency).grow().fillHeight(),
                b.column(.{
                    b.row(.{ b.spacer(), b.text(step).font(.small).color(.name) }),
                    b.row(.{ b.spacer(), b.text(b.format("{s}, Squelch {s}", .{ strength, squelch })).font(.small).color(.text) }),
                }).width(152),
            }).height(2 * kit.small.lineHeight()),
            b.row(.{ b.text(name).grow().ellipsis().color(if (is_emergency) .highlight else .name), b.text(state).color(role) }).gap(.medium),
        });
    }

    fn typingHeader(self: *const Radio, b: kit.Builder) Element {
        const typing = &self.page.typing;
        const typed = stations.readTyped(typing.field.text());
        const is_emergency = if (typed.hz) |hz| stations.isEmergency(hz) else false;
        var buffer: [16]u8 = undefined;
        const line = if (typing.is_wrong)
            "It has to be from 24 to 1766 MHz."
        else if (is_emergency)
            b.format("{s} MHz is the emergency channel.", .{stations.writeHz(typed.hz.?, &buffer)})
        else if (typed.hz) |hz|
            // What Enter would tune to, as a number can be in MHz or in kHz.
            b.format("This is {s} MHz.", .{stations.writeHz(hz, &buffer)})
        else
            "Examples are 98.5, and 145500 in kHz.";
        return b.column(.{
            b.inputWith(&typing.field, if (typed.is_khz) "kHz" else "MHz", .{ .invalid = typing.is_wrong }),
            b.text(line).color(if (typing.is_wrong or is_emergency) .highlight else .text),
        });
    }

    fn mainView(self: *const Radio, b: kit.Builder) kit.Screen {
        const is_typing = self.page == .typing;
        const known = self.problem();
        const picture_part = b.paint(self, drawPicture).grow().fillWidth();
        const escape: Hint = .{ .key = "Esc", .action = "Back" };
        var screen: kit.Screen = .{
            .title = "Radio",
            .body = b.column(.{ if (is_typing) self.typingHeader(b) else self.header(b), picture_part }).gap(.screen).fillHeight(),
        };
        if (is_typing) {
            screen.hints = kit.Hints.of(&.{ .{ .key = "Ent", .action = "Tune" }, .{ .key = "Esc", .action = "Cancel" } });
            screen.focus = &self.page.typing.field;
            return screen;
        }
        if (self.notice_left_ms > 0) screen.notification = self.notice.get();
        const list: Hint = .{ .key = "Ent", .action = "List" };
        if (known != null and self.is_on) {
            screen.body = b.emptyState(if (known == .taken) b.format("{s} has the receiver.", .{self.taker.get()}) else known.?.message(), .{ .detail = known.?.advice(antenna_band) });
            screen.hints = kit.Hints.of(&.{ list, escape });
            return screen;
        }
        if (self.source == .none) {
            screen.body = b.emptyState("There is nothing to play.", .{ .detail = "QUBIX_SDR can only be sample." });
            screen.hints = kit.Hints.of(&.{escape});
            return screen;
        }
        b.frame.tightHints();
        b.help(&.{ .{ .key = "0-9", .action = "Type a Frequency" }, .{ .key = "F/X", .action = "Squelch Up / Down" }, .{ .key = "S", .action = "Next Step Size" }, .{ .key = "M", .action = "FM, Narrow FM, AM" }, .{ .key = "W", .action = "Wide or Narrow Picture" }, escape });
        screen.hints = kit.Hints.of(&.{ .{ .key = "Z/C", .action = "Tune" }, .{ .key = "B/N", .action = "Seek" }, list, .{ .key = "Spc", .action = if (self.is_on) "Stop" else "Play" } });
        return screen;
    }

    fn stationsView(self: *const Radio, b: kit.Builder) kit.Screen {
        const settings = &self.settings;
        const total = settings.count + stations.bands.len;
        const first = self.list.first(total);
        const shown = @min(total, first + list_rows) - first;
        var items: [list_rows]kit.ui.ListItem = undefined;
        for (items[0..shown], first..) |*item, index| {
            var buffer: [16]u8 = undefined;
            if (index < settings.count) {
                const station = &settings.stations[index];
                item.* = .{ .label = station.name.get(), .value = b.format("{s} {s}", .{ stations.writeHz(station.hz, &buffer), modeName(station.mode) }) };
                continue;
            }
            const band = &stations.bands[index - settings.count];
            item.* = .{ .label = band.name, .value = b.format("From {s} {s}", .{ stations.writeHz(band.from, &buffer), modeName(band.mode) }) };
        }
        var buffer: [16]u8 = undefined;
        const is_saved = self.list.selected < settings.count;
        const line = if (self.is_unread)
            unread_text
        else if (self.mistake > 0)
            b.format("Line {d} of radio.conf has a mistake.", .{self.mistake})
        else if (is_saved and stations.isEmergency(settings.stations[self.list.selected].hz))
            b.format("{s} MHz is the emergency channel.", .{stations.writeHz(settings.stations[self.list.selected].hz, &buffer)})
        else
            b.format("N saves {s} {s}.", .{ stations.writeHz(settings.hz, &buffer), modeName(settings.mode) });
        var screen: kit.Screen = .{
            .title = "Radio / Stations",
            .body = b.column(.{
                b.listWindow(&self.list, items[0..shown], total, .{ .density = .compact, .scroll_bar = true }),
                b.spacer(),
                b.text(line).color(if (self.mistake > 0 or self.is_unread) .highlight else .text),
            }).fillHeight(),
            .hints = if (is_saved)
                kit.Hints.of(&.{ .{ .key = "Ent", .action = "Tune" }, .{ .key = "N", .action = "New" }, .{ .key = "R", .action = "Rename" }, .{ .key = "D", .action = "Delete" } })
            else
                kit.Hints.of(&.{ .{ .key = "Ent", .action = "Tune" }, .{ .key = "N", .action = "New" }, .{ .key = "Esc", .action = "Back" } }),
        };
        b.help(&.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Esc", .action = "Back" } });
        if (self.page == .deleting) screen.modal = b.dialog(&self.page.deleting) else if (self.notice_left_ms > 0) screen.notification = self.notice.get();
        return screen;
    }

    fn namingView(self: *const Radio, b: kit.Builder) kit.Screen {
        const naming = &self.page.naming;
        var buffer: [16]u8 = undefined;
        const hz, const mode = if (naming.index) |index| .{ self.settings.stations[index].hz, self.settings.stations[index].mode } else .{ self.settings.hz, self.settings.mode };
        return .{
            .title = if (naming.index == null) "Radio / New Station" else "Radio / Rename",
            .body = b.column(.{
                b.text(b.format("{s} MHz, {s}", .{ stations.writeHz(hz, &buffer), modeName(mode) })).color(.name),
                b.inputWith(&naming.field, "Name", .{ .invalid = naming.is_wrong }),
                if (naming.is_wrong) b.text("A station needs a name.").color(.highlight) else null,
            }).gap(.medium),
            .hints = kit.Hints.of(&.{ .{ .key = "Ent", .action = "Save" }, .{ .key = "Esc", .action = "Cancel" } }),
            .focus = &naming.field,
        };
    }

    pub fn view(self: *const Radio, b: kit.Builder) kit.Screen {
        var screen = switch (self.page) {
            .main, .typing => self.mainView(b),
            .stations, .deleting => self.stationsView(b),
            .naming => self.namingView(b),
        };
        if (self.beside.length > 0) {
            screen.notification = null;
            screen.modal = .{ .content = b.dialogBox(self.beside.get(), &.{"OK"}, &.{}), .hints = kit.Hints.of(&.{.{ .key = "Ent", .action = "OK" }}) };
        }
        return screen;
    }

    /// The whole frame, for the snapshots, which draw it outside the runtime.
    pub fn render(self: *const Radio, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

/// The pictures of the documents.
pub const Example = enum { fm, narrow, stations, typing, missing };

/// Puts the app into the state of a picture, with the invented band. The tuner is one that isn't there.
pub fn showExample(self: *Radio, io: std.Io, example: Example, tuner: *Tuner) void {
    self.init(.{ .io = io, .rate = dsp.audio_rate, .choice = .off }, 50);
    self.source = .{ .sample = .{} };
    for ([_]stations.Station{ .{ .hz = 98_500_000, .mode = .fm, .name = .init("Sample One") }, .{ .hz = 98_800_000, .mode = .fm, .name = .init("Sample Two") }, .{ .hz = 145_500_000, .mode = .nfm, .name = .init("Calling Channel") } }) |station| _ = self.settings.add(station) catch unreachable;
    switch (example) {
        .fm => self.tick(5000),
        .narrow => {
            self.choose(2);
            self.chain.width = .narrow;
            self.tick(5000);
        },
        .stations => {
            self.tick(200);
            self.openStations();
        },
        .typing => {
            self.tick(5000);
            self.openTyping('1');
            self.page.typing.field.setText("145500");
        },
        .missing => {
            tuner.init(io, "rtl_tcp", 0);
            tuner.receiver.problem = .missing;
            self.source = .{ .tuner = tuner };
        },
    }
}

fn press(app: *Radio, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    const action = app.handleKey(.{ .key = key, .down = true });
    _ = app.handleKey(.{ .key = key, .down = false });
    return action;
}

fn typeText(app: *Radio, text: []const u8) void {
    for (text) |character| _ = press(app, if (character == ' ') .{ .named = .space } else .{ .character = character });
}

// Too large for the stack.
var test_app: Radio = undefined;
var test_tuner: Tuner = undefined;
var test_canvas: kit.Canvas = .{};

fn startTest() *Radio {
    test_app.init(.{ .io = std.testing.io, .rate = dsp.audio_rate, .choice = .off }, 50);
    test_app.source = .{ .sample = .{} };
    return &test_app;
}

test "keys tune, change the mode, the step and the squelch, and a frequency can be typed" {
    const app = startTest();
    typeText(app, "c");
    try std.testing.expectEqual(98_600_000, app.settings.hz);
    typeText(app, "zzs");
    try std.testing.expectEqual(98_400_000, app.settings.hz);
    typeText(app, "c");
    try std.testing.expectEqual(98_600_000, app.settings.hz);
    typeText(app, "145.5");
    try std.testing.expect(app.page == .typing);
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(145_500_000, app.settings.hz);
    // The band brought its mode, with its own step and squelch.
    try std.testing.expectEqual(.nfm, app.settings.mode);
    typeText(app, "cfff");
    try std.testing.expectEqual(145_512_500, app.settings.hz);
    try std.testing.expectEqual(18, app.chain.squelch);
    typeText(app, "m");
    try std.testing.expectEqual(.am, app.settings.mode);
    try std.testing.expectEqual(9, app.chain.squelch);
    typeText(app, "9999");
    _ = press(app, .{ .named = .enter });
    try std.testing.expect(app.page.typing.is_wrong);
    _ = press(app, .{ .named = .esc });
    try std.testing.expectEqual(145_512_500, app.settings.hz);
    typeText(app, "1");
    _ = press(app, .{ .named = .backspace });
    try std.testing.expect(app.page == .main);
    try std.testing.expectEqual(.quit, press(app, .{ .named = .esc }));
}

/// Whether some text of the frame has this in it.
fn shows(app: *const Radio, wanted: []const u8) bool {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, app);
    for (0..ui.count) |index| switch (ui.element(@intCast(index)).content) {
        .text => |text| if (std.mem.indexOf(u8, text, wanted) != null) return true,
        else => {},
    };
    return false;
}

test "a typed frequency shows its unit, and the emergency channel its name" {
    const app = startTest();
    typeText(app, "145500");
    try std.testing.expect(shows(app, "This is 145.500 MHz."));
    _ = press(app, .{ .named = .esc });
    typeText(app, "121.5");
    try std.testing.expect(shows(app, "121.500 MHz is the emergency channel."));
    try std.testing.expect(!shows(app, "Emergency Channel"));
    _ = press(app, .{ .named = .enter });
    try std.testing.expect(shows(app, "Emergency Channel"));
    // A name of the user's own doesn't hide it.
    _ = try app.settings.add(.{ .hz = 121_500_000, .mode = .am, .name = .init("Guard") });
    try std.testing.expect(shows(app, "Emergency Channel, Guard"));
    _ = press(app, .{ .named = .enter });
    try std.testing.expect(shows(app, "121.500 MHz is the emergency channel."));
}

test "seek finds the next station, a key ends it, and it says when there is none" {
    const app = startTest();
    app.tick(200);
    typeText(app, "n");
    app.tick(1000);
    try std.testing.expectEqual(98_800_000, app.settings.hz);
    try std.testing.expect(app.seek == null);
    typeText(app, "n");
    app.tick(100);
    try std.testing.expect(app.seek != null);
    _ = press(app, .{ .named = .esc });
    try std.testing.expect(app.seek == null);
    try std.testing.expectEqual(98_800_000, app.settings.hz);
    app.tune(200_000_000);
    typeText(app, "b");
    app.tick(6000);
    try std.testing.expect(app.seek == null);
    try std.testing.expectEqual(200_000_000, app.settings.hz);
    try std.testing.expectEqualStrings("There is no strong station here.", app.notice.get());
}

test "the waterfall stays at its frequencies when the station changes" {
    const app = startTest();
    app.tick(500);
    try std.testing.expectEqual(5, app.count);
    typeText(app, "c");
    // 100 kHz is 43 columns.
    try std.testing.expectEqual(-43, app.columnsAway(app.lines[app.last].hz));
    app.tick(100);
    try std.testing.expectEqual(0, app.columnsAway(app.lines[app.last].hz));
    typeText(app, "w");
    try std.testing.expectEqual(0, app.count);
}

test "space stops everything, and out of sight it goes on without a picture" {
    const app = startTest();
    app.tick(500);
    typeText(app, " ");
    try std.testing.expectEqual(null, app.tickInterval());
    app.tick(1000);
    try std.testing.expectEqual(5, app.count);
    typeText(app, " ");
    app.focused(false);
    const blocks = app.chain.blocks;
    app.tick(1000);
    try std.testing.expectEqual(200, app.chain.blocks - blocks);
    try std.testing.expectEqual(5, app.count);
    app.focused(true);
    app.tick(100);
    try std.testing.expectEqual(6, app.count);
}

test "stations are saved, renamed and deleted, and the file is left alone when it has a mistake" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const length = try directory.dir.realPath(io, &buffer);
    const path = try std.fmt.bufPrint(buffer[length..], "/new/radio.conf", .{});
    const app = startTest();
    app.system = .{ .io = io, .path = buffer[0 .. length + path.len] };
    app.load();
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(0, app.list.selected);
    typeText(app, "n");
    _ = press(app, .{ .named = .enter });
    try std.testing.expect(app.page.naming.is_wrong);
    typeText(app, "one two");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings("one two", app.settings.saved()[0].name.get());
    typeText(app, "r3");
    _ = press(app, .{ .named = .enter });
    var text: [1024]u8 = undefined;
    const written = try directory.dir.readFile(io, "new/radio.conf", &text);
    try std.testing.expect(std.mem.endsWith(u8, written, "station 98.500 fm one two3\n"));
    // A band, and back to the station.
    typeText(app, "xx");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(118_000_000, app.settings.hz);
    try std.testing.expectEqual(.am, app.settings.mode);
    _ = press(app, .{ .named = .enter });
    typeText(app, "ff");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(98_500_000, app.settings.hz);
    _ = press(app, .{ .named = .enter });
    typeText(app, "d");
    typeText(app, "c");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(0, app.settings.count);

    try directory.dir.writeFile(io, .{ .sub_path = "new/radio.conf", .data = "tuned 99.1 fm\nstation ninety fm Example\n" });
    app.load();
    try std.testing.expectEqual(99_100_000, app.settings.hz);
    try std.testing.expectEqual(2, app.mistake);
    try std.testing.expect(!app.save());
    try std.testing.expectEqualStrings("tuned 99.1 fm\nstation ninety fm Example\n", try directory.dir.readFile(io, "new/radio.conf", &text));
}

test "a file that can't be read is left alone, and the screen says so" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const length = try directory.dir.realPath(io, &buffer);
    const name = "/radio.conf";
    @memcpy(buffer[length..][0..name.len], name);
    // Longer than the app reads, so its end isn't known.
    const long: [stations.max_file + 1]u8 = @splat('#');
    try directory.dir.writeFile(io, .{ .sub_path = "radio.conf", .data = &long });
    const app = startTest();
    app.system = .{ .io = io, .path = buffer[0 .. length + name.len] };
    app.load();
    try std.testing.expectEqualStrings(unread_text, app.notice.get());
    _ = press(app, .{ .named = .enter });
    typeText(app, "nmine");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings("Not kept. radio.conf can't be read.", app.notice.get());
    try std.testing.expectEqual(1, app.settings.count);
    const theme = kit.BuiltInTheme.default.load();
    kit.ui.draw(app, &test_canvas, .{ .theme = &theme, .status = .{} });
    // It saves in the background and at its end too.
    app.focused(false);
    try std.testing.expect(!app.save());
    try std.testing.expectEqual(long.len, (try directory.dir.statFile(io, "radio.conf", .{})).size);
    // Radio reads it at its next start.
    try directory.dir.writeFile(io, .{ .sub_path = "radio.conf", .data = "station 99.1 fm Example\n" });
    const again = startTest();
    again.system = .{ .io = io, .path = buffer[0 .. length + name.len] };
    again.load();
    try std.testing.expect(!again.is_unread and again.save());
    // Windows has no Unix modes, and root reads everything.
    if (@import("builtin").os.tag == .windows) return;
    try directory.dir.setFilePermissions(io, "radio.conf", .fromMode(0), .{});
    var text: [1024]u8 = undefined;
    if (directory.dir.readFile(io, "radio.conf", &text)) |_| return else |_| {}
    const last = startTest();
    last.system = .{ .io = io, .path = buffer[0 .. length + name.len] };
    last.load();
    try std.testing.expect(last.is_unread and !last.save());
    try directory.dir.setFilePermissions(io, "radio.conf", .fromMode(0o600), .{});
    try std.testing.expect(std.mem.endsWith(u8, try directory.dir.readFile(io, "radio.conf", &text), "station 99.1 fm Example\n"));
}

test "what somebody else wrote into the file is read again, and never written over" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const length = try directory.dir.realPath(io, &buffer);
    const name = "/radio.conf";
    @memcpy(buffer[length..][0..name.len], name);
    var text: [1024]u8 = undefined;
    const app = startTest();
    app.system = .{ .io = io, .path = buffer[0 .. length + name.len] };
    // A first start that changes nothing leaves no file.
    app.load();
    app.focused(false);
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "radio.conf", .{}));
    app.focused(true);
    typeText(app, "c");
    app.focused(false);
    try std.testing.expect(std.mem.indexOf(u8, try directory.dir.readFile(io, "radio.conf", &text), "tuned 98.600 fm\n") != null);
    // Changed in Editor: it is read on the way back, and leaving writes nothing.
    const theirs = "# mine\ntuned 101.7 fm\nstation 99.1 fm One\n";
    try directory.dir.writeFile(io, .{ .sub_path = "radio.conf", .data = theirs });
    app.focused(true);
    try std.testing.expectEqual(101_700_000, app.settings.hz);
    try std.testing.expectEqualStrings("One", app.settings.saved()[0].name.get());
    app.focused(false);
    try std.testing.expect(app.save());
    try std.testing.expectEqualStrings(theirs, try directory.dir.readFile(io, "radio.conf", &text));
    // Changed while Radio is in front, where only the dial was turned: what plays goes on.
    app.focused(true);
    typeText(app, "c");
    const others = "tuned 90 fm\nstation 99.1 fm Two\nstation 99.3 fm Three\n";
    try directory.dir.writeFile(io, .{ .sub_path = "radio.conf", .data = others });
    app.focused(false);
    try std.testing.expect(app.save());
    try std.testing.expectEqual(101_800_000, app.settings.hz);
    try std.testing.expectEqual(2, app.settings.count);
    try std.testing.expectEqualStrings(others, try directory.dir.readFile(io, "radio.conf", &text));
    // With a station saved here at the same time, both are kept.
    for (2..4) |number| {
        app.focused(true);
        app.page = .stations;
        typeText(app, "nhere");
        var other: [64]u8 = undefined;
        const changed = try std.fmt.bufPrint(&other, "tuned 90 fm\nstation 99.{d} fm Four\n", .{number});
        try directory.dir.writeFile(io, .{ .sub_path = "radio.conf", .data = changed });
        _ = press(app, .{ .named = .enter });
        try std.testing.expectEqualStrings(changed, try directory.dir.readFile(io, "radio.conf", &text));
        var copy_name: [16]u8 = undefined;
        const copy = try directory.dir.readFile(io, try std.fmt.bufPrint(&copy_name, "radio-{d}.conf", .{number}), &text);
        try std.testing.expect(std.mem.indexOf(u8, copy, "station 101.800 fm here\n") != null);
        try std.testing.expectEqual(1, app.settings.count);
        try std.testing.expect(std.mem.indexOf(u8, app.beside.get(), "elsewhere. Your stations are in radio-") != null);
        try std.testing.expect(shows(app, "OK"));
        // The key that closes it does nothing else.
        _ = press(app, .{ .named = .esc });
        try std.testing.expect(app.page == .stations and app.beside.length == 0);
        _ = press(app, .{ .named = .esc });
    }
    // One with a mistake is left alone until it is right.
    try directory.dir.writeFile(io, .{ .sub_path = "radio.conf", .data = "station ninety fm x\n" });
    app.focused(true);
    try std.testing.expect(app.mistake == 1 and app.settings.count == 1 and !app.save());
    try directory.dir.writeFile(io, .{ .sub_path = "radio.conf", .data = "station 90 fm x\n" });
    app.focused(true);
    try std.testing.expect(app.mistake == 0);
    try std.testing.expectEqual(90_000_000, app.settings.saved()[0].hz);
    try std.testing.expect(app.save());
}

test "a new connection begins with an empty block" {
    const app = startTest();
    test_tuner.init(std.testing.io, "unused", 98_260_000);
    app.source = .{ .tuner = &test_tuner };
    app.tuned_hz = 98_260_000;
    app.filled = 5;
    app.chain.readings = 3;
    test_tuner.connections = 1;
    app.receive(&test_tuner, 0);
    try std.testing.expectEqual(0, app.filled);
    // The spectrum of before says nothing of this one.
    try std.testing.expectEqual(0, app.chain.readings);
    app.filled = 5;
    app.receive(&test_tuner, 0);
    try std.testing.expectEqual(5, app.filled);
}

test "every screen renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        const app = &test_app;
        for (std.enums.values(Example)) |example| {
            showExample(app, std.testing.io, example, &test_tuner);
            app.render(&test_canvas, context);
        }
        for (std.enums.values(kit.rtl_sdr.Problem)) |problem| {
            test_tuner.receiver.problem = problem;
            app.render(&test_canvas, context);
        }
        app.page = .{ .naming = .{ .index = 0 } };
        app.render(&test_canvas, context);
        app.page = .stations;
        typeText(app, "d");
        app.render(&test_canvas, context);
        app.source = .none;
        app.page = .main;
        app.render(&test_canvas, context);
        // The lowest and the highest frequency.
        for ([_]u32{ stations.lowest_hz, stations.highest_hz }) |hz| {
            showExample(app, std.testing.io, .narrow, &test_tuner);
            app.tune(hz);
            typeText(app, "wnb");
            app.tick(300);
            app.render(&test_canvas, context);
        }
    }
}
