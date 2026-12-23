//! Fetches orbital elements from CelesTrak with curl, only when the user asks. The request says which
//! group is wanted and nothing about the user or the place.
//!
//! CelesTrak renews its data every two hours and asks for one download of each, and to stop after an
//! error. So a group that is younger isn't fetched again, and after a refusal nothing is for two
//! hours. A file replaces the last one only when there are elements in it.

const std = @import("std");
const kit = @import("kit");
const library = @import("library.zig");

const Group = library.Group;

const address = "https://celestrak.org/NORAD/elements/gp.php?GROUP={t}&FORMAT=csv";
/// How long the data stays the same.
pub const pause_s = 2 * 3600;
const timeout_ms = 40_000;
/// Its time says when the server last refused.
const refused_name = "refused";
const temporary_name = "download.part";
/// What curl ends with when the server answered with an error.
const http_error = 22;

pub const Problem = enum {
    no_curl,
    no_folder,
    no_network,
    refused,
    not_elements,
    not_saved,

    pub fn message(self: Problem) []const u8 {
        return switch (self) {
            .no_curl => "curl isn't installed. Run sudo apt install curl in Terminal.",
            .no_folder => "There is no home folder to keep the elements in.",
            .no_network => "celestrak.org doesn't answer. Is Wi-Fi on? The old elements stay.",
            .refused => "celestrak.org said no. It wants two hours between downloads. The old elements stay.",
            .not_elements => "What came wasn't elements. The old ones stay.",
            .not_saved => "The elements couldn't be saved. Is the card full?",
        };
    }
};

pub const Fetcher = struct {
    io: std.Io,
    /// The folder that keeps the files. "" without a home folder.
    folder: []const u8 = "",
    program: []const u8 = "curl",
    job: kit.Job,
    output: [256]u8 = undefined,
    waiting: std.EnumSet(Group) = .empty,
    current: ?Group = null,
    problem: ?Problem = null,
    /// How many groups the last run brought.
    fetched: usize = 0,

    /// The job writes into the buffer in this struct, so it is made in place.
    pub fn init(self: *Fetcher, io: std.Io, folder: []const u8) void {
        self.* = .{ .io = io, .folder = folder, .job = undefined };
        self.job = .init(io, &self.output);
    }

    fn pathOf(self: *const Fetcher, name: []const u8, buffer: []u8) ?[]const u8 {
        if (self.folder.len == 0) return null;
        return std.fmt.bufPrint(buffer, "{s}/{s}", .{ self.folder, name }) catch null;
    }

    /// When a file was written, in seconds since 1970.
    fn writtenAt(self: *const Fetcher, name: []const u8) ?i64 {
        var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const stat = std.Io.Dir.cwd().statFile(self.io, self.pathOf(name, &buffer) orelse return null, .{}) catch return null;
        return stat.mtime.toSeconds();
    }

    /// How long ago a list was fetched, which isn't how old the orbits in it are. Null for one that
    /// isn't there, or that the user wrote.
    pub fn sinceFetch(self: *const Fetcher, group: Group, now: i64) ?i64 {
        if (group == .own) return null;
        return @max(now - (self.writtenAt(group.fileName()) orelse return null), 0);
    }

    fn secondsLeft(self: *const Fetcher, name: []const u8, now: i64) i64 {
        const age = now - (self.writtenAt(name) orelse return 0);
        // A file from the future was written before the clock was set right. One written since the
        // last tick isn't.
        return if (age < -60) 0 else std.math.clamp(pause_s - age, 0, pause_s);
    }

    /// How long until a fetch would bring something new. 0 when it would now.
    pub fn wait(self: *const Fetcher, now: i64) i64 {
        const refused = self.secondsLeft(refused_name, now);
        if (refused > 0) return refused;
        var least: i64 = pause_s;
        for (Group.fetched) |group| least = @min(least, self.secondsLeft(group.fileName(), now));
        return least;
    }

    pub fn isRunning(self: *const Fetcher) bool {
        return self.current != null;
    }

    fn stopWith(self: *Fetcher, problem: Problem) void {
        self.problem = problem;
        self.current = null;
        self.waiting = .empty;
    }

    fn next(self: *Fetcher) void {
        self.current = null;
        for (Group.fetched) |group| if (self.waiting.contains(group)) {
            self.waiting.remove(group);
            var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
            const temporary = self.pathOf(temporary_name, &path) orelse return self.stopWith(.no_folder);
            var url: [128]u8 = undefined;
            const from = std.fmt.bufPrint(&url, address, .{group}) catch unreachable;
            // -q keeps a .curlrc of the user out of it. Without --location it goes nowhere else.
            _ = self.job.start(&.{
                self.program,   "-q",             "--fail",                                          "--silent",
                "--show-error", "--proto",        "=https",                                          "--max-time",
                "30",           "--max-filesize", std.fmt.comptimePrint("{d}", .{library.max_file}), "--output",
                temporary,      from,
            }, timeout_ms);
            self.current = group;
            return;
        };
    }

    /// Starts to fetch the groups that may be fetched now.
    pub fn start(self: *Fetcher, now: i64) void {
        if (self.isRunning()) return;
        self.problem = null;
        self.fetched = 0;
        if (self.secondsLeft(refused_name, now) > 0) return self.stopWith(.refused);
        if (self.folder.len == 0) return self.stopWith(.no_folder);
        std.Io.Dir.cwd().createDirPath(self.io, self.folder) catch return self.stopWith(.not_saved);
        for (Group.fetched) |group| if (self.secondsLeft(group.fileName(), now) == 0) self.waiting.insert(group);
        self.next();
    }

    /// Puts what came in the place of the last file, when it is what was asked for.
    fn keep(self: *Fetcher, group: Group, buffer: []u8) ?Problem {
        const cwd = std.Io.Dir.cwd();
        var from: [std.Io.Dir.max_path_bytes]u8 = undefined;
        var to: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const temporary = self.pathOf(temporary_name, &from) orelse return .no_folder;
        const path = self.pathOf(group.fileName(), &to) orelse return .no_folder;
        const text = cwd.readFile(self.io, temporary, buffer) catch return .not_saved;
        if (library.countIn(text) == 0) return .not_elements;
        cwd.rename(temporary, cwd, path, self.io) catch return .not_saved;
        return null;
    }

    fn noteRefusal(self: *Fetcher) void {
        var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const path = self.pathOf(refused_name, &buffer) orelse return;
        std.Io.Dir.cwd().writeFile(self.io, .{ .sub_path = path, .data = "" }) catch {};
    }

    /// Asked on each tick. True once, when a run has ended and brought something. The buffer has room
    /// for a file.
    pub fn poll(self: *Fetcher, buffer: []u8) bool {
        const group = self.current orelse return false;
        if (!self.job.finished()) return false;
        const problem: ?Problem = switch (self.job.outcome) {
            .missing => .no_curl,
            .timed_out, .failed => .no_network,
            .exited => switch (self.job.code) {
                0 => self.keep(group, buffer),
                http_error => .refused,
                else => .no_network,
            },
        };
        if (problem) |found| {
            std.log.info("{t} not fetched: {t} {d} {s}", .{ group, found, self.job.code, self.job.reason() });
            // An answer that isn't elements is a refusal in other words.
            if (found == .refused or found == .not_elements) self.noteRefusal();
            self.stopWith(found);
        } else {
            self.fetched += 1;
            self.next();
        }
        return self.current == null and self.fetched > 0;
    }

    pub fn stop(self: *Fetcher) void {
        self.job.cancel();
        self.current = null;
        self.waiting = .empty;
    }
};

const testing = std.testing;
var test_buffer: [library.max_file]u8 = undefined;

fn waitFor(fetcher: *Fetcher) !bool {
    for (0..2000) |_| {
        if (fetcher.poll(&test_buffer)) return true;
        if (!fetcher.isRunning()) return false;
        try fetcher.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.TestUnexpectedResult;
}

test "it fetches each group once in two hours, keeps the old file after an error, and then waits" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = testing.io;
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    var root: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const base = root[0..try directory.dir.realPath(io, &root)];
    var folder: [std.Io.Dir.max_path_bytes]u8 = undefined;
    var program: [std.Io.Dir.max_path_bytes]u8 = undefined;
    // Stands in for curl: writes down its arguments, and gives elements or an error.
    try directory.dir.writeFile(io, .{ .sub_path = "curl", .data =
        \\#!/bin/sh
        \\here=$(dirname "$0")
        \\echo "$@" >> "$here/calls"
        \\while [ "$1" != "--output" ]; do shift; done
        \\[ -e "$here/refuse" ] && { echo 'curl: (22) The requested URL returned error: 403' >&2; exit 22; }
        \\[ -e "$here/offline" ] && { echo 'curl: (6) Could not resolve host' >&2; exit 6; }
        \\cp "$here/elements" "$2"
        \\
    , .flags = .{ .permissions = .fromMode(0o755) } });
    try directory.dir.writeFile(io, .{ .sub_path = "elements", .data =
        \\SAMPLE
        \\1 88888U          80275.98708465  .00073094  13844-3  66816-4 0    87
        \\2 88888  72.8435 115.9689 0086731  52.6988 110.5714 16.05824518  1058
    });
    var fetcher: Fetcher = undefined;
    fetcher.init(io, try std.fmt.bufPrint(&folder, "{s}/data/satellites", .{base}));
    fetcher.program = try std.fmt.bufPrint(&program, "{s}/curl", .{base});

    // Without a network it may be tried again at once.
    const now = std.Io.Clock.real.now(io).toSeconds();
    try directory.dir.writeFile(io, .{ .sub_path = "offline", .data = "" });
    fetcher.start(now);
    try testing.expect(!try waitFor(&fetcher));
    try testing.expectEqual(.no_network, fetcher.problem.?);
    try testing.expectEqual(0, fetcher.wait(now));
    try directory.dir.deleteFile(io, "offline");

    fetcher.start(now);
    try testing.expect(fetcher.isRunning());
    try testing.expect(try waitFor(&fetcher));
    try testing.expectEqual(null, fetcher.problem);
    try testing.expectEqual(3, fetcher.fetched);
    var calls: [4096]u8 = undefined;
    const said = try directory.dir.readFile(io, "calls", &calls);
    try testing.expectEqual(4, std.mem.count(u8, said, "\n"));
    try testing.expect(std.mem.indexOf(u8, said, "https://celestrak.org/NORAD/elements/gp.php?GROUP=weather&FORMAT=csv\n") != null);
    _ = try directory.dir.statFile(io, "data/satellites/visual.csv", .{});

    // Fetched now, whatever the age of the orbits in it.
    try testing.expect(fetcher.sinceFetch(.visual, now + 60).? <= 60);
    try testing.expectEqual(null, fetcher.sinceFetch(.own, now));

    // Nothing is asked for again within two hours.
    try testing.expect(fetcher.wait(now) > pause_s - 60);
    fetcher.start(now);
    try testing.expect(!fetcher.isRunning());

    // Two hours later the server says no: the files stay, and the app waits.
    try directory.dir.writeFile(io, .{ .sub_path = "refuse", .data = "" });
    const later = now + pause_s + 60;
    try testing.expectEqual(0, fetcher.wait(later));
    fetcher.start(later);
    try testing.expect(!try waitFor(&fetcher));
    try testing.expectEqual(.refused, fetcher.problem.?);
    try testing.expectEqual(1, library.countIn(try directory.dir.readFile(io, "data/satellites/visual.csv", &test_buffer)));
    try testing.expect(fetcher.wait(now) > 0);
    fetcher.start(now);
    try testing.expect(!fetcher.isRunning());
    try testing.expectEqual(5, std.mem.count(u8, try directory.dir.readFile(io, "calls", &calls), "\n"));

    // A page instead of elements changes nothing either.
    try directory.dir.deleteFile(io, "refuse");
    try directory.dir.deleteFile(io, "data/satellites/refused");
    try directory.dir.writeFile(io, .{ .sub_path = "elements", .data = "<html>Come back later</html>" });
    fetcher.start(later);
    try testing.expect(!try waitFor(&fetcher));
    try testing.expectEqual(.not_elements, fetcher.problem.?);

    fetcher.program = "qubix-no-such-program";
    try directory.dir.deleteFile(io, "data/satellites/refused");
    fetcher.start(later);
    try testing.expect(!try waitFor(&fetcher));
    try testing.expectEqual(.no_curl, fetcher.problem.?);
}
