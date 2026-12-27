//! Runs apt-get as root, for the Store and for removing an app from Home: the commands, the progress,
//! the errors in plain words, and apt itself while it runs.
//!
//! Nothing stops apt halfway, because half an install breaks the system. sudo gets the user's
//! password from kit.Password alone: apt's standard input is empty.
//!
//! In a test, and in an emulator after guard, the real programs never start: a computer may let sudo
//! run without a password.

const builtin = @import("builtin");
const std = @import("std");
const exitCode = @import("command.zig").exitCode;
const hardware = @import("hardware.zig");
const paths = @import("paths.zig");

/// Runs a program as root, with its errors in English for reasonIn. sudo starts a program with few
/// variables, so they are named here.
pub const as_root = [_][]const u8{ "sudo", "-n", "LC_ALL=C" };
/// apt-get as root, and without questions.
pub const program = as_root ++ [_][]const u8{ "DEBIAN_FRONTEND=noninteractive", "apt-get" };
pub const nothing_changed = "Nothing changed.";

/// Whether apt or dpkg changes the system now, whoever started it: turning the device off would leave
/// packages half installed. `processes` is /proc, where Linux lists what runs.
pub fn isChanging(io: std.Io, processes: []const u8) bool {
    var folder = std.Io.Dir.cwd().openDir(io, processes, .{ .iterate = true }) catch return false;
    defer folder.close(io);
    var entries = folder.iterate();
    while (entries.next(io) catch null) |entry| {
        if (!std.ascii.isDigit(entry.name[0])) continue;
        var path_buffer: [32]u8 = undefined;
        var name_buffer: [32]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buffer, "{s}/comm", .{entry.name}) catch continue;
        const name = std.mem.trimEnd(u8, folder.readFile(io, path, &name_buffer) catch continue, "\n");
        for ([_][]const u8{ "dpkg", "apt-get", "apt" }) |tool| if (std.mem.eql(u8, name, tool)) return true;
    }
    return false;
}

/// Whether the real sudo and apt-get may start. No test may ever run them.
var may_change_system = !builtin.is_test;

/// Keeps the real sudo and apt-get from starting in an emulator. A program that uses Run calls it
/// once, at its start.
pub fn guard(environment: *const std.process.Environ.Map) void {
    if (!hardware.mayUse(environment)) may_change_system = false;
}

/// Whether these arguments run a program of the system. A stand-in of a test is named by its path.
fn isReal(arguments: []const []const u8) bool {
    return arguments.len > 0 and std.mem.indexOfScalar(u8, arguments[0], '/') == null;
}

pub const Arguments = struct {
    list: [16][]const u8 = undefined,
    count: usize = 0,

    pub fn init(parts: []const []const []const u8) Arguments {
        var arguments: Arguments = .{};
        for (parts) |part| for (part) |argument| {
            arguments.list[arguments.count] = argument;
            arguments.count += 1;
        };
        return arguments;
    }

    pub fn slice(self: *const Arguments) []const []const u8 {
        return self.list[0..self.count];
    }
};

/// apt reports its progress on its standard output, which sudo leaves open.
const status_option = [_][]const u8{ "-o", "APT::Status-Fd=1" };

/// Nobody was asked about another package. So apt stops when one would have to go, by what it finds at that moment.
const keeps_others = "--no-remove";

/// Installs a package file, or updates to it, and what it needs. It keeps the settings files that the user changed, and every other
/// package.
pub fn installArguments(apt: []const []const u8, path: []const u8) Arguments {
    return .init(&.{ apt, &.{ "install", "-y", keeps_others, "-o", "Dpkg::Options::=--force-confold" }, &status_option, &.{path} });
}

/// Fetches the lists of packages again. Without this option apt says that all is well when it could
/// fetch only some of them, or none, and goes on with the old ones.
pub fn updateArguments(apt: []const []const u8) Arguments {
    return .init(&.{ apt, &.{ "update", "-o", "APT::Update::Error-Mode=any" }, &status_option });
}

/// Installs the newer versions of what is installed. It keeps the settings files that the user changed, and every package.
pub fn upgradeArguments(apt: []const []const u8) Arguments {
    return .init(&.{ apt, &.{ "upgrade", "-y", keeps_others, "-o", "Dpkg::Options::=--force-confold" }, &status_option });
}

/// Installs the newer version of one package that is installed, and what that needs. It keeps every other package.
pub fn upgradeOneArguments(apt: []const []const u8, name: []const u8) Arguments {
    return .init(&.{ apt, &.{ "install", "--only-upgrade", "-y", keeps_others, "-o", "Dpkg::Options::=--force-confold" }, &status_option, &.{name} });
}

/// Removes an installed package. Its settings files stay. Packages that need it go too, and apt has no option against that: ask it
/// with -s right before, and compare.
pub fn removeArguments(apt: []const []const u8, name: []const u8) Arguments {
    return .init(&.{ apt, &.{ "remove", "-y" }, &status_option, &.{name} });
}

/// How far apt is: it fetches what the package needs, then installs.
pub const Progress = struct { is_fetching: bool, percent: u8 };

/// Reads a progress line of apt's, such as "pmstatus:dice:40.0000:Unpacking dice (arm64)" or
/// "dlstatus:1:12.5:Retrieving file 1 of 2".
fn progressIn(line: []const u8) ?Progress {
    const is_fetching = std.mem.startsWith(u8, line, "dlstatus:");
    if (!is_fetching and !std.mem.startsWith(u8, line, "pmstatus:")) return null;
    var fields = std.mem.splitScalar(u8, line["pmstatus:".len..], ':');
    // The package's name may have an architecture after a colon of its own.
    _ = fields.next();
    while (fields.next()) |field| {
        const whole = field[0 .. std.mem.indexOfScalar(u8, field, '.') orelse field.len];
        const percent = std.fmt.parseInt(u8, whole, 10) catch continue;
        return .{ .is_fetching = is_fetching, .percent = @min(percent, 100) };
    }
    return null;
}

fn hasAny(text: []const u8, wanted: []const []const u8) bool {
    for (wanted) |each| if (std.mem.indexOf(u8, text, each) != null) return true;
    return false;
}

/// Whether sudo stopped before apt ran: then it alone has written, in the user's language.
pub fn isOnlySudo(log: []const u8) bool {
    var lines = std.mem.tokenizeAny(u8, log, "\r\n");
    var count: usize = 0;
    while (lines.next()) |line| : (count += 1) if (!std.mem.startsWith(u8, line, "sudo:")) return false;
    return count > 0;
}

/// Why apt failed, from the end of what it wrote.
pub fn reasonIn(log: []const u8) anyerror {
    if (hasAny(log, &.{"apt-get: command not found"})) return error.NoApt;
    if (isOnlySudo(log) or hasAny(log, &.{ "are you root?", "is not allowed to execute", "not in the sudoers" })) return error.NoRoot;
    if (hasAny(log, &.{ "Could not get lock", "frontend lock", "locked by another process" })) return error.AptBusy;
    if (hasAny(log, &.{ "No space left on device", "enough free space" })) return error.NoSpaceLeft;
    if (hasAny(log, &.{"Read-only file system"})) return error.ReadOnlyFileSystem;
    if (hasAny(log, &.{"dpkg was interrupted"})) return error.AptInterrupted;
    if (hasAny(log, &.{"does not match system"})) return error.WrongArchitecture;
    if (hasAny(log, &.{ "Failed to fetch", "Unable to fetch", "index files failed to download", "Temporary failure resolving", "Could not resolve", "Could not connect" })) return error.CantFetch;
    if (hasAny(log, &.{"remove is disabled"})) return error.OthersInTheWay;
    if (hasAny(log, &.{ "unmet dependencies", "held broken packages", "Unable to correct problems", "dependency problems" })) return error.BrokenDependencies;
    return error.AptFailed;
}

/// The last error that apt wrote, without its "E: ".
pub fn lastError(log: []const u8) []const u8 {
    var lines = std.mem.splitBackwardsScalar(u8, log, '\n');
    while (lines.next()) |line| if (std.mem.cutPrefix(u8, line, "E: ")) |text| return std.mem.trim(u8, text, " \r");
    return "";
}

/// What sudo said, when it alone has written.
pub fn firstLine(log: []const u8) []const u8 {
    return log[0 .. std.mem.indexOfAny(u8, log, "\r\n") orelse log.len];
}

/// What a failure says on the screen: what is wrong, and what follows from it or to do.
pub const Reason = struct { message: []const u8, note: []const u8 = nothing_changed };

/// What apt's errors say on the screen, or null for an error of something else.
pub fn describe(problem: anyerror) ?Reason {
    return switch (problem) {
        error.NotTheDevice => .{ .message = "This needs the device." },
        error.NoApt => .{ .message = "This system has no apt or no sudo." },
        error.NoRoot => .{ .message = "sudo refused to run apt as root." },
        error.AptBusy => .{ .message = "Another apt is running.", .note = "Try again when it has finished." },
        error.NoSpaceLeft, error.DiskQuota => .{ .message = "The disk is full.", .note = "Free some space, then try again." },
        error.AccessDenied, error.PermissionDenied, error.ReadOnlyFileSystem => .{ .message = "The disk can't be written." },
        error.AptInterrupted => .{ .message = "An earlier install was interrupted.", .note = "Run: sudo dpkg --configure -a" },
        error.WrongArchitecture => .{ .message = "The package isn't for this device." },
        error.CantFetch => .{ .message = "Can't fetch the packages it needs.", .note = "Check the network, then try again." },
        error.BrokenDependencies => .{ .message = "Packages it needs can't be installed.", .note = "apt can't find them, or they clash." },
        error.OthersInTheWay => .{ .message = "Another package would have to go." },
        error.AptFailed => .{ .message = "apt failed.", .note = "" },
        else => null,
    };
}

/// How large a disk is, and what of it is free for a user, in bytes.
pub const Space = struct { total: u64, free: u64 };

/// The space of the disk of a folder, or null where the system doesn't say.
pub fn spaceOf(folder: std.Io.Dir) ?Space {
    if (builtin.os.tag != .linux or @sizeOf(usize) != 8) return null;
    // struct statfs: its second word is the size of a block, its third the number of blocks, and its
    // fifth the blocks that are free for a user.
    var words: [32]u64 = @splat(0);
    const result = std.os.linux.syscall2(.fstatfs, @bitCast(@as(isize, folder.handle)), @intFromPtr(&words));
    if (std.os.linux.errno(result) != .SUCCESS) return null;
    return .{ .total = words[1] *| words[2], .free = words[1] *| words[4] };
}

/// The bytes free on the disk of a folder, or null where the system doesn't say.
pub fn freeSpace(folder: std.Io.Dir) ?u64 {
    return if (spaceOf(folder)) |space| space.free else null;
}

/// Whether a program still holds the lock on a job's log.
pub fn isLocked(io: std.Io, folder: std.Io.Dir, stem: []const u8) bool {
    var buffer: [80]u8 = undefined;
    const name = std.fmt.bufPrint(&buffer, "{s}.log", .{stem}) catch return true;
    // Something else than an ordinary file is no log.
    const log = paths.openFile(io, folder, name, .{}) catch |err| return err != error.FileNotFound and err != error.NotAFile;
    defer log.close(io);
    return !(log.tryLock(io, .exclusive) catch return true);
}

/// apt-get while it runs. It has a process group of its own, so pausing the app doesn't pause it,
/// and it writes to a file, so it goes on when the app quits. It holds the lock of that file until it
/// ends, also after the app is gone (see isLocked).
pub const Run = struct {
    io: std.Io = undefined,
    log: std.Io.File = undefined,
    pid: std.process.Child.Id = undefined,
    progress: Progress = .{ .is_fetching = true, .percent = 0 },
    /// How much of the log was read, and the start of a line that hasn't ended.
    read_to: u64 = 0,
    line: [512]u8 = undefined,
    line_length: usize = 0,

    /// Starts apt, which writes to the log. The log must be open and locked, and stays the caller's.
    pub fn start(io: std.Io, log: std.Io.File, arguments: Arguments, progress: Progress) !Run {
        if (!may_change_system and isReal(arguments.slice())) return error.NotTheDevice;
        const child = std.process.spawn(io, .{
            .argv = arguments.slice(),
            .stdin = .ignore,
            .stdout = .{ .file = log },
            .stderr = .{ .file = log },
            .pgid = if (builtin.os.tag == .windows) null else 0,
        }) catch |err| return if (err == error.FileNotFound) error.NoApt else err;
        return .{ .io = io, .log = log, .pid = child.id orelse return error.AptFailed, .progress = progress };
    }

    /// Reads what apt has written since the last look, for its progress.
    pub fn follow(self: *Run) void {
        while (true) {
            const count = self.log.readPositional(self.io, &.{self.line[self.line_length..]}, self.read_to) catch return;
            if (count == 0) return;
            self.read_to += count;
            self.line_length += count;
            var from: usize = 0;
            while (std.mem.indexOfScalarPos(u8, self.line[0..self.line_length], from, '\n')) |end| : (from = end + 1) {
                if (progressIn(self.line[from..end])) |progress| self.progress = progress;
            }
            std.mem.copyForwards(u8, &self.line, self.line[from..self.line_length]);
            self.line_length -= from;
            // A line longer than the buffer is no progress line.
            if (self.line_length == self.line.len) self.line_length = 0;
        }
    }

    /// The exit code once apt has ended, or null while it runs. Ask no more after that.
    pub fn ended(self: *Run) ?u8 {
        const code = exitCode(self.pid) orelse return null;
        self.follow();
        return code;
    }

    /// The end of what apt and sudo wrote, for reasonIn.
    pub fn said(self: *const Run, buffer: []u8) []const u8 {
        return buffer[0 .. self.log.readPositionalAll(self.io, buffer, self.read_to -| buffer.len) catch 0];
    }
};

const testing = std.testing;

test "the commands are lists of arguments, with root in one place" {
    const install = installArguments(&program, "/work/job-1.deb");
    const expected = [_][]const u8{ "sudo", "-n", "LC_ALL=C", "DEBIAN_FRONTEND=noninteractive", "apt-get", "install", "-y", "--no-remove", "-o", "Dpkg::Options::=--force-confold", "-o", "APT::Status-Fd=1", "/work/job-1.deb" };
    try testing.expectEqual(expected.len, install.count);
    for (expected, install.slice()) |left, right| try testing.expectEqualStrings(left, right);
    // Nothing that installs may remove a package on the way. apt refuses instead.
    for ([_]Arguments{ install, upgradeArguments(&program), upgradeOneArguments(&program, "pocket-dice") }) |arguments| {
        for (arguments.slice()) |argument| {
            if (std.mem.eql(u8, argument, "--no-remove")) break;
        } else return error.TestUnexpectedResult;
    }
    const remove = removeArguments(&program, "pocket-dice");
    try testing.expectEqualStrings("remove", remove.slice()[5]);
    try testing.expectEqualStrings("pocket-dice", remove.slice()[remove.count - 1]);
    const update = updateArguments(&program);
    try testing.expectEqualStrings("update", update.slice()[5]);
    try testing.expectEqualStrings("APT::Update::Error-Mode=any", update.slice()[7]);
}

test "no test and no emulator starts the real sudo or apt-get" {
    const io = testing.io;
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    const log = try directory.dir.createFile(io, "log", .{});
    defer log.close(io);
    // As for a program that isn't a test, which an emulator started with the stock variable.
    const before = may_change_system;
    defer may_change_system = before;
    var environment: std.process.Environ.Map = .init(testing.allocator);
    defer environment.deinit();
    may_change_system = true;
    guard(&environment);
    try testing.expect(may_change_system);
    try environment.put("CARDPUTER_FB", "frame");
    guard(&environment);
    for ([_][]const []const u8{ &program, &.{"apt-get"}, &.{"qubix-no-such-program"} }) |apt|
        try testing.expectError(error.NotTheDevice, Run.start(io, log, updateArguments(apt), .{ .is_fetching = true, .percent = 0 }));
    try testing.expect(!isReal(&.{"/tmp/test/apt"}));
    may_change_system = before;
    try testing.expectError(error.NotTheDevice, Run.start(io, log, updateArguments(&program), .{ .is_fetching = true, .percent = 0 }));
}

test "apt's progress lines" {
    try testing.expectEqual(Progress{ .is_fetching = false, .percent = 40 }, progressIn("pmstatus:dice:40.0000:Unpacking dice (arm64)").?);
    try testing.expectEqual(Progress{ .is_fetching = false, .percent = 7 }, progressIn("pmstatus:libc6:arm64:7.5:Configuring").?);
    try testing.expectEqual(Progress{ .is_fetching = true, .percent = 12 }, progressIn("dlstatus:1:12.5:Retrieving file 1 of 2").?);
    for ([_][]const u8{ "", "pmstatus:", "pmstatus:dice", "Reading package lists...", "pmerror:dice:40.0:failed" }) |line| try testing.expectEqual(null, progressIn(line));
}

test "apt's errors in plain words" {
    const cases = [_]struct { []const u8, anyerror }{
        .{ "sudo: a password is required\n", error.NoRoot },
        .{ "E: Could not open lock file /var/lib/dpkg/lock-frontend - open (13: Permission denied)\nE: Unable to acquire the dpkg frontend lock (/var/lib/dpkg/lock-frontend), are you root?\n", error.NoRoot },
        .{ "sudo: apt-get: command not found\n", error.NoApt },
        // sudo only grumbles here, and apt went on.
        .{ "sudo: unable to resolve host sample: Name or service not known\nE: Could not get lock /var/lib/dpkg/lock-frontend. It is held by process 812 (apt-get)\n", error.AptBusy },
        .{ "dpkg: error processing archive x.deb (--unpack): cannot copy extracted data: failed to write (No space left on device)\nE: Sub-process /usr/bin/dpkg returned an error code (1)\n", error.NoSpaceLeft },
        .{ "E: You don't have enough free space in /var/cache/apt/archives/.\n", error.NoSpaceLeft },
        .{ "E: dpkg was interrupted, you must manually run 'sudo dpkg --configure -a' to correct the problem.\n", error.AptInterrupted },
        .{ "Err:1 http://deb.example.org stable InRelease\n  Temporary failure resolving 'deb.example.org'\nE: Unable to fetch some archives, maybe run apt-get update\n", error.CantFetch },
        .{ "E: Some index files failed to download. They have been ignored, or old ones used instead.\n", error.CantFetch },
        .{ "The following packages have unmet dependencies:\n dice : Depends: libdice1 but it is not installable\nE: Unable to correct problems, you have held broken packages.\n", error.BrokenDependencies },
        .{ "dpkg: error processing archive x.deb (--unpack):\n package architecture (arm64) does not match system (armhf)\n", error.WrongArchitecture },
        .{ "The following packages will be REMOVED:\n  viewer\nE: Packages need to be removed but remove is disabled.\n", error.OthersInTheWay },
        .{ "E: Something new\n", error.AptFailed },
        .{ "", error.AptFailed },
    };
    for (cases) |case| {
        try testing.expectEqual(case[1], reasonIn(case[0]));
    }
    for ([_]anyerror{ error.NoApt, error.NoRoot, error.AptBusy, error.NoSpaceLeft, error.AccessDenied, error.AptInterrupted, error.WrongArchitecture, error.CantFetch, error.BrokenDependencies, error.OthersInTheWay, error.AptFailed }) |problem| {
        const reason = describe(problem).?;
        // A line across the screen.
        try testing.expect(reason.message.len <= 38 and reason.note.len <= 38);
    }
    try testing.expectEqual(null, describe(error.HttpStatus));
    try testing.expectEqualStrings("Something new", lastError("E: First\nE: Something new\nW: a warning\n"));
}

test "the lock of a log says that apt runs, and a pipe is no log" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = testing.io;
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    const log = try directory.dir.createFile(io, "job-1.log", .{ .lock = .exclusive });
    try testing.expect(isLocked(io, directory.dir, "job-1"));
    log.close(io);
    try testing.expect(!isLocked(io, directory.dir, "job-1"));
    try testing.expect(!isLocked(io, directory.dir, "job-2"));
    var path: [128]u8 = undefined;
    var pipes: paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/job-3.log", .{directory.sub_path})});
    const is_locked = isLocked(io, directory.dir, "job-3");
    try pipes.expectNoWait();
    try testing.expect(!is_locked);
}

test "Linux says how much of the disk is free" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    const free = freeSpace(directory.dir) orelse return error.NoAnswer;
    // Blocks counted as bytes would be too few, and a wrong field far too many.
    try testing.expect(free > 1 << 20 and free < 1 << 50);
}

test "a package tool that runs is found among the processes" {
    const io = std.testing.io;
    var processes = std.testing.tmpDir(.{ .iterate = true });
    defer processes.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = buffer[0..try processes.dir.realPathFile(io, ".", &buffer)];
    for ([_][]const u8{ "1", "72", "sys" }) |name| try processes.dir.createDirPath(io, name);
    try processes.dir.writeFile(io, .{ .sub_path = "1/comm", .data = "systemd\n" });
    try processes.dir.writeFile(io, .{ .sub_path = "sys/comm", .data = "dpkg\n" });
    try processes.dir.writeFile(io, .{ .sub_path = "72/comm", .data = "dpkg-query\n" });
    try std.testing.expect(!isChanging(io, path));
    try processes.dir.writeFile(io, .{ .sub_path = "72/comm", .data = "dpkg\n" });
    try std.testing.expect(isChanging(io, path));
    try std.testing.expect(!isChanging(io, "/nowhere"));
}
