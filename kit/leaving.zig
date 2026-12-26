//! Turning the device off and restarting it, as Home and Settings ask Linux for it, and the seconds that count down
//! meanwhile.
//!
//! Linux ends Qubix OS within a second or two and needs longer for itself, so whatever Qubix OS has drawn would stand still
//! until the end. That looks like a device that hangs. So a service of the package, qubix-leaving@.service, starts
//! first and counts on: Linux ends it last. It has no way to ask for the choice, the theme or the time, so its name says
//! them, such as qubix-leaving@off-orange-1234567.service. Without the package, as on a computer, it is missing and
//! nothing else changes.

const std = @import("std");
const front = @import("front.zig");
const BuiltIn = @import("theme.zig").BuiltIn;

/// How long it usually takes at most. The log of a device ended about 5 s after the choice, three times. The rest is for writing
/// to a slow card and for the last step of Linux, which no log shows. It is an estimate: nothing here can see when the card is
/// closed. So the end of the count never says that the power may go. Only the dark screen and the red light of the card do, see
/// packaging/dark-when-off.
pub const count_ms = 15_000;

/// When the device is still on then, something is wrong. Linux itself gives each service 90 s to end.
pub const patience_ms = 120_000;

/// How long Linux may take to agree or to refuse. It answers at once when all is well.
pub const answer_ms = 10_000;

/// How the command ends when no answer came in time. systemctl has no such code.
pub const no_answer = 124;

/// How the command ends when the app that asked was paused before Linux was asked. systemctl, env and sudo have no such code.
pub const not_sent = 122;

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

    /// What to say when no answer came in time. The request is taken back, but Linux may have it already. It fits one line.
    pub fn unanswered(self: Choice) []const u8 {
        return switch (self) {
            .turn_off => "No answer. It may still turn off.",
            .restart => "No answer. It may still restart.",
        };
    }
};

/// What to say when Linux has agreed and nothing has happened after patience_ms. It fits one line.
pub const still_on = "The device is still on.";

/// The argument of the system's program that asks for the count. What it is about comes after it.
pub const flag = "--leaving";

/// What to say when the app comes back after that. It fits one line.
pub const sent_nothing = "Nothing was sent. Choose it again.";

/// What to say to a new request while the count of one before it is still on the screen. It fits one line.
pub const still_ending = "Wait. The last try is still ending.";

/// How the command below starts, so that it can be found among what runs.
const mark = ": qubix-request\n";

/// Starts the count, asks Linux, and ends the count again when Linux refuses. $0 is systemctl.
///
/// First it looks whether the app that asked is still in the same stay in front, see front.zig. The system can pause Settings between the
/// key and this command. It then ends the stay, and looks what runs only after that. So either it finds this command, or this command
/// finds that the stay is over and asks nothing, however much later it starts. It asks nothing either when it can't read which one it is.
///
/// While it runs, a request is on its way, whether or not the count could start: see `isUnderWay`. When Linux has agreed, a copy of the
/// shell stays for as long as the device may need. The `:` at its end keeps it from becoming the sleep, which has no mark. sudo can hang
/// up when the command has ended, and it has to outlast that.
///
/// It has its own clock, and stops itself with SIGTERM when no answer comes in time. Then the request is taken back and the count
/// ends too, or it would go on over a screen that works. Whoever runs this can't see to that: Settings is paused while it is behind
/// another app or the Lock Screen. So it also needs a process group of its own, or it would be paused with Settings.
/// The shell only hears the signal while it waits, not while a program runs in front of it, so all of them run behind it. When Linux has agreed after all, it sends the same signal to everything that Qubix OS has
/// started, and the count has to go on.
///
/// The count ends in a process of its own. A systemd that doesn't answer the request may not answer that either, and whoever runs this
/// would wait for it, with a screen that stands still. If it never answers, the count ends by itself after patience_ms.
const script = mark ++
    std.fmt.comptimePrint("[ -z \"$5\" ] || [ \"$(cat \"$5\" 2>/dev/null)\" = \"$6\" ] || exit {d}\n", .{not_sent}) ++
    \\end_count() {
    \\    sh -c '[ "$("$0" is-system-running)" = stopping ] || "$0" --no-ask-password --no-block stop "$1"' "$0" "$1" </dev/null >/dev/null 2>&1 &
    \\}
    \\trap 'kill "$clock" "$asked" 2>/dev/null; end_count "$1"; exit 124' TERM
    \\{ sleep "$3"; kill "$$"; } </dev/null >/dev/null 2>&1 &
    \\clock=$!
    \\"$0" --no-ask-password start "$1" 2>/dev/null &
    \\asked=$!
    \\wait "$asked"
    \\"$0" --no-ask-password "$2" &
    \\asked=$!
    \\wait "$asked"
    \\status=$?
    \\kill "$clock" 2>/dev/null
    \\[ "$status" = 0 ] && { { trap '' HUP; sleep "$4"; :; } </dev/null >/dev/null 2>&1 & exit 0; }
    \\end_count "$1"
    \\exit $status
;

pub const Request = struct {
    choice: Choice,
    theme: BuiltIn = .default,
    /// When it was made, on the clock that counts from the start of the device. It is the same in every program.
    at_ms: u64 = 0,
    /// How long Linux may take to answer.
    limit_ms: u32 = answer_ms,

    /// Room for the name of the service, the limit and the number of the stay.
    pub const max_name = 100;

    pub fn init(io: std.Io, choice: Choice, theme: BuiltIn) Request {
        return .{ .choice = choice, .theme = theme, .at_ms = nowMs(io) };
    }

    pub fn nowMs(io: std.Io) u64 {
        return @intCast(@max(0, std.Io.Clock.awake.now(io).toMilliseconds()));
    }

    /// How long to wait for the command. It ends itself before that.
    pub fn patienceMs(self: Request) u32 {
        return self.limit_ms + 1000;
    }

    /// The command that does it, for a process group of its own, chosen in that stay. The name and the numbers are in the buffer.
    pub fn arguments(self: Request, program: []const u8, stay: front.Stay, buffer: *[max_name]u8) [10][]const u8 {
        const name = std.fmt.bufPrint(buffer, "qubix-leaving@{s}-{t}-{d}.service", .{ self.choice.word(), self.theme, self.at_ms }) catch unreachable;
        const limit = std.fmt.bufPrint(buffer[name.len..], "{d}.{d:0>3}", .{ self.limit_ms / 1000, self.limit_ms % 1000 }) catch unreachable;
        const number = stay.print(buffer[name.len + limit.len ..][0..20]);
        return .{ "sh", "-c", script, program, name, self.choice.command(), limit, std.fmt.comptimePrint("{d}", .{patience_ms / 1000}), stay.path, number };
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

/// The request that a program has under way, by its words with a zero byte after each, or null. sudo and env have the same words after
/// their own.
fn requestIn(words: []const u8) ?Request {
    const start = std.mem.indexOf(u8, words, "sh\x00-c\x00" ++ mark) orelse return null;
    var rest = std.mem.splitScalar(u8, words[start..], 0);
    // sh, -c, the script and systemctl.
    for (0..4) |_| _ = rest.next();
    const name = std.mem.cutPrefix(u8, rest.next() orelse return null, "qubix-leaving@") orelse return null;
    return .parse(std.mem.cutSuffix(u8, name, ".service") orelse return null);
}

const Found = enum { nothing, request, count };

/// What runs of a Turn Off or Restart. A count goes before a request.
fn look(io: std.Io, processes: []const u8) Found {
    var folder = std.Io.Dir.cwd().openDir(io, processes, .{ .iterate = true }) catch return .nothing;
    defer folder.close(io);
    var found: Found = .nothing;
    var entries = folder.iterate();
    while (entries.next(io) catch null) |entry| {
        if (!std.ascii.isDigit(entry.name[0])) continue;
        var path_buffer: [32]u8 = undefined;
        // Room for the script and the paths before it.
        var words_buffer: [4096]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buffer, "{s}/cmdline", .{entry.name}) catch continue;
        const text = folder.readFile(io, path, &words_buffer) catch continue;
        var words = std.mem.splitScalar(u8, text, 0);
        if (std.mem.endsWith(u8, words.first(), "/qubix-system") and std.mem.eql(u8, words.next() orelse "", flag)) return .count;
        if (requestIn(text)) |request| if (request.waitedMs(Request.nowMs(io)) < patience_ms) {
            found = .request;
        };
    }
    return found;
}

/// Whether the service counts now, and so has the display. A systemd that is slow can leave it on the screen for a while after Linux has
/// refused. `processes` is /proc, where Linux lists what runs.
pub fn isCounting(io: std.Io, processes: []const u8) bool {
    return look(io, processes) == .count;
}

/// Whether a Turn Off or Restart is on its way, whoever asked for it: Linux was asked and hasn't refused, or the service still counts. The
/// service can start late or never, so it alone doesn't tell. It is over two minutes after the request, when the device is still on.
pub fn isUnderWay(io: std.Io, processes: []const u8) bool {
    return look(io, processes) != .nothing;
}

/// The seconds that are left, rounded up, so that the count starts with 15 and 0 means that it takes longer than usual.
pub fn secondsLeft(waited_ms: u32) u32 {
    return std.math.divCeil(u32, count_ms -| waited_ms, 1000) catch unreachable;
}

test "the name of the service says everything that the count needs" {
    var buffer: [Request.max_name]u8 = undefined;
    for (std.enums.values(Choice)) |choice| for (std.enums.values(BuiltIn)) |theme| {
        const request: Request = .{ .choice = choice, .theme = theme, .at_ms = std.math.maxInt(u64) };
        const words = request.arguments("systemctl", .{}, &buffer);
        const start = std.mem.indexOfScalar(u8, words[4], '@').? + 1;
        const end = std.mem.lastIndexOfScalar(u8, words[4], '.').?;
        try std.testing.expectEqual(request, Request.parse(words[4][start..end]).?);
    };
    for ([_][]const u8{ "", "off", "off-default", "off-default-", "off-default-x", "off-default-1-2", "on-default-1", "off-blue-1", "off-default--1" }) |text| {
        try std.testing.expectEqual(null, Request.parse(text));
    }
}

test "a count is found among what runs, and the system itself is none" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = buffer[0..try directory.dir.realPath(io, &buffer)];
    for ([_][]const u8{ "12", "340", "self" }) |name| try directory.dir.createDirPath(io, name);
    try directory.dir.writeFile(io, .{ .sub_path = "12/cmdline", .data = "/usr/lib/qubix/qubix-system\x00" });
    try directory.dir.writeFile(io, .{ .sub_path = "340/cmdline", .data = "grep\x00--leaving\x00" });
    try std.testing.expect(!isCounting(io, path));
    try directory.dir.writeFile(io, .{ .sub_path = "340/cmdline", .data = "/usr/lib/qubix/qubix-system\x00--leaving\x00off-default-7\x00" });
    try std.testing.expect(isCounting(io, path));
    try std.testing.expect(!isCounting(io, "/no/such/folder"));
}

/// What Linux lists of a program with these words.
fn listed(buffer: []u8, words: []const []const u8) []const u8 {
    var length: usize = 0;
    for (words) |word| length += (std.fmt.bufPrint(buffer[length..], "{s}\x00", .{word}) catch unreachable).len;
    return buffer[0..length];
}

test "a request is found among what runs without its count, also behind sudo, and for two minutes at most" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = buffer[0..try directory.dir.realPath(io, &buffer)];
    try directory.dir.createDirPath(io, "12");
    const now_ms = Request.nowMs(io);
    for (std.enums.values(Choice)) |choice| for ([_][]const []const u8{ &.{}, &.{ "env", "LC_ALL=C.UTF-8" }, &.{ "sudo", "-n", "LC_ALL=C.UTF-8" } }) |before| {
        for ([_]u64{ 0, patience_ms }) |waited_ms| {
            if (now_ms < waited_ms) continue;
            var name: [Request.max_name]u8 = undefined;
            const own = (Request{ .choice = choice, .at_ms = now_ms - waited_ms }).arguments("/usr/bin/systemctl", .{}, &name);
            var words: [14][]const u8 = undefined;
            @memcpy(words[0..before.len], before);
            @memcpy(words[before.len..][0..own.len], &own);
            var text: [4096]u8 = undefined;
            try directory.dir.writeFile(io, .{ .sub_path = "12/cmdline", .data = listed(&text, words[0 .. before.len + own.len]) });
            try std.testing.expectEqual(waited_ms == 0, isUnderWay(io, path));
            // It has no display.
            try std.testing.expect(!isCounting(io, path));
        }
    };
    for ([_][]const []const u8{ &.{ "sh", "-c", "sleep 1" }, &.{ "systemctl", "poweroff" }, &.{ "sh", "-c", mark }, &.{ "sh", "-c", mark, "systemctl", "other.service" } }) |words| {
        var text: [200]u8 = undefined;
        try directory.dir.writeFile(io, .{ .sub_path = "12/cmdline", .data = listed(&text, words) });
        try std.testing.expect(!isUnderWay(io, path));
    }
    try directory.dir.writeFile(io, .{ .sub_path = "12/cmdline", .data = "/usr/lib/qubix/qubix-system\x00--leaving\x00off-default-1\x00" });
    try std.testing.expect(isUnderWay(io, path) and isCounting(io, path));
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

    /// What it does for a word, as cases of a shell. A stop can come after the test has ended and its folder is gone. It then writes nothing.
    pub fn init(comptime cases: []const u8) !StandIn {
        const io = std.testing.io;
        var self: StandIn = .{ .directory = std.testing.tmpDir(.{}) };
        errdefer self.directory.cleanup();
        try self.directory.dir.writeFile(io, .{
            .sub_path = "systemctl",
            .flags = .{ .permissions = .fromMode(0o755) },
            .data = "#!/bin/sh\ncd \"$(dirname \"$0\")\" || exit\nfor last; do :; done\n[ \"$1\" = is-system-running ] || echo \"$*\" >>said\ncase \"$*\" in\n" ++ cases ++ "\nesac\n",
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

    /// The count ends in a process of its own, so it may take a moment until it has asked for that.
    pub fn waitForWord(self: *StandIn, last: []const u8) !void {
        for (0..2000) |_| {
            if (std.mem.endsWith(u8, self.asked(), last)) return;
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        return error.NotAsked;
    }

    /// A file that one of its cases makes.
    pub fn waitForFile(self: *StandIn, name: []const u8) !void {
        for (0..2000) |_| {
            if (self.directory.dir.access(std.testing.io, name, .{})) return else |_| {}
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        return error.NoFile;
    }
};

test "a request without an answer is taken back at once, and the count ends as soon as systemd answers" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const Command = @import("command.zig").Command;
    // What is slow: to agree, to start the count, to say how the system is, and to end the count. The last one has agreed after all.
    for ([_][]const u8{ "poweroff", "start", "state", "stop", "stopping" }) |slow| {
        var systemctl: StandIn = try .init(
            \\  *--no-block*) [ ! -e stop ] || sleep 2; : >ended;;
            \\  *" start "*) [ ! -e start ] || exec sleep 20;;
            \\  *poweroff) exec sleep 20;;
            \\  is-system-running) [ ! -e state ] || sleep 2; if [ -e stopping ]; then echo stopping; else echo running; fi; : >looked;;
        );
        defer systemctl.deinit();
        errdefer std.debug.print("slow: {s}\n", .{slow});
        try systemctl.directory.dir.writeFile(io, .{ .sub_path = slow, .data = "" });
        var buffer: [Request.max_name]u8 = undefined;
        const words = (Request{ .choice = .turn_off, .at_ms = 7 }).arguments(systemctl.program(), .{}, &buffer);
        var command: Command = try .start(io, &words, .{ .errors = true });
        try systemctl.waitForWord(if (std.mem.eql(u8, slow, "start")) "service\n" else "poweroff\n");
        const before = std.Io.Clock.awake.now(io).toMilliseconds();
        command.stop();
        // The screen that runs this stands still for so long.
        try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - before < 1000);
        try systemctl.waitForFile("looked");
        const stop = "--no-block stop qubix-leaving@off-default-7.service\n";
        if (std.mem.eql(u8, slow, "stopping")) {
            try io.sleep(.fromMilliseconds(200), .awake);
            try std.testing.expect(!std.mem.endsWith(u8, systemctl.asked(), stop));
        } else {
            try systemctl.waitForWord(stop);
            try systemctl.waitForFile("ended");
        }
    }
}

test "a request without an answer ends by itself, also when nobody looks and the group of the app is paused" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_][]const u8{ "poweroff", "start" }) |slow| {
        errdefer std.debug.print("slow: {s}\n", .{slow});
        var systemctl: StandIn = try .init(
            \\  *--no-block*) : >ended;;
            \\  *" start "*) [ ! -e start ] || exec sleep 20;;
            \\  *poweroff) exec sleep 20;;
            \\  is-system-running) echo running;;
        );
        defer systemctl.deinit();
        try systemctl.directory.dir.writeFile(io, .{ .sub_path = slow, .data = "" });
        var buffer: [Request.max_name]u8 = undefined;
        const request: Request = .{ .choice = .turn_off, .at_ms = 7, .limit_ms = 300 };
        var output: [100]u8 = undefined;
        var job: @import("command.zig").Job = .init(io, &output);
        job.own_group = true;
        try std.testing.expect(job.start(&request.arguments(systemctl.program(), .{}, &buffer), request.patienceMs()));
        // A signal to the group of the app doesn't reach it.
        try std.posix.kill(-job.command.?.child.id.?, .CONT);
        try systemctl.waitForFile("ended");
        // The app comes back much later, and hears why.
        try io.sleep(.fromMilliseconds(request.patienceMs()), .awake);
        try std.testing.expect(job.finished());
        try std.testing.expectEqual(no_answer, job.code);
    }
}

test "a refusal is reported at once, also when systemd is slow to end the count" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var systemctl: StandIn = try .init(
        \\  *--no-block*) : >ended;;
        \\  *poweroff) echo Refused >&2; exit 4;;
        \\  is-system-running) sleep 2; echo running;;
    );
    defer systemctl.deinit();
    var buffer: [Request.max_name]u8 = undefined;
    const words = (Request{ .choice = .turn_off, .at_ms = 7 }).arguments(systemctl.program(), .{}, &buffer);
    var output: [100]u8 = undefined;
    var job: @import("command.zig").Job = .init(io, &output);
    try std.testing.expect(job.start(&words, 20_000));
    const before = std.Io.Clock.awake.now(io).toMilliseconds();
    while (!job.finished()) try io.sleep(.fromMilliseconds(5), .awake);
    try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - before < 1500);
    try std.testing.expectEqual(4, job.code);
    try std.testing.expectEqualStrings("Refused", job.reason());
    try systemctl.waitForFile("ended");
}

test "a request from a stay in front that is over asks Linux nothing, and starts no count" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var systemctl: StandIn = try .init("");
    defer systemctl.deinit();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = path_buffer[0..try systemctl.directory.dir.realPath(io, &path_buffer)];
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("XDG_RUNTIME_DIR", folder);
    try front.begin(io, &environment);
    defer front.finish(io);
    for (0..2) |pauses| {
        const stay: front.Stay = .now(io, &environment);
        for ([_]bool{ true, false }) |is_over| for (std.enums.values(Choice)) |choice| {
            errdefer std.debug.print("{d}, {t}, {}\n", .{ pauses, choice, is_over });
            systemctl.directory.dir.deleteFile(io, "said") catch {};
            if (is_over) front.end(io);
            const chosen: front.Stay = if (is_over) stay else .now(io, &environment);
            var buffer: [Request.max_name]u8 = undefined;
            const words = Request.init(io, choice, .default).arguments(systemctl.program(), chosen, &buffer);
            var output: [100]u8 = undefined;
            var job: @import("command.zig").Job = .init(io, &output);
            try std.testing.expect(job.start(&words, 5000));
            while (!job.finished()) try io.sleep(.fromMilliseconds(5), .awake);
            try std.testing.expectEqual(@as(u8, if (is_over) not_sent else 0), job.code);
            const asked = systemctl.asked();
            if (is_over) try std.testing.expectEqualStrings("", asked) else try std.testing.expect(std.mem.endsWith(u8, std.mem.trimEnd(u8, asked, "\n"), choice.command()));
        };
    }
    // Nor does one that can't read which stay it is, whatever it was before.
    systemctl.directory.dir.deleteFile(io, "said") catch {};
    const last: front.Stay = .now(io, &environment);
    for ([_]front.Stay{ .{ .path = "/no/such/file", .number = last.number }, .{ .path = "/no/such/file" }, .{ .path = "/dev/null" }, .{ .path = last.path } }) |chosen| {
        var buffer: [Request.max_name]u8 = undefined;
        const words = Request.init(io, .restart, .default).arguments(systemctl.program(), chosen, &buffer);
        const result = try std.process.run(std.testing.allocator, io, .{ .argv = &words });
        defer std.testing.allocator.free(result.stdout);
        defer std.testing.allocator.free(result.stderr);
        try std.testing.expectEqual(std.process.Child.Term{ .exited = not_sent }, result.term);
        try std.testing.expectEqualStrings("", systemctl.asked());
    }
}

test "the count starts before Linux is asked, and ends when Linux refuses" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var systemctl: StandIn = try .init("  *reboot) exit 1;;");
    defer systemctl.deinit();
    var buffer: [Request.max_name]u8 = undefined;
    for ([_]Choice{ .turn_off, .restart }, [_]bool{ true, false }) |choice, agrees| {
        const words = (Request{ .choice = choice, .at_ms = 7 }).arguments(systemctl.program(), .{}, &buffer);
        const result = try std.process.run(std.testing.allocator, io, .{ .argv = &words });
        defer std.testing.allocator.free(result.stdout);
        defer std.testing.allocator.free(result.stderr);
        try std.testing.expectEqual(agrees, result.term.success());
    }
    try systemctl.waitForWord("--no-block stop qubix-leaving@restart-default-7.service\n");
    try std.testing.expectEqualStrings(
        \\start qubix-leaving@off-default-7.service
        \\poweroff
        \\start qubix-leaving@restart-default-7.service
        \\reboot
        \\--no-block stop qubix-leaving@restart-default-7.service
        \\
    , systemctl.asked());
}

/// The program that has the request of this moment under way, on Linux. Other tests can have requests of their own.
fn findRequest(io: std.Io, at_ms: u64) ?std.posix.pid_t {
    var folder = std.Io.Dir.cwd().openDir(io, "/proc", .{ .iterate = true }) catch return null;
    defer folder.close(io);
    var entries = folder.iterate();
    while (entries.next(io) catch null) |entry| {
        const id = std.fmt.parseInt(std.posix.pid_t, entry.name, 10) catch continue;
        var path_buffer: [32]u8 = undefined;
        var words_buffer: [4096]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buffer, "{s}/cmdline", .{entry.name}) catch continue;
        const request = requestIn(folder.readFile(io, path, &words_buffer) catch continue) orelse continue;
        if (request.at_ms == at_ms) return id;
    }
    return null;
}

test "Linux lists a request while it waits and after it was agreed to, and not after a refusal or without an answer" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const io = std.testing.io;
    // The count never starts, and ending it takes a while.
    inline for (.{ .{ "exit 0", true }, .{ "exit 1", false }, .{ "exec sleep 20", false } }, 0..) |case, index| {
        var systemctl: StandIn = try .init("  *--no-block*) sleep 2;;\n  *\" start \"*) exit 5;;\n  *poweroff) while [ ! -e go ]; do sleep 0.02; done; " ++ case[0] ++ ";;\n  is-system-running) sleep 2; echo running;;");
        defer systemctl.deinit();
        // No device has been on for so long.
        const request: Request = .{ .choice = .turn_off, .at_ms = std.math.maxInt(u64) - index, .limit_ms = 1500 };
        var buffer: [Request.max_name]u8 = undefined;
        var output: [100]u8 = undefined;
        var job: @import("command.zig").Job = .init(io, &output);
        job.own_group = true;
        try std.testing.expect(job.start(&request.arguments(systemctl.program(), .{}, &buffer), request.patienceMs()));
        try systemctl.waitForWord("poweroff\n");
        try std.testing.expect(findRequest(io, request.at_ms) != null);
        try systemctl.directory.dir.writeFile(io, .{ .sub_path = "go", .data = "" });
        while (!job.finished()) try io.sleep(.fromMilliseconds(5), .awake);
        // The process that ends the count has just begun.
        try io.sleep(.fromMilliseconds(200), .awake);
        const left = findRequest(io, request.at_ms);
        try std.testing.expectEqual(case[1], left != null);
        if (left) |id| try std.posix.kill(id, .TERM);
    }
}
