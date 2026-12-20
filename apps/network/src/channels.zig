//! The Wi-Fi channels screen: a chart of nearby networks per channel of one band, with the
//! selected channel's count and strongest signal below. Z/C choose the channel and B the band.
//! The scan runs again every few seconds, in the background on the device.

const std = @import("std");
const kit = @import("kit");
const Job = @import("job.zig").Job;
const scans = @import("scan.zig");

const Band = scans.Band;

/// How often the scan runs again while the chart shows, and otherwise for the link's channel.
pub const scan_every_ms = 10_000;
pub const scan_idle_ms = 30_000;
const scan_timeout_ms = 15_000;
const chart_bottom = 88;
const chart_height = 40;
const readings_top = 119;

/// Why there are no readings.
pub const Problem = enum { scanning, missing, failed };

// Too large for the stack.
var scan_output: [256 * 1024]u8 = undefined;

fn isLetter(event: kit.KeyEvent, letter: u8) bool {
    return event.key == .character and std.ascii.toLower(event.key.character) == letter;
}

/// Where each bar of a band stands: its left edge and its width.
pub fn barPlace(band: Band, index: usize) struct { x: i32, w: i32 } {
    const count: i32 = @intCast(band.channels().len);
    const pitch: i32 = @divTrunc(300, count);
    const left = @divTrunc(320 - pitch * count, 2);
    const gap: i32 = if (pitch > 16) 5 else 3;
    return .{ .x = left + @as(i32, @intCast(index)) * pitch + @divTrunc(gap, 2), .w = pitch - gap };
}

/// Whether a channel's number goes under its bar. All of 2.4 GHz fit; in 5 GHz the first of
/// each group does, and the selected channel's, which pushes away its neighbours.
fn labelShows(band: Band, index: usize, selected: usize) bool {
    if (index == selected) return true;
    if (band == .ghz_2_4) return true;
    const distance = if (index > selected) index - selected else selected - index;
    if (distance <= 2) return false;
    const channel = band.channels()[index];
    return switch (channel) {
        36, 52, 100, 116, 132, 149, 165 => true,
        else => false,
    };
}

pub const Channels = struct {
    scan: scans.Scan = .{},
    /// A scan has finished, so the readings are real.
    scanned: bool = false,
    problem: ?Problem = .scanning,
    reason_buffer: [40]u8 = undefined,
    reason_len: usize = 0,
    band: Band = .ghz_2_4,
    /// The selected channel of each band, as an index into its channels.
    selected: [2]usize = .{ 5, 0 },
    /// Until a key moves the selection, it follows the connected network.
    moved: bool = false,
    job: ?Job = null,
    /// Scanning needs root; without it the scan already done by the system is read instead.
    use_dump: bool = false,
    since_scan_ms: u32 = 0,

    pub fn channel(self: *const Channels) u8 {
        return self.band.channels()[self.selected[@backingInt(self.band)]];
    }

    pub fn reading(self: *const Channels) scans.Reading {
        return scans.readingAt(&self.scan, self.band, self.channel());
    }

    /// The channel of the network this device is connected to.
    pub fn linkChannel(self: *const Channels) ?u8 {
        const network = self.scan.associated() orelse return null;
        return (network.place() orelse return null).channel;
    }

    /// Takes a scan's output.
    pub fn apply(self: *Channels, text: []const u8) void {
        scans.parse(text, &self.scan);
        self.scanned = true;
        self.problem = null;
        if (self.moved) return;
        const network = self.scan.associated() orelse return;
        const place = network.place() orelse return;
        const index = std.mem.indexOfScalar(u8, place.band.channels(), place.channel) orelse return;
        self.band = place.band;
        self.selected[@backingInt(place.band)] = index;
    }

    fn fail(self: *Channels, problem: Problem, reason: []const u8) void {
        self.problem = problem;
        self.reason_len = @min(reason.len, self.reason_buffer.len);
        @memcpy(self.reason_buffer[0..self.reason_len], reason[0..self.reason_len]);
    }

    /// Reads a scan saved in a file, as in the emulator.
    pub fn readFile(self: *Channels, io: std.Io, path: []const u8) void {
        self.since_scan_ms = 0;
        const text = std.Io.Dir.cwd().readFile(io, path, &scan_output) catch return self.fail(.failed, "No saved scan to read.");
        self.apply(text);
    }

    fn startCommand(self: *Channels, interface: []const u8) void {
        const job = &(self.job.?);
        const scan = [_][]const u8{ "iw", "dev", interface, "scan" };
        const dump = [_][]const u8{ "iw", "dev", interface, "scan", "dump" };
        _ = job.start(if (self.use_dump) &dump else &scan, scan_timeout_ms);
    }

    /// Runs "iw dev <interface> scan" in the background.
    pub fn startScan(self: *Channels, io: std.Io, interface: []const u8) void {
        self.since_scan_ms = 0;
        if (self.job == null) self.job = .init(io, &scan_output);
        if (self.job.?.isRunning()) return;
        self.startCommand(interface);
    }

    pub fn isScanning(self: *const Channels) bool {
        return if (self.job) |*job| job.isRunning() else false;
    }

    /// Takes the scan's output once it is there. Returns true when something changed.
    pub fn poll(self: *Channels, interface: []const u8) bool {
        const job = if (self.job) |*job| job else return false;
        if (!job.finished()) return false;
        switch (job.outcome) {
            .exited => if (job.code == 0) self.apply(job.output()) else if (!self.use_dump) {
                self.use_dump = true;
                self.startCommand(interface);
            } else self.fail(.failed, job.reason()),
            .missing => self.fail(.missing, ""),
            .timed_out => self.fail(.failed, "The scan took too long."),
            .failed => self.fail(.failed, "The scan could not run."),
        }
        return true;
    }

    /// Z/C, or the arrows, move along the band; B changes it. Returns false for other keys.
    pub fn handleKey(self: *Channels, event: kit.KeyEvent) bool {
        const slot = &self.selected[@backingInt(self.band)];
        if (event.is(.left) or isLetter(event, 'z')) {
            slot.* -|= 1;
        } else if (event.is(.right) or isLetter(event, 'c')) {
            if (slot.* + 1 < self.band.channels().len) slot.* += 1;
        } else if (isLetter(event, 'b')) {
            self.band = self.band.other();
        } else return false;
        self.moved = true;
        return true;
    }

    fn renderChart(self: *const Channels, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const channels = self.band.channels();
        const selected = self.selected[@backingInt(self.band)];
        const most = scans.busiest(&self.scan, self.band);
        for (channels, 0..) |number, index| {
            const place = barPlace(self.band, index);
            const count = scans.readingAt(&self.scan, self.band, number).count;
            const height = scans.barHeight(count, most, chart_height);
            const color = if (index == selected) theme.highlight else theme.main;
            canvas.fill(.{ .x = place.x, .y = chart_bottom - height, .w = place.w, .h = height }, color);
            if (!labelShows(self.band, index, selected)) continue;
            var label: [4]u8 = undefined;
            const text = std.fmt.bufPrint(&label, "{d}", .{number}) catch unreachable;
            const x = place.x + @divTrunc(place.w - kit.mono.measure(text), 2);
            kit.mono.draw(canvas, x, chart_bottom + 5, text, if (index == selected) theme.highlight else theme.name);
        }
    }

    fn renderReadings(self: *const Channels, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        var line: [48]u8 = undefined;
        if (self.problem) |problem| if (!self.scanned) {
            switch (problem) {
                .scanning => kit.mono.draw(canvas, 10, readings_top, "Scanning...", theme.name),
                .missing => {
                    kit.mono.draw(canvas, 10, readings_top, "iw isn't installed.", theme.name);
                    kit.mono.draw(canvas, 10, readings_top + 18, "It scans for nearby networks.", theme.text);
                },
                .failed => {
                    kit.mono.draw(canvas, 10, readings_top, "Can't scan for networks.", theme.name);
                    kit.mono.draw(canvas, 10, readings_top + 18, self.reason_buffer[0..self.reason_len], theme.text);
                },
            }
            return;
        };
        const now = self.reading();
        kit.mono.draw(canvas, 10, readings_top, std.fmt.bufPrint(&line, "Ch {d}", .{self.channel()}) catch unreachable, theme.highlight);
        const networks = std.fmt.bufPrint(&line, "{d} {s}", .{ now.count, if (now.count == 1) "network" else "networks" }) catch unreachable;
        kit.mono.draw(canvas, 82, readings_top, networks, theme.name);
        kit.mono.draw(canvas, 10, readings_top + 18, "Strongest signal", theme.text);
        const signal = if (now.strongest) |dbm| std.fmt.bufPrint(&line, "{d} dBm", .{dbm}) catch unreachable else "--";
        kit.mono.draw(canvas, 170, readings_top + 18, signal, theme.name);
    }

    pub fn render(self: *const Channels, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        kit.mono.draw(canvas, 8, 25, "Networks per channel", theme.text);
        var number: [8]u8 = undefined;
        kit.mono.drawRightAligned(canvas, 312, 25, std.fmt.bufPrint(&number, "Ch {d}", .{self.channel()}) catch unreachable, theme.highlight);
        self.renderChart(canvas, theme);
        canvas.fill(.{ .x = 7, .y = 110, .w = 306, .h = 1 }, theme.main);
        self.renderReadings(canvas, theme);
        var title: [24]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, theme, std.fmt.bufPrint(&title, "channels / {s}", .{self.band.label()}) catch unreachable, context.status);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "z/c", .action = "channel" },
            .{ .key = "b", .action = "band" },
            .{ .key = "esc", .action = "back" },
        }, null);
    }
};

test "the bars of a band fit the screen and don't overlap" {
    for ([_]Band{ .ghz_2_4, .ghz_5 }) |band| {
        var right: i32 = 0;
        for (0..band.channels().len) |index| {
            const place = barPlace(band, index);
            try std.testing.expect(place.x > right and place.w >= 6);
            right = place.x + place.w;
        }
        try std.testing.expect(right <= 315);
    }
}

test "5 GHz labels never touch" {
    const band = Band.ghz_5;
    for (0..band.channels().len) |selected| {
        var last_right: i32 = -100;
        for (0..band.channels().len) |index| {
            if (!labelShows(band, index, selected)) continue;
            const place = barPlace(band, index);
            const width = kit.mono.advance * 3;
            const x = place.x + @divTrunc(place.w - width, 2);
            try std.testing.expect(x > last_right);
            last_right = x + width;
        }
    }
}
