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

/// How long it usually takes at most. The log of a device ended about 5 s after the choice, three times. The rest is for writing
/// to a slow card and for the last step of Linux, which no log shows. It is an estimate: nothing here can see when the card is
/// closed. So the end of the count never says that the power may go. Only the dark screen does, see packaging/dark-when-off.
pub const count_ms = 15_000;

/// When the device is still on then, something is wrong. Linux itself gives each service 90 s to end.
pub const patience_ms = 120_000;

/// How long Linux may take to agree or to refuse. It answers at once when all is well.
pub const answer_ms = 10_000;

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
///
/// Whoever runs this stops it with SIGTERM when no answer comes in time. Then the request is taken back and the count
/// ends too, or it would go on over a screen that works. The shell only hears the signal while it waits, not while a program runs in
/// front of it, so both run behind it. When Linux has agreed after all, it sends the same signal to everything that Qubix OS has
/// started, and the count has to go on.
const script =
    \\end_count() {
    \\    [ "$("$0" is-system-running 2>/dev/null)" = stopping ] || "$0" --no-ask-password --no-block stop "$1" 2>/dev/null
    \\}
    \\trap 'kill "$asked" 2>/dev/null; end_count "$1"; exit 1' TERM
    \\"$0" --no-ask-password start "$1" 2>/dev/null &
    \\asked=$!
    \\wait "$asked"
    \\"$0" --no-ask-password "$2" &
    \\asked=$!
    \\wait "$asked" && exit
    \\status=$?
    \\end_count "$1"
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

/// The seconds that are left, rounded up, so that the count starts with 15 and 0 means that it takes longer than usual.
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

/// Stands in for systemctl in the tests, and for its answers. It writes down what it is asked.
pub const StandIn = struct {
    directory: std.testing.TmpDir,
    path_buffer: [std.fs.max_path_bytes]u8 = undefined,
    path_length: usize = 0,
    said: [600]u8 = undefined,

    /// What it does for a word, as cases of a shell.
    pub fn init(comptime cases: []const u8) !StandIn {
        const io = std.testing.io;
        var self: StandIn = .{ .directory = std.testing.tmpDir(.{}) };
        errdefer self.directory.cleanup();
        try self.directory.dir.writeFile(io, .{
            .sub_path = "systemctl",
            .flags = .{ .permissions = .fromMode(0o755) },
            .data = "#!/bin/sh\ncd \"$(dirname \"$0\")\"\nfor last; do :; done\n[ \"$1\" = is-system-running ] || echo \"$*\" >>said\ncase \"$*\" in\n" ++ cases ++ "\nesac\n",
        });
        self.path_length = try self.directory.dir.realPathFile(io, "systemctl", &self.path_buffer);
        return self;
    }

    pub fn deinit(self: *StandIn) void {
        self.directory.cleanup();
    }

    pub fn program(self: *const StandIn) []const u8 {
        return self.path_buffer[0..self.path_length];
    }

    /// What it was asked, line by line, without the option that every line has.
    pub fn asked(self: *StandIn) []const u8 {
        var buffer: [800]u8 = undefined;
        const text = self.directory.dir.readFile(std.testing.io, "said", &buffer) catch return "";
        const option = "--no-ask-password ";
        const count = std.mem.replace(u8, text, option, "", &self.said);
        return self.said[0 .. text.len - count * option.len];
    }
};

test "a request without an answer is taken back, and the count ends" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const Command = @import("command.zig").Command;
    // Slow to refuse, slow to start the count, and one that has agreed: Linux stops everything then.
    for ([_][]const u8{ "poweroff", "start", "stopping" }) |slow| {
        var systemctl: StandIn = try .init(
            \\  *start*) [ ! -e start ] || exec sleep 20;;
            \\  *poweroff) exec sleep 20;;
            \\  is-system-running) if [ -e stopping ]; then echo stopping; else echo running; fi;;
        );
        defer systemctl.deinit();
        try systemctl.directory.dir.writeFile(io, .{ .sub_path = slow, .data = "" });
        var buffer: [Request.max_name]u8 = undefined;
        const words = (Request{ .choice = .turn_off, .at_ms = 7 }).arguments(systemctl.program(), &buffer);
        var command: Command = try .start(io, &words, .{ .errors = true });
        const last = if (std.mem.eql(u8, slow, "start")) "service\n" else "poweroff\n";
        for (0..1000) |_| {
            if (std.mem.endsWith(u8, systemctl.asked(), last)) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        const before = std.Io.Clock.awake.now(io).toMilliseconds();
        command.stop();
        // It doesn't wait for the program that is slow.
        try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - before < 5000);
        const is_stopped = std.mem.endsWith(u8, systemctl.asked(), "--no-block stop qubix-leaving@off-default-7.service\n");
        try std.testing.expectEqual(!std.mem.eql(u8, slow, "stopping"), is_stopped);
    }
}

test "the count starts before Linux is asked, and ends when Linux refuses" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var systemctl: StandIn = try .init("  *reboot) exit 1;;");
    defer systemctl.deinit();
    var buffer: [Request.max_name]u8 = undefined;
    for ([_]Choice{ .turn_off, .restart }, [_]bool{ true, false }) |choice, agrees| {
        const words = (Request{ .choice = choice, .at_ms = 7 }).arguments(systemctl.program(), &buffer);
        const result = try std.process.run(std.testing.allocator, io, .{ .argv = &words });
        defer std.testing.allocator.free(result.stdout);
        defer std.testing.allocator.free(result.stderr);
        try std.testing.expectEqual(agrees, result.term.success());
    }
    try std.testing.expectEqualStrings(
        \\start qubix-leaving@off-default-7.service
        \\poweroff
        \\start qubix-leaving@restart-default-7.service
        \\reboot
        \\--no-block stop qubix-leaving@restart-default-7.service
        \\
    , systemctl.asked());
}
