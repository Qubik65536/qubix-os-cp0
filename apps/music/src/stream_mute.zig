//! Mutes the sound of another device, and nothing else, with WirePlumber's wpctl. Its status lists the
//! sound of a Bluetooth device under a name with bluez_input, and a number that set-mute takes.
//!
//! A stream may keep its mute for the next time, so the sound is also turned on again whenever a
//! device starts to send, and at the end of the app.

const std = @import("std");
const kit = @import("kit");

const command_ms = 2000;

/// The number of the first Bluetooth stream in the output of "wpctl status -n", whose lines look
/// like " │      72. bluez_input.00_00_5E_00_53_01.2 [vol: 1.00]".
fn findStream(text: []const u8) ?u32 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const name = std.mem.indexOf(u8, line, ". bluez_input") orelse continue;
        var start = name;
        while (start > 0 and std.ascii.isDigit(line[start - 1])) start -= 1;
        return std.fmt.parseInt(u32, line[start..name], 10) catch continue;
    }
    return null;
}

pub const StreamMute = struct {
    io: std.Io,
    /// The program, or null where there is nothing to mute.
    wpctl: ?[]const u8,
    /// What is wanted. It holds until it is changed.
    is_muted: bool = false,
    is_due: bool = false,
    step: enum { find, set } = .find,
    job: ?kit.Job = null,
    output: [16 << 10]u8 = undefined,

    pub fn set(self: *StreamMute, is_muted: bool) void {
        self.is_muted = is_muted;
        self.is_due = self.wpctl != null;
        self.work();
    }

    fn start(self: *StreamMute, step: @FieldType(StreamMute, "step"), arguments: []const []const u8) void {
        self.step = step;
        self.job = .init(self.io, &self.output);
        _ = self.job.?.start(arguments, command_ms);
    }

    pub fn work(self: *StreamMute) void {
        const wpctl = self.wpctl orelse return;
        if (self.job) |*job| {
            if (!job.finished()) return;
            const text = if (job.outcome == .exited and job.code == 0) job.output() else "";
            const step = self.step;
            if (job.outcome == .missing) self.wpctl = null;
            self.job = null;
            if (step == .find and !self.is_due) if (findStream(text)) |number| {
                var buffer: [16]u8 = undefined;
                const id = std.fmt.bufPrint(&buffer, "{d}", .{number}) catch unreachable;
                return self.start(.set, &.{ wpctl, "set-mute", id, if (self.is_muted) "1" else "0" });
            };
        }
        if (!self.is_due) return;
        self.is_due = false;
        self.start(.find, &.{ wpctl, "status", "-n" });
    }

    pub fn isBusy(self: *const StreamMute) bool {
        return self.job != null;
    }

    /// Turns the sound on again if it is off, and waits for that.
    pub fn close(self: *StreamMute) void {
        if (self.is_muted) self.set(false);
        while (self.job != null) {
            self.work();
            if (self.job != null) self.io.sleep(.fromMilliseconds(5), .awake) catch return;
        }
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

test "the stream of a Bluetooth device is found" {
    try std.testing.expectEqual(72, findStream(sample_status));
    try std.testing.expectEqual(null, findStream("  51. alsa_output.platform [vol: 0.40]\n"));
    try std.testing.expectEqual(null, findStream(". bluez_input\n"));
    try std.testing.expectEqual(null, findStream("99999999999. bluez_input.1\n"));
}

test "the stream is muted, and turned on again at the end" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    try directory.dir.writeFile(io, .{ .sub_path = "wpctl", .data =
        \\#!/bin/sh
        \\cd "$(dirname "$0")"
        \\[ "$1" = status ] && exec cat status
        \\echo "$*" >> asked
        \\
    , .flags = .{ .permissions = .executable_file } });
    try directory.dir.writeFile(io, .{ .sub_path = "status", .data = sample_status });
    @memcpy(buffer[folder.len..][0.."/wpctl".len], "/wpctl");
    var mute: StreamMute = .{ .io = io, .wpctl = buffer[0 .. folder.len + "/wpctl".len] };
    mute.set(true);
    for (0..2000) |_| {
        mute.work();
        if (!mute.isBusy()) break;
        io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    mute.close();
    var asked: [128]u8 = undefined;
    try std.testing.expectEqualStrings("set-mute 72 1\nset-mute 72 0\n", try directory.dir.readFile(io, "asked", &asked));
}
