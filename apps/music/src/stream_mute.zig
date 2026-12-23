//! Mutes the sound of another device, and nothing else, with WirePlumber's wpctl. Its status lists the
//! sound of a Bluetooth device under a name with bluez_input, and a number that set-mute takes.
//!
//! A stream may keep its mute for the next time, so the sound is also turned on again whenever a
//! device starts to send, and at the end of the app.

const std = @import("std");
const kit = @import("kit");

const command_ms = 2000;
/// How long to wait before another try after one that failed.
const retry_ms = 1000;
/// How often the sound is turned on again at the end before Music gives up.
const last_tries = 3;
/// More devices than can play here at once.
const max_streams = 4;

/// The numbers of the Bluetooth streams in the output of "wpctl status -n", whose lines look
/// like " │      72. bluez_input.00_00_5E_00_53_01.2 [vol: 1.00]".
fn findStreams(text: []const u8, numbers: *[max_streams]u32) []const u32 {
    var count: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (count == max_streams) break;
        const name = std.mem.indexOf(u8, line, ". bluez_input") orelse continue;
        var start = name;
        while (start > 0 and std.ascii.isDigit(line[start - 1])) start -= 1;
        numbers[count] = std.fmt.parseInt(u32, line[start..name], 10) catch continue;
        count += 1;
    }
    return numbers[0..count];
}

pub const StreamMute = struct {
    io: std.Io,
    /// The program, or null where there is none.
    wpctl: ?[]const u8,
    /// An invented device makes no sound, so nothing has to run.
    is_sample: bool = false,
    /// What is wanted. It holds until it is changed.
    is_wanted: bool = false,
    /// What came of it.
    result: enum { unknown, done, failed } = .done,
    /// A stream was asked to be mute, and not yet to sound again.
    may_be_muted: bool = false,
    is_due: bool = false,
    retry_left_ms: u32 = 0,
    streams: [max_streams]u32 = undefined,
    stream_count: usize = 0,
    /// How many of the streams were asked.
    asked: usize = 0,
    step: enum { find, set } = .find,
    job: ?kit.Job = null,
    output: [16 << 10]u8 = undefined,

    pub fn set(self: *StreamMute, is_wanted: bool) void {
        self.is_wanted = is_wanted;
        self.result = .unknown;
        self.is_due = true;
        self.work(0);
    }

    /// Whether the other device is known to be silent here.
    pub fn isMuted(self: *const StreamMute) bool {
        return self.is_wanted and self.result == .done;
    }

    /// Whether it should be silent, and may not be.
    pub fn hasFailed(self: *const StreamMute) bool {
        return self.is_wanted and self.result == .failed;
    }

    fn start(self: *StreamMute, step: @FieldType(StreamMute, "step"), arguments: []const []const u8) void {
        self.step = step;
        self.job = .init(self.io, &self.output);
        _ = self.job.?.start(arguments, command_ms);
    }

    fn end(self: *StreamMute, is_good: bool) void {
        self.result = if (is_good) .done else .failed;
        self.retry_left_ms = retry_ms;
        if (is_good and !self.is_wanted) self.may_be_muted = false;
    }

    /// Asks the next of the streams that were found.
    fn askNext(self: *StreamMute, wpctl: []const u8) void {
        // Without a stream there is nothing to turn on, but the sound may come at any moment.
        if (self.asked == self.stream_count) return self.end(self.stream_count > 0 or !self.is_wanted);
        var buffer: [16]u8 = undefined;
        const id = std.fmt.bufPrint(&buffer, "{d}", .{self.streams[self.asked]}) catch unreachable;
        self.asked += 1;
        if (self.is_wanted) self.may_be_muted = true;
        self.start(.set, &.{ wpctl, "set-mute", id, if (self.is_wanted) "1" else "0" });
    }

    fn finishJob(self: *StreamMute, wpctl: []const u8) void {
        const job = &self.job.?;
        const is_good = job.outcome == .exited and job.code == 0;
        if (job.outcome == .missing) self.wpctl = null;
        const text = if (is_good) job.output() else "";
        self.job = null;
        // Something else is wanted since then.
        if (self.is_due) return;
        if (!is_good) return self.end(false);
        if (self.step == .find) {
            self.stream_count = findStreams(text, &self.streams).len;
            self.asked = 0;
        }
        self.askNext(wpctl);
    }

    pub fn work(self: *StreamMute, elapsed_ms: u32) void {
        if (self.is_sample or self.wpctl == null) {
            if (self.is_due) self.end(self.is_sample or !self.is_wanted);
            self.is_due = false;
            return;
        }
        const wpctl = self.wpctl.?;
        if (self.job) |*job| {
            if (!job.finished()) return;
            self.finishJob(wpctl);
            if (self.job != null) return;
        } else if (self.result == .failed and (self.is_wanted or self.may_be_muted)) {
            self.retry_left_ms -|= elapsed_ms;
            if (self.retry_left_ms == 0) self.is_due = true;
        }
        if (!self.is_due) return;
        if (self.wpctl == null) return self.work(0);
        self.is_due = false;
        self.start(.find, &.{ wpctl, "status", "-n" });
    }

    pub fn isBusy(self: *const StreamMute) bool {
        return self.job != null;
    }

    /// Turns the sound on again if it may be off, and waits for that.
    pub fn close(self: *StreamMute) void {
        for (0..last_tries) |_| {
            if (!self.is_wanted and !self.may_be_muted) break;
            self.set(false);
            while (self.isBusy()) {
                self.io.sleep(.fromMilliseconds(5), .awake) catch return;
                self.work(0);
            }
        }
        if (self.may_be_muted) std.log.warn("the other device may still be muted", .{});
        if (self.job) |*job| job.cancel();
        self.job = null;
    }
};

const sample_status =
    \\Audio
    \\ ├─ Sinks:
    \\ │  *   51. alsa_output.platform-sound.stereo-fallback [vol: 0.40]
    \\ └─ Streams:
    \\        72. bluez_input.00_00_5E_00_53_01.2
    \\             66. output_FL       > sample:playback_FL [active]
    \\
;

test "the streams of Bluetooth devices are found" {
    var numbers: [max_streams]u32 = undefined;
    try std.testing.expectEqualSlices(u32, &.{72}, findStreams(sample_status, &numbers));
    try std.testing.expectEqualSlices(u32, &.{ 72, 72 }, findStreams(sample_status ++ sample_status, &numbers));
    for ([_][]const u8{ "  51. alsa_output.platform [vol: 0.40]\n", ". bluez_input\n", "99999999999. bluez_input.1\n" }) |text| {
        try std.testing.expectEqual(0, findStreams(text, &numbers).len);
    }
}

/// A folder with a script in the place of wpctl. It prints the file "status", and keeps what else it
/// was asked. While there is a file "broken", setting fails.
pub const FakeWpctl = struct {
    directory: std.testing.TmpDir,
    path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined,
    path_length: usize = 0,
    asked_buffer: [512]u8 = undefined,

    pub fn init(self: *FakeWpctl, status: []const u8) !void {
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        try self.write("wpctl",
            \\#!/bin/sh
            \\cd "$(dirname "$0")"
            \\[ "$1" = status ] && exec cat status
            \\echo "$*" >> asked
            \\[ ! -e broken ]
            \\
        );
        try self.write("status", status);
        self.path_length = try self.directory.dir.realPathFile(io, "wpctl", &self.path_buffer);
    }

    pub fn path(self: *const FakeWpctl) []const u8 {
        return self.path_buffer[0..self.path_length];
    }

    pub fn write(self: *FakeWpctl, name: []const u8, text: []const u8) !void {
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = text, .flags = .{ .permissions = if (@import("builtin").os.tag == .windows) .default_file else .executable_file } });
    }

    pub fn remove(self: *FakeWpctl, name: []const u8) !void {
        try self.directory.dir.deleteFile(std.testing.io, name);
    }

    pub fn expectAsked(self: *FakeWpctl, expected: []const u8) !void {
        try std.testing.expectEqualStrings(expected, self.directory.dir.readFile(std.testing.io, "asked", &self.asked_buffer) catch "");
    }
};

/// Waits until the commands under way have ended.
fn settle(mute: *StreamMute) void {
    for (0..2000) |_| {
        mute.work(0);
        if (!mute.isBusy()) return;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
}

test "the stream is muted, and turned on again at the end" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var wpctl: FakeWpctl = undefined;
    try wpctl.init(sample_status);
    defer wpctl.directory.cleanup();
    var mute: StreamMute = .{ .io = std.testing.io, .wpctl = wpctl.path() };
    mute.set(true);
    // Nothing is known until wpctl has answered.
    try std.testing.expect(!mute.isMuted() and !mute.hasFailed());
    settle(&mute);
    try std.testing.expect(mute.isMuted());
    mute.close();
    try wpctl.expectAsked("set-mute 72 1\nset-mute 72 0\n");
}

test "a mute that didn't work is told, and tried again" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var wpctl: FakeWpctl = undefined;
    try wpctl.init("Audio\n");
    defer wpctl.directory.cleanup();
    var mute: StreamMute = .{ .io = std.testing.io, .wpctl = wpctl.path() };
    // There is no stream, and then one that wpctl can't mute.
    mute.set(true);
    settle(&mute);
    try std.testing.expect(mute.hasFailed() and !mute.isMuted());
    try wpctl.write("status", sample_status);
    try wpctl.write("broken", "");
    mute.work(retry_ms - 1);
    try std.testing.expect(!mute.isBusy());
    mute.work(1);
    settle(&mute);
    try std.testing.expect(mute.hasFailed());
    try wpctl.remove("broken");
    mute.work(retry_ms);
    settle(&mute);
    try std.testing.expect(mute.isMuted());
    // Turning it on again is tried more than once too.
    try wpctl.write("broken", "");
    mute.set(false);
    settle(&mute);
    try std.testing.expect(mute.may_be_muted and !mute.isMuted());
    try wpctl.remove("broken");
    mute.close();
    try std.testing.expect(!mute.may_be_muted);
    try wpctl.expectAsked("set-mute 72 1\nset-mute 72 1\nset-mute 72 0\nset-mute 72 0\n");
}

test "closing while the mute is under way leaves the sound on" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var wpctl: FakeWpctl = undefined;
    try wpctl.init(sample_status);
    defer wpctl.directory.cleanup();
    var mute: StreamMute = .{ .io = std.testing.io, .wpctl = wpctl.path() };
    mute.set(true);
    for (0..2000) |_| {
        if (mute.step == .set) break;
        mute.work(0);
        std.testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
    }
    mute.close();
    try wpctl.expectAsked("set-mute 72 1\nset-mute 72 0\n");
}

test "without wpctl nothing is promised" {
    var mute: StreamMute = .{ .io = std.testing.io, .wpctl = "/no/such/wpctl" };
    mute.set(true);
    settle(&mute);
    try std.testing.expect(mute.hasFailed());
    mute.set(false);
    try std.testing.expect(!mute.hasFailed() and !mute.isBusy());
    // An invented device makes no sound.
    mute.is_sample = true;
    mute.set(true);
    try std.testing.expect(mute.isMuted());
    mute.close();
}
