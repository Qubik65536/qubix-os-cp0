//! The Sub-GHz listener's screens, which only receive. Levels compares channels with bars and
//! peak markers, Scope follows the selected channel over 30 seconds, and Bursts lists signals
//! that crossed the trigger. Z and C switch views, F and X select a channel or a burst, and
//! Enter saves the selected reading.

const std = @import("std");
const kit = @import("kit");
const recording = @import("recording.zig");
const bursts = @import("bursts.zig");
const readings = @import("readings.zig");
const Radio = @import("radio.zig").Radio;

/// For the pictures of the documents, which play the sample recording.
pub const Playback = recording.Playback;
pub const Recording = recording.Recording;
pub const sample_recording = recording.sample;

const max_channels = recording.max_channels;
/// One sample every tick, 30 seconds of them.
pub const tick_ms = 100;
const history_len = 300;
/// The peak markers hold the strongest sample of the last 10 seconds.
const peak_len = 100;
const scope_seconds = 30;
/// How long the line about a saved reading stays.
const saved_ms = 3000;
/// The level bars run from -110 to -40 dBm.
const bar_floor = -110;
const bar_ceiling = -40;
/// When the clock starts without a real one, as in the tests: Dec 19, 2026, 14:07 UTC.
pub const manual_start_ms: i64 = 1_797_689_220_000;

pub const View = enum { levels, scope, bursts };

fn isCharacter(event: kit.KeyEvent, character: u8) bool {
    return event.key == .character and event.key.character == character;
}

fn writeMhz(khz: u32, buffer: *[16]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}.{d:0>2}", .{ khz / 1000, khz % 1000 / 10 }) catch "";
}

/// Local time from UTC, by the offset between the status bar's clock and the real one, in
/// steps of 15 minutes as time zones have.
pub fn localOffsetMinutes(clock: [2]u8, now_ms: i64) i64 {
    const utc = @mod(@divFloor(now_ms, 60_000), 1440);
    var difference = @as(i64, clock[0]) * 60 + clock[1] - utc;
    if (difference < -720) difference += 1440;
    if (difference >= 840) difference -= 1440;
    return @divFloor(difference + 7, 15) * 15;
}

fn writeAgo(ms: i64, buffer: *[16]u8) []const u8 {
    const seconds = @divFloor(@max(ms, 0), 1000);
    if (seconds < 60) return std.fmt.bufPrint(buffer, "{d}s", .{seconds}) catch "";
    if (seconds < 3600) return std.fmt.bufPrint(buffer, "{d}m", .{@divFloor(seconds, 60)}) catch "";
    return std.fmt.bufPrint(buffer, "{d}h", .{@divFloor(seconds, 3600)}) catch "";
}

pub const Listener = struct {
    io: std.Io,
    radio: Radio = .none,
    /// The home folder, where readings are saved.
    home: []const u8 = "",
    real_clock: bool = false,
    now_ms: i64 = manual_start_ms,
    view: View = .levels,
    channel: usize = 0,
    level: [max_channels]?i16 = @splat(null),
    history: [max_channels][history_len]?i16 = @splat(@splat(null)),
    /// Where the next sample goes in each channel's ring.
    history_at: usize = 0,
    detector: bursts.Detector(max_channels) = .{},
    log: bursts.Log = .{},
    /// The selected burst. None follows the newest until one is chosen.
    burst: ?u32 = null,
    saved_name: [40]u8 = undefined,
    saved_len: usize = 0,
    save_error: ?anyerror = null,
    saved_left_ms: u32 = 0,

    pub fn init(io: std.Io, radio: Radio, home: []const u8) Listener {
        var listener: Listener = .{ .io = io, .radio = radio, .home = home };
        // 433.92 MHz, where most small remotes send, when the radio has it.
        for (radio.channels(), 0..) |khz, index| {
            if (khz == 433_920) listener.channel = index;
        }
        return listener;
    }

    fn channels(self: *const Listener) []const u32 {
        return self.radio.channels();
    }

    /// A sample by age: 0 is the newest.
    fn sampleAt(self: *const Listener, channel: usize, ago: usize) ?i16 {
        return self.history[channel][(self.history_at + history_len - 1 - ago) % history_len];
    }

    fn peak(self: *const Listener, channel: usize) ?i16 {
        var strongest: ?i16 = null;
        for (0..peak_len) |ago| {
            const value = self.sampleAt(channel, ago) orelse continue;
            strongest = if (strongest) |known| @max(known, value) else value;
        }
        return strongest;
    }

    /// The strongest sample of each of the last 30 seconds, oldest first. None where the
    /// receiver took no sample.
    fn seconds(self: *const Listener, channel: usize, out: *[scope_seconds]?i16) void {
        const per_second = 1000 / tick_ms;
        for (out, 0..) |*second, index| {
            second.* = null;
            for (0..per_second) |step| {
                const ago = (scope_seconds - 1 - index) * per_second + step;
                const value = self.sampleAt(channel, ago) orelse continue;
                second.* = if (second.*) |known| @max(known, value) else value;
            }
        }
    }

    fn selectedBurst(self: *const Listener) ?*const bursts.Burst {
        if (self.log.count == 0) return null;
        if (self.burst) |id| return self.log.get(id);
        return self.log.newest(0);
    }

    fn selectedBurstIndex(self: *const Listener) usize {
        return if (self.burst) |id| self.log.indexOf(id) orelse 0 else 0;
    }

    fn channelOf(self: *const Listener, khz: u32) ?usize {
        for (self.channels(), 0..) |known, index| if (known == khz) return index;
        return null;
    }

    pub fn tickInterval(self: *const Listener) ?u32 {
        return if (self.radio == .none) null else tick_ms;
    }

    pub fn tick(self: *Listener, elapsed_ms: u32) void {
        if (self.real_clock) self.now_ms = std.Io.Clock.real.now(self.io).toMilliseconds() else self.now_ms += elapsed_ms;
        // Scope listens to its channel alone; the other views go round all of them.
        var listen: [max_channels]bool = @splat(self.view != .scope);
        listen[self.channel] = true;
        const count = self.channels().len;
        var frame: recording.Frame = .{};
        self.radio.sample(elapsed_ms, listen[0..count], &frame);
        // A long tick fills the slots it covers with what it found.
        const slots = std.math.clamp(elapsed_ms / tick_ms, 1, history_len);
        for (0..slots) |slot| {
            for (0..count) |channel| self.history[channel][(self.history_at + slot) % history_len] = frame.dbm[channel];
        }
        self.history_at = (self.history_at + slots) % history_len;
        for (self.channels(), 0..) |khz, channel| {
            self.level[channel] = frame.dbm[channel];
            self.detector.feed(channel, khz, frame.dbm[channel], self.now_ms, &self.log);
        }
        if (frame.pulses) |pulses| self.detector.attach(self.channelOf(pulses.khz), pulses, self.now_ms, &self.log);
        if (self.burst) |id| if (self.log.indexOf(id) == null) {
            self.burst = null;
        };
        self.saved_left_ms -|= elapsed_ms;
    }

    fn writeReading(self: *const Listener, writer: *std.Io.Writer) !void {
        const khz = self.channels()[self.channel];
        switch (self.view) {
            .levels => {
                var list: [max_channels]readings.ChannelLevel = undefined;
                for (self.channels(), 0..) |known, channel| list[channel] = .{ .khz = known, .level = self.level[channel], .peak = self.peak(channel) };
                try readings.levels(writer, self.now_ms, khz, list[0..self.channels().len]);
            },
            .scope => {
                var list: [scope_seconds]?i16 = undefined;
                self.seconds(self.channel, &list);
                try readings.scope(writer, self.now_ms, khz, &list);
            },
            .bursts => try readings.burst(writer, self.selectedBurst() orelse return error.NoBurst),
        }
    }

    fn save(self: *Listener) void {
        if (self.channels().len == 0) return;
        if (self.view == .bursts and self.log.count == 0) return;
        var buffer: [4096]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        self.saved_left_ms = saved_ms;
        self.save_error = null;
        self.writeReading(&writer) catch |err| {
            self.save_error = err;
            return;
        };
        if (self.home.len == 0) {
            self.save_error = error.NoHomeFolder;
            return;
        }
        self.saved_len = (readings.save(self.io, self.home, self.now_ms, writer.buffered(), &self.saved_name) catch |err| {
            self.save_error = err;
            return;
        }).len;
    }

    pub fn handleKey(self: *Listener, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        if (event.is(.esc)) return .quit;
        const views = std.enums.values(View).len;
        if (event.is(.left) or isCharacter(event, 'z')) self.view = @fromBackingInt(@intCast((@backingInt(self.view) + views - 1) % views));
        if (event.is(.right) or isCharacter(event, 'c')) self.view = @fromBackingInt(@intCast((@backingInt(self.view) + 1) % views));
        const up = event.is(.up) or isCharacter(event, 'f');
        const down = event.is(.down) or isCharacter(event, 'x');
        if (up or down) switch (self.view) {
            .levels, .scope => {
                const count = self.channels().len;
                if (count > 0) self.channel = if (down) @min(self.channel + 1, count - 1) else self.channel -| 1;
            },
            .bursts => if (self.log.count > 0) {
                const index = self.selectedBurstIndex();
                const chosen = if (down) @min(index + 1, self.log.count - 1) else index -| 1;
                self.burst = self.log.newest(chosen).id;
            },
        };
        if (event.is(.enter)) self.save();
        return .none;
    }

    fn renderLevels(self: *const Listener, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        kit.mono.draw(canvas, 7, 26, "MHz", theme.text);
        kit.mono.draw(canvas, 74, 26, "Level", theme.name);
        var peak_buffer: [16]u8 = undefined;
        const peak_text = if (self.peak(self.channel)) |value| std.fmt.bufPrint(&peak_buffer, "Peak {d}", .{value}) catch "" else "Peak --";
        kit.mono.draw(canvas, 182, 26, peak_text, theme.highlight);
        kit.mono.drawRightAligned(canvas, 310, 26, "dBm", theme.text);
        const count = self.channels().len;
        const first = @min(self.channel -| 5, count -| 6);
        for (first..@min(count, first + 6)) |channel| {
            const top = 43 + @as(i32, @intCast(channel - first)) * 18;
            const selected = channel == self.channel;
            if (selected) canvas.fill(.{ .x = 4, .y = top - 4, .w = 312, .h = 17 }, theme.selected_tile);
            const label = if (selected) theme.text_on_main else theme.text;
            var mhz: [16]u8 = undefined;
            kit.mono.draw(canvas, 9, top, writeMhz(self.channels()[channel], &mhz), label);
            const track: kit.Rect = .{ .x = 74, .y = top, .w = 196, .h = 9 };
            if (selected) canvas.fill(track, theme.background);
            if (self.level[channel]) |dbm| {
                const width = @divTrunc((std.math.clamp(dbm, bar_floor, bar_ceiling) - bar_floor) * track.w, bar_ceiling - bar_floor);
                canvas.fill(.{ .x = track.x, .y = top, .w = width, .h = 9 }, if (selected) theme.highlight else theme.icon);
            }
            if (self.peak(channel)) |dbm| {
                const at = @divTrunc((std.math.clamp(dbm, bar_floor, bar_ceiling) - bar_floor) * track.w, bar_ceiling - bar_floor);
                canvas.fill(.{ .x = track.x + at, .y = top - 2, .w = 2, .h = 13 }, if (selected) theme.text_on_main else theme.name);
            }
            var value: [8]u8 = undefined;
            const text = if (self.level[channel]) |dbm| std.fmt.bufPrint(&value, "{d}", .{dbm}) catch "" else "--";
            kit.mono.drawRightAligned(canvas, 310, top, text, if (selected) theme.text_on_main else theme.name);
        }
    }

    fn renderScope(self: *const Listener, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        var mhz: [16]u8 = undefined;
        var header: [24]u8 = undefined;
        kit.mono.draw(canvas, 7, 26, std.fmt.bufPrint(&header, "{s} MHz", .{writeMhz(self.channels()[self.channel], &mhz)}) catch "", theme.name);
        var level: [16]u8 = undefined;
        kit.mono.draw(canvas, 118, 26, if (self.level[self.channel]) |dbm| std.fmt.bufPrint(&level, "{d} dBm", .{dbm}) catch "" else "-- dBm", theme.highlight);
        var peak_buffer: [16]u8 = undefined;
        kit.mono.draw(canvas, 222, 26, if (self.peak(self.channel)) |dbm| std.fmt.bufPrint(&peak_buffer, "Peak {d}", .{dbm}) catch "" else "Peak --", theme.name);
        const box: kit.Rect = .{ .x = 6, .y = 47, .w = 308, .h = 83 };
        canvas.fill(box, theme.tile);
        // -40, -70 and -100 dBm: dotted lines, and their labels on the left.
        const lines = [_]struct { []const u8, i32 }{ .{ "-40", 57 }, .{ "-70", 89 }, .{ "-100", 121 } };
        for (lines) |line| {
            kit.mono.draw(canvas, 10, line[1] - 4, line[0], theme.text);
            var x: i32 = 42;
            while (x < 310) : (x += 6) canvas.fill(.{ .x = x, .y = line[1], .w = 2, .h = 1 }, theme.main);
        }
        var list: [scope_seconds]?i16 = undefined;
        self.seconds(self.channel, &list);
        for (list, 0..) |second, index| {
            const dbm = second orelse continue;
            // -100 dBm at y 121 and -40 at y 57; weaker ones still show a stub.
            const y = std.math.clamp(121 - @divTrunc((@as(i32, dbm) + 100) * 64, 60), box.y + 2, box.y + box.h - 4);
            const x = 43 + @as(i32, @intCast(index)) * 9;
            canvas.fill(.{ .x = x, .y = y, .w = 7, .h = box.y + box.h - y }, if (dbm >= bursts.trigger_dbm) theme.highlight else theme.icon);
        }
        kit.mono.draw(canvas, 43, 136, "-30 s", theme.text);
        kit.mono.drawRightAligned(canvas, 304, 136, "now", theme.name);
    }

    fn renderBursts(self: *const Listener, canvas: *kit.Canvas, theme: *const kit.Theme, context: kit.Context) void {
        const columns = [_]struct { []const u8, i32 }{ .{ "Time", 10 }, .{ "MHz", 111 }, .{ "dBm", 205 }, .{ "Ago", 264 } };
        for (columns) |column| kit.mono.draw(canvas, column[1], 26, column[0], theme.text);
        if (self.log.count == 0) {
            kit.mono.draw(canvas, 10, 56, "No bursts yet.", theme.name);
            kit.mono.draw(canvas, 10, 76, "Signals above the trigger show here.", theme.text);
        }
        const selected = self.selectedBurstIndex();
        const first = @min(selected -| 3, self.log.count -| 4);
        const offset = localOffsetMinutes(context.status.clock, self.now_ms) * 60_000;
        for (first..@min(self.log.count, first + 4)) |index| {
            const burst = self.log.newest(index);
            const rect: kit.Rect = .{ .x = 4, .y = 43 + @as(i32, @intCast(index - first)) * 21, .w = 312, .h = 19 };
            const is_selected = index == selected;
            if (is_selected) canvas.fill(rect, theme.selected_tile);
            const color = if (is_selected) theme.text_on_main else theme.name;
            const time: readings.Time = .fromMs(burst.start_ms + offset);
            var texts: [4][16]u8 = undefined;
            const values = [_][]const u8{
                std.fmt.bufPrint(&texts[0], "{d:0>2}:{d:0>2}:{d:0>2}", .{ time.hour, time.minute, time.second }) catch "",
                writeMhz(burst.khz, &texts[1]),
                std.fmt.bufPrint(&texts[2], "{d}", .{burst.peak_dbm}) catch "",
                writeAgo(self.now_ms - burst.start_ms, &texts[3]),
            };
            for (columns, values) |column, value| kit.mono.draw(canvas, column[1], rect.y + 5, value, color);
        }
        canvas.fill(.{ .x = 6, .y = 128, .w = 308, .h = 1 }, theme.main);
        var trigger: [24]u8 = undefined;
        kit.mono.draw(canvas, 9, 136, std.fmt.bufPrint(&trigger, "Trigger {d} dBm", .{bursts.trigger_dbm}) catch "", theme.text);
        var hits: [24]u8 = undefined;
        kit.mono.drawRightAligned(canvas, 310, 136, std.fmt.bufPrint(&hits, "Last {d} hit{s}", .{ self.log.count, if (self.log.count == 1) "" else "s" }) catch "", theme.highlight);
    }

    pub fn render(self: *const Listener, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        kit.wallpaper.drawDots(canvas, theme);
        if (self.channels().len == 0) {
            kit.mono.draw(canvas, 9, 27, "No radio.", theme.name);
            kit.mono.draw(canvas, 9, 49, "Plug in the CC1101 cap, which has one.", theme.text);
            kit.mono.draw(canvas, 9, 71, "QUBIX_RADIO names a recording to", theme.text);
            kit.mono.draw(canvas, 9, 90, "play instead, such as src/sample.rec.", theme.text);
            kit.widgets.drawTitleBar(canvas, theme, "sub-ghz", context.status);
            kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "back" }}, null);
            return;
        }
        switch (self.view) {
            .levels => self.renderLevels(canvas, theme),
            .scope => self.renderScope(canvas, theme),
            .bursts => self.renderBursts(canvas, theme, context),
        }
        kit.widgets.drawTitleBar(canvas, theme, switch (self.view) {
            .levels => "sub-ghz / levels",
            .scope => "sub-ghz / scope",
            .bursts => "sub-ghz / bursts",
        }, context.status);
        if (self.saved_left_ms > 0) {
            var line: [48]u8 = undefined;
            const text = if (self.save_error) |err|
                std.fmt.bufPrint(&line, "not saved: {t}", .{err}) catch "not saved"
            else
                std.fmt.bufPrint(&line, "saved {s}", .{self.saved_name[0..self.saved_len]}) catch "saved";
            kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "ent", .action = text }}, null);
            return;
        }
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "z/c", .action = "view" },
            .{ .key = "f/x", .action = switch (self.view) {
                .levels => "channel",
                .scope => "tune",
                .bursts => "burst",
            } },
            .{ .key = "ent", .action = "save" },
        }, null);
    }

    /// The screen in a given state, for the pictures of the documents: the radio played for
    /// some seconds, one view, and the burst that many places down the log selected.
    pub fn showing(io: std.Io, radio: Radio, view: View, played_s: u32, older: usize) Listener {
        var listener: Listener = .init(io, radio, "");
        for (0..played_s * 1000 / tick_ms) |_| listener.tick(tick_ms);
        listener.view = view;
        if (older > 0 and listener.log.count > 0) listener.burst = listener.log.newest(@min(older, listener.log.count - 1)).id;
        return listener;
    }
};

// The tests: the sample recording, played in ticks as the runtime would.

var test_playback: recording.Playback = undefined;
var test_listener: Listener = undefined;
var test_canvas: kit.Canvas = .{};

fn startSample() *Listener {
    test_playback = .init(recording.Recording.init(recording.sample) catch unreachable);
    test_listener = .init(std.testing.io, .{ .recorded = &test_playback }, "");
    return &test_listener;
}

fn play(listener: *Listener, ms: u32) void {
    for (0..ms / tick_ms) |_| listener.tick(tick_ms);
}

fn press(listener: *Listener, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return listener.handleKey(.{ .key = key, .down = true });
}

fn pressCharacter(listener: *Listener, character: u8) kit.Action {
    return press(listener, .{ .character = character });
}

fn renderBoth(listener: *const Listener) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        listener.render(&test_canvas, .{ .theme = &theme, .status = .{ .clock = .{ 14, 7 } } });
    }
}

test "the recording's bursts are found on their channels, with their pulses" {
    const listener = startSample();
    try std.testing.expectEqual(4, listener.channel); // 433.92 MHz
    play(listener, 22_000);
    // The bursts at 3, 7.5, 11, 14.2 and 19 s.
    try std.testing.expectEqual(5, listener.log.count);
    const newest = listener.log.newest(0);
    try std.testing.expectEqual(433_920, newest.khz);
    try std.testing.expect(newest.peak_dbm >= -54 and newest.peak_dbm <= -52);
    try std.testing.expectEqual(50, newest.pulses.count);
    try std.testing.expectEqual(433_420, listener.log.newest(3).khz);
    try std.testing.expectEqual(0, listener.log.newest(4).pulses.count);
    try std.testing.expectEqual(manual_start_ms + 3000, listener.log.newest(4).start_ms);
    renderBoth(listener);
}

test "Levels and Scope share the channel, Scope leaves gaps where it didn't listen" {
    const listener = startSample();
    play(listener, 2000);
    _ = pressCharacter(listener, 'f'); // 433.82
    _ = pressCharacter(listener, 'c');
    try std.testing.expectEqual(View.scope, listener.view);
    play(listener, 2000);
    // In Scope only 433.82 was sampled: the other channels have a gap.
    try std.testing.expect(listener.sampleAt(3, 0) != null);
    try std.testing.expectEqual(null, listener.sampleAt(4, 0));
    try std.testing.expect(listener.sampleAt(4, 25) != null);
    _ = pressCharacter(listener, 'x'); // tune to 433.92 in Scope
    _ = pressCharacter(listener, 'z');
    try std.testing.expectEqual(View.levels, listener.view);
    try std.testing.expectEqual(4, listener.channel);
    _ = pressCharacter(listener, 'z');
    try std.testing.expectEqual(View.bursts, listener.view);
    // The recording's own gap from 24 to 26 s shows as a missing second at 25.5 s.
    listener.view = .levels;
    play(listener, 21_500);
    var list: [scope_seconds]?i16 = undefined;
    listener.seconds(0, &list);
    try std.testing.expectEqual(null, list[scope_seconds - 1]);
    try std.testing.expect(list[scope_seconds - 5] != null);
    // Before the app started there was nothing either.
    try std.testing.expectEqual(null, list[0]);
    renderBoth(listener);
}

test "an older burst stays selected across views, and Enter saves that one" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const listener = startSample();
    listener.home = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    play(listener, 16_000);
    listener.view = .bursts;
    // The newest is 433.82 MHz at 14.2 s; one down is 433.92 MHz at 11 s.
    _ = pressCharacter(listener, 'x');
    const chosen = listener.selectedBurst().?.*;
    try std.testing.expectEqual(433_920, chosen.khz);
    _ = pressCharacter(listener, 'c');
    play(listener, 6000); // the burst at 19 s arrives meanwhile
    _ = pressCharacter(listener, 'z');
    try std.testing.expectEqual(View.bursts, listener.view);
    try std.testing.expectEqual(chosen.id, listener.selectedBurst().?.id);
    try std.testing.expectEqual(2, listener.selectedBurstIndex());
    _ = press(listener, .{ .named = .enter });
    try std.testing.expectEqual(null, listener.save_error);
    renderBoth(listener);
    var name_buffer: [64]u8 = undefined;
    const name = try std.fmt.bufPrint(&name_buffer, "sub-ghz/{s}", .{listener.saved_name[0..listener.saved_len]});
    var text_buffer: [1024]u8 = undefined;
    const text = try home.dir.readFile(io, name, &text_buffer);
    var expected: [1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&expected);
    try readings.burst(&writer, &chosen);
    try std.testing.expectEqualStrings(writer.buffered(), text);
    // Levels and Scope save too; without a home folder saving says so.
    for ([_]View{ .levels, .scope }) |view| {
        listener.view = view;
        listener.now_ms += 1000;
        _ = press(listener, .{ .named = .enter });
        try std.testing.expectEqual(null, listener.save_error);
    }
    listener.home = "";
    _ = press(listener, .{ .named = .enter });
    try std.testing.expect(listener.save_error != null);
    renderBoth(listener);
    play(listener, saved_ms);
    try std.testing.expectEqual(0, listener.saved_left_ms);
}

test "without a radio, and in every view for the pictures, it renders" {
    var listener: Listener = .init(std.testing.io, .none, "");
    renderBoth(&listener);
    try std.testing.expectEqual(null, listener.tickInterval());
    _ = pressCharacter(&listener, 'x');
    _ = press(&listener, .{ .named = .enter });
    listener.tick(100);
    try std.testing.expectEqual(kit.Action.quit, press(&listener, .{ .named = .esc }));
    for (std.enums.values(View)) |view| {
        test_playback = .init(try recording.Recording.init(recording.sample));
        const shown = Listener.showing(std.testing.io, .{ .recorded = &test_playback }, view, 31, 2);
        renderBoth(&shown);
    }
    try std.testing.expectEqual(60, localOffsetMinutes(.{ 15, 7 }, manual_start_ms));
    try std.testing.expectEqual(-330, localOffsetMinutes(.{ 8, 37 }, manual_start_ms));
    try std.testing.expectEqual(0, localOffsetMinutes(.{ 14, 8 }, manual_start_ms));
}

test "random keys and signals keep every rule" {
    var prng: std.Random.DefaultPrng = .init(0x1157);
    const random = prng.random();
    const listener = startSample();
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'z' }, .{ .character = 'c' }, .{ .character = 'f' }, .{ .character = 'x' },
        .{ .named = .up },     .{ .named = .down },   .{ .named = .left },   .{ .named = .right },
        .{ .named = .enter },  .{ .named = .esc },
    };
    for (0..5000) |_| {
        const choice = random.uintLessThan(usize, keys.len + 4);
        if (choice < keys.len) {
            const before = listener.burst;
            const view = listener.view;
            if (press(listener, keys[choice]) == .quit) {
                listener.view = .levels;
                continue;
            }
            // Switching views keeps the selected burst.
            if (listener.view != view) try std.testing.expectEqual(before, listener.burst);
        } else listener.tick(random.uintAtMost(u32, 1500));
        try std.testing.expect(listener.channel < listener.channels().len);
        if (listener.burst) |id| try std.testing.expect(listener.log.indexOf(id) != null);
        try std.testing.expect(listener.log.count <= bursts.max_log);
        renderBoth(listener);
        // Esc leads out from every view at once.
        try std.testing.expectEqual(kit.Action.quit, listener.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    }
}
