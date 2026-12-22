//! Installs, updates and removes Debian packages with apt.
//!
//! An install downloads the package into the Store's work folder, checks its size and checksum
//! and that it is the package the catalogue names, and then runs apt-get, which also brings what
//! the package depends on. The steps run on the app's ticks. Until apt starts, cancelling leaves
//! everything as it was.
//!
//! Nothing stops apt halfway: it runs in a process group of its own, so pausing the Store doesn't
//! pause it, and it writes to a file rather than a pipe, so it goes on when the Store quits. apt
//! holds a lock on that file while it runs. A later start of the Store clears the work folder of
//! jobs without a lock.
//!
//! When sudo wants the user's password, the job is `locked` until the Store has asked for it with
//! kit.Password. apt itself never gets it: its standard input is empty.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const debian = @import("debian.zig");
const official = @import("official.zig");
const package = @import("package.zig");
const reasons = @import("reasons.zig");
const sources = @import("source.zig");
const Text = @import("text.zig").Text;

/// The largest package the Store downloads.
const max_size = 256 << 20;
/// Room to leave on the disk beside the download and the unpacked app.
const spare_room = 16 << 20;
const inspect_timeout_ms = 30_000;
const nothing_changed = "Nothing changed.";

/// The programs that a job runs. Tests give their own.
pub const Tools = struct {
    /// Checks the user's password.
    sudo: []const u8 = "sudo",
    /// apt-get as root. This is the only place that says how the Store gets root. sudo starts
    /// a program with few variables, so those for apt are named here: its errors in English,
    /// for reasonIn, and no questions.
    apt: []const []const u8 = &.{ "sudo", "-n", "LC_ALL=C", "DEBIAN_FRONTEND=noninteractive", "apt-get" },
    /// Whether the Store asks for the password when sudo wants one. The emulator doesn't.
    asks: bool = true,
    /// Reads the fields of a package.
    inspect: []const u8 = "dpkg-deb",
    /// The packages are for the device. Another computer only shows the catalogue.
    is_device: bool = builtin.os.tag == .linux and builtin.cpu.arch == .aarch64,
};

const Arguments = struct {
    list: [16][]const u8 = undefined,
    count: usize = 0,

    fn init(parts: []const []const []const u8) Arguments {
        var arguments: Arguments = .{};
        for (parts) |part| for (part) |argument| {
            arguments.list[arguments.count] = argument;
            arguments.count += 1;
        };
        return arguments;
    }

    fn slice(self: *const Arguments) []const []const u8 {
        return self.list[0..self.count];
    }
};

/// apt reports its progress on its standard output, which sudo leaves open.
const status_option = [_][]const u8{ "-o", "APT::Status-Fd=1" };

/// Installs a package file, or updates to it, and keeps the settings files that the user changed.
fn installArguments(tools: *const Tools, path: []const u8) Arguments {
    return .init(&.{ tools.apt, &.{ "install", "-y", "-o", "Dpkg::Options::=--force-confold" }, &status_option, &.{path} });
}

fn removeArguments(tools: *const Tools, name: []const u8) Arguments {
    return .init(&.{ tools.apt, &.{ "remove", "-y" }, &status_option, &.{name} });
}

/// How far apt is: it fetches what the package needs, then installs.
const Progress = struct { is_fetching: bool, percent: u8 };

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
fn isOnlySudo(log: []const u8) bool {
    var lines = std.mem.tokenizeAny(u8, log, "\r\n");
    var count: usize = 0;
    while (lines.next()) |line| : (count += 1) if (!std.mem.startsWith(u8, line, "sudo:")) return false;
    return count > 0;
}

/// Why apt failed, from the end of what it wrote.
fn reasonIn(log: []const u8) anyerror {
    if (hasAny(log, &.{"apt-get: command not found"})) return error.NoApt;
    if (isOnlySudo(log) or hasAny(log, &.{ "are you root?", "is not allowed to execute", "not in the sudoers" })) return error.NoRoot;
    if (hasAny(log, &.{ "Could not get lock", "frontend lock", "locked by another process" })) return error.AptBusy;
    if (hasAny(log, &.{ "No space left on device", "enough free space" })) return error.NoSpaceLeft;
    if (hasAny(log, &.{"Read-only file system"})) return error.ReadOnlyFileSystem;
    if (hasAny(log, &.{"dpkg was interrupted"})) return error.AptInterrupted;
    if (hasAny(log, &.{"does not match system"})) return error.WrongArchitecture;
    if (hasAny(log, &.{ "Failed to fetch", "Unable to fetch", "Temporary failure resolving", "Could not resolve", "Could not connect" })) return error.CantFetch;
    if (hasAny(log, &.{ "unmet dependencies", "held broken packages", "Unable to correct problems", "dependency problems" })) return error.BrokenDependencies;
    return error.AptFailed;
}

/// The last error that apt wrote, without its "E: ".
fn lastError(log: []const u8) []const u8 {
    var lines = std.mem.splitBackwardsScalar(u8, log, '\n');
    while (lines.next()) |line| if (std.mem.cutPrefix(u8, line, "E: ")) |text| return std.mem.trim(u8, text, " \r");
    return "";
}

fn firstLine(log: []const u8) []const u8 {
    return log[0 .. std.mem.indexOfAny(u8, log, "\r\n") orelse log.len];
}

/// What a failure says on the screen: what is wrong, and what follows from it or to do.
pub const Reason = struct { message: []const u8, note: []const u8 = nothing_changed };

fn describe(problem: anyerror) Reason {
    return switch (problem) {
        error.NotTheDevice => .{ .message = "Installing needs the device.", .note = "Here the Store only shows the apps." },
        error.NoApt => .{ .message = "This system has no apt or no sudo." },
        error.NoRoot => .{ .message = "sudo refused to run apt as root." },
        error.AptBusy => .{ .message = "Another apt is running.", .note = "Try again when it has finished." },
        error.NoSpaceLeft, error.DiskQuota => .{ .message = "The disk is full.", .note = "Free some space, then try again." },
        error.AccessDenied, error.PermissionDenied, error.ReadOnlyFileSystem => .{ .message = "The disk can't be written." },
        error.AptInterrupted => .{ .message = "An earlier install was interrupted.", .note = "Run: sudo dpkg --configure -a" },
        error.WrongArchitecture => .{ .message = "The package isn't for this device." },
        error.CantFetch => .{ .message = "Can't fetch the packages it needs.", .note = "Check the network, then try again." },
        error.BrokenDependencies => .{ .message = "Packages it needs can't be installed.", .note = "apt can't find them, or they clash." },
        error.AptFailed => .{ .message = "apt failed.", .note = "" },
        error.TooLarge => .{ .message = "The package is over 256 MB." },
        error.WrongPackage => .{ .message = "The download is another package." },
        error.NoWorkFolder => .{ .message = "There is no home folder." },
        error.HttpStatus => .{ .message = "The package isn't on the server." },
        else => .{ .message = reasons.describe(problem) },
    };
}

/// The bytes free on the disk of a folder, or null where the system doesn't say.
fn freeSpace(folder: std.Io.Dir) ?u64 {
    if (builtin.os.tag != .linux or @sizeOf(usize) != 8) return null;
    // struct statfs: its second word is the size of a block, its fifth the blocks that are free
    // for a user.
    var words: [32]u64 = @splat(0);
    const result = std.os.linux.syscall2(.fstatfs, @bitCast(@as(isize, folder.handle)), @intFromPtr(&words));
    return if (std.os.linux.errno(result) == .SUCCESS) words[1] *| words[4] else null;
}

/// How a program ended, or null while it runs: its exit code, or 255 after a signal.
fn exitCode(pid: std.process.Child.Id) ?u8 {
    if (builtin.os.tag == .windows) return 255;
    const W = std.posix.W;
    var status: c_int = 0;
    if (builtin.os.tag == .linux) {
        const result = std.os.linux.waitpid(pid, &status, W.NOHANG);
        switch (std.os.linux.errno(result)) {
            .SUCCESS => if (result == 0) return null,
            .INTR => return null,
            else => return 255,
        }
    } else {
        const result = std.c.waitpid(pid, &status, W.NOHANG);
        if (result == 0 or (result < 0 and std.c.errno(result) == .INTR)) return null;
        if (result < 0) return 255;
    }
    const bits: u32 = @bitCast(status);
    return if (W.IFEXITED(bits)) W.EXITSTATUS(bits) else 255;
}

const file_start = "job-";

/// Whether a program still holds the lock on a job's log.
fn isLocked(io: std.Io, folder: std.Io.Dir, stem: []const u8) bool {
    var buffer: [80]u8 = undefined;
    const name = std.fmt.bufPrint(&buffer, "{s}.log", .{stem}) catch return true;
    const log = folder.openFile(io, name, .{ .lock = .exclusive, .lock_nonblocking = true }) catch |err| return err != error.FileNotFound;
    log.close(io);
    return false;
}

/// Deletes the files of jobs that have ended, such as a download that a flat battery cut short.
fn sweep(io: std.Io, folder: std.Io.Dir) void {
    // Read first, then change: a folder shouldn't change while it is read.
    var names: [32]Text(64) = undefined;
    var count: usize = 0;
    var entries = folder.iterate();
    while (entries.next(io) catch null) |entry| {
        if (count == names.len) break;
        if (!std.mem.startsWith(u8, entry.name, file_start) or entry.name.len > 64) continue;
        names[count] = .init(entry.name);
        count += 1;
    }
    // The packages first, since a log says whether its package is in use.
    for ([_][]const u8{ ".deb", ".log" }) |ending| for (names[0..count]) |*name| {
        const stem = std.mem.cutSuffix(u8, name.get(), ending) orelse continue;
        if (!isLocked(io, folder, stem)) folder.deleteFile(io, name.get()) catch {};
    };
}

/// The same for a work folder by its path, when the Store starts.
pub fn sweepAt(io: std.Io, path: []const u8) void {
    var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
    defer folder.close(io);
    sweep(io, folder);
}

pub const Kind = enum { install, update, remove };

pub const Phase = enum {
    idle,
    downloading,
    checking,
    /// sudo wants the user's password before it runs apt.
    locked,
    running,
    done,
    failed,
    cancelled,
};

pub const Job = struct {
    io: std.Io = undefined,
    tools: Tools = .{},
    phase: Phase = .idle,
    kind: Kind = .install,
    name: Text(debian.max_name) = .{},
    version: Text(debian.max_version) = .{},
    size: u64 = 0,
    sha256: [32]u8 = undefined,
    received: u64 = 0,
    folder: ?std.Io.Dir = null,
    /// The files are job-<number>.deb and job-<number>.log.
    number: i64 = 0,
    deb: ?std.Io.File = null,
    log: ?std.Io.File = null,
    transfer: sources.Transfer = .{},
    inspection: ?kit.Job = null,
    inspected: [256]u8 = undefined,
    pid: std.process.Child.Id = undefined,
    /// The user gave the password, so sudo refuses for another reason now.
    given: bool = false,
    /// apt has run, so the installed packages may have changed, also when it failed.
    has_run: bool = false,
    progress: Progress = .{ .is_fetching = true, .percent = 0 },
    /// How much of the log was read, and the start of a line that hasn't ended.
    read_to: u64 = 0,
    line: [512]u8 = undefined,
    line_length: usize = 0,
    message: Text(48) = .{},
    note: Text(160) = .{},

    pub fn isBusy(self: *const Job) bool {
        return switch (self.phase) {
            .downloading, .checking, .locked, .running => true,
            else => false,
        };
    }

    /// Esc stops everything before apt, and nothing after it: apt halfway leaves a broken system.
    pub fn canCancel(self: *const Job) bool {
        return self.phase == .downloading or self.phase == .checking or self.phase == .locked;
    }

    /// The share of the step at hand, from 0 to 100.
    pub fn percent(self: *const Job) u8 {
        return switch (self.phase) {
            .downloading => if (self.size == 0) 0 else @intCast(@min(100, self.received * 100 / self.size)),
            .running => self.progress.percent,
            else => 100,
        };
    }

    fn fileName(self: *const Job, ending: []const u8, buffer: *[64]u8) []const u8 {
        return std.fmt.bufPrint(buffer, file_start ++ "{d}.{s}", .{ self.number, ending }) catch unreachable;
    }

    /// Closes the files, and deletes them unless a program still uses them.
    fn clear(self: *Job, keep_files: bool) void {
        if (self.transfer.isRunning()) self.transfer.cancel();
        if (self.inspection) |*inspection| inspection.cancel();
        self.inspection = null;
        if (self.deb) |file| file.close(self.io);
        if (self.log) |file| file.close(self.io);
        self.deb = null;
        self.log = null;
        var folder = self.folder orelse return;
        self.folder = null;
        defer folder.close(self.io);
        if (keep_files) return;
        var buffer: [64]u8 = undefined;
        folder.deleteFile(self.io, self.fileName("deb", &buffer)) catch {};
        folder.deleteFile(self.io, self.fileName("log", &buffer)) catch {};
    }

    fn fail(self: *Job, problem: anyerror) void {
        self.clear(false);
        self.phase = .failed;
        const reason = describe(problem);
        // A job that knows more, such as how much space is missing, has said it already.
        if (self.message.length == 0) self.message.set(reason.message);
        if (self.note.length == 0) self.note.set(reason.note);
        std.log.info("can't {t} {s}: {t} {s}", .{ self.kind, self.name.get(), problem, self.note.get() });
    }

    fn openLog(self: *Job) !void {
        var buffer: [64]u8 = undefined;
        self.log = try self.folder.?.createFile(self.io, self.fileName("log", &buffer), .{ .read = true, .lock = .exclusive, .lock_nonblocking = true });
    }

    fn open(self: *Job, work_folder: ?[]const u8) !void {
        if (!self.tools.is_device) return error.NotTheDevice;
        const path = work_folder orelse return error.NoWorkFolder;
        self.folder = try std.Io.Dir.cwd().createDirPathOpen(self.io, path, .{ .open_options = .{ .iterate = true } });
        sweep(self.io, self.folder.?);
        self.number = std.Io.Clock.real.now(self.io).toMilliseconds();
        try self.openLog();
    }

    fn megabytes(bytes: u64) u64 {
        return (bytes +| ((1 << 20) - 1)) >> 20;
    }

    /// The download and the unpacked app must fit, so ask for about twice the package.
    fn checkSpace(self: *Job, free: ?u64) !void {
        const needed = 2 * self.size + spare_room;
        if ((free orelse return) >= needed) return;
        self.message.print("It needs {d} MB of free space.", .{megabytes(needed)});
        self.note.print("{d} MB is free. " ++ nothing_changed, .{free.? >> 20});
        return error.NoSpaceLeft;
    }

    fn startDownload(self: *Job, url: []const u8, work_folder: ?[]const u8) !void {
        if (self.size > max_size) return error.TooLarge;
        try self.open(work_folder);
        try self.checkSpace(freeSpace(self.folder.?));
        var buffer: [64]u8 = undefined;
        self.deb = try self.folder.?.createFile(self.io, self.fileName("deb", &buffer), .{});
        try self.transfer.start(self.io, url, .{ .file = self.deb.? }, self.size);
    }

    /// Starts to install or update to an app of the catalogue.
    pub fn begin(self: *Job, io: std.Io, tools: Tools, work_folder: ?[]const u8, entry: *const official.Entry, kind: Kind) void {
        if (self.isBusy()) return;
        self.* = .{ .io = io, .tools = tools, .phase = .downloading, .kind = kind, .name = .init(entry.package), .version = .init(entry.version), .size = entry.size, .sha256 = entry.sha256 };
        self.startDownload(entry.url, work_folder) catch |err| self.fail(err);
    }

    fn run(self: *Job, arguments: Arguments) !void {
        const log = self.log.?;
        const child = std.process.spawn(self.io, .{
            .argv = arguments.slice(),
            .stdin = .ignore,
            .stdout = .{ .file = log },
            .stderr = .{ .file = log },
            // A group of its own: the system pauses the Store's group when it leaves the front.
            .pgid = if (builtin.os.tag == .windows) null else 0,
        }) catch |err| return if (err == error.FileNotFound) error.NoApt else err;
        self.pid = child.id orelse return error.AptFailed;
        self.has_run = true;
        self.phase = .running;
    }

    /// sudo refused before apt ran, for want of a password. The files stay for the next try.
    fn lock(self: *Job) !void {
        self.log.?.close(self.io);
        self.log = null;
        try self.openLog();
        self.read_to = 0;
        self.line_length = 0;
        self.has_run = false;
        self.phase = .locked;
    }

    fn debPath(self: *Job, buffer: []u8) ![]const u8 {
        // apt takes a file only by a path that starts with a slash or a dot.
        var name: [64]u8 = undefined;
        return buffer[0..try self.folder.?.realPathFile(self.io, self.fileName("deb", &name), buffer)];
    }

    fn runApt(self: *Job) !void {
        if (self.kind == .remove) return self.run(removeArguments(&self.tools, self.name.get()));
        var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
        try self.run(installArguments(&self.tools, try self.debPath(&path)));
    }

    /// Starts to remove an installed package. Its settings files stay, as with apt remove.
    pub fn beginRemove(self: *Job, io: std.Io, tools: Tools, work_folder: ?[]const u8, name: []const u8) void {
        if (self.isBusy()) return;
        self.* = .{ .io = io, .tools = tools, .kind = .remove, .name = .init(name) };
        self.progress.is_fetching = false;
        self.open(work_folder) catch |err| return self.fail(err);
        self.runApt() catch |err| self.fail(err);
    }

    /// Runs apt again after the user gave the password.
    pub fn unlock(self: *Job) void {
        if (self.phase != .locked) return;
        self.given = true;
        self.runApt() catch |err| self.fail(err);
    }

    /// Ends a locked job, with why sudo didn't take a password.
    pub fn refuse(self: *Job, message: []const u8) void {
        if (self.phase != .locked) return;
        self.message.print("{s}.", .{message});
        self.fail(error.NoRoot);
    }

    fn download(self: *Job, elapsed_ms: u32) !void {
        const is_finished = self.transfer.finished();
        self.received = self.transfer.received.load(.acquire);
        if (!is_finished) return if (self.transfer.isSilent(elapsed_ms)) error.Timeout else {};
        try self.transfer.result;
        if (self.received != self.size) return error.WrongSize;
        if (!std.mem.eql(u8, &self.transfer.hasher.finalResult(), &self.sha256)) return error.ChecksumMismatch;
        self.deb.?.close(self.io);
        self.deb = null;
        self.phase = .checking;
        self.inspection = .init(self.io, &self.inspected);
        var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
        _ = self.inspection.?.start(&.{ self.tools.inspect, "-f", try self.debPath(&path), "Package" }, inspect_timeout_ms);
    }

    /// Whether the download is the package that the catalogue names, by its own Package field.
    fn check(self: *Job) !void {
        const inspection = &self.inspection.?;
        if (!inspection.finished()) return;
        switch (inspection.outcome) {
            .exited => if (inspection.code != 0) return error.BrokenPackage,
            .missing => return error.NoApt,
            .timed_out, .failed => return error.BrokenPackage,
        }
        if (!std.mem.eql(u8, std.mem.trim(u8, inspection.output(), " \r\n"), self.name.get())) return error.WrongPackage;
        self.inspection = null;
        try self.runApt();
    }

    /// Reads what apt has written since the last look, for its progress.
    fn follow(self: *Job) void {
        while (true) {
            const count = self.log.?.readPositional(self.io, &.{self.line[self.line_length..]}, self.read_to) catch return;
            if (count == 0) return;
            self.read_to += count;
            self.line_length += count;
            var start: usize = 0;
            while (std.mem.indexOfScalarPos(u8, self.line[0..self.line_length], start, '\n')) |end| : (start = end + 1) {
                if (progressIn(self.line[start..end])) |progress| self.progress = progress;
            }
            std.mem.copyForwards(u8, &self.line, self.line[start..self.line_length]);
            self.line_length -= start;
            // A line longer than the buffer is no progress line.
            if (self.line_length == self.line.len) self.line_length = 0;
        }
    }

    fn finishRun(self: *Job) !void {
        const code = exitCode(self.pid) orelse return;
        self.follow();
        if (code == 0) {
            self.clear(false);
            self.phase = .done;
            return;
        }
        var tail: [8 * 1024]u8 = undefined;
        const length = self.log.?.readPositionalAll(self.io, &tail, self.read_to -| tail.len) catch 0;
        const problem = reasonIn(tail[0..length]);
        if (problem == error.NoRoot and isOnlySudo(tail[0..length])) {
            if (self.tools.asks and !self.given) return self.lock();
            // What sudo said, such as that it wants the password every time.
            self.note.set(firstLine(tail[0..length]));
        }
        if (problem == error.AptFailed) self.note.set(lastError(tail[0..length]));
        return problem;
    }

    /// One step. The app calls it on each tick while the job is busy.
    pub fn step(self: *Job, elapsed_ms: u32) void {
        switch (self.phase) {
            .downloading => self.download(elapsed_ms) catch |err| self.fail(err),
            .checking => self.check() catch |err| self.fail(err),
            .running => {
                self.follow();
                self.finishRun() catch |err| self.fail(err);
            },
            else => {},
        }
    }

    /// Stops a download and leaves everything as it was. It does nothing once apt runs.
    pub fn cancel(self: *Job) void {
        if (!self.canCancel()) return;
        self.clear(false);
        self.phase = .cancelled;
    }

    /// The Store quits: a download stops, and a running apt goes on by itself.
    pub fn leave(self: *Job) void {
        self.cancel();
        if (self.phase == .running) self.clear(true);
        self.phase = .idle;
    }
};

const testing = std.testing;

/// A work folder and stand-ins for apt-get and dpkg-deb, for the tests.
pub const Fake = struct {
    directory: std.testing.TmpDir,
    root: [1024]u8 = undefined,
    root_length: usize = 0,
    work: [1100]u8 = undefined,
    work_length: usize = 0,
    apt: [1100]u8 = undefined,
    inspect: [1100]u8 = undefined,
    inspect_length: usize = 0,
    sudo: [1100]u8 = undefined,
    sudo_length: usize = 0,
    apt_arguments: [1][]const u8 = undefined,

    /// `apt_script` runs in the folder of the test. The script for dpkg-deb gives the name.
    pub fn init(self: *Fake, apt_script: []const u8, package_name: []const u8) !void {
        const io = testing.io;
        self.* = .{ .directory = testing.tmpDir(.{ .iterate = true }) };
        self.root_length = try self.directory.dir.realPath(io, &self.root);
        const folder = self.root[0..self.root_length];
        var script: [4096]u8 = undefined;
        const flags: std.Io.Dir.CreateFileOptions = .{ .permissions = .executable_file };
        try self.directory.dir.writeFile(io, .{ .sub_path = "apt", .flags = flags, .data = try std.fmt.bufPrint(&script, "#!/bin/sh\ncd '{s}'\n{s}\n", .{ folder, apt_script }) });
        try self.directory.dir.writeFile(io, .{ .sub_path = "inspect", .flags = flags, .data = try std.fmt.bufPrint(&script, "#!/bin/sh\ntest \"$1 $3\" = '-f Package' && test -s \"$2\" && echo '{s}'\n", .{package_name}) });
        // It takes "sample" as the password, and leaves a file for the script of apt.
        try self.directory.dir.writeFile(io, .{ .sub_path = "sudo", .flags = flags, .data = try std.fmt.bufPrint(&script, "#!/bin/sh\nread line; [ \"$line\" = sample ] && touch '{s}/ticket' && exit 0\necho 'Sorry, try again.' >&2; exit 1\n", .{folder}) });
        self.sudo_length = (try std.fmt.bufPrint(&self.sudo, "{s}/sudo", .{folder})).len;
        self.apt_arguments[0] = try std.fmt.bufPrint(&self.apt, "{s}/apt", .{folder});
        self.inspect_length = (try std.fmt.bufPrint(&self.inspect, "{s}/inspect", .{folder})).len;
        self.work_length = (try std.fmt.bufPrint(&self.work, "{s}/work", .{folder})).len;
    }

    pub fn deinit(self: *Fake) void {
        self.directory.cleanup();
    }

    pub fn tools(self: *const Fake) Tools {
        return .{ .sudo = self.sudo[0..self.sudo_length], .apt = &self.apt_arguments, .inspect = self.inspect[0..self.inspect_length], .is_device = true };
    }

    pub fn workPath(self: *const Fake) []const u8 {
        return self.work[0..self.work_length];
    }

    /// What the script left in a file, without the last line's end, or "" when there is none.
    pub fn read(self: *Fake, name: []const u8, buffer: []u8) []const u8 {
        return std.mem.trimEnd(u8, self.directory.dir.readFile(testing.io, name, buffer) catch "", "\n");
    }

    pub fn workFiles(self: *Fake) !usize {
        var folder = self.directory.dir.openDir(testing.io, "work", .{ .iterate = true }) catch return 0;
        defer folder.close(testing.io);
        var entries = folder.iterate();
        var count: usize = 0;
        while (try entries.next(testing.io)) |_| count += 1;
        return count;
    }
};

pub const test_deb = "not really a package";
pub const test_answer = std.fmt.comptimePrint("HTTP/1.1 200 OK\r\nContent-Length: {d}\r\n\r\n", .{test_deb.len}) ++ test_deb;

/// The catalogue's entry for the package of the tests.
pub fn testEntry(url: []const u8) official.Entry {
    var entry: official.Entry = .{ .package = "pocket-dice", .title = "Pocket Dice", .version = "1.2-1", .url = url, .sha256 = undefined, .size = test_deb.len };
    package.Sha256.hash(test_deb, &entry.sha256, .{});
    return entry;
}

fn finish(job: *Job) !void {
    for (0..4000) |_| {
        if (!job.isBusy()) return;
        job.step(5);
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.TestTimedOut;
}

var fake: Fake = undefined;
// Too large for the stack, with its buffers.
var test_job: Job = .{};

test "the commands are lists of arguments, with root in one place" {
    const tools: Tools = .{};
    const install = installArguments(&tools, "/work/job-1.deb");
    const expected = [_][]const u8{ "sudo", "-n", "LC_ALL=C", "DEBIAN_FRONTEND=noninteractive", "apt-get", "install", "-y", "-o", "Dpkg::Options::=--force-confold", "-o", "APT::Status-Fd=1", "/work/job-1.deb" };
    try testing.expectEqual(expected.len, install.count);
    for (expected, install.slice()) |left, right| try testing.expectEqualStrings(left, right);
    const remove = removeArguments(&tools, "pocket-dice");
    try testing.expectEqualStrings("remove", remove.slice()[5]);
    try testing.expectEqualStrings("pocket-dice", remove.slice()[remove.count - 1]);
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
        .{ "The following packages have unmet dependencies:\n dice : Depends: libdice1 but it is not installable\nE: Unable to correct problems, you have held broken packages.\n", error.BrokenDependencies },
        .{ "dpkg: error processing archive x.deb (--unpack):\n package architecture (arm64) does not match system (armhf)\n", error.WrongArchitecture },
        .{ "E: Something new\n", error.AptFailed },
        .{ "", error.AptFailed },
    };
    for (cases) |case| {
        try testing.expectEqual(case[1], reasonIn(case[0]));
    }
    for ([_]anyerror{ error.NotTheDevice, error.NoApt, error.NoRoot, error.AptBusy, error.NoSpaceLeft, error.AccessDenied, error.AptInterrupted, error.WrongArchitecture, error.CantFetch, error.BrokenDependencies, error.TooLarge, error.WrongPackage, error.HttpStatus }) |problem| {
        const reason = describe(problem);
        // A line across the screen.
        try testing.expect(reason.message.len <= 38 and reason.note.len <= 38);
    }
    try testing.expectEqualStrings("Something new", lastError("E: First\nE: Something new\nW: a warning\n"));
}

test "an install downloads, checks and runs apt on the file, and cleans up" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    try fake.init("echo \"$@\" > arguments; cp \"$7\" copy; echo 'pmstatus:pocket-dice:60.0:Unpacking'; sleep 0.2", "pocket-dice");
    defer fake.deinit();
    const url = try sources.test_server.start(testing.io, test_answer);
    defer sources.test_server.stop();
    const entry = testEntry(url);
    test_job.begin(testing.io, fake.tools(), fake.workPath(), &entry, .install);
    try testing.expect(test_job.canCancel());
    var saw_progress = false;
    while (test_job.isBusy()) {
        test_job.step(5);
        saw_progress = saw_progress or (test_job.phase == .running and test_job.percent() == 60);
        // Too late to stop.
        if (test_job.phase == .running) test_job.cancel();
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try testing.expectEqualStrings("", test_job.message.get());
    try testing.expectEqual(Phase.done, test_job.phase);
    try testing.expect(saw_progress);
    var buffer: [2048]u8 = undefined;
    const arguments = fake.read("arguments", &buffer);
    try testing.expect(std.mem.startsWith(u8, arguments, "install -y -o Dpkg::Options::=--force-confold -o APT::Status-Fd=1 /"));
    try testing.expect(std.mem.endsWith(u8, arguments, ".deb"));
    try testing.expectEqualStrings(test_deb, fake.read("copy", &buffer));
    try testing.expectEqual(0, try fake.workFiles());
}

test "removing runs apt with the package's name, and a failure says why" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    try fake.init("echo \"$@\" > arguments; echo 'E: Something new' >&2; exit 100", "pocket-dice");
    defer fake.deinit();
    test_job.beginRemove(testing.io, fake.tools(), fake.workPath(), "pocket-dice");
    try finish(&test_job);
    try testing.expectEqual(Phase.failed, test_job.phase);
    try testing.expectEqualStrings("apt failed.", test_job.message.get());
    try testing.expectEqualStrings("Something new", test_job.note.get());
    var buffer: [2048]u8 = undefined;
    try testing.expectEqualStrings("remove -y -o APT::Status-Fd=1 pocket-dice", fake.read("arguments", &buffer));
    try testing.expectEqual(0, try fake.workFiles());
}

test "a download that isn't what the catalogue lists never reaches apt" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const Wrong = enum { checksum, size, package, too_large, cancelled, device };
    const cases = [_]struct { Wrong, Phase, []const u8 }{
        .{ .checksum, .failed, "The checksum doesn't match." },
        .{ .size, .failed, "The download has the wrong size." },
        .{ .package, .failed, "The download is another package." },
        .{ .too_large, .failed, "The package is over 256 MB." },
        .{ .cancelled, .cancelled, "" },
        .{ .device, .failed, "Installing needs the device." },
    };
    for (cases) |case| {
        try fake.init("touch ran", if (case[0] == .package) "other-app" else "pocket-dice");
        defer fake.deinit();
        const url = try sources.test_server.start(testing.io, test_answer);
        defer sources.test_server.stop();
        var entry = testEntry(url);
        var tools = fake.tools();
        switch (case[0]) {
            .checksum => entry.sha256[0] +%= 1,
            .size => entry.size += 1,
            .too_large => entry.size = max_size + 1,
            .device => tools.is_device = false,
            .package, .cancelled => {},
        }
        test_job.begin(testing.io, tools, fake.workPath(), &entry, .install);
        if (case[0] == .cancelled) test_job.cancel();
        try finish(&test_job);
        try testing.expectEqual(case[1], test_job.phase);
        try testing.expectEqualStrings(case[2], test_job.message.get());
        try testing.expectError(error.FileNotFound, fake.directory.dir.statFile(testing.io, "ran", .{}));
        try testing.expectEqual(0, try fake.workFiles());
    }
}

test "a disk without room for the package says how much it needs" {
    test_job = .{ .size = 100 << 20 };
    try testing.expectError(error.NoSpaceLeft, test_job.checkSpace(50 << 20));
    try testing.expectEqualStrings("It needs 216 MB of free space.", test_job.message.get());
    try testing.expectEqualStrings("50 MB is free. Nothing changed.", test_job.note.get());
    try test_job.checkSpace(216 << 20);
    // Where the system doesn't say, the write itself fails on a full disk.
    try test_job.checkSpace(null);
}

test "Linux says how much of the disk is free" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    const free = freeSpace(directory.dir) orelse return error.NoAnswer;
    // Blocks counted as bytes would be too few, and a wrong field far too many.
    try testing.expect(free > 1 << 20 and free < 1 << 50);
}

test "apt goes on when the Store quits, and its files stay until it ends" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = testing.io;
    try fake.init("kill -s 0 -- -$$ && touch leads; touch started; sleep 0.5; echo more output; touch ended", "pocket-dice");
    defer fake.deinit();
    test_job.beginRemove(io, fake.tools(), fake.workPath(), "pocket-dice");
    for (0..1000) |_| {
        if (fake.directory.dir.statFile(io, "started", .{})) |_| break else |_| try io.sleep(.fromMilliseconds(5), .awake);
    }
    test_job.leave();
    sweepAt(io, fake.workPath());
    try testing.expectEqual(1, try fake.workFiles());
    for (0..1000) |_| {
        if (fake.directory.dir.statFile(io, "ended", .{})) |_| break else |_| try io.sleep(.fromMilliseconds(5), .awake);
    } else return error.TestTimedOut;
    // It led a process group of its own, which a paused Store doesn't pause.
    _ = try fake.directory.dir.statFile(io, "leads", .{});
    // The lock goes with the program, a moment after its last command.
    for (0..1000) |_| {
        sweepAt(io, fake.workPath());
        if (try fake.workFiles() == 0) return;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.TestTimedOut;
}
