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
/// A radio that gives no sample for this many ticks has stopped answering, such as when its cap
/// came off. It has then lost its settings too, so the app has to open it again.
const lost_ticks = 20;
/// How long the line about a saved reading stays.
const saved_ms = 3000;
/// The level bars run from -110 to -40 dBm.
const bar_floor = -110;
const bar_ceiling = -40;
/// When the clock starts without a real one, as in the tests: Dec 19, 2026, 14:07 UTC.
pub const manual_start_ms: i64 = 1_797_689_220_000;

pub const View = enum { levels, scope, bursts };

/// Levels shows six channels at once, Bursts five.
const shown_channels = 6;
const shown_bursts = 5;
const bar_height = 13;
/// The levels at the bottom and the top of the scope, and the weakest one it draws: a sample
/// below still shows as a stub, as it was received.
const scope_floor = -110;
const scope_ceiling = -30;
const scope_stub = scope_floor + 3;
/// What the lines of the scope mark. The kit puts the labels left of the bars.
const scope_lines = [_]kit.ui.ChartGuide{ .{ .value = -40, .label = "-40" }, .{ .value = -70, .label = "-70" }, .{ .value = -100, .label = "-100" } };

fn isCharacter(event: kit.KeyEvent, character: u8) bool {
    return event.key == .character and event.key.character == character;
}

fn writeMhz(khz: u32, buffer: *[16]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}.{d:0>2}", .{ khz / 1000, khz % 1000 / 10 }) catch "";
}

fn writeAgo(ms: i64, buffer: *[16]u8) []const u8 {
    const seconds = @divFloor(@max(ms, 0), 1000);
    if (seconds < 60) return std.fmt.bufPrint(buffer, "{d}s", .{seconds}) catch "";
    if (seconds < 3600) return std.fmt.bufPrint(buffer, "{d}m", .{@divFloor(seconds, 60)}) catch "";
    return std.fmt.bufPrint(buffer, "{d}h", .{@divFloor(seconds, 3600)}) catch "";
}

/// A channel's level as a bar from -110 to -40 dBm, with a mark at its peak. The mark takes
/// the role the kit gives a part of a selected row.
const Bar = struct { level: ?i16, peak: ?i16, selected: bool, filled: bool, mark: kit.Role };

fn barAt(dbm: i16, width: i32) i32 {
    return @divTrunc((std.math.clamp(dbm, bar_floor, bar_ceiling) - bar_floor) * width, bar_ceiling - bar_floor);
}

fn drawBar(bar: Bar, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    // The mark reaches past the bar, so the bar is the middle of the rect.
    const track: kit.Rect = .{ .x = rect.x, .y = rect.y + 2, .w = rect.w - 2, .h = rect.h - 4 };
    if (bar.filled) canvas.fill(track, theme.background);
    if (bar.level) |dbm| canvas.fill(.{ .x = track.x, .y = track.y, .w = barAt(dbm, track.w), .h = track.h }, if (bar.selected) theme.highlight else theme.icon);
    if (bar.peak) |dbm| canvas.fill(.{ .x = track.x + barAt(dbm, track.w), .y = rect.y, .w = 2, .h = rect.h }, bar.mark.of(theme));
}

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "listener-bursts";

/// Why there is no radio: what is missing, what to do, and last a detail for who wants to look further.
pub const Problem = struct {
    title: []const u8 = "There is no radio.",
    advice: []const u8 = "Turn the device off, then put on the CC1101 Cap (Cap-CC1101) with its antenna.",
    detail: []const u8 = "",
};

pub const Listener = struct {
    io: std.Io,
    radio: Radio = .none,
    /// Why there is no radio, for the screen.
    problem: Problem = .{},
    /// The home folder, where readings are saved.
    home: []const u8 = "",
    real_clock: bool = false,
    now_ms: i64 = manual_start_ms,
    /// The time since the start, for lengths and ages. The real clock can jump, this one can't.
    steady_ms: i64 = 0,
    /// Time that has no place in the history yet, less than a sample's.
    unplaced_ms: u32 = 0,
    /// The time zone of the bursts' times and the readings' names.
    zone: kit.time.Zone = .utc,
    current: View = .levels,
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
    /// That only a part of the recording is played, for a moment.
    part: []const u8 = "",
    part_left_ms: u32 = 0,
    /// Ticks in a row in which the radio gave no sample.
    silent_ticks: u32 = 0,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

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

    /// A recording may have long gaps; the radio always has a sample while it answers.
    fn isLost(self: *const Listener) bool {
        return self.radio == .cc1101 and self.silent_ticks >= lost_ticks;
    }

    /// Says that something of the recording is left out.
    pub fn sayPart(self: *Listener, text: []const u8) void {
        self.part = text;
        self.part_left_ms = kit.readingMs(text, saved_ms);
    }

    pub fn tickInterval(self: *const Listener) ?u32 {
        return if (self.radio == .none) null else tick_ms;
    }

    pub fn tick(self: *Listener, elapsed_ms: u32) void {
        if (self.real_clock) self.now_ms = std.Io.Clock.real.now(self.io).toMilliseconds() else self.now_ms += elapsed_ms;
        self.steady_ms += elapsed_ms;
        // Scope listens to its channel alone; the other views go round all of them.
        var listen: [max_channels]bool = @splat(self.current != .scope);
        listen[self.channel] = true;
        const count = self.channels().len;
        var frame: recording.Frame = .{};
        if (!self.isLost()) {
            self.radio.sample(elapsed_ms, listen[0..count], &frame);
            self.silent_ticks = for (frame.dbm[0..count]) |dbm| {
                if (dbm != null) break 0;
            } else self.silent_ticks + 1;
        }
        // The sample is of now. After a long tick, such as when the device was busy, nothing is known of the time before it.
        self.unplaced_ms +|= elapsed_ms;
        const slots = std.math.clamp(self.unplaced_ms / tick_ms, 1, history_len);
        self.unplaced_ms = if (self.unplaced_ms < tick_ms) 0 else self.unplaced_ms % tick_ms;
        for (0..slots) |slot| {
            for (0..count) |channel| self.history[channel][(self.history_at + slot) % history_len] = if (slot + 1 == slots) frame.dbm[channel] else null;
        }
        self.history_at = (self.history_at + slots) % history_len;
        const now: bursts.Moment = .{ .steady_ms = self.steady_ms, .real_ms = self.now_ms };
        for (self.channels(), 0..) |khz, channel| {
            self.level[channel] = frame.dbm[channel];
            self.detector.feed(channel, khz, frame.dbm[channel], now, &self.log);
        }
        if (frame.pulses) |pulses| self.detector.attach(self.channelOf(pulses.khz), pulses, now, &self.log);
        if (self.burst) |id| if (self.log.indexOf(id) == null) {
            self.burst = null;
        };
        self.saved_left_ms -|= elapsed_ms;
        self.part_left_ms -|= elapsed_ms;
    }

    fn writeReading(self: *const Listener, writer: *std.Io.Writer) !void {
        const khz = self.channels()[self.channel];
        switch (self.current) {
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
        if (self.current == .bursts and self.log.count == 0) return;
        var buffer: [4096]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        self.saved_left_ms = saved_ms;
        self.save_error = null;
        self.writeReading(&writer) catch |err| {
            std.log.info("reading not written: {t}", .{err});
            self.save_error = err;
            return;
        };
        if (self.home.len == 0) {
            self.save_error = error.NoHomeFolder;
            return;
        }
        self.saved_len = (readings.save(self.io, self.home, self.zone.local(@divFloor(self.now_ms, 1000)), writer.buffered(), &self.saved_name) catch |err| {
            std.log.info("reading not saved: {t}", .{err});
            self.save_error = err;
            return;
        }).len;
    }

    /// A change of view brought the bursts. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Listener) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    pub fn handleKey(self: *Listener, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        if (event.is(.esc)) return .quit;
        const before = self.current;
        const views = std.enums.values(View).len;
        if (event.is(.left) or isCharacter(event, 'z')) self.current = @fromBackingInt(@intCast((@backingInt(self.current) + views - 1) % views));
        if (event.is(.right) or isCharacter(event, 'c')) self.current = @fromBackingInt(@intCast((@backingInt(self.current) + 1) % views));
        if (self.current != before and self.current == .bursts and self.channels().len > 0) self.reachExample();
        const up = event.is(.up) or isCharacter(event, 'f');
        const down = event.is(.down) or isCharacter(event, 'x');
        if (up or down) switch (self.current) {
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
        // Held, Enter would save a file with every repeat.
        if (event.is(.enter) and !event.repeat) self.save();
        return .none;
    }

    fn peakText(self: *const Listener, ui: *kit.Ui) []const u8 {
        return if (self.peak(self.channel)) |dbm| ui.print("Peak {d}", .{dbm}) else "Peak --";
    }

    /// One channel: its frequency, a bar of its level with the peak marked, and the level.
    fn levelRow(self: *const Listener, ui: *kit.Ui, channel: usize) *kit.ui.Element {
        const selected = channel == self.channel;
        const filled = selected and ui.theme.selected == .fill;
        var mhz: [16]u8 = undefined;
        const value = if (self.level[channel]) |dbm| ui.print("{d}", .{dbm}) else "--";
        const bar: Bar = .{ .level = self.level[channel], .peak = self.peak(channel), .selected = selected, .filled = filled, .mark = ui.selectedRole(selected, .name) };
        const row = ui.selectable(ui.row().height(kit.ui.dense_height).alignment(.center).gap(.medium).paddingX(.small), selected);
        return row.children(.{
            ui.text(ui.keepBytes(writeMhz(self.channels()[channel], &mhz))).width(kit.mono.measure("000.00")).color(ui.selectedRole(selected, .text)),
            ui.paint(bar, drawBar).grow().height(bar_height),
            ui.row().width(kit.mono.measure("-100")).justify(.end).child(ui.text(value)),
        });
    }

    fn levels(self: *const Listener, ui: *kit.Ui) void {
        const header = ui.row().gap(.medium).paddingX(.small).children(.{
            ui.text("MHz").width(kit.mono.measure("000.00")),
            ui.row().grow().gap(.large).children(.{ ui.text("Level").color(.name), ui.text(self.peakText(ui)).color(.highlight) }),
            ui.row().width(kit.mono.measure("-100")).justify(.end).child(ui.text("dBm")),
        });
        const rows = ui.column().gap(.tiny);
        const count = self.channels().len;
        const first = @min(self.channel -| (shown_channels - 1), count -| shown_channels);
        for (first..@min(count, first + shown_channels)) |channel| _ = rows.child(self.levelRow(ui, channel));
        ui.add(.{ header, rows });
    }

    fn scope(self: *const Listener, ui: *kit.Ui) void {
        var mhz: [16]u8 = undefined;
        var strongest: [scope_seconds]?i16 = undefined;
        self.seconds(self.channel, &strongest);
        // A bar for each second, with a gap where the receiver took no sample.
        var bars: [scope_seconds]i32 = undefined;
        for (strongest, &bars) |second, *bar| bar.* = if (second) |dbm| @max(dbm, scope_stub) else kit.ui.missing_sample;
        const chart = ui.chart(&bars, .{
            .low = scope_floor,
            .high = scope_ceiling,
            .threshold = bursts.trigger_dbm,
            .gap = .tiny,
            .guides = &scope_lines,
            .unlit = .icon,
        });
        // The times stand under the bars, right of the widest label.
        const bars_left = kit.mono.measure("-100") + kit.ui.Space.small.pixels();
        ui.add(.{
            ui.row().gap(.large).paddingX(.small).children(.{
                ui.textf("{s} MHz", .{writeMhz(self.channels()[self.channel], &mhz)}).color(.name),
                ui.text(if (self.level[self.channel]) |dbm| ui.print("{d} dBm", .{dbm}) else "-- dBm").color(.highlight),
                ui.text(self.peakText(ui)).color(.name),
            }),
            ui.column().grow().fillWidth().paddingX(.small).background(.tile).child(chart),
            ui.row().paddingLeft(.px(bars_left + kit.ui.Space.small.pixels())).paddingRight(.medium).children(.{ ui.text("-30 s"), ui.spacer(), ui.text("Now").color(.name) }),
        });
    }

    fn burstsView(self: *const Listener, ui: *kit.Ui) void {
        const columns = [_]kit.ui.TableColumn{ .{ .title = "Time" }, .{ .title = "MHz" }, .{ .title = "dBm", .alignment = .end }, .{ .title = "Ago", .alignment = .end } };
        const selected = self.selectedBurstIndex();
        const first = @min(selected -| (shown_bursts - 1), self.log.count -| shown_bursts);
        const shown = @min(self.log.count, first + shown_bursts) - first;
        var cells: [shown_bursts][4][]const u8 = undefined;
        var rows: [shown_bursts][]const []const u8 = undefined;
        for (cells[0..shown], rows[0..shown], first..) |*line, *row, index| {
            const burst = self.log.newest(index);
            const time = self.zone.local(@divFloor(burst.start_ms, 1000));
            var mhz: [16]u8 = undefined;
            var ago: [16]u8 = undefined;
            line.* = .{
                ui.print("{d:0>2}:{d:0>2}:{d:0>2}", .{ time.hour, time.minute, time.second }),
                ui.keepBytes(writeMhz(burst.khz, &mhz)),
                ui.print("{d}", .{burst.peak_dbm}),
                ui.keepBytes(writeAgo(self.steady_ms - burst.steady_ms, &ago)),
            };
            row.* = line;
        }
        const list = if (self.log.count == 0)
            ui.emptyState("There are no bursts yet.", .{ .detail = "Signals above the trigger show here." })
        else
            ui.table(&columns, rows[0..shown], .{ .selected = selected - first, .compact = true });
        ui.add(.{
            list,
            ui.spacer(),
            ui.row().borderTop(.main).paddingTop(.tiny).paddingX(.small).children(.{
                ui.textf("Trigger {d} dBm", .{bursts.trigger_dbm}),
                ui.spacer(),
                ui.textf("Last {d} Hit{s}", .{ self.log.count, if (self.log.count == 1) "" else "s" }).color(.highlight),
            }),
        });
    }

    fn savedText(self: *const Listener, ui: *kit.Ui) []const u8 {
        if (self.save_error) |err| return ui.print("Not Saved: {s}", .{readings.reason(err)});
        return ui.print("Saved {s}", .{self.saved_name[0..self.saved_len]});
    }

    pub fn view(self: *const Listener, ui: *kit.Ui) void {
        if (self.channels().len == 0) {
            ui.title("Sub-GHz");
            ui.hint("Esc", "Back");
            const problem = self.problem;
            return ui.add(ui.emptyState(problem.title, .{ .detail = problem.advice }).child(if (problem.detail.len > 0) ui.text(problem.detail).font(.small) else null));
        }
        if (self.part_left_ms > 0) ui.notification(self.part);
        ui.title(switch (self.current) {
            .levels => "Sub-GHz / Levels",
            .scope => "Sub-GHz / Scope",
            .bursts => "Sub-GHz / Bursts",
        });
        const moves: [2]kit.widgets.Hint = .{ .{ .key = "Z/C", .action = "View" }, .{ .key = "F/X", .action = switch (self.current) {
            .levels => "Channel",
            .scope => "Tune",
            .bursts => "Burst",
        } } };
        if (self.saved_left_ms > 0) {
            // What was saved takes the room of the other hints for a moment.
            ui.hint("Ent", self.savedText(ui));
            ui.help(&moves);
        } else {
            ui.hints(&moves);
            ui.hint("Ent", "Save");
        }
        // The log of bursts stays, whatever happened to the radio.
        if (self.isLost() and self.current != .bursts) {
            return ui.add(ui.emptyState("The radio doesn't answer.", .{ .detail = "Turn the device off, and push the CC1101 Cap (Cap-CC1101) on firmly." }));
        }
        switch (self.current) {
            .levels => self.levels(ui),
            .scope => self.scope(ui),
            .bursts => self.burstsView(ui),
        }
    }

    /// The whole frame, for the snapshots, which draw the listener outside the runtime.
    pub fn render(self: *const Listener, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// The screen in a given state, for the pictures of the documents: the radio played for
    /// some seconds, one view, and the burst that many places down the log selected.
    pub fn showing(io: std.Io, radio: Radio, shown_view: View, played_s: u32, older: usize) Listener {
        var listener: Listener = .init(io, radio, "");
        for (0..played_s * 1000 / tick_ms) |_| listener.tick(tick_ms);
        listener.current = shown_view;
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

/// As if the system opened the app for this example of its tour, or for none with "".
fn setExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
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
    try std.testing.expectEqual(View.scope, listener.current);
    play(listener, 2000);
    // In Scope only 433.82 was sampled: the other channels have a gap.
    try std.testing.expect(listener.sampleAt(3, 0) != null);
    try std.testing.expectEqual(null, listener.sampleAt(4, 0));
    try std.testing.expect(listener.sampleAt(4, 25) != null);
    _ = pressCharacter(listener, 'x'); // tune to 433.92 in Scope
    _ = pressCharacter(listener, 'z');
    try std.testing.expectEqual(View.levels, listener.current);
    try std.testing.expectEqual(4, listener.channel);
    _ = pressCharacter(listener, 'z');
    try std.testing.expectEqual(View.bursts, listener.current);
    // The recording's own gap from 24 to 26 s shows as a missing second at 25.5 s.
    listener.current = .levels;
    play(listener, 21_500);
    var list: [scope_seconds]?i16 = undefined;
    listener.seconds(0, &list);
    try std.testing.expectEqual(null, list[scope_seconds - 1]);
    try std.testing.expect(list[scope_seconds - 5] != null);
    // Before the app started there was nothing either.
    try std.testing.expectEqual(null, list[0]);
    renderBoth(listener);
}

test "a long tick leaves a gap for the time without a sample" {
    const listener = startSample();
    play(listener, 2000);
    listener.tick(1050);
    const channel = listener.channel;
    try std.testing.expect(listener.sampleAt(channel, 0) != null);
    for (1..10) |ago| try std.testing.expectEqual(null, listener.sampleAt(channel, ago));
    try std.testing.expect(listener.sampleAt(channel, 10) != null);
    // What is left of a sample's time adds up, so that the 30 seconds stay 30 seconds.
    listener.tick(tick_ms);
    try std.testing.expect(listener.sampleAt(channel, 1) != null);
    listener.tick(tick_ms + 50);
    try std.testing.expect(listener.sampleAt(channel, 0) != null);
    try std.testing.expectEqual(null, listener.sampleAt(channel, 1));
    try std.testing.expectEqual(3300, listener.steady_ms);
}

test "the tour's example is done when Bursts shows after a change of view, and only then" {
    defer setExample("") catch {};
    for ([_][]const u8{ example_name, "camera-zoom", "" }) |example| {
        try setExample(example);
        const listener = startSample();
        play(listener, 4000);
        _ = pressCharacter(listener, 'c');
        try std.testing.expect(!listener.example_reached);
        _ = pressCharacter(listener, 'c');
        try std.testing.expectEqual(View.bursts, listener.current);
        try std.testing.expectEqual(std.mem.eql(u8, example, example_name), listener.example_reached);
    }
    // Without a radio no view shows.
    try setExample(example_name);
    test_listener = .init(std.testing.io, .none, "");
    _ = pressCharacter(&test_listener, 'z');
    try std.testing.expect(!test_listener.example_reached);
}

test "while the hints say what was saved, the help on Fn+H keeps the other keys" {
    const listener = startSample();
    play(listener, 1000);
    _ = press(listener, .{ .named = .enter });
    try std.testing.expect(listener.saved_left_ms > 0);
    try expectHelp(listener, "Z/C");
}

test "an older burst stays selected across views, and Enter saves that one" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const listener = startSample();
    listener.home = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    play(listener, 16_000);
    listener.current = .bursts;
    // The newest is 433.82 MHz at 14.2 s; one down is 433.92 MHz at 11 s.
    _ = pressCharacter(listener, 'x');
    const chosen = listener.selectedBurst().?.*;
    try std.testing.expectEqual(433_920, chosen.khz);
    _ = pressCharacter(listener, 'c');
    play(listener, 6000); // the burst at 19 s arrives meanwhile
    _ = pressCharacter(listener, 'z');
    try std.testing.expectEqual(View.bursts, listener.current);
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
    // Held, Enter saves once.
    for (0..3) |_| _ = listener.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    var folder = try home.dir.openDir(io, readings.folder_name, .{ .iterate = true });
    defer folder.close(io);
    var files: usize = 0;
    var entries = folder.iterate();
    while (try entries.next(io)) |_| files += 1;
    try std.testing.expectEqual(1, files);
    // Levels and Scope save too; without a home folder saving says so.
    for ([_]View{ .levels, .scope }) |view| {
        listener.current = view;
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

test "a reading that can't be saved says why in plain words" {
    // Windows has no Unix modes, and Zig's library can't set its permissions yet.
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.createDir(io, readings.folder_name, .default_dir);
    try home.dir.setFilePermissions(io, readings.folder_name, @fromBackingInt(0o555), .{});
    defer home.dir.setFilePermissions(io, readings.folder_name, .default_dir, .{}) catch {};
    // Root writes anyway, so the test means nothing there.
    if (home.dir.createFile(io, readings.folder_name ++ "/probe", .{})) |probe| {
        probe.close(io);
        return error.SkipZigTest;
    } else |_| {}
    var path_buffer: [1024]u8 = undefined;
    const listener = startSample();
    listener.home = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    play(listener, 1000);
    _ = press(listener, .{ .named = .enter });
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    try std.testing.expectEqualStrings("Not Saved: ~/sub-ghz Is Read-Only", listener.savedText(&ui));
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
}

test "a radio that stops answering is named as such, and isn't asked again" {
    var radio: @import("cc1101.zig").Radio = .{ .spi = .{ .fd = -1, .speed_hz = 1 } };
    var listener: Listener = .init(std.testing.io, .{ .cc1101 = &radio }, "");
    for (0..lost_ticks - 1) |_| listener.tick(tick_ms);
    try std.testing.expect(!listener.isLost());
    listener.tick(tick_ms);
    try std.testing.expect(listener.isLost());
    for (std.enums.values(View)) |view| {
        listener.current = view;
        listener.tick(tick_ms);
        renderBoth(&listener);
    }
    try std.testing.expectEqual(lost_ticks, listener.silent_ticks);
    // A gap in a recording isn't a lost radio.
    const played = startSample();
    played.silent_ticks = lost_ticks;
    try std.testing.expect(!played.isLost());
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
            const view = listener.current;
            if (press(listener, keys[choice]) == .quit) {
                listener.current = .levels;
                continue;
            }
            // Switching views keeps the selected burst.
            if (listener.current != view) try std.testing.expectEqual(before, listener.burst);
        } else listener.tick(random.uintAtMost(u32, 1500));
        try std.testing.expect(listener.channel < listener.channels().len);
        if (listener.burst) |id| try std.testing.expect(listener.log.indexOf(id) != null);
        try std.testing.expect(listener.log.count <= bursts.max_log);
        renderBoth(listener);
        // Esc leads out from every view at once.
        try std.testing.expectEqual(kit.Action.quit, listener.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    }
}
