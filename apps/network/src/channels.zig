//! The Wi-Fi channels screen: a chart of nearby networks per channel of one band, with the
//! selected channel's count and strongest signal below. Z/C choose the channel and B the band.
//! The scan runs again every few seconds, in the background on the device.
//!
//! iw gives the signal in dBm, but only root may scan with it. nmcli scans for any user and
//! gives a percentage, so the readings say which of the two they are.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const Job = kit.Job;
const scans = @import("scan.zig");

const Band = scans.Band;

/// How often the scan runs again while the chart shows, and otherwise for the link's channel.
pub const scan_every_ms = 10_000;
pub const scan_idle_ms = 30_000;
/// From this age on the chart says how old it is, also when no scan has failed.
const old_ms = 60_000;
const scan_timeout_ms = 15_000;
/// The chart's drawing: room above the bars, the tallest bar, the channel numbers below
/// them and the line under it all.
const chart_top = 10;
const chart_height = 40;
const label_gap = 5;
const line_gap = 17;
const drawing_height = chart_top + chart_height + line_gap + 1;

/// Why there are no readings.
pub const Problem = enum { scanning, missing, failed };

/// Where a scan comes from, in the order they are tried. The last asks for what the kernel kept
/// of an earlier scan, which can be the connected network alone.
const Source = enum { iw, nmcli, iw_dump };

// Too large for the stack.
var scan_output: [256 * 1024]u8 = undefined;
var bands_output: [64 * 1024]u8 = undefined;

/// F, X, Z and C or the arrows; Shift doesn't change what a letter does. Null for other keys.
pub fn navOf(event: kit.KeyEvent) ?kit.Nav {
    var plain = event;
    if (event.key == .character) plain.key = .{ .character = std.ascii.toLower(event.key.character) };
    return switch (kit.nav(plain) orelse return null) {
        .up, .down, .left, .right => |direction| direction,
        else => null,
    };
}

fn isLetter(event: kit.KeyEvent, letter: u8) bool {
    return event.key == .character and std.ascii.toLower(event.key.character) == letter;
}

/// Where each bar of a band stands in a chart `width` wide: its left edge and its width.
pub fn barPlace(band: Band, index: usize, width: i32) struct { x: i32, w: i32 } {
    const count: i32 = @intCast(band.channels().len);
    const pitch: i32 = @divTrunc(width - 12, count);
    const left = @divTrunc(width - pitch * count, 2);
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
    /// The time since the readings came.
    age_ms: u32 = 0,
    /// Every source failed since then, so the readings are only those of before.
    failed: bool = false,
    /// The readings are what the kernel kept, and networks may be missing.
    is_partial: bool = false,
    /// The bands that this device can receive, once iw has told them.
    bands: ?scans.Bands = null,
    bands_job: ?Job = null,
    /// Whether it may use the Wi-Fi. In the emulator it reads only files.
    may_scan: bool = true,
    problem: ?Problem = .scanning,
    reason_buffer: [160]u8 = undefined,
    reason_len: usize = 0,
    band: Band = .ghz_2_4,
    /// The selected channel of each band, as an index into its channels.
    selected: [2]usize = .{ 5, 0 },
    /// Until a key moves the selection, it follows the connected network.
    moved: bool = false,
    job: ?Job = null,
    /// The source that the running scan uses.
    source: Source = .iw,
    /// The programs that scan. Tests name others.
    iw: []const u8 = "iw",
    nmcli: []const u8 = "nmcli",
    since_scan_ms: u32 = 0,

    pub fn channel(self: *const Channels) u8 {
        return self.band.channels()[self.selected[@backingInt(self.band)]];
    }

    pub fn reading(self: *const Channels) scans.Reading {
        return scans.readingAt(&self.scan, self.band, self.channel());
    }

    /// Whether the readings may no longer be true.
    fn isOld(self: *const Channels) bool {
        return self.failed or self.age_ms >= old_ms;
    }

    /// Whether this device has no radio for the band, so that its channels only look empty. A
    /// network that was seen there says more than iw.
    fn isDeaf(self: *const Channels) bool {
        const bands = self.bands orelse return false;
        return !bands.contains(self.band) and scans.busiest(&self.scan, self.band) == 0;
    }

    /// Time has passed.
    pub fn age(self: *Channels, elapsed_ms: u32) void {
        self.since_scan_ms +|= elapsed_ms;
        self.age_ms +|= elapsed_ms;
    }

    /// The channel of the network this device is connected to.
    pub fn linkChannel(self: *const Channels) ?u8 {
        if (self.isOld()) return null;
        const network = self.scan.associated() orelse return null;
        return (network.place() orelse return null).channel;
    }

    /// Takes the output of a scan.
    fn apply(self: *Channels, source: Source, text: []const u8) void {
        if (source == .nmcli) scans.parseNmcli(text, &self.scan) else scans.parse(text, &self.scan);
        self.scanned = true;
        self.age_ms = 0;
        self.failed = false;
        self.is_partial = source == .iw_dump;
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
        const text = kit.paths.readFile(io, .cwd(), path, &scan_output) catch {
            self.failed = true;
            return self.fail(.failed, "There is no saved scan to read.");
        };
        self.apply(.iw, text);
    }

    /// Asks once which bands this device can receive, which needs no root and sends nothing.
    fn askBands(self: *Channels, io: std.Io) void {
        if (self.bands_job != null) return;
        self.bands_job = .init(io, &bands_output);
        _ = self.bands_job.?.start(&.{ self.iw, "phy" }, scan_timeout_ms);
    }

    fn takeBands(self: *Channels) bool {
        const job = if (self.bands_job) |*job| job else return false;
        if (!job.finished()) return false;
        if (job.outcome == .exited and job.code == 0) self.bands = scans.parseBands(job.output());
        return self.bands != null;
    }

    fn startCommand(self: *Channels, interface: []const u8) void {
        const job = &(self.job.?);
        _ = job.start(switch (self.source) {
            .iw => &.{ self.iw, "dev", interface, "scan" },
            // It scans by itself when its list is older than 30 s.
            .nmcli => &.{ self.nmcli, "-t", "-f", scans.nmcli_fields, "device", "wifi", "list", "ifname", interface },
            .iw_dump => &.{ self.iw, "dev", interface, "scan", "dump" },
        }, scan_timeout_ms);
    }

    /// Scans in the background, with the first source that works.
    pub fn startScan(self: *Channels, io: std.Io, interface: []const u8) void {
        self.since_scan_ms = 0;
        if (!self.may_scan) return self.fail(.failed, "Scanning is turned off here.");
        self.askBands(io);
        if (self.job == null) self.job = .init(io, &scan_output);
        if (self.job.?.isRunning()) return;
        self.source = .iw;
        self.problem = .scanning;
        self.startCommand(interface);
    }

    fn isAsking(self: *const Channels) bool {
        return if (self.bands_job) |*job| job.isRunning() else false;
    }

    /// Whether something runs whose answer poll takes.
    pub fn isBusy(self: *const Channels) bool {
        return self.isScanning() or self.isAsking();
    }

    pub fn isScanning(self: *const Channels) bool {
        return if (self.job) |*job| job.isRunning() else false;
    }

    /// Ends the programs that run. Nobody would stop them after the app.
    pub fn close(self: *Channels) void {
        for ([_]*?Job{ &self.job, &self.bands_job }) |slot| if (slot.*) |*job| job.cancel();
    }

    /// Takes the scan's output once it is there. Returns true when something changed.
    pub fn poll(self: *Channels, interface: []const u8) bool {
        const has_bands = self.takeBands();
        const job = if (self.job) |*job| job else return has_bands;
        if (!job.finished()) return has_bands;
        switch (job.outcome) {
            .exited => {
                if (job.code == 0) {
                    self.apply(self.source, job.output());
                    return true;
                }
                self.fail(.failed, job.reason());
            },
            // What stopped another program says more than that this one is missing.
            .missing => if (self.problem != .failed) self.fail(.missing, ""),
            .timed_out => self.fail(.failed, "The scan took too long."),
            .failed => self.fail(.failed, "The scan could not run."),
        }
        self.source = switch (self.source) {
            .iw => .nmcli,
            .nmcli => .iw_dump,
            .iw_dump => {
                self.failed = true;
                return true;
            },
        };
        self.startCommand(interface);
        return true;
    }

    /// Z/C, or the arrows, move along the band; B changes it. Returns false for other keys.
    pub fn handleKey(self: *Channels, event: kit.KeyEvent) bool {
        const slot = &self.selected[@backingInt(self.band)];
        const direction = navOf(event);
        if (direction == .left) {
            slot.* -|= 1;
        } else if (direction == .right) {
            if (slot.* + 1 < self.band.channels().len) slot.* += 1;
        } else if (isLetter(event, 'b')) {
            self.band = self.band.other();
        } else return false;
        self.moved = true;
        return true;
    }

    /// The bars of the band, the channel numbers and the line below them.
    fn drawChart(self: *const Channels, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        const channels = self.band.channels();
        const selected = self.selected[@backingInt(self.band)];
        const most = scans.busiest(&self.scan, self.band);
        const bottom = rect.y + chart_top + chart_height;
        for (channels, 0..) |number, index| {
            const place = barPlace(self.band, index, rect.w);
            const x = rect.x + place.x;
            const count = scans.readingAt(&self.scan, self.band, number).count;
            const height = scans.barHeight(count, most, chart_height);
            const color = if (index == selected) theme.highlight else if (self.isOld()) theme.disabled else theme.main;
            canvas.fill(.{ .x = x, .y = bottom - height, .w = place.w, .h = height }, color);
            if (!labelShows(self.band, index, selected)) continue;
            var label: [4]u8 = undefined;
            const text = std.fmt.bufPrint(&label, "{d}", .{number}) catch unreachable;
            kit.mono.draw(canvas, x + @divTrunc(place.w - kit.mono.measure(text), 2), bottom + label_gap, text, if (index == selected) theme.highlight else theme.name);
        }
        canvas.fill(.{ .x = rect.x + 3, .y = bottom + line_gap, .w = rect.w - 6, .h = 1 }, theme.main);
    }

    /// The strongest signal of the selected channel, in the unit it was measured in.
    fn strongestText(self: *const Channels, ui: *kit.Ui) []const u8 {
        const signal = self.reading().strongest orelse return "--";
        return switch (self.scan.unit) {
            .dbm => ui.print("{d} dBm", .{signal}),
            .percent => ui.print("{d}%", .{signal}),
        };
    }

    /// Why nothing could be scanned yet, in place of a chart that would show empty channels.
    fn failureNote(self: *const Channels, ui: *kit.Ui) ?*kit.ui.Element {
        if (self.scanned) return null;
        return ui.emptyState("Can't scan for networks.", .{ .detail = switch (self.problem orelse return null) {
            .scanning => return null,
            .missing => "It takes iw or nmcli, and neither is installed.",
            .failed => ui.keepBytes(self.reason_buffer[0..self.reason_len]),
        } });
    }

    /// What the chart is: how old when it is no longer current, whether some may be missing, or
    /// what its bars count.
    fn caption(self: *const Channels, ui: *kit.Ui) []const u8 {
        if (self.scanned and self.isOld()) {
            const seconds = self.age_ms / 1000;
            const start = if (self.failed) "Scan failed. " else "";
            return if (seconds < 100) ui.print("{s}This is {d} s old.", .{ start, seconds }) else ui.print("{s}This is {d} min old.", .{ start, @min(seconds / 60, 999) });
        }
        return if (self.is_partial) "Cached. Some may be missing." else "Networks Per Channel";
    }

    /// The selected channel's count and strongest signal.
    fn readings(self: *const Channels, ui: *kit.Ui) *kit.ui.Element {
        if (!self.scanned) return ui.emptyState("Scanning...", .{});
        const now = self.reading();
        const values = [_][]const u8{
            ui.print("{d} {s}", .{ now.count, if (now.count == 1) "Network" else "Networks" }),
            self.strongestText(ui),
        };
        const labels = [_][]const u8{ ui.print("Ch {d}", .{self.channel()}), "Strongest Signal" };
        return ui.descriptionList(ui.keep(labels).?, ui.keep(values).?, .{ .selected = 0 }).paddingX(.medium);
    }

    pub fn view(self: *const Channels, ui: *kit.Ui) void {
        ui.title(ui.print("Channels / {s}", .{self.band.label()}));
        if (self.failureNote(ui)) |note| {
            ui.hint("Esc", "Back");
            return ui.add(note);
        }
        ui.hints(&.{
            .{ .key = "Z/C", .action = "Channel" },
            .{ .key = "B", .action = "Band" },
            .{ .key = "Esc", .action = "Back" },
        });
        if (self.isDeaf()) return ui.add(ui.emptyState(ui.print("This device has no {s} Wi-Fi.", .{self.band.label()}), .{ .detail = "Networks there don't show here." }));
        ui.add(.{
            ui.row().paddingX(.small).children(.{
                ui.text(self.caption(ui)).color(if (self.scanned and self.isOld()) .highlight else .text),
                ui.spacer(),
                ui.textf("Ch {d}", .{self.channel()}).color(.highlight),
            }),
            ui.paint(self, drawChart).height(drawing_height),
            self.readings(ui),
        });
    }
};

/// The width of the chart on the standard screen.
const chart_width = kit.width - 2 * kit.ui.Space.small.pixels();

/// Two programs that stand in for iw and nmcli, in a temporary folder. Each writes its name to
/// "calls" there and then runs its script.
const FakeScanners = struct {
    directory: std.testing.TmpDir,
    folder: [512]u8 = undefined,
    iw: [600]u8 = undefined,
    nmcli: [600]u8 = undefined,

    fn addProgram(self: *FakeScanners, folder: []const u8, name: []const u8, script: []const u8, buffer: []u8) ![]const u8 {
        var text: [1024]u8 = undefined;
        const io = std.testing.io;
        try self.directory.dir.writeFile(io, .{
            .sub_path = name,
            .data = try std.fmt.bufPrint(&text, "#!/bin/sh\n[ \"$1\" = phy ] && exit 1\necho \"{s} $*\" >> '{s}/calls'\n{s}\n", .{ name, folder, script }),
            .flags = .{ .permissions = .executable_file },
        });
        return std.fmt.bufPrint(buffer, "{s}/{s}", .{ folder, name });
    }

    /// Scans once to the end with the two scripts; null leaves a program out.
    fn scan(self: *FakeScanners, channels: *Channels, iw: ?[]const u8, nmcli: ?[]const u8) !void {
        const io = std.testing.io;
        const folder = self.folder[0..try self.directory.dir.realPathFile(io, ".", &self.folder)];
        channels.* = .{ .iw = "qubix-no-such-iw", .nmcli = "qubix-no-such-nmcli" };
        if (iw) |script| channels.iw = try self.addProgram(folder, "iw", script, &self.iw);
        if (nmcli) |script| channels.nmcli = try self.addProgram(folder, "nmcli", script, &self.nmcli);
        channels.startScan(io, "wlan0");
        for (0..2000) |_| {
            _ = channels.poll("wlan0");
            if (!channels.isScanning()) return;
            io.sleep(.fromMilliseconds(5), .awake) catch {};
        }
        return error.TestUnexpectedResult;
    }
};

var test_channels: Channels = .{};

/// What iw does for a user who isn't root: only the dump works, with the connected network.
const iw_without_root =
    \\case "$*" in *dump) printf 'BSS 02:00:00:00:00:01(on wlan0) -- associated\n\tfreq: 2437\n\tsignal: -58.00 dBm\n';;
    \\*) echo 'command failed: Operation not permitted (-1)' >&2; exit 255;; esac
;

/// Whether the chart shows, rather than a note about why it can't.
fn chartShows(channels: *const Channels) bool {
    const canvas = struct {
        var value: kit.Canvas = .{};
    };
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&canvas.value, .{ .theme = &theme, .status = .{} });
    channels.view(&ui);
    const shows = ui.hint_count == 3;
    ui.end();
    return shows;
}

fn expectStrongest(expected: []const u8, channels: *const Channels) !void {
    const canvas = struct {
        var value: kit.Canvas = .{};
    };
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&canvas.value, .{ .theme = &theme, .status = .{} });
    try std.testing.expectEqualStrings(expected, channels.strongestText(&ui));
    channels.view(&ui);
    ui.end();
}

test "without root nmcli scans, and its signal is a percentage" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var fake: FakeScanners = .{ .directory = std.testing.tmpDir(.{}) };
    defer fake.directory.cleanup();
    const channels = &test_channels;
    try fake.scan(channels, iw_without_root, "printf ' :1:2412 MHz:72\\n*:6:2437 MHz:58\\n :6:2437 MHz:87\\n'");
    try std.testing.expect(channels.scanned and channels.problem == null);
    try std.testing.expectEqual(3, channels.scan.count);
    try std.testing.expectEqual(6, channels.channel());
    try std.testing.expectEqual(6, channels.linkChannel().?);
    try expectStrongest("87%", channels);
    var calls: [512]u8 = undefined;
    try std.testing.expectEqualStrings(
        "iw dev wlan0 scan\nnmcli -t -f IN-USE,CHAN,FREQ,SIGNAL device wifi list ifname wlan0\n",
        try fake.directory.dir.readFile(std.testing.io, "calls", &calls),
    );
}

test "as root iw scans, in dBm; without nmcli the kernel's last scan is read" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var fake: FakeScanners = .{ .directory = std.testing.tmpDir(.{}) };
    defer fake.directory.cleanup();
    const channels = &test_channels;
    try fake.scan(channels, "printf 'BSS 02:00:00:00:00:01(on wlan0)\\n\\tfreq: 2437\\n\\tsignal: -52.00 dBm\\n'", "exit 1");
    try expectStrongest("-52 dBm", channels);
    for ([_]?[]const u8{ null, "echo 'Error: NetworkManager is not running.' >&2; exit 8" }) |nmcli| {
        try fake.scan(channels, iw_without_root, nmcli);
        try std.testing.expectEqual(1, channels.scan.count);
        try expectStrongest("-58 dBm", channels);
    }
}

fn expectCaption(expected: []const u8, channels: *const Channels) !void {
    const canvas = struct {
        var value: kit.Canvas = .{};
    };
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&canvas.value, .{ .theme = &theme, .status = .{} });
    try std.testing.expectEqualStrings(expected, channels.caption(&ui));
    channels.view(&ui);
    ui.end();
}

test "after a failed scan the chart says so, and how old it is" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var fake: FakeScanners = .{ .directory = std.testing.tmpDir(.{}) };
    defer fake.directory.cleanup();
    const channels = &test_channels;
    const io = std.testing.io;
    try fake.scan(channels, "printf 'BSS 02:00:00:00:00:01(on wlan0) -- associated\n\tfreq: 2437\n\tsignal: -52.00 dBm\n'", null);
    channels.age(10_000);
    try expectCaption("Networks Per Channel", channels);
    try std.testing.expectEqual(6, channels.linkChannel().?);
    channels.iw = "qubix-no-such-iw";
    channels.startScan(io, "wlan0");
    // The next source may still answer.
    try expectCaption("Networks Per Channel", channels);
    for (0..2000) |_| {
        _ = channels.poll("wlan0");
        if (!channels.isScanning()) break;
        io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
    channels.age(15_000);
    try expectCaption("Scan failed. This is 25 s old.", channels);
    try std.testing.expectEqual(null, channels.linkChannel());
    channels.age(200_000);
    try expectCaption("Scan failed. This is 3 min old.", channels);
    // Without a failure too, as when a scan hangs.
    channels.failed = false;
    try expectCaption("This is 3 min old.", channels);
    // What the kernel kept may be the connected network alone.
    try fake.scan(channels, iw_without_root, null);
    try expectCaption("Cached. Some may be missing.", channels);
}

test "a band without a radio isn't an empty band" {
    const channels = &test_channels;
    channels.* = .{ .scanned = true, .problem = null, .band = .ghz_5 };
    try std.testing.expect(!channels.isDeaf());
    channels.bands = scans.parseBands("\t\t\t* 2412.0 MHz [1] (20.0 dBm)\n\t\t\t* 5180 MHz [36] (disabled)\n");
    try std.testing.expect(channels.isDeaf());
    try expectCaption("Networks Per Channel", channels);
    channels.band = .ghz_2_4;
    try std.testing.expect(!channels.isDeaf());
}

test "the programs of a scan end with the app" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [512]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    var text: [700]u8 = undefined;
    // One that ends well leaves a file, and so does one that nobody stopped.
    try directory.dir.writeFile(io, .{
        .sub_path = "iw",
        .data = try std.fmt.bufPrint(&text, "#!/bin/sh\ntouch '{s}/started-'$1\nsleep 1\ntouch '{s}/ended-'$1\n", .{ folder, folder }),
        .flags = .{ .permissions = .executable_file },
    });
    var path: [600]u8 = undefined;
    const channels = &test_channels;
    channels.* = .{ .iw = try std.fmt.bufPrint(&path, "{s}/iw", .{folder}) };
    channels.startScan(io, "wlan0");
    for ([_][]const u8{ "started-phy", "started-dev" }) |name| {
        for (0..2000) |_| {
            directory.dir.access(io, name, .{}) catch {
                try io.sleep(.fromMilliseconds(5), .awake);
                continue;
            };
            break;
        } else return error.TestUnexpectedResult;
    }
    channels.close();
    try std.testing.expect(!channels.isBusy());
    try io.sleep(.fromMilliseconds(1300), .awake);
    for ([_][]const u8{ "ended-phy", "ended-dev" }) |name| try std.testing.expectError(error.FileNotFound, directory.dir.access(io, name, .{}));
}

test "without leave to use the Wi-Fi no program runs" {
    const channels = &test_channels;
    channels.* = .{ .may_scan = false };
    channels.startScan(std.testing.io, "wlan0");
    try std.testing.expect(channels.job == null and channels.bands_job == null);
    try std.testing.expectEqualStrings("Scanning is turned off here.", channels.reason_buffer[0..channels.reason_len]);
    try std.testing.expect(!chartShows(channels));
}

test "a scan that can't run says why" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var fake: FakeScanners = .{ .directory = std.testing.tmpDir(.{}) };
    defer fake.directory.cleanup();
    const channels = &test_channels;
    try fake.scan(channels, null, null);
    try std.testing.expectEqual(Problem.missing, channels.problem.?);
    try std.testing.expect(!chartShows(channels));
    // nmcli says more than that iw is missing.
    try fake.scan(channels, null, "echo 'Error: NetworkManager is not running.' >&2; exit 8");
    try std.testing.expectEqual(Problem.failed, channels.problem.?);
    try std.testing.expectEqualStrings("Error: NetworkManager is not running.", channels.reason_buffer[0..channels.reason_len]);
    try std.testing.expect(!chartShows(channels));
    // While the first scan runs, the chart waits for it.
    channels.problem = .scanning;
    try std.testing.expect(chartShows(channels));
}

test "the bars of a band fit the screen and don't overlap" {
    for ([_]Band{ .ghz_2_4, .ghz_5 }) |band| {
        var right: i32 = 0;
        for (0..band.channels().len) |index| {
            const place = barPlace(band, index, chart_width);
            try std.testing.expect(place.x > right and place.w >= 6);
            right = place.x + place.w;
        }
        try std.testing.expect(right <= chart_width - 3);
    }
}

test "5 GHz labels never touch" {
    const band = Band.ghz_5;
    for (0..band.channels().len) |selected| {
        var last_right: i32 = -100;
        for (0..band.channels().len) |index| {
            if (!labelShows(band, index, selected)) continue;
            const place = barPlace(band, index, chart_width);
            const width = kit.mono.advance * 3;
            const x = place.x + @divTrunc(place.w - width, 2);
            try std.testing.expect(x > last_right);
            last_right = x + width;
        }
    }
}
