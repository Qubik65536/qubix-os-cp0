//! The audio scope's three views of the same input: the tuner, the waveform and the spectrum.
//! Space freezes the samples, so that every view shows the same instant; Z and C change the
//! view, F and X raise and lower the gate below which no note is shown. A chooses the microphone.

const std = @import("std");
const kit = @import("kit");
const fft = @import("fft.zig");
const pitch = @import("pitch.zig");

/// Samples a second: the spectrum reaches 24 kHz.
pub const rate = 48000;
/// The samples that each view analyses: 85 ms.
pub const block = 4096;
/// The waveform shows 10 ms.
const wave_samples = rate / 100;
const bar_count = 76;
const lowest_hz = 40.0;
const highest_hz = 24000.0;
/// The spectrum's scale, in dBFS, from top to bottom.
const floor_db = -80.0;
const gate_step = 6;
const min_gate = -90;
const max_gate = -6;
/// Samples this close to full scale count as clipped.
const clip_level = 32700;
const hold_ms = 1000;
/// How fast a held peak falls after its second, in dB a second.
const fall_db = 30.0;
/// The waveform's height: what the screen has under the readings, less a line of captions.
const wave_height = 83;

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "scope-clipping";

pub const View = enum {
    tuner,
    wave,
    spectrum,

    fn title(self: View) []const u8 {
        return switch (self) {
            .tuner => "Scope / Tuner",
            .wave => "Scope / Wave",
            .spectrum => "Scope / Spectrum",
        };
    }
};

/// What the views show of one block of samples.
pub const Analysis = struct {
    /// The loudest sample in dBFS, null for silence.
    level_db: ?f32 = null,
    clipped: bool = false,
    /// Null when the level is below the gate, or the signal has no steady pitch.
    frequency: ?f32 = null,
    /// The loudest level in each band of the spectrum, in dBFS.
    bars: [bar_count]f32 = @splat(-180),
    /// Where the waveform starts: a rising zero crossing, so that a steady tone stands still.
    trigger: usize = 0,
};

/// The frequency where a band starts: the bands are equally wide on a log scale.
fn bandStart(band: usize) f64 {
    return lowest_hz * std.math.pow(f64, highest_hz / lowest_hz, @as(f64, @floatFromInt(band)) / bar_count);
}

/// Where the bands go in the spectrum's plot: four pixels each, in the middle.
fn bandsBox(plot: kit.Rect) kit.Rect {
    const width = bar_count * 4;
    return .{ .x = plot.x + @divTrunc(plot.w - width, 2) + 2, .y = plot.y, .w = width, .h = plot.h };
}

/// The x of a frequency among the bands.
fn frequencyX(bands: kit.Rect, hz: f64) i32 {
    const share = std.math.log(f64, highest_hz / lowest_hz, hz / lowest_hz);
    return bands.x + @as(i32, @intFromFloat(share * @as(f64, @floatFromInt(bands.w))));
}

/// The first rising zero crossing after the signal was clearly below zero, early enough to
/// leave a whole waveform after it.
fn findTrigger(samples: []const i16, peak: u16) usize {
    const hysteresis: i32 = @max(64, peak / 8);
    var armed = false;
    for (samples[0 .. samples.len - wave_samples], 0..) |value, index| {
        if (value < -hysteresis) armed = true;
        if (armed and value >= 0) return index;
    }
    return samples.len - wave_samples;
}

/// Writes a frequency: "446.0 Hz", or "1.25 kHz".
fn writeFrequency(frequency: ?f32, buffer: []u8) []const u8 {
    const hz = frequency orelse return "-- Hz";
    if (hz >= 1000) return std.fmt.bufPrint(buffer, "{d:.2} kHz", .{hz / 1000}) catch unreachable;
    return std.fmt.bufPrint(buffer, "{d:.1} Hz", .{hz}) catch unreachable;
}

fn writeNote(note: pitch.Note, buffer: []u8) []const u8 {
    const cents: i32 = @intFromFloat(@round(note.cents));
    if (cents == 0) return std.fmt.bufPrint(buffer, "{s}{d} 0c", .{ note.name, note.octave }) catch unreachable;
    return std.fmt.bufPrint(buffer, "{s}{d} {s}{d}c", .{ note.name, note.octave, if (cents > 0) "+" else "-", @abs(cents) }) catch unreachable;
}

fn drawGrid(canvas: *kit.Canvas, theme: *const kit.Theme, box: kit.Rect) void {
    canvas.fill(box, theme.tile);
    for (1..8) |column| {
        const x = box.x + @divTrunc(box.w * @as(i32, @intCast(column)), 8);
        canvas.fill(.{ .x = x, .y = box.y, .w = 1, .h = box.h }, theme.wallpaper);
    }
    for (1..4) |row| {
        const y = box.y + @divTrunc(box.h * @as(i32, @intCast(row)), 4);
        canvas.fill(.{ .x = box.x, .y = y, .w = box.w, .h = 1 }, theme.wallpaper);
    }
}

pub const Scope = struct {
    io: std.Io,
    input: kit.audio.Input,
    /// The page that chooses the microphone for this app.
    audio: kit.AudioPage = .{},
    is_choosing: bool = false,
    choices: kit.audio.Choices,
    /// Whether the devices here may be asked for.
    may_look: bool = false,
    /// Opens the input again with the new microphone. Null in tests and pictures.
    openInput: ?*const fn () kit.audio.Input = null,
    mode: View = .tuner,
    frozen: bool = false,
    /// Samples have come since the start.
    has_samples: bool = false,
    gate_db: i32 = -54,
    /// The newest samples, the newest last.
    ring: [block]i16 = @splat(0),
    /// The samples that the views show: the ring at the last tick, or the frozen instant.
    shown: [block]i16 = @splat(0),
    analysis: Analysis = .{},
    /// The spectrum's recent peaks, and how long each is still held.
    holds: [bar_count]f32 = @splat(-180),
    hold_left_ms: [bar_count]u32 = @splat(0),
    incoming: [block * 2]i16 = undefined,
    re: [block]f32 = undefined,
    im: [block]f32 = undefined,
    levels: [block / 2]f32 = undefined,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

    pub fn init(self: *Scope, io: std.Io, input: kit.audio.Input) void {
        self.* = .{ .io = io, .input = input, .choices = .{ .io = io, .app = .scope } };
    }

    /// Takes new samples into the ring.
    fn push(self: *Scope, samples: []const i16) void {
        if (samples.len > 0) self.has_samples = true;
        if (samples.len >= block) {
            @memcpy(&self.ring, samples[samples.len - block ..]);
            return;
        }
        std.mem.copyForwards(i16, self.ring[0 .. block - samples.len], self.ring[samples.len..]);
        @memcpy(self.ring[block - samples.len ..], samples);
    }

    /// Reads the shown samples into the analysis.
    pub fn analyse(self: *Scope) void {
        var analysis: Analysis = .{};
        var peak: u16 = 0;
        var clipped: usize = 0;
        for (self.shown) |value| {
            peak = @max(peak, @abs(value));
            if (@abs(value) >= clip_level) clipped += 1;
        }
        analysis.clipped = clipped >= 4;
        if (peak > 0) analysis.level_db = 20 * std.math.log10(@as(f32, @floatFromInt(peak)) / 32768);
        const above_gate = if (analysis.level_db) |db| db >= @as(f32, @floatFromInt(self.gate_db)) else false;
        if (above_gate) analysis.frequency = pitch.detect(&self.shown, rate);
        analysis.trigger = findTrigger(&self.shown, peak);
        fft.spectrum(&self.shown, &self.re, &self.im, &self.levels);
        const bin_hz = @as(f64, rate) / block;
        for (&analysis.bars, 0..) |*bar, band| {
            const from = bandStart(band) / bin_hz;
            const to = bandStart(band + 1) / bin_hz;
            var first: usize = @intFromFloat(@ceil(from));
            const last: usize = @min(@as(usize, @intFromFloat(@ceil(to))), self.levels.len);
            // A band narrower than a bin takes the bin it lies in.
            if (first >= last) first = @min(@as(usize, @intFromFloat(@round((from + to) / 2))), self.levels.len - 1);
            bar.* = std.mem.max(f32, self.levels[first..@max(last, first + 1)]);
        }
        self.analysis = analysis;
    }

    /// Lets held peaks fall once their second is over, and holds new ones.
    fn updateHolds(self: *Scope, elapsed_ms: u32) void {
        for (&self.holds, &self.hold_left_ms, self.analysis.bars) |*hold, *left, bar| {
            if (bar >= hold.*) {
                hold.* = bar;
                left.* = hold_ms;
            } else if (left.* > 0) {
                left.* -|= elapsed_ms;
            } else hold.* = @max(bar, hold.* - fall_db * @as(f32, @floatFromInt(elapsed_ms)) / 1000);
        }
    }

    /// The band with the loudest level above the gate: the one the tuner names, or its harmonic.
    fn strongestBar(self: *const Scope) ?usize {
        const loudest = std.mem.indexOfMax(f32, &self.analysis.bars);
        if (self.analysis.bars[loudest] < @as(f32, @floatFromInt(self.gate_db))) return null;
        return loudest;
    }

    /// Whether the views have samples to show. Frozen ones stay even when the microphone has gone.
    fn hasSound(self: *const Scope) bool {
        return self.frozen or self.input.source != .none or self.input.problem == null;
    }

    /// A change of view brought the waveform. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Scope) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    /// The microphone runs all the time, so a new one is opened at once.
    fn handleAudioKey(self: *Scope, event: kit.KeyEvent) void {
        switch (self.audio.handleKey(event)) {
            .none => {},
            .back => {
                self.audio.close();
                self.is_choosing = false;
            },
            .changed => if (self.openInput) |open| {
                self.input.close();
                self.input = open();
            },
        }
    }

    /// Before the app ends: the microphone stops with it.
    pub fn close(self: *Scope) void {
        self.input.close();
        self.audio.close();
    }

    pub fn handleKey(self: *Scope, event: kit.KeyEvent) kit.Action {
        if (self.is_choosing) {
            self.handleAudioKey(event);
            return .none;
        }
        if (!event.down) return .none;
        const character: u8 = if (event.key == .character) std.ascii.toLower(event.key.character) else 0;
        // Held keys go on changing the view and the gate, but freeze and leave only once.
        if (!event.repeat) {
            if (event.is(.esc)) return .quit;
            // Without samples there is no moment to hold, and the reason has to stay on the screen.
            if (event.is(.space) or character == ' ') self.frozen = !self.frozen and self.has_samples and self.hasSound();
        }
        if (character == 'a' and !event.repeat and !event.ctrl and !event.alt) {
            self.audio.open(.of(self.choices, self.may_look), .input);
            self.is_choosing = true;
            return .none;
        }
        const before = self.mode;
        const views = std.enums.values(View).len;
        if (character == 'z' or event.is(.left)) self.mode = @fromBackingInt(@intCast((@backingInt(self.mode) + views - 1) % views));
        if (character == 'c' or event.is(.right)) self.mode = @fromBackingInt(@intCast((@backingInt(self.mode) + 1) % views));
        if (self.mode != before and self.mode == .wave and self.hasSound()) self.reachExample();
        const old_gate = self.gate_db;
        if (character == 'f' or event.is(.up)) self.gate_db = @min(self.gate_db + gate_step, max_gate);
        if (character == 'x' or event.is(.down)) self.gate_db = @max(self.gate_db - gate_step, min_gate);
        // The gate decides what is shown, so the frozen instant is read again; its samples stay.
        if (self.gate_db != old_gate) self.analyse();
        return .none;
    }

    pub fn tickInterval(self: *const Scope) ?u32 {
        if (self.input.source == .none) return if (self.is_choosing) self.audio.tickInterval() else null;
        // Frozen, the input is still read, so that the microphone's output never backs up.
        return if (self.frozen) 200 else 50;
    }

    pub fn tick(self: *Scope, elapsed_ms: u32) void {
        if (self.is_choosing) self.audio.tick(elapsed_ms);
        // All that has arrived: what is left in the microphone's pipe would show late, and a full
        // pipe stops it.
        var elapsed = elapsed_ms;
        while (true) {
            const count = self.input.read(elapsed, &self.incoming);
            if (!self.frozen) self.push(self.incoming[0..count]);
            if (count < self.incoming.len) break;
            elapsed = 0;
        }
        if (self.frozen) return;
        self.shown = self.ring;
        self.analyse();
        self.updateHolds(elapsed_ms);
    }

    /// Puts the app in the state of a sketch of the design: a tone 23 cents above A4 in the
    /// tuner, a clipped 440 Hz tone in the waveform, or 446 Hz with harmonics in the spectrum.
    pub fn showSample(self: *Scope, io: std.Io, sample: View) void {
        self.init(io, .{ .io = io, .rate = rate });
        self.mode = sample;
        for (&self.ring, 0..) |*value, index| {
            const t = @as(f64, @floatFromInt(index)) / rate;
            var sum: f64 = 0;
            switch (sample) {
                .tuner => sum = 0.355 * @sin(2 * std.math.pi * 446 * t),
                .wave => sum = std.math.clamp(2.5 * @sin(2 * std.math.pi * 440 * t), -0.9, 0.9),
                .spectrum => for ([_]f64{ 0.355, 0.12, 0.08, 0.05, 0.03, 0.02 }, [_]f64{ 1, 2, 3, 4, 5, 9 }) |amplitude, harmonic| {
                    sum += amplitude * @sin(2 * std.math.pi * 446 * harmonic * t);
                },
            }
            value.* = @intFromFloat(@round(std.math.clamp(sum, -1, 1) * 32767));
        }
        self.shown = self.ring;
        self.analyse();
        // Clipped where the sketch is: the converter's limit, a little below full scale.
        if (sample == .wave) self.analysis.clipped = true;
        self.updateHolds(50);
    }

    /// The frequency, the note, the level and whether the input is live, held or clipped. The
    /// note stays in one place while the frequency's text changes length.
    fn readings(self: *const Scope, ui: *kit.Ui) *kit.ui.Element {
        var frequency_text: [24]u8 = undefined;
        const frequency = ui.keepBytes(writeFrequency(self.analysis.frequency, &frequency_text));
        var note: [24]u8 = undefined;
        const note_text = if (self.analysis.frequency) |hz| ui.keepBytes(writeNote(pitch.noteOf(hz), &note)) else "--";
        // Rounded to whole decibels; full scale reads 0, not -0.
        const level = if (self.analysis.level_db) |db| ui.print("{d} dBFS", .{@as(i32, @intFromFloat(@round(db)))}) else "-- dBFS";
        const state = if (self.frozen) "Hold" else if (self.analysis.clipped) "Clip" else "Live";
        return ui.row().paddingX(.small).gap(.large).children(.{
            ui.text(frequency).width(kit.mono.measure("00.00 kHz")).color(if (self.analysis.frequency != null) .highlight else .text),
            ui.text(note_text).color(.name),
            ui.spacer(),
            ui.text(level),
            ui.text(state).color(if (self.frozen or self.analysis.clipped) .highlight else .text),
        });
    }

    /// The note in large letters over a scale from -50 to +50 cents, a tick each 5, longer
    /// each 25, with the needle where the pitch is.
    fn drawTuner(self: *const Scope, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        const found = if (self.analysis.frequency) |hz| pitch.noteOf(hz) else null;
        var name: [8]u8 = undefined;
        const big = if (found) |note| std.fmt.bufPrint(&name, "{s}{d}", .{ note.name, note.octave }) catch unreachable else "--";
        const centre = box.x + @divTrunc(box.w, 2);
        kit.large.draw(canvas, centre - @divTrunc(kit.large.measure(big), 2), box.y + 14, big, if (found != null) theme.name else theme.text);
        const span = 280;
        const left = centre - span / 2;
        const line_y = box.y + 62;
        canvas.fill(.{ .x = left + span / 2 - span / 20, .y = line_y - 3, .w = span / 10, .h = 8 }, theme.main);
        canvas.fill(.{ .x = left, .y = line_y, .w = span + 1, .h = 2 }, theme.main);
        for (0..21) |tick_index| {
            const x = left + @divTrunc(@as(i32, @intCast(tick_index)) * span, 20);
            const long = tick_index % 5 == 0;
            canvas.fill(.{ .x = x, .y = if (long) line_y - 11 else line_y - 5, .w = 1, .h = if (long) 11 else 5 }, theme.text);
        }
        const labels_y = line_y + 15;
        kit.mono.draw(canvas, left - 11, labels_y, "-50", theme.text);
        kit.mono.draw(canvas, centre - @divTrunc(kit.mono.measure("0"), 2), labels_y, "0", theme.text);
        kit.mono.drawRightAligned(canvas, left + span + 12, labels_y, "+50", theme.text);
        const note = found orelse return;
        const x = left + @as(i32, @intFromFloat(@round((note.cents + 50) / 100 * span)));
        canvas.fill(.{ .x = x - 1, .y = line_y - 15, .w = 2, .h = 25 }, theme.highlight);
    }

    /// How far the note is from in tune, or why there is none.
    fn tunerMessage(self: *const Scope, ui: *kit.Ui) *kit.ui.Element {
        const found = if (self.analysis.frequency) |hz| pitch.noteOf(hz) else null;
        const message = if (found) |note| message: {
            const cents: i32 = @intFromFloat(@round(note.cents));
            if (@abs(cents) < 3) break :message "In Tune";
            break :message ui.print("{d} Cents {s}", .{ @abs(cents), if (cents > 0) "Sharp" else "Flat" });
        } else if (self.analysis.level_db == null) "Silence" else if (self.analysis.level_db.? < @as(f32, @floatFromInt(self.gate_db))) "Below the Gate" else "No Steady Pitch";
        return ui.row().justify(.center).child(ui.text(message).color(if (found != null) .highlight else .text));
    }

    /// 10 ms of the signal from its trigger, over a grid.
    fn drawWave(self: *const Scope, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        drawGrid(canvas, theme, box);
        const middle = box.y + @divTrunc(box.h, 2);
        canvas.fill(.{ .x = box.x, .y = middle, .w = box.w, .h = 1 }, theme.text);
        const half = @divTrunc(box.h, 2) - 2;
        var previous: ?i32 = null;
        for (0..@intCast(box.w)) |column| {
            const index = self.analysis.trigger + column * wave_samples / @as(usize, @intCast(box.w));
            const value: i32 = self.shown[@min(index, block - 1)];
            const y = middle - @divTrunc(value * half, 32768);
            const from = @min(y, previous orelse y);
            const to = @max(y, previous orelse y);
            canvas.fill(.{ .x = box.x + @as(i32, @intCast(column)), .y = from, .w = 1, .h = to - from + 1 }, theme.highlight);
            previous = y;
        }
    }

    fn levelY(plot: kit.Rect, db: f32) i32 {
        const share = std.math.clamp((db - floor_db) / -floor_db, 0, 1);
        return plot.y + plot.h - @as(i32, @intFromFloat(share * @as(f32, @floatFromInt(plot.h))));
    }

    /// The bands over a grid, each with its held peak, the gate as a dashed line, and the
    /// frequencies under them.
    fn drawSpectrum(self: *const Scope, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        const plot: kit.Rect = .{ .x = box.x, .y = box.y, .w = box.w, .h = box.h - kit.mono.lineHeight() };
        drawGrid(canvas, theme, plot);
        const bands = bandsBox(plot);
        const strongest = self.strongestBar();
        const bottom = plot.y + plot.h;
        for (self.analysis.bars, self.holds, 0..) |bar, hold, band| {
            const x = bands.x + @as(i32, @intCast(band)) * 4;
            const top = levelY(plot, bar);
            if (top < bottom) canvas.fill(.{ .x = x, .y = top, .w = 3, .h = bottom - top }, if (strongest == band) theme.highlight else theme.main);
            const held = levelY(plot, hold);
            if (held < top - 1) canvas.fill(.{ .x = x, .y = held, .w = 3, .h = 1 }, theme.text);
        }
        const gate_y = levelY(plot, @floatFromInt(self.gate_db));
        var x = plot.x;
        while (x < plot.x + plot.w) : (x += 8) canvas.fill(.{ .x = x, .y = gate_y, .w = 4, .h = 1 }, theme.text);
        // Text sits in its line box: half of what the capitals leave is above them.
        const labels_y = bottom + @divTrunc(kit.mono.lineHeight() - kit.mono.cap_height, 2);
        const labels = [_]struct { f64, []const u8 }{ .{ 100, "100" }, .{ 500, "500" }, .{ 1000, "1k" }, .{ 5000, "5k" }, .{ 15000, "15k" } };
        kit.mono.draw(canvas, bands.x, labels_y, "40", theme.text);
        for (labels) |label| {
            const centre = frequencyX(bands, label[0]);
            kit.mono.draw(canvas, centre - @divTrunc(kit.mono.measure(label[1]), 2), labels_y, label[1], theme.text);
        }
    }

    /// Words at the left and the right ends of a line, and one in the middle.
    fn captions(ui: *kit.Ui, left: []const u8, middle: []const u8, middle_role: kit.Role, right: []const u8) *kit.ui.Element {
        return ui.row().paddingX(.small).children(.{
            ui.text(left).grow(),
            ui.text(middle).color(middle_role),
            ui.row().grow().justify(.end).child(ui.text(right)),
        });
    }

    pub fn view(self: *const Scope, ui: *kit.Ui) void {
        if (self.is_choosing) return ui.submit(self.audio.view(ui.builder(), "Scope / Audio", null));
        ui.title(self.mode.title());
        if (self.hasSound()) ui.hint("Spc", if (self.frozen) "Live" else "Hold");
        ui.hint("Z/C", "View");
        ui.hint("F/X", "Gate");
        ui.help(&.{.{ .key = "A", .action = "Microphone" }});
        ui.pages(std.enums.values(View).len, @backingInt(self.mode));
        if (!self.hasSound()) {
            const detail = ui.print("{s} Open Scope again to retry.", .{self.input.problem.?});
            return ui.add(ui.emptyState("There is no sound to show.", .{ .detail = detail }));
        }
        ui.add(self.readings(ui));
        switch (self.mode) {
            .tuner => ui.add(.{ ui.paint(self, drawTuner).grow().fillWidth(), self.tunerMessage(ui) }),
            .wave => ui.add(.{
                ui.paint(self, drawWave).height(wave_height).fillWidth(),
                captions(ui, "0 ms", if (self.analysis.clipped) "Clipped" else "", .highlight, "10 ms"),
            }),
            .spectrum => ui.add(.{
                ui.paint(self, drawSpectrum).grow().fillWidth(),
                captions(ui, ui.print("Gate {d} dB", .{self.gate_db}), "", .text, "Peak / 1 s Hold"),
            }),
        }
    }

    /// The whole frame, for the snapshots, which draw the scope outside the runtime.
    pub fn render(self: *const Scope, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

var test_scope: Scope = undefined;
var escape_scope: Scope = undefined;
var test_canvas: kit.Canvas = .{};

fn press(scope: *Scope, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return scope.handleKey(.{ .key = key, .down = true });
}

/// The input that the test below opens again.
fn testInput() kit.audio.Input {
    opened += 1;
    return kit.audio.openSpec(std.testing.io, "tone:440", null, rate, &.{});
}
var opened: usize = 0;

test "A chooses the microphone for Scope alone, and it is opened again at once" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    for ([_]kit.BuiltInTheme{ .default, .orange }) |built_in| {
        const theme = built_in.load();
        test_scope.init(io, testInput());
        defer test_scope.close();
        test_scope.openInput = testInput;
        test_scope.choices.path = path;
        opened = 0;
        _ = press(&test_scope, .{ .character = 'a' });
        try std.testing.expect(test_scope.is_choosing and test_scope.audio.side == .input);
        // There is no output to choose, so Z and C do nothing, and the keys of Scope neither.
        _ = press(&test_scope, .{ .character = 'c' });
        try std.testing.expect(test_scope.mode == .tuner and test_scope.audio.side == .input);
        _ = press(&test_scope, .{ .character = 'f' });
        _ = press(&test_scope, .{ .character = 'f' });
        _ = press(&test_scope, .{ .character = 'x' });
        _ = press(&test_scope, .{ .named = .enter });
        test_scope.tick(50);
        test_scope.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        try std.testing.expectEqual(1, opened);
        const saved = kit.settings.load(io, path);
        try std.testing.expect(saved.scope_input == .built_in and saved.audio_input == .automatic);
        try std.testing.expectEqual(.none, press(&test_scope, .{ .named = .esc }));
        try std.testing.expect(!test_scope.is_choosing);
        try std.testing.expectEqual(.quit, press(&test_scope, .{ .named = .esc }));
    }
}

/// As if the system opened the app for this example of its tour, or for none with "".
fn setExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

fn listening(spec: []const u8) *Scope {
    test_scope.init(std.testing.io, .{ .io = std.testing.io, .rate = rate, .source = .{ .tone = kit.audio.parseSpec(spec).tone } });
    for (0..4) |_| test_scope.tick(50);
    return &test_scope;
}

test "the device checks: silence, 440 Hz, 446 Hz and a clipped input" {
    const silent = listening("silence");
    try std.testing.expectEqual(null, silent.analysis.frequency);
    try std.testing.expectEqual(null, silent.analysis.level_db);
    try std.testing.expectEqual(null, silent.strongestBar());

    const in_tune = listening("tone:440");
    const a4 = pitch.noteOf(in_tune.analysis.frequency.?);
    try std.testing.expectEqualStrings("A", a4.name);
    try std.testing.expectApproxEqAbs(0, a4.cents, 1);
    try std.testing.expectApproxEqAbs(-9, in_tune.analysis.level_db.?, 0.1);
    try std.testing.expect(!in_tune.analysis.clipped);
    // The strongest band holds 440 Hz.
    const band = in_tune.strongestBar().?;
    try std.testing.expect(bandStart(band) <= 440 and bandStart(band + 1) > 440);

    const sharp = listening("tone:446");
    try std.testing.expectApproxEqAbs(23.4, pitch.noteOf(sharp.analysis.frequency.?).cents, 1);

    const clipped = listening("tone:440:clip");
    try std.testing.expect(clipped.analysis.clipped);
    try std.testing.expectApproxEqAbs(440, clipped.analysis.frequency.?, 0.5);
    // The waveform starts on a rising edge.
    const start = clipped.analysis.trigger;
    try std.testing.expect(clipped.shown[start] >= 0 and clipped.shown[start - 1] < 0);
}

test "frozen, every view shows the same samples while audio flows" {
    const scope = listening("tone:446");
    _ = press(scope, .{ .named = .space });
    const frozen = scope.shown;
    const reading = scope.analysis;
    for (0..3) |_| {
        _ = press(scope, .{ .character = 'c' });
        for (0..10) |_| scope.tick(50);
        try std.testing.expectEqualSlices(i16, &frozen, &scope.shown);
        try std.testing.expectEqual(reading.frequency, scope.analysis.frequency);
        try std.testing.expectEqual(reading.trigger, scope.analysis.trigger);
    }
    try std.testing.expectEqual(View.tuner, scope.mode);
    // The ring moved on underneath; resuming shows it.
    _ = press(scope, .{ .named = .space });
    scope.tick(50);
    try std.testing.expect(!std.mem.eql(i16, &frozen, &scope.shown));
}

test "the tour's example is done when Waveform shows after a change of view, and only then" {
    defer setExample("") catch {};
    for ([_][]const u8{ example_name, "camera-zoom", "" }) |example| {
        try setExample(example);
        const scope = listening("tone:446");
        _ = press(scope, .{ .character = 'f' });
        try std.testing.expect(!scope.example_reached);
        // Z goes round to Spectrum first.
        _ = press(scope, .{ .character = 'z' });
        try std.testing.expect(!scope.example_reached);
        _ = press(scope, .{ .character = 'z' });
        try std.testing.expectEqual(View.wave, scope.mode);
        try std.testing.expectEqual(std.mem.eql(u8, example, example_name), scope.example_reached);
    }
    // Without a microphone the view has no waveform.
    try setExample(example_name);
    test_scope.init(std.testing.io, .{ .io = std.testing.io, .rate = rate, .source = .none, .problem = "There is no microphone." });
    _ = press(&test_scope, .{ .character = 'c' });
    try std.testing.expectEqual(View.wave, test_scope.mode);
    try std.testing.expect(!test_scope.example_reached);
}

test "a held Space freezes once" {
    const scope = listening("tone:446");
    _ = press(scope, .{ .named = .space });
    for (0..3) |_| _ = scope.handleKey(.{ .key = .{ .named = .space }, .down = true, .repeat = true });
    try std.testing.expect(scope.frozen);
}

test "frozen, a tick takes all that the microphone has sent, so nothing shows late" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var script: [256]u8 = undefined;
    // A stand-in for arecord: 24000 samples of silence, as after half a second, then one of 257.
    const text = try std.fmt.bufPrint(&script, "head -c 48000 /dev/zero; printf '\\001\\001'; : > .zig-cache/tmp/{s}/sent; sleep 5", .{directory.sub_path});
    test_scope.init(io, .{ .io = io, .rate = rate, .source = .{ .device = .{ .command = try .start(io, &.{ "sh", "-c", text }, .{}) } } });
    defer test_scope.input.close();
    for (0..1000) |_| {
        if (directory.dir.access(io, "sent", .{})) break else |_| {}
        io.sleep(.fromMilliseconds(5), .awake) catch {};
    } else return error.NothingSent;
    test_scope.frozen = true;
    test_scope.tick(200);
    try std.testing.expectEqual(0, test_scope.input.read(0, &test_scope.incoming));
}

test "the gate hides the note of a quiet tone" {
    const scope = listening("tone:440");
    try std.testing.expect(scope.analysis.frequency != null);
    for (0..8) |_| _ = press(scope, .{ .character = 'f' });
    try std.testing.expectEqual(max_gate, scope.gate_db);
    try std.testing.expectEqual(null, scope.analysis.frequency);
    for (0..20) |_| _ = press(scope, .{ .character = 'x' });
    try std.testing.expectEqual(min_gate, scope.gate_db);
    try std.testing.expect(scope.analysis.frequency != null);
}

test "held peaks fall after a second" {
    const scope = listening("tone:1000");
    const band = scope.strongestBar().?;
    const peak = scope.holds[band];
    scope.input.source = .{ .tone = kit.audio.parseSpec("silence").tone };
    for (0..10) |_| scope.tick(50);
    try std.testing.expectEqual(peak, scope.holds[band]);
    for (0..30) |_| scope.tick(50);
    try std.testing.expect(scope.holds[band] < peak - 10);
}

test "every view renders in both themes, with and without sound" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for (std.enums.values(View)) |sample| {
            test_scope.showSample(std.testing.io, sample);
            test_scope.render(&test_canvas, context);
            for ([_][]const u8{ "silence", "tone:60", "tone:1900:clip" }) |spec| {
                const scope = listening(spec);
                scope.mode = sample;
                scope.render(&test_canvas, context);
            }
        }
        test_scope.init(std.testing.io, .{ .io = std.testing.io, .rate = rate, .problem = "There is no microphone here." });
        test_scope.render(&test_canvas, context);
        try std.testing.expectEqual(null, test_scope.tickInterval());
    }
}

test "thousands of random keys while audio flows keep the frozen samples and every rule" {
    const scope = listening("tone:446");
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .named = .space },  .{ .character = 'z' }, .{ .character = 'c' }, .{ .character = 'f' },
        .{ .character = 'x' }, .{ .named = .enter },  .{ .named = .left },   .{ .named = .right },
        .{ .character = 'q' }, .{ .named = .up },     .{ .named = .down },   .{ .named = .tab },
    };
    var prng: std.Random.DefaultPrng = .init(0x5c0be);
    const random = prng.random();
    const Static = struct {
        var frozen: [block]i16 = undefined;
    };
    for (0..3000) |step| {
        const was_frozen = scope.frozen;
        Static.frozen = scope.shown;
        _ = scope.handleKey(.{ .key = keys[random.uintLessThan(usize, keys.len)], .down = random.uintLessThan(u8, 5) != 0 });
        if (random.boolean()) scope.tick(random.uintLessThan(u32, 200));
        if (step % 300 == 0) scope.input.source = .{ .tone = kit.audio.parseSpec(if (random.boolean()) "tone:440:clip" else "silence").tone };
        if (was_frozen and scope.frozen) try std.testing.expectEqualSlices(i16, &Static.frozen, &scope.shown);
        try std.testing.expect(scope.gate_db >= min_gate and scope.gate_db <= max_gate);
        if (scope.analysis.frequency) |hz| try std.testing.expect(hz >= pitch.lowest_hz - 5 and hz <= pitch.highest_hz + 50);
        scope.render(&test_canvas, context);
        if (step % 100 == 0) {
            escape_scope = scope.*;
            try std.testing.expectEqual(kit.Action.quit, press(&escape_scope, .{ .named = .esc }));
        }
    }
}

test "only samples that came can be frozen, and silence counts as some" {
    var file_buffer: [16]u8 = undefined;
    const scope = &test_scope;
    // No microphone: the reason stays on the screen.
    scope.init(std.testing.io, kit.audio.openSpec(std.testing.io, "none", null, rate, &file_buffer));
    _ = press(scope, .{ .named = .space });
    try std.testing.expect(!scope.frozen);
    try std.testing.expect(!scope.hasSound());
    // A microphone in a silent room.
    scope.init(std.testing.io, kit.audio.openSpec(std.testing.io, "silence", null, rate, &file_buffer));
    _ = press(scope, .{ .named = .space });
    try std.testing.expect(!scope.frozen);
    scope.tick(50);
    _ = press(scope, .{ .named = .space });
    try std.testing.expect(scope.frozen);
    // Frozen, it stays when the microphone goes. Live again, there is nothing to freeze.
    scope.input.close();
    scope.input.problem = "The microphone stopped.";
    try std.testing.expect(scope.hasSound());
    for (0..2) |_| {
        _ = press(scope, .{ .named = .space });
        try std.testing.expect(!scope.frozen);
        try std.testing.expect(!scope.hasSound());
    }
}
