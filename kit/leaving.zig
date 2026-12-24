//! Turning the device off and restarting it, as Home and Settings ask Linux for it, and the seconds that count down
//! meanwhile.
//!
//! Linux ends Qubix OS within a second or two and needs longer for itself, so whatever Qubix OS has drawn would stand still
//! until the end. That looks like a device that hangs. So a service of the package, qubix-leaving@.service, starts
//! first and counts on: Linux ends it last. It has no way to ask for the choice, the theme or the time, so its name says
//! them, such as qubix-leaving@off-orange-1234567.service. Without the package, as on a computer, it is missing and
//! nothing else changes.

const std = @import("std");
const BuiltIn = @import("theme.zig").BuiltIn;

/// How long the count is. The log of a device ended about 5 s after the choice, three times. The rest is for writing to a
/// slow card and for the last step of Linux, which no log shows.
pub const count_ms = 15_000;

/// The service gives up when the device is still on then.
pub const patience_ms = 60_000;

pub const Choice = enum {
    turn_off,
    restart,

    /// In the name of the service.
    fn word(self: Choice) []const u8 {
        return switch (self) {
            .turn_off => "off",
            .restart => "restart",
        };
    }

    fn command(self: Choice) []const u8 {
        return switch (self) {
            .turn_off => "poweroff",
            .restart => "reboot",
        };
    }
};

/// Starts the count, asks Linux, and ends the count again when Linux refuses. $0 is systemctl.
const script =
    \\"$0" --no-ask-password start "$1" 2>/dev/null
    \\"$0" --no-ask-password "$2" && exit
    \\status=$?
    \\"$0" --no-ask-password stop "$1" 2>/dev/null
    \\exit $status
;

pub const Request = struct {
    choice: Choice,
    theme: BuiltIn = .default,
    /// When it was made, on the clock that counts from the start of the device. It is the same in every program.
    at_ms: u64 = 0,

    pub const max_name = 80;

    pub fn init(io: std.Io, choice: Choice, theme: BuiltIn) Request {
        return .{ .choice = choice, .theme = theme, .at_ms = nowMs(io) };
    }

    pub fn nowMs(io: std.Io) u64 {
        return @intCast(@max(0, std.Io.Clock.awake.now(io).toMilliseconds()));
    }

    /// The command that does it. The name is in the buffer.
    pub fn arguments(self: Request, program: []const u8, buffer: *[max_name]u8) [6][]const u8 {
        const name = std.fmt.bufPrint(buffer, "qubix-leaving@{s}-{t}-{d}.service", .{ self.choice.word(), self.theme, self.at_ms }) catch unreachable;
        return .{ "sh", "-c", script, program, name, self.choice.command() };
    }

    /// What the name of the service says between @ and the dot.
    pub fn parse(text: []const u8) ?Request {
        var parts = std.mem.splitScalar(u8, text, '-');
        const word = parts.first();
        const choice = for (std.enums.values(Choice)) |choice| {
            if (std.mem.eql(u8, word, choice.word())) break choice;
        } else return null;
        const theme = std.meta.stringToEnum(BuiltIn, parts.next() orelse return null) orelse return null;
        const at_ms = std.fmt.parseInt(u64, parts.next() orelse return null, 10) catch return null;
        return if (parts.next() == null) .{ .choice = choice, .theme = theme, .at_ms = at_ms } else null;
    }

    /// How long ago it was made. A time that is still to come counts as now.
    pub fn waitedMs(self: Request, now_ms: u64) u32 {
        return @intCast(@min(now_ms -| self.at_ms, std.math.maxInt(u32)));
    }
};

/// The seconds that are left, rounded up, so that the count starts with 15 and 0 means that the time is over.
pub fn secondsLeft(waited_ms: u32) u32 {
    return std.math.divCeil(u32, count_ms -| waited_ms, 1000) catch unreachable;
}

test "the name of the service says everything that the count needs" {
    var buffer: [Request.max_name]u8 = undefined;
    for (std.enums.values(Choice)) |choice| for (std.enums.values(BuiltIn)) |theme| {
        const request: Request = .{ .choice = choice, .theme = theme, .at_ms = std.math.maxInt(u64) };
        const words = request.arguments("systemctl", &buffer);
        const start = std.mem.indexOfScalar(u8, words[4], '@').? + 1;
        const end = std.mem.lastIndexOfScalar(u8, words[4], '.').?;
        try std.testing.expectEqual(request, Request.parse(words[4][start..end]).?);
    };
    for ([_][]const u8{ "", "off", "off-default", "off-default-", "off-default-x", "off-default-1-2", "on-default-1", "off-blue-1", "off-default--1" }) |text| {
        try std.testing.expectEqual(null, Request.parse(text));
    }
}

test "the count goes down by one each second and ends at 0" {
    try std.testing.expectEqual(15, secondsLeft(0));
    try std.testing.expectEqual(15, secondsLeft(999));
    var second: u32 = 0;
    while (second <= 15) : (second += 1) try std.testing.expectEqual(15 - second, secondsLeft(second * 1000));
    try std.testing.expectEqual(0, secondsLeft(std.math.maxInt(u32)));
    const request: Request = .{ .choice = .restart, .at_ms = 5000 };
    try std.testing.expectEqual(0, request.waitedMs(4000));
    try std.testing.expectEqual(2500, request.waitedMs(7500));
}

test "the count starts before Linux is asked, and ends when Linux refuses" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPathFile(io, ".", &path_buffer)];
    try directory.dir.writeFile(io, .{ .sub_path = "systemctl", .flags = .{ .permissions = .fromMode(0o755) }, .data =
        \\#!/bin/sh
        \\cd "$(dirname "$0")"
        \\echo "$2 $3" >>said
        \\[ "$2" != reboot ]
        \\
    });
    var program_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const program = try std.fmt.bufPrint(&program_buffer, "{s}/systemctl", .{path});
    var buffer: [Request.max_name]u8 = undefined;
    for ([_]Choice{ .turn_off, .restart }, [_]bool{ true, false }) |choice, agrees| {
        const words = (Request{ .choice = choice, .at_ms = 7 }).arguments(program, &buffer);
        const result = try std.process.run(std.testing.allocator, io, .{ .argv = &words });
        defer std.testing.allocator.free(result.stdout);
        defer std.testing.allocator.free(result.stderr);
        try std.testing.expectEqual(agrees, result.term.success());
    }
    var said: [400]u8 = undefined;
    try std.testing.expectEqualStrings(
        \\start qubix-leaving@off-default-7.service
        \\poweroff 
        \\start qubix-leaving@restart-default-7.service
        \\reboot 
        \\stop qubix-leaving@restart-default-7.service
        \\
    , try directory.dir.readFile(io, "said", &said));
}
