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
//! Removing a package takes those that need it along. So the Store asks apt first what would go, for
//! its question, and again right before apt runs. When the answer differs, nothing goes and the Store
//! asks the user again. An install starts only while the installed version is the one that the page
//! showed, and never removes a package.
//!
//! When sudo wants the user's password, the job is `locked` until the Store has asked for it with
//! kit.Password. apt itself never gets it: its standard input is empty.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const official = @import("official.zig");
const package = @import("package.zig");
const reasons = @import("reasons.zig");
const sources = @import("source.zig");

const debian = kit.debian;
const Text = kit.Text;

/// The largest package the Store downloads.
const max_size = 256 << 20;
/// Room to leave on the disk beside the download and the unpacked app.
const spare_room = 16 << 20;
const inspect_timeout_ms = 30_000;
/// apt reads all its lists for the answer.
const look_timeout_ms = 60_000;
/// How many names of what goes the question can use.
const max_named = 4;
const max_status = 64 << 20;
const nothing_changed = kit.apt.nothing_changed;

/// The programs that a job runs. Tests give their own.
pub const Tools = struct {
    /// Checks the user's password.
    sudo: []const u8 = "sudo",
    /// apt-get as root. Nothing else of the Store's runs as root.
    apt: []const []const u8 = &kit.apt.program,
    /// Whether the Store asks for the password when sudo wants one. The emulator doesn't.
    asks: bool = true,
    /// apt-get, which only says what it would do. That needs no root.
    simulate: []const []const u8 = &.{ "env", "LC_ALL=C", "apt-get", "-s" },
    /// dpkg's list of packages. The files of each package are listed in the folder info beside it.
    dpkg_status: []const u8 = "/var/lib/dpkg/status",
    /// Reads the fields of a package.
    inspect: []const u8 = "dpkg-deb",
    /// The packages are for the device. Another computer, and an emulator on any computer, only
    /// shows the catalogue.
    is_device: bool = builtin.os.tag == .linux and builtin.cpu.arch == .aarch64,
};

/// What a failure says on the screen.
fn describe(problem: anyerror) kit.apt.Reason {
    if (problem == error.NotTheDevice) return .{ .message = "Installing needs the device.", .note = "Here the Store only shows the apps." };
    if (kit.apt.describe(problem)) |reason| return reason;
    return switch (problem) {
        error.TooLarge => .{ .message = "The package is over 256 MB." },
        error.WrongPackage => .{ .message = "The download is another package." },
        error.NoWorkFolder => .{ .message = "There is no home folder." },
        error.HttpStatus => .{ .message = "The package isn't on the server." },
        error.NotRemovable => .{ .message = "apt wouldn't remove it." },
        error.TooManyGo => .{ .message = "Too many packages would go with it." },
        error.ChangedPackage => .{ .message = "It has changed, so it stays.", .note = "Look at it, then choose again." },
        error.UnreadableStatus => .{ .message = "Can't read the installed apps." },
        else => .{ .message = reasons.describe(problem) },
    };
}

const file_start = "job-";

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
        if (!kit.apt.isLocked(io, folder, stem)) folder.deleteFile(io, name.get()) catch {};
    };
}

/// The same for a work folder by its path, when the Store starts.
pub fn sweepAt(io: std.Io, path: []const u8) void {
    var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
    defer folder.close(io);
    sweep(io, folder);
}

/// The first few names of what goes, and how many there are.
pub const Names = struct {
    list: [max_named]Text(debian.max_name) = @splat(.{}),
    count: usize = 0,

    fn add(self: *Names, name: []const u8) void {
        if (self.count < max_named) self.list[self.count].set(kit.utf8.cut(name, debian.max_name));
        self.count += 1;
    }
};

/// What goes when apt removes a package.
pub const Plan = struct {
    /// The other packages.
    packages: Names = .{},
    /// The apps of the package itself, by their desktop entries.
    apps: Names = .{},
    /// Tells two plans apart, also by the versions and by names that didn't fit.
    hash: u64 = 0,

    fn isSame(self: *const Plan, other: *const Plan) bool {
        return self.hash == other.hash and self.packages.count == other.packages.count and self.apps.count == other.apps.count;
    }

    /// Notes a line of what goes. Their order says nothing.
    fn note(self: *Plan, line: []const u8) void {
        self.hash +%= std.hash.Wyhash.hash(0, line);
    }

    /// Reads apt's lines, such as "Remv dice [1.0]". Fails when it wouldn't remove this package.
    fn readPackages(self: *Plan, answer: []const u8, name: []const u8) !void {
        var is_removed = false;
        var lines = std.mem.tokenizeScalar(u8, answer, '\n');
        while (lines.next()) |line| {
            const rest = std.mem.cutPrefix(u8, line, "Remv ") orelse std.mem.cutPrefix(u8, line, "Purg ") orelse continue;
            const each = rest[0 .. std.mem.indexOfScalar(u8, rest, ' ') orelse rest.len];
            self.note(line);
            if (std.mem.eql(u8, each, name)) is_removed = true else self.packages.add(each);
        }
        if (!is_removed) return error.NotRemovable;
    }

    /// Finds the desktop entries among the files of the package, as dpkg lists them.
    fn readApps(self: *Plan, io: std.Io, dpkg_status: []const u8, name: []const u8) !void {
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        const cwd = std.Io.Dir.cwd();
        const path = try std.fmt.allocPrint(arena.allocator(), "{s}/info/{s}.list", .{ std.fs.path.dirname(dpkg_status) orelse ".", name });
        const files = cwd.readFileAlloc(io, path, arena.allocator(), .limited(max_status)) catch |err| return if (err == error.FileNotFound) {} else err;
        var lines = std.mem.tokenizeScalar(u8, files, '\n');
        while (lines.next()) |file| {
            if (!std.mem.endsWith(u8, file, ".desktop") or !std.mem.endsWith(u8, std.fs.path.dirnamePosix(file) orelse "", "/applications")) continue;
            const stem = std.fs.path.stem(file);
            var buffer: [4096]u8 = undefined;
            // The lines of a desktop entry are like those of an app.conf, and Name in another language has another key.
            const shown = package.confValue(kit.paths.readFile(io, cwd, file, &buffer) catch "", "Name") orelse stem;
            self.note(file);
            self.apps.add(shown);
        }
    }
};

/// The version that dpkg has installed, or null for none.
fn installedVersion(io: std.Io, dpkg_status: []const u8, name: []const u8) !?Text(debian.max_version) {
    const gpa = std.heap.page_allocator;
    const status = std.Io.Dir.cwd().readFileAlloc(io, dpkg_status, gpa, .limited(max_status)) catch |err| {
        // A computer without dpkg.
        if (err == error.FileNotFound) return null;
        std.log.info("can't read {s}: {t}", .{ dpkg_status, err });
        return error.UnreadableStatus;
    };
    defer gpa.free(status);
    var packages: debian.InstalledPackages = .init(status);
    while (packages.next()) |installed| if (std.mem.eql(u8, installed.name, name)) return .init(installed.version);
    return null;
}

pub const Kind = enum { install, update, remove };

pub const Phase = enum {
    idle,
    /// apt says what would go with a package.
    looking,
    /// The answer is in `plan`, and the user should be asked.
    planned,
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
    /// The answer of dpkg-deb, or of apt about what would go.
    inspected: [32 * 1024]u8 = undefined,
    /// The installed version that the page showed, or null for none.
    shown_version: ?Text(debian.max_version) = null,
    /// What goes with a package that is removed. The question showed it.
    plan: Plan = .{},
    /// What is installed isn't what the page showed, so the lists should be read again.
    saw_change: bool = false,
    apt: kit.apt.Run = .{},
    /// The user gave the password, so sudo refuses for another reason now.
    given: bool = false,
    /// apt has run, so the installed packages may have changed, also when it failed.
    has_run: bool = false,
    progress: kit.apt.Progress = .{ .is_fetching = true, .percent = 0 },
    message: Text(48) = .{},
    note: Text(160) = .{},

    pub fn isBusy(self: *const Job) bool {
        return switch (self.phase) {
            .looking, .downloading, .checking, .locked, .running => true,
            else => false,
        };
    }

    /// Esc stops everything before apt, and nothing after it: apt halfway leaves a broken system.
    pub fn canCancel(self: *const Job) bool {
        return switch (self.phase) {
            .looking, .downloading, .checking, .locked => true,
            else => false,
        };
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
        try self.checkSpace(kit.apt.freeSpace(self.folder.?));
        var buffer: [64]u8 = undefined;
        self.deb = try self.folder.?.createFile(self.io, self.fileName("deb", &buffer), .{});
        try self.transfer.start(self.io, url, .{ .file = self.deb.? }, self.size);
    }

    /// Starts to install or update to an app of the catalogue. `shown` is the installed version on the page, or null for none.
    pub fn begin(self: *Job, io: std.Io, tools: Tools, work_folder: ?[]const u8, entry: *const official.Entry, kind: Kind, shown: ?[]const u8) void {
        if (self.isBusy()) return;
        self.* = .{ .io = io, .tools = tools, .phase = .downloading, .kind = kind, .name = .init(entry.package), .version = .init(entry.version), .size = entry.size, .sha256 = entry.sha256 };
        if (shown) |version| self.shown_version = .init(version);
        self.startDownload(entry.url, work_folder) catch |err| self.fail(err);
    }

    fn run(self: *Job, arguments: kit.apt.Arguments) !void {
        self.apt = try .start(self.io, self.log.?, arguments, self.progress);
        self.has_run = true;
        self.phase = .running;
    }

    /// sudo refused before apt ran, for want of a password. The files stay for the next try.
    fn lock(self: *Job) !void {
        self.log.?.close(self.io);
        self.log = null;
        try self.openLog();
        self.has_run = false;
        self.phase = .locked;
    }

    fn debPath(self: *Job, buffer: []u8) ![]const u8 {
        // apt takes a file only by a path that starts with a slash or a dot.
        var name: [64]u8 = undefined;
        return buffer[0..try self.folder.?.realPathFile(self.io, self.fileName("deb", &name), buffer)];
    }

    /// The download took a while, and the password too.
    fn checkInstalled(self: *Job) !void {
        const now = try installedVersion(self.io, self.tools.dpkg_status, self.name.get());
        const is_same = if (now) |version| self.shown_version != null and std.mem.eql(u8, version.get(), self.shown_version.?.get()) else self.shown_version == null;
        if (is_same) return;
        self.saw_change = true;
        return error.ChangedPackage;
    }

    fn runInstall(self: *Job) !void {
        try self.checkInstalled();
        var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
        try self.run(kit.apt.installArguments(self.tools.apt, try self.debPath(&path)));
    }

    /// Asks apt what removing the package would do now.
    fn startLook(self: *Job, phase: Phase) void {
        self.phase = phase;
        var arguments: [12][]const u8 = undefined;
        var list: std.ArrayList([]const u8) = .initBuffer(&arguments);
        list.appendSliceAssumeCapacity(self.tools.simulate);
        list.appendSliceAssumeCapacity(&.{ "remove", self.name.get() });
        self.inspection = .init(self.io, &self.inspected);
        _ = self.inspection.?.start(list.items, look_timeout_ms);
    }

    /// Takes apt's answer. The user is asked when there was no question yet, or one about something else.
    fn finishLook(self: *Job) !void {
        const inspection = &self.inspection.?;
        if (!inspection.finished()) return;
        switch (inspection.outcome) {
            .exited => {},
            .missing => return error.NoApt,
            .timed_out => return error.AptFailed,
            .failed => return error.TooManyGo,
        }
        if (inspection.code != 0) {
            const said = inspection.errors[0..inspection.errors_length];
            const problem = kit.apt.reasonIn(said);
            if (problem == error.AptFailed) self.note.set(kit.apt.lastError(said));
            return problem;
        }
        var plan: Plan = .{};
        plan.readPackages(inspection.output(), self.name.get()) catch |err| {
            self.saw_change = true;
            return err;
        };
        plan.readApps(self.io, self.tools.dpkg_status, self.name.get()) catch return error.UnreadableStatus;
        self.inspection = null;
        if (self.phase == .checking and plan.isSame(&self.plan)) return self.run(kit.apt.removeArguments(self.tools.apt, self.name.get()));
        self.saw_change = self.phase == .checking;
        self.plan = plan;
        self.clear(false);
        self.phase = .planned;
    }

    /// Finds out what would go with an installed package, for the question. It changes nothing.
    pub fn beginLook(self: *Job, io: std.Io, tools: Tools, name: []const u8) void {
        if (self.isBusy()) return;
        self.* = .{ .io = io, .tools = tools, .kind = .remove, .name = .init(name) };
        if (!tools.is_device) return self.fail(error.NotTheDevice);
        self.startLook(.looking);
    }

    /// Starts to remove an installed package, and with it what the plan of the question says and nothing else. Its
    /// settings files stay, as with apt remove.
    pub fn beginRemove(self: *Job, io: std.Io, tools: Tools, work_folder: ?[]const u8, name: []const u8, plan: Plan) void {
        if (self.isBusy()) return;
        self.* = .{ .io = io, .tools = tools, .kind = .remove, .name = .init(name), .plan = plan };
        self.progress.is_fetching = false;
        self.open(work_folder) catch |err| return self.fail(err);
        self.startLook(.checking);
    }

    /// Runs apt again after the user gave the password.
    pub fn unlock(self: *Job) void {
        if (self.phase != .locked) return;
        self.given = true;
        if (self.kind == .remove) self.startLook(.checking) else self.runInstall() catch |err| self.fail(err);
    }

    /// Ends a locked job, with why sudo didn't take a password.
    pub fn refuse(self: *Job, message: []const u8) void {
        if (self.phase != .locked) return;
        self.message.set(message);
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
        try self.runInstall();
    }

    fn finishRun(self: *Job) !void {
        const code = self.apt.ended() orelse return;
        self.progress = self.apt.progress;
        if (code == 0) {
            self.clear(false);
            self.phase = .done;
            return;
        }
        var tail: [8 * 1024]u8 = undefined;
        const said = self.apt.said(&tail);
        const problem = kit.apt.reasonIn(said);
        if (problem == error.NoRoot and kit.apt.isOnlySudo(said)) {
            if (self.tools.asks and !self.given) return self.lock();
            // What sudo said, such as that it wants the password every time.
            self.note.set(kit.apt.firstLine(said));
        }
        if (problem == error.AptFailed) self.note.set(kit.apt.lastError(said));
        return problem;
    }

    /// One step. The app calls it on each tick while the job is busy.
    pub fn step(self: *Job, elapsed_ms: u32) void {
        switch (self.phase) {
            .downloading => self.download(elapsed_ms) catch |err| self.fail(err),
            .looking => self.finishLook() catch |err| self.fail(err),
            .checking => (if (self.kind == .remove) self.finishLook() else self.check()) catch |err| self.fail(err),
            .running => {
                self.apt.follow();
                self.progress = self.apt.progress;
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
    simulate: [1100]u8 = undefined,
    simulate_arguments: [1][]const u8 = undefined,
    status: [1100]u8 = undefined,
    status_length: usize = 0,

    /// `apt_script` runs in the folder of the test. The script for dpkg-deb gives the name. What removing would do is in the
    /// file plan, which has only that package here.
    pub fn init(self: *Fake, apt_script: []const u8, package_name: []const u8) !void {
        const io = testing.io;
        self.* = .{ .directory = testing.tmpDir(.{ .iterate = true }) };
        self.root_length = try self.directory.dir.realPath(io, &self.root);
        const folder = self.root[0..self.root_length];
        var script: [4096]u8 = undefined;
        const flags: std.Io.Dir.CreateFileOptions = .{ .permissions = .executable_file };
        try self.directory.dir.writeFile(io, .{ .sub_path = "apt", .flags = flags, .data = try std.fmt.bufPrint(&script, "#!/bin/sh\ncd '{s}'\n{s}\n", .{ folder, apt_script }) });
        try self.directory.dir.writeFile(io, .{ .sub_path = "inspect", .flags = flags, .data = try std.fmt.bufPrint(&script, "#!/bin/sh\ntest \"$1 $3\" = '-f Package' && test -s \"$2\" && echo '{s}'\n", .{package_name}) });
        try self.directory.dir.writeFile(io, .{ .sub_path = "simulate", .flags = flags, .data = try std.fmt.bufPrint(&script, "#!/bin/sh\n[ \"$1\" = remove ] || exit 2\necho 'NOTE: This is only a simulation!'\ncat '{s}/plan'\n", .{folder}) });
        try self.directory.dir.writeFile(io, .{ .sub_path = "plan", .data = try std.fmt.bufPrint(&script, "Remv {s} [1.1-9]\n", .{package_name}) });
        self.simulate_arguments[0] = try std.fmt.bufPrint(&self.simulate, "{s}/simulate", .{folder});
        self.status_length = (try std.fmt.bufPrint(&self.status, "{s}/status", .{folder})).len;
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
        return .{ .sudo = self.sudo[0..self.sudo_length], .apt = &self.apt_arguments, .simulate = &self.simulate_arguments, .dpkg_status = self.status[0..self.status_length], .inspect = self.inspect[0..self.inspect_length], .is_device = true };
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

/// Looks at what goes with Pocket Dice, and removes it.
fn beginTestRemoval() !void {
    test_job.beginLook(testing.io, fake.tools(), "pocket-dice");
    try finish(&test_job);
    try testing.expectEqual(Phase.planned, test_job.phase);
    const plan = test_job.plan;
    test_job.beginRemove(testing.io, fake.tools(), fake.workPath(), "pocket-dice", plan);
}

test "every failure is short enough for a line of the screen" {
    for ([_]anyerror{ error.NotTheDevice, error.NoApt, error.NoRoot, error.TooLarge, error.WrongPackage, error.HttpStatus, error.NotRemovable, error.TooManyGo, error.ChangedPackage, error.UnreadableStatus, error.ConcurrencyUnavailable }) |problem| {
        const reason = describe(problem);
        try testing.expect(reason.message.len <= 38 and reason.note.len <= 38);
    }
}

test "a desktop entry that is a pipe has the name of its file in the question" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = testing.io;
    var directory = testing.tmpDir(.{});
    defer directory.cleanup();
    var root_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const root = root_buffer[0..try directory.dir.realPath(io, &root_buffer)];
    try directory.dir.createDirPath(io, "applications");
    try directory.dir.createDirPath(io, "info");
    try directory.dir.writeFile(io, .{ .sub_path = "applications/dice.desktop", .data = "[Desktop Entry]\nName=Pocket Dice\n" });
    var pipe: [std.fs.max_path_bytes]u8 = undefined;
    var pipes: kit.paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&pipe, "{s}/applications/pipe.desktop", .{root})});
    try directory.dir.symLink(io, "pipe.desktop", "applications/link.desktop", .{});
    var list: [4 * std.fs.max_path_bytes]u8 = undefined;
    try directory.dir.writeFile(io, .{ .sub_path = "info/pocket-dice.list", .data = try std.fmt.bufPrint(&list, "{0s}/applications/pipe.desktop\n{0s}/applications/link.desktop\n{0s}/applications/dice.desktop\n", .{root}) });
    var status: [std.fs.max_path_bytes]u8 = undefined;
    var plan: Plan = .{};
    try plan.readApps(io, try std.fmt.bufPrint(&status, "{s}/status", .{root}), "pocket-dice");
    try pipes.expectNoWait();
    try testing.expectEqual(3, plan.apps.count);
    for ([_][]const u8{ "pipe", "link", "Pocket Dice" }, plan.apps.list[0..3]) |name, *shown| try testing.expectEqualStrings(name, shown.get());
}

test "an install downloads, checks and runs apt on the file, and cleans up" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    try fake.init("echo \"$@\" > arguments; cp \"$8\" copy; echo 'pmstatus:pocket-dice:60.0:Unpacking'; sleep 0.2", "pocket-dice");
    defer fake.deinit();
    const url = try sources.test_server.start(testing.io, test_answer);
    defer sources.test_server.stop();
    const entry = testEntry(url);
    test_job.begin(testing.io, fake.tools(), fake.workPath(), &entry, .install, null);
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
    try testing.expect(std.mem.startsWith(u8, arguments, "install -y --no-remove -o Dpkg::Options::=--force-confold -o APT::Status-Fd=1 /"));
    try testing.expect(std.mem.endsWith(u8, arguments, ".deb"));
    try testing.expectEqualStrings(test_deb, fake.read("copy", &buffer));
    try testing.expectEqual(0, try fake.workFiles());
}

test "removing runs apt with the package's name, and a failure says why" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    try fake.init("echo \"$@\" > arguments; echo 'E: Something new' >&2; exit 100", "pocket-dice");
    defer fake.deinit();
    try beginTestRemoval();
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
        test_job.begin(testing.io, tools, fake.workPath(), &entry, .install, null);
        if (case[0] == .cancelled) test_job.cancel();
        try finish(&test_job);
        try testing.expectEqual(case[1], test_job.phase);
        try testing.expectEqualStrings(case[2], test_job.message.get());
        try testing.expectError(error.FileNotFound, fake.directory.dir.statFile(testing.io, "ran", .{}));
        try testing.expectEqual(0, try fake.workFiles());
    }
}

test "without room for a second task nothing is installed or left, and the next try works" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    try fake.init("touch ran", "pocket-dice");
    defer fake.deinit();
    var threaded: std.Io.Threaded = .init(testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    const entry = testEntry(try sources.test_server.start(testing.io, test_answer));
    defer sources.test_server.stop();
    test_job.begin(threaded.io(), fake.tools(), fake.workPath(), &entry, .install, null);
    try testing.expectEqual(Phase.failed, test_job.phase);
    try testing.expectEqualStrings("The system is busy. Close some apps.", test_job.message.get());
    try testing.expectEqual(0, try fake.workFiles());
    test_job.begin(testing.io, fake.tools(), fake.workPath(), &entry, .install, null);
    try finish(&test_job);
    try testing.expectEqual(Phase.done, test_job.phase);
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

test "apt goes on when the Store quits, and its files stay until it ends" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = testing.io;
    try fake.init("kill -s 0 -- -$$ && touch leads; touch started; sleep 0.5; echo more output; touch ended", "pocket-dice");
    defer fake.deinit();
    try beginTestRemoval();
    for (0..1000) |_| {
        test_job.step(5);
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
