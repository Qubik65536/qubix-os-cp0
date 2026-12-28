//! Removes an installed app, and brings one back. Home and All Apps start these jobs and show them.
//!
//! An official app is a Debian package. apt removes it, with root. One that no store has is first made
//! into a package again (see repack.zig), and that copy stays in a folder of the user until it is
//! brought back or deleted. An app that Qubix installed is a folder, and only that goes.
//!
//!     look: removal.Look = .{},     // while the menu of an official app is open
//!     job: removal.Job = .{},
//!     copies: removal.Copies = .{}, // what All Apps shows at its end
//!
//! The work that waits for other programs runs in a task beside the screen, and the owner calls step on
//! its ticks. Until apt starts, cancelling leaves everything as it was. Nothing stops apt halfway: it
//! goes on when Qubix quits, and the next start puts right what is left (see Copies.load).
//!
//! The folder of the copies:
//!
//!     removed/tide-table/     a copy: copy.deb, app.desktop, picture and info
//!     removed/tide-table/busy apt was removing or installing this package
//!     removed/.work/          the logs of jobs, and copies that aren't finished

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const desktop = @import("desktop.zig");
const repack = @import("repack.zig");
const installed = @import("installed.zig");
const valueIn = installed.valueIn;

const debian = kit.debian;
const Repack = repack.Repack;
const Sha256 = std.crypto.hash.sha2.Sha256;
const Text = kit.Text;
pub const Facts = repack.Facts;
pub const Tools = repack.Tools;

/// All Apps shows this many copies.
pub const max_copies = 96;
const max_path = 1024;
/// The largest desktop entry and picture that a copy keeps for its tile.
const max_entry = repack.max_entry;
const max_picture = 256 * 1024;
/// More than any system's list of packages takes.
const max_status = 64 << 20;
/// More than the Store's list takes: 2 MB with 441 apps.
const max_list = 32 << 20;

const work_name = ".work";
const job_start = "job-";
const old_start = "old-";
const busy_name = "busy";
const info_name = "info";
const deb_name = Repack.deb_name;
const entry_name = "app.desktop";
const picture_name = "picture";
/// Where the Store keeps its unfinished work, beside the apps folder. It clears names it doesn't know.
const store_work_name = ".qubix-store";
/// How often and how far apart to ask for that folder while Store works there.
const store_tries = 10;
const store_wait_ms = 100;
const no_copy = "Nothing was removed.";

/// The desktop entry of an official app, from its id "official:tide-table". Null for another app.
pub fn entryPath(environment: *const std.process.Environ.Map, id: []const u8, buffer: []u8) ?[]const u8 {
    const stem = std.mem.cutPrefix(u8, id, apps.official_prefix) orelse return null;
    const folder = desktop.folderPath(environment) orelse return null;
    return std.fmt.bufPrint(buffer, "{s}/{s}.desktop", .{ folder, stem }) catch null;
}

/// The folder of the copies: ~/.local/share/qubix/removed.
pub fn folderPath(environment: *const std.process.Environ.Map, buffer: []u8) ?[]const u8 {
    return kit.paths.data(environment, "removed", buffer);
}

/// What a failure says on the screen.
pub fn describe(problem: anyerror) kit.apt.Reason {
    return switch (problem) {
        error.NotTheDevice => .{ .message = "Removing it needs the device." },
        error.NoFolder => .{ .message = "There is no home folder." },
        error.NoDpkg => .{ .message = "This system has no dpkg or no tar." },
        error.DpkgFailed, error.Timeout => .{ .message = "dpkg didn't answer." },
        error.NoPackage => .{ .message = "No single package has this app." },
        error.Essential => .{ .message = "The system needs this package." },
        error.Launcher => .{ .message = "It is part of the stock launcher." },
        error.NotRemovable => .{ .message = "apt wouldn't remove it." },
        // The names come before the note.
        error.OthersGo => .{ .message = "Other packages would go with it.", .note = "" },
        error.NoRoot => .{ .message = "sudo refused it." },
        error.MissingFile => .{ .message = "A file of the app is missing.", .note = no_copy },
        error.ChangedFile => .{ .message = "A file of the app was changed.", .note = no_copy },
        error.UnusualFile => .{ .message = "The app has a file of a rare kind.", .note = no_copy },
        error.UnsafeFolder => .{ .message = "Others can change one of its folders.", .note = no_copy },
        error.TarFailed, error.PackFailed, error.BadCopy => .{ .message = "The copy didn't work.", .note = no_copy },
        error.NoCopy => .{ .message = "There is no copy of the app." },
        error.DamagedCopy => .{ .message = "The copy is damaged." },
        error.WrongPackage => .{ .message = "The copy is another package." },
        error.Busy => .{ .message = "apt is still working on it.", .note = "Try again when it has finished." },
        error.NotInstalled => .{ .message = "It isn't installed any more." },
        error.AlreadyInstalled => .{ .message = "It is installed already." },
        error.NotAnApp => .{ .message = "That isn't an installed app." },
        error.ChangedApp => .{ .message = "The folder of the app was changed.", .note = no_copy },
        error.ChangedPackage => .{ .message = "The package of the app was changed.", .note = no_copy },
        error.LinkedWork => .{ .message = "The work folder is a link.", .note = no_copy },
        error.StoreBusy => .{ .message = "Store is working on an app.", .note = "Try again when it has finished." },
        error.ConcurrencyUnavailable => .{ .message = "The system is busy. Close some apps." },
        else => kit.apt.describe(problem) orelse .{ .message = "It failed." },
    };
}

/// Text on one line, for a file of lines.
fn lineOf(comptime capacity: usize, value: []const u8) Text(capacity) {
    var line: Text(capacity) = .init(kit.utf8.cut(value, capacity));
    for (line.bytes[0..line.length]) |*character| if (std.ascii.isControl(character.*)) {
        character.* = ' ';
    };
    return line;
}

/// A path to keep, or none when it is too long. A part of it would be another path.
fn pathOf(path: []const u8) Text(max_path) {
    return .init(if (path.len > max_path) "" else path);
}

/// The packages that dpkg has installed, read once for several questions.
const Status = struct {
    text: []const u8,

    fn read(io: std.Io, gpa: std.mem.Allocator, path: []const u8) !Status {
        return .{ .text = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_status)) };
    }

    fn has(self: Status, name: []const u8) bool {
        var packages: debian.InstalledPackages = .init(self.text);
        while (packages.next()) |package| if (std.mem.eql(u8, package.name, name)) return true;
        return false;
    }
};

fn exists(io: std.Io, folder: std.Io.Dir, path: []const u8) bool {
    _ = folder.statFile(io, path, .{ .follow_symlinks = false }) catch return false;
    return true;
}

/// Whether apt is still at work for a job of this or an earlier run of Qubix.
fn hasRunningJob(io: std.Io, folder: std.Io.Dir) bool {
    var work = folder.openDir(io, work_name, .{ .iterate = true }) catch return false;
    defer work.close(io);
    var entries = work.iterate();
    while (entries.next(io) catch return true) |entry| {
        const stem = std.mem.cutSuffix(u8, entry.name, ".log") orelse continue;
        if (std.mem.startsWith(u8, stem, job_start) and kit.apt.isLocked(io, work, stem)) return true;
    }
    return false;
}

/// Clears what stopped jobs left in the work folder. A job whose apt still runs keeps its files.
fn sweep(io: std.Io, folder: std.Io.Dir) void {
    var work = folder.openDir(io, work_name, .{ .iterate = true }) catch return;
    defer work.close(io);
    // Read first, then change: a folder shouldn't change while it is read.
    var names: [32]Text(80) = undefined;
    var count: usize = 0;
    var entries = work.iterate();
    while (entries.next(io) catch null) |entry| {
        if (count == names.len) break;
        if (entry.name.len > 80) continue;
        names[count] = .init(entry.name);
        count += 1;
    }
    for (names[0..count]) |*text| {
        const name = text.get();
        const stem = std.mem.cutSuffix(u8, name, ".log") orelse name;
        if (std.mem.startsWith(u8, stem, job_start) and kit.apt.isLocked(io, work, stem)) continue;
        work.deleteTree(io, name) catch {};
    }
}

/// Deletes a copy, or a folder that isn't one. It leaves the list first, so half a copy never shows.
fn deleteFolder(io: std.Io, folder: std.Io.Dir, package: []const u8) !void {
    var buffer: [96]u8 = undefined;
    const old = std.fmt.bufPrint(&buffer, work_name ++ "/" ++ old_start ++ "{s}", .{package}) catch return error.NoCopy;
    try folder.createDirPath(io, work_name);
    folder.deleteTree(io, old) catch {};
    folder.rename(package, folder, old, io) catch |err| return if (err == error.FileNotFound) error.NoCopy else err;
    // What stays here goes at the next start.
    folder.deleteTree(io, old) catch {};
}

/// Puts a copy right after apt has ended, whichever way: while the package is installed nobody needs the
/// copy, and otherwise it is the app. Returns whether the copy is still there.
fn settle(io: std.Io, folder: std.Io.Dir, package: []const u8, status: Status) bool {
    if (status.has(package)) {
        deleteFolder(io, folder, package) catch |err| std.log.info("can't delete the copy of {s}: {t}", .{ package, err });
        return false;
    }
    var buffer: [96]u8 = undefined;
    folder.deleteFile(io, std.fmt.bufPrint(&buffer, "{s}/" ++ busy_name, .{package}) catch return true) catch {};
    return exists(io, folder, package);
}

/// Deletes the copy of an app for good. It only deletes files of the user, and needs no root.
pub fn deleteCopy(io: std.Io, path: []const u8, package: []const u8) !void {
    if (!debian.isValidName(package)) return error.NoCopy;
    var folder = std.Io.Dir.cwd().openDir(io, path, .{}) catch return error.NoCopy;
    defer folder.close(io);
    var buffer: [96]u8 = undefined;
    const busy = std.fmt.bufPrint(&buffer, "{s}/" ++ busy_name, .{package}) catch return error.NoCopy;
    if (exists(io, folder, busy) and hasRunningJob(io, folder)) return error.Busy;
    try deleteFolder(io, folder, package);
}

/// What a copy's info says, as a file of "key = value" lines.
const Info = struct {
    package: Text(debian.max_name) = .{},
    version: Text(debian.max_version) = .{},
    architecture: Text(16) = .{},
    name: Text(apps.max_name) = .{},
    id: Text(apps.max_id) = .{},
    /// Of copy.deb, in bytes.
    size: u64 = 0,
    sha256: [Sha256.digest_length]u8 = undefined,

    fn print(self: *const Info, out: *std.Io.Writer) !void {
        try out.print("package = {s}\nversion = {s}\narchitecture = {s}\nname = {s}\nid = {s}\nsize = {d}\nsha256 = {s}\n", .{
            self.package.get(), self.version.get(), self.architecture.get(), self.name.get(), self.id.get(), self.size, &std.fmt.bytesToHex(self.sha256, .lower),
        });
    }

    /// Reads the info in a copy's folder. The folder has the name of the package.
    fn read(io: std.Io, folder: std.Io.Dir, package: []const u8) !Info {
        var buffer: [2048]u8 = undefined;
        const text = try kit.paths.readFile(io, folder, info_name, &buffer);
        const version = valueIn(text, "version") orelse return error.DamagedCopy;
        const digest = valueIn(text, "sha256") orelse return error.DamagedCopy;
        if (!std.mem.eql(u8, valueIn(text, "package") orelse "", package) or !debian.isValidVersion(version)) return error.DamagedCopy;
        var info: Info = .{
            .package = .init(package),
            .version = .init(version),
            .architecture = .init(valueIn(text, "architecture") orelse ""),
            .name = lineOf(apps.max_name, valueIn(text, "name") orelse package),
            .id = lineOf(apps.max_id, valueIn(text, "id") orelse ""),
            .size = std.fmt.parseInt(u64, valueIn(text, "size") orelse "", 10) catch return error.DamagedCopy,
        };
        if (digest.len != 2 * info.sha256.len) return error.DamagedCopy;
        _ = std.fmt.hexToBytes(&info.sha256, digest) catch return error.DamagedCopy;
        const deb = try folder.statFile(io, deb_name, .{ .follow_symlinks = false });
        if (deb.kind != .file or deb.size != info.size) return error.DamagedCopy;
        return info;
    }
};

/// A removed app that can come back.
pub const Copy = struct {
    /// Its folder has this name, and the functions here take it.
    package: Text(debian.max_name) = .{},
    version: Text(debian.max_version) = .{},
    /// The app's name on its tile, and its id as in apps.App.
    name: Text(apps.max_name) = .{},
    id: Text(apps.max_id) = .{},
    /// What the copy takes on the disk, in bytes.
    size: u64 = 0,
    has_picture: bool = false,
    /// apt still removes or installs it, from before Qubix started again.
    is_busy: bool = false,
    /// The package is installed again, but not from this copy. It can only be deleted.
    is_installed: bool = false,
};

fn byName(_: void, one: Copy, other: Copy) bool {
    return switch (std.ascii.orderIgnoreCase(one.name.get(), other.name.get())) {
        .lt => true,
        .gt => false,
        .eq => std.mem.lessThan(u8, one.package.get(), other.package.get()),
    };
}

/// The copies, in order of name. Too large for the stack.
pub const Copies = struct {
    list: [max_copies]Copy = undefined,
    count: usize = 0,

    pub fn all(self: *const Copies) []const Copy {
        return self.list[0..self.count];
    }

    fn read(io: std.Io, folder: std.Io.Dir, name: []const u8) !Copy {
        var own = try folder.openDir(io, name, .{ .follow_symlinks = false });
        defer own.close(io);
        const info: Info = try .read(io, own, name);
        return .{
            .package = info.package,
            .version = info.version,
            .name = info.name,
            .id = info.id,
            .size = info.size,
            .has_picture = exists(io, own, picture_name),
            .is_busy = exists(io, own, busy_name),
        };
    }

    /// Clears what stopped jobs left, then reads the copies. A folder that isn't a whole copy is left
    /// out, and the log says why. Call it at the start of Qubix and when a job has ended, and not
    /// while a job runs.
    pub fn load(self: *Copies, io: std.Io, tools: *const Tools, path: []const u8) void {
        self.count = 0;
        var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
        defer folder.close(io);
        // First, as apt can end at any moment. When it has ended, dpkg's list is read after that and says what it did. An answer from
        // before could call a package installed that is gone, and its copy is the only one.
        const is_running = hasRunningJob(io, folder);
        sweep(io, folder);
        var entries = folder.iterate();
        while (entries.next(io) catch null) |entry| {
            if (!debian.isValidName(entry.name)) continue;
            if (self.count == self.list.len) {
                std.log.info("left out the copy of {s}: there are {d} already", .{ entry.name, self.list.len });
                continue;
            }
            self.list[self.count] = read(io, folder, entry.name) catch |err| {
                std.log.info("left out the copy of {s}: {t}", .{ entry.name, err });
                continue;
            };
            self.count += 1;
        }
        if (self.count == 0) return;
        std.mem.sort(Copy, self.list[0..self.count], {}, byName);

        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        // Without dpkg's list nothing says that a copy isn't needed.
        const status = Status.read(io, arena.allocator(), tools.status) catch return;
        var kept: usize = 0;
        for (self.list[0..self.count]) |each| {
            var copy = each;
            if (copy.is_busy and !is_running) {
                if (!settle(io, folder, copy.package.get(), status)) continue;
                copy.is_busy = false;
            }
            copy.is_installed = !copy.is_busy and status.has(copy.package.get());
            self.list[kept] = copy;
            kept += 1;
        }
        self.count = kept;
    }

    pub const Part = enum { entry, picture };

    /// The path of a copy's desktop entry or picture, for its tile.
    pub fn partPath(path: []const u8, copy: *const Copy, part: Part, buffer: []u8) ?[]const u8 {
        if (part == .picture and !copy.has_picture) return null;
        return std.fmt.bufPrint(buffer, "{s}/{s}/{s}", .{ path, copy.package.get(), switch (part) {
            .entry => entry_name,
            .picture => picture_name,
        } }) catch null;
    }
};

/// Work beside the screen.
fn Task(comptime Owner: type, comptime work: fn (*Owner) void) type {
    return struct {
        future: ?std.Io.Future(void) = null,
        done: std.atomic.Value(bool) = .init(false),

        const Self = @This();

        fn run(self: *Self, owner: *Owner) void {
            defer self.done.store(true, .release);
            work(owner);
        }

        /// The work can take a minute, so without room for a task it doesn't begin.
        fn start(self: *Self, io: std.Io, owner: *Owner) std.Io.ConcurrentError!void {
            self.done.store(false, .release);
            self.future = try io.concurrent(run, .{ self, owner });
        }

        /// Does the work here and now, for work that is short. It has ended for the next `finished`.
        fn runHere(self: *Self, owner: *Owner) void {
            self.run(owner);
            self.future = .{ .any_future = null, .result = {} };
        }

        /// True once, when the work has ended.
        fn finished(self: *Self, io: std.Io) bool {
            var future = self.future orelse return false;
            if (!self.done.load(.acquire)) return false;
            future.await(io);
            self.future = null;
            return true;
        }

        /// Ends the work and the program it waits for.
        fn stop(self: *Self, io: std.Io) void {
            var future = self.future orelse return;
            future.cancel(io);
            self.future = null;
        }
    };
}

/// Whether the Store's list, a file of JSON, offers a package. No list, or one that can't be read, offers
/// nothing: then an app is copied rather than lost.
fn isOffered(io: std.Io, list: []const u8, package: []const u8) bool {
    const gpa = std.heap.page_allocator;
    const text = kit.paths.readFileAlloc(io, .cwd(), list, gpa, .limited(max_list)) catch return false;
    defer gpa.free(text);
    var rest: []const u8 = text;
    while (std.mem.cut(u8, rest, "\"package\"")) |parts| {
        rest = parts[1];
        const value = std.mem.trimStart(u8, rest, " \t\r\n:");
        if (value.len > package.len + 1 and value[0] == '"' and std.mem.startsWith(u8, value[1..], package) and value[package.len + 1] == '"') return true;
    }
    return false;
}

/// An app that Qubix installed, as Home showed it. By the time it goes, something else can have its place.
pub const OwnApp = struct {
    /// The path of its program, in its folder.
    program: []const u8,
    /// Its name in app.conf, and the one to show.
    name: []const u8,
    title: []const u8,
    /// What ownVersion said when the user was asked. Without one nothing goes.
    version: ?installed.Version,
};

/// What is at the place of an app that Qubix installed: which version, and the title in its app.conf, if it has one.
pub const Own = struct {
    version: installed.Version,
    title: Text(apps.max_name) = .{},
};

/// Looks at an app that Qubix installed, at a path in a folder. It fails when that isn't the complete app of this name. A link leads to
/// a folder that isn't Qubix's to delete.
fn lookAtOwn(io: std.Io, parent: std.Io.Dir, path: []const u8, name: []const u8) !Own {
    const stat = parent.statFile(io, path, .{ .follow_symlinks = false }) catch |err| return if (err == error.FileNotFound) error.NotInstalled else err;
    if (stat.kind != .directory) return error.NotAnApp;
    var folder = parent.openDir(io, path, .{ .follow_symlinks = false }) catch return error.ChangedApp;
    defer folder.close(io);
    var buffer: [installed.max_conf + 1]u8 = undefined;
    const conf, const version = installed.check(io, folder, name, &buffer) catch return error.ChangedApp;
    return .{ .version = version, .title = .init(kit.utf8.cut(installed.valueIn(conf, "title") orelse "", apps.max_name)) };
}

/// The same from the path of its program, for the question. Null when the app isn't there or isn't complete.
pub fn ownAt(io: std.Io, program: []const u8) ?Own {
    const path = std.fs.path.dirname(program) orelse return null;
    return lookAtOwn(io, .cwd(), path, std.fs.path.basename(path)) catch null;
}

/// Holds the folder for unfinished work, as Store does while it installs, removes or clears there. The lock ends when the folder is
/// closed, or with the program.
fn holdWork(io: std.Io, folder: std.Io.Dir) !std.Io.Dir {
    if (!exists(io, folder, store_work_name)) try folder.createDirPath(io, store_work_name);
    // What is in it gets deleted, so it must not lead to a folder of the user.
    if ((try folder.statFile(io, store_work_name, .{ .follow_symlinks = false })).kind != .directory) return error.LinkedWork;
    const held = try folder.openDir(io, store_work_name, .{ .iterate = true, .follow_symlinks = false });
    errdefer held.close(io);
    // Windows has no lock for a folder, and there Qubix is only tried out.
    if (builtin.os.tag == .windows) return held;
    const itself: std.Io.File = .{ .handle = held.handle, .flags = .{ .nonblocking = false } };
    for (0..store_tries) |attempt| {
        if (attempt > 0) try io.sleep(.fromMilliseconds(store_wait_ms), .awake);
        if (itself.tryLock(io, .exclusive) catch |err| if (err == error.FileLocksUnsupported) true else return err) return held;
    }
    return error.StoreBusy;
}

/// Puts a folder back that was moved aside, and never over something. When its place is taken, it gets a number.
fn putBack(io: std.Io, work_folder: std.Io.Dir, aside: []const u8, folder: std.Io.Dir, place: []const u8) !void {
    var buffer: [max_path + 4]u8 = undefined;
    for (1..10) |number| {
        const wanted = if (number == 1) place else try std.fmt.bufPrint(&buffer, "{s}-{d}", .{ place, number });
        if (folder.statFile(io, wanted, .{ .follow_symlinks = false })) |_| continue else |_| {}
        // A folder that came just now stays: only an empty one can be replaced.
        return work_folder.rename(aside, folder, wanted, io) catch continue;
    }
    return error.PathAlreadyExists;
}

/// Finds out whether an official app can be removed, while its menu is open. It runs dpkg-query three
/// times and changes nothing.
pub const Look = struct {
    io: std.Io = undefined,
    tools: Tools = .{},
    entry: Text(max_path) = .{},
    /// The list that the Store has kept, and whether the package is in it.
    store_list: Text(max_path) = .{},
    is_offered: bool = false,
    task: Task(Look, work) = .{},
    /// There was no room for the task, so the next step starts it.
    waits_for_room: bool = false,
    facts: Facts = .{},
    result: anyerror!void = error.NoPackage,

    fn find(self: *Look) !void {
        if (!self.tools.is_device) return error.NotTheDevice;
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        var percent: std.atomic.Value(u8) = .init(0);
        var package: Repack = .{ .io = self.io, .arena = arena.allocator(), .tools = &self.tools, .percent = &percent };
        try package.find(self.entry.get());
        self.facts = package.facts;
        self.is_offered = isOffered(self.io, self.store_list.get(), self.facts.package.get());
    }

    fn work(self: *Look) void {
        self.result = self.find();
    }

    fn begin(self: *Look) void {
        self.waits_for_room = if (self.task.start(self.io, self)) false else |_| true;
    }

    /// Starts to look, for the desktop entry of an app (see entryPath) and in the Store's list. The names in
    /// tools must last.
    pub fn start(self: *Look, io: std.Io, tools: Tools, entry: []const u8, store_list: []const u8) void {
        self.stop();
        self.* = .{ .io = io, .tools = tools };
        self.entry = pathOf(entry);
        self.store_list = pathOf(store_list);
        self.begin();
    }

    pub fn isRunning(self: *const Look) bool {
        return self.waits_for_room or self.task.future != null;
    }

    /// True once, when the answer is there.
    pub fn step(self: *Look) bool {
        if (self.waits_for_room) self.begin();
        return self.task.finished(self.io);
    }

    /// The package of the app, or null while nobody knows and when the app can't be removed.
    pub fn answer(self: *const Look) ?*const Facts {
        if (self.isRunning()) return null;
        self.result catch return null;
        return &self.facts;
    }

    /// The menu has closed.
    pub fn stop(self: *Look) void {
        self.waits_for_room = false;
        self.task.stop(self.io);
        self.result = error.NoPackage;
    }
};

pub const Kind = enum { remove, bring_back, remove_own };

pub const Phase = enum {
    idle,
    /// Asks dpkg and apt, or checks the copy. Nothing has changed yet.
    checking,
    /// Makes the copy.
    copying,
    /// sudo wants the user's password for the next step.
    locked,
    /// apt runs, and nothing can stop it. An app of Qubix goes in this phase too.
    running,
    done,
    failed,
    cancelled,
};

/// One app that is removed or comes back. The owner calls step on each tick while isBusy, opens
/// kit.Password while the phase is locked, and shows percent, message and note. It must not move
/// while it is busy.
pub const Job = struct {
    io: std.Io = undefined,
    tools: Tools = .{},
    kind: Kind = .remove,
    phase: Phase = .idle,
    /// The app's name, and its id as in apps.App.
    name: Text(apps.max_name) = .{},
    id: Text(apps.max_id) = .{},
    package: Text(debian.max_name) = .{},
    entry: Text(max_path) = .{},
    /// For an app of Qubix: its name in app.conf, and the version that the question was about.
    own_name: Text(apps.max_name) = .{},
    own_version: ?installed.Version = null,
    /// For an official app: what the question said that goes.
    shown: Facts = .{},
    keeps_copy: bool = false,
    /// What happens once the task beside the screen is done, or after the password.
    next: enum { look, secrets, build, check, apt, settle } = .look,
    task: Task(Job, work) = .{},
    result: anyerror!void = {},
    /// The task is making the copy.
    is_copying: std.atomic.Value(bool) = .init(false),
    copied: std.atomic.Value(u8) = .init(0),
    arena: ?std.heap.ArenaAllocator = null,
    repacked: Repack = undefined,
    /// Where the copy is made, before it moves into its place.
    making: ?std.Io.Dir = null,
    /// The folder of the copies. For an app of Qubix, the one that holds the apps folder.
    folder: ?std.Io.Dir = null,
    /// The job's files are .work/job-<number>.log and the folder .work/job-<number>.
    number: i64 = 0,
    log: ?std.Io.File = null,
    apt: kit.apt.Run = .{},
    /// Why apt failed, until the copy is put right.
    problem: ?anyerror = null,
    /// Why the job failed, for the owner to ask again after a change.
    failure: ?anyerror = null,
    /// The user gave the password, so sudo refuses for another reason now.
    given: bool = false,
    /// The copy lies in its place. Whether it stays depends on what dpkg says at the end.
    has_copy: bool = false,
    message: Text(48) = .{},
    note: Text(160) = .{},

    pub fn isBusy(self: *const Job) bool {
        return switch (self.phase) {
            .checking, .copying, .locked, .running => true,
            else => false,
        };
    }

    /// Esc stops everything before apt, and nothing after it: apt halfway leaves a broken system.
    pub fn canCancel(self: *const Job) bool {
        return switch (self.phase) {
            .checking, .copying, .locked => true,
            else => false,
        };
    }

    /// How far the copy or apt is, from 0 to 100.
    pub fn percent(self: *const Job) u8 {
        return switch (self.phase) {
            .copying => self.copied.load(.acquire),
            .running => self.apt.progress.percent,
            .done => 100,
            else => 0,
        };
    }

    fn workName(self: *const Job, ending: []const u8, buffer: *[64]u8) []const u8 {
        return std.fmt.bufPrint(buffer, work_name ++ "/" ++ job_start ++ "{d}{s}", .{ self.number, ending }) catch unreachable;
    }

    fn removePart(self: *Job, name: []const u8) void {
        self.folder.?.deleteTree(self.io, name) catch {};
    }

    /// Closes the files, and deletes them unless apt still uses them.
    fn clear(self: *Job, keep_files: bool) void {
        self.task.stop(self.io);
        if (self.log) |file| file.close(self.io);
        self.log = null;
        if (self.making) |folder| folder.close(self.io);
        self.making = null;
        if (self.folder) |*folder| {
            if (!keep_files and self.kind != .remove_own) {
                var buffer: [64]u8 = undefined;
                self.removePart(self.workName(".log", &buffer));
                self.removePart(self.workName("", &buffer));
            }
            folder.close(self.io);
        }
        self.folder = null;
        if (self.arena) |*arena| arena.deinit();
        self.arena = null;
    }

    /// Puts the copy right by what dpkg says now.
    fn settleCopy(self: *Job) !void {
        if (!self.has_copy) return;
        const status: Status = try .read(self.io, self.arena.?.allocator(), self.tools.status);
        self.has_copy = settle(self.io, self.folder.?, self.package.get(), status);
    }

    fn fail(self: *Job, problem: anyerror) void {
        // Before apt, or when dpkg can't be asked: the copy stays for the next start to look at.
        if (self.next != .settle) self.settleCopy() catch {};
        const reason = describe(problem);
        self.failure = problem;
        self.message.set(reason.message);
        if (self.note.length == 0) switch (problem) {
            error.OthersGo => self.note.print("{s}", .{self.repacked.detail}),
            error.MissingFile, error.ChangedFile, error.UnusualFile, error.UnsafeFolder, error.BadCopy => if (self.repacked.detail.len > 0)
                self.note.print("Nothing was removed, because of {s}.", .{self.repacked.detail})
            else
                self.note.set(no_copy),
            error.AptFailed => self.note.set(if (self.arena != null) kit.apt.firstLine(self.repacked.detail) else ""),
            else => self.note.set(reason.note),
        };
        if (self.kind == .remove and self.next == .settle and self.has_copy) self.note.set("It is half removed. Its copy stays.");
        std.log.info("can't {t} {s}: {t}. {s} {s}", .{ self.kind, self.package.get(), problem, self.note.get(), if (self.arena != null) self.repacked.detail else "" });
        self.clear(false);
        self.phase = .failed;
    }

    fn openLog(self: *Job) !void {
        var buffer: [64]u8 = undefined;
        self.log = try self.folder.?.createFile(self.io, self.workName(".log", &buffer), .{ .read = true, .lock = .exclusive, .lock_nonblocking = true, .permissions = repack.private_file });
    }

    /// Opens the folder of the copies and starts the job's own files in it.
    fn open(self: *Job, path: ?[]const u8) !void {
        self.arena = .init(std.heap.page_allocator);
        self.repacked = .{ .io = self.io, .arena = undefined, .tools = &self.tools, .percent = &self.copied };
        if (!self.tools.is_device) return error.NotTheDevice;
        self.folder = try std.Io.Dir.cwd().createDirPathOpen(self.io, path orelse return error.NoFolder, .{ .permissions = repack.private_folder, .open_options = .{ .iterate = true } });
        if (hasRunningJob(self.io, self.folder.?)) return error.Busy;
        _ = try self.folder.?.createDirPathStatus(self.io, work_name, repack.private_folder);
        sweep(self.io, self.folder.?);
        self.number = std.Io.Clock.real.now(self.io).toMilliseconds();
        try self.openLog();
    }

    fn startTask(self: *Job) void {
        self.phase = if (self.is_copying.load(.acquire)) .copying else .checking;
        // Here and not in open, since the arena must not move once it is in use.
        self.repacked.arena = self.arena.?.allocator();
        self.task.start(self.io, self) catch |err| self.fail(err);
    }

    pub const Request = struct {
        /// The app's desktop entry (see entryPath), its name, and its id as in apps.App.
        entry: []const u8,
        name: []const u8,
        id: []const u8,
        /// For an app that the Store couldn't bring back.
        keeps_copy: bool,
        /// What the question said that goes.
        shown: Facts,
    };

    /// Starts to remove an official app. The app must have ended. The path is that of the copies.
    pub fn begin(self: *Job, io: std.Io, tools: Tools, path: ?[]const u8, request: Request) void {
        if (self.isBusy()) return;
        self.* = .{ .io = io, .tools = tools, .kind = .remove, .shown = request.shown, .keeps_copy = request.keeps_copy, .name = lineOf(apps.max_name, request.name), .id = lineOf(apps.max_id, request.id) };
        self.entry = pathOf(request.entry);
        self.open(path) catch |err| return self.fail(err);
        self.startTask();
    }

    /// Starts to install an app from its copy, and then deletes the copy.
    pub fn beginBringBack(self: *Job, io: std.Io, tools: Tools, path: ?[]const u8, copy: *const Copy) void {
        if (self.isBusy()) return;
        self.* = .{ .io = io, .tools = tools, .kind = .bring_back, .name = copy.name, .id = copy.id, .package = copy.package };
        self.open(path) catch |err| return self.fail(err);
        self.startTask();
    }

    /// Starts to remove an app that Qubix installed: its folder in the apps folder, as long as it is the version that the question was
    /// about. It needs no root.
    pub fn beginOwn(self: *Job, io: std.Io, apps_folder: []const u8, app: OwnApp) void {
        if (self.isBusy()) return;
        self.* = .{ .io = io, .kind = .remove_own, .name = lineOf(apps.max_name, app.title), .own_name = .init(app.name), .own_version = app.version };
        self.arena = .init(std.heap.page_allocator);
        self.repacked = .{ .io = io, .arena = undefined, .tools = &self.tools, .percent = &self.copied };
        const own = std.fs.path.dirname(app.program) orelse "";
        const file = std.fs.path.basename(own);
        const parent = std.mem.trimEnd(u8, apps_folder, "/\\");
        if (!std.mem.eql(u8, std.fs.path.dirname(own) orelse "", parent) or file.len == 0 or file[0] == '.') return self.fail(error.NotAnApp);
        self.entry = pathOf(own);
        if (self.entry.length == 0) return self.fail(error.NotAnApp);
        self.startTask();
        if (self.phase == .checking) self.phase = .running;
    }

    /// Fails unless the folder at this path is the version of the app that the question was about.
    fn checkOwn(self: *const Job, parent: std.Io.Dir, path: []const u8) !void {
        const name = std.fs.path.basename(self.entry.get());
        const found = try lookAtOwn(self.io, parent, path, name);
        // Home cuts a long name in the same way.
        if (!std.mem.eql(u8, kit.utf8.cut(name, apps.max_name), self.own_name.get())) return error.ChangedApp;
        if (!std.meta.eql(found.version, self.own_version orelse return error.ChangedApp)) return error.ChangedApp;
    }

    /// Moves the app out of the apps folder, so that Home never finds half of it, and then deletes it.
    fn removeOwn(self: *Job) !void {
        const own = self.entry.get();
        const apps_folder = std.fs.path.dirname(own).?;
        const io = self.io;
        self.folder = try std.Io.Dir.cwd().openDir(io, std.fs.path.dirname(apps_folder) orelse ".", .{});
        const folder = self.folder.?;
        const arena = self.arena.?.allocator();
        // Store knows this name, and deletes such a leftover after ten minutes.
        const old = try std.fmt.allocPrint(arena, "removed-{s}", .{std.fs.path.basename(own)});
        const place = try std.fs.path.join(arena, &.{ std.fs.path.basename(apps_folder), std.fs.path.basename(own) });
        try self.checkOwn(folder, place);
        const work_folder = try holdWork(io, folder);
        defer work_folder.close(io);
        // What an interrupted removal left.
        work_folder.deleteTree(io, old) catch {};
        try folder.rename(place, work_folder, old, io);
        // Another folder may have come between the look and the move. Nothing can take its place here.
        self.checkOwn(work_folder, old) catch |err| {
            try putBack(io, work_folder, old, folder, place);
            return err;
        };
        work_folder.deleteTree(io, old) catch |err| std.log.info("can't delete all of {s}: {t}", .{ old, err });
    }

    /// Keeps what the tile of the copy needs: the desktop entry and the picture it names.
    fn keepLooks(self: *Job, out: std.Io.Dir) !void {
        const arena = self.repacked.arena;
        const root = try std.Io.Dir.cwd().openDir(self.io, self.tools.root, .{});
        defer root.close(self.io);
        const entry = self.entry.get();
        const text = kit.paths.readFileAlloc(self.io, root, entry[1..], arena, .limited(max_entry)) catch return error.MissingFile;
        try out.writeFile(self.io, .{ .sub_path = entry_name, .data = text, .flags = .{ .permissions = repack.private_file } });
        // A relative one starts in the folder above the entries, as the programs do.
        const icon = desktop.valueOf(text, "Icon") orelse return;
        const base = std.fs.path.dirnamePosix(std.fs.path.dirnamePosix(entry) orelse "/") orelse "/";
        const path = if (icon.len > 0 and icon[0] == '/') icon else try std.fmt.allocPrint(arena, "{s}/{s}", .{ base, icon });
        // Without a picture the tile has an icon of Qubix's.
        const stat = root.statFile(self.io, path[1..], .{}) catch return;
        if (stat.kind != .file or stat.size > max_picture) return;
        const picture = kit.paths.readFileAlloc(self.io, root, path[1..], arena, .limited(max_picture + 1)) catch return;
        try out.writeFile(self.io, .{ .sub_path = picture_name, .data = picture, .flags = .{ .permissions = repack.private_file } });
    }

    /// The size and checksum of a package file.
    fn hashDeb(self: *Job, folder: std.Io.Dir) !struct { u64, [Sha256.digest_length]u8 } {
        const file = try folder.openFile(self.io, deb_name, .{ .follow_symlinks = false });
        defer file.close(self.io);
        var hash: Sha256 = .init(.{});
        var buffer: [64 * 1024]u8 = undefined;
        var size: u64 = 0;
        while (true) {
            const count = try file.readPositionalAll(self.io, &buffer, size);
            hash.update(buffer[0..count]);
            size += count;
            if (count < buffer.len) return .{ size, hash.finalResult() };
        }
    }

    fn writeInfo(self: *Job, out: std.Io.Dir) !void {
        const facts = &self.repacked.facts;
        const size, const sha256 = try self.hashDeb(out);
        const info: Info = .{
            .package = facts.package,
            .version = facts.version,
            .architecture = facts.architecture,
            .name = if (self.name.length > 0) self.name else lineOf(apps.max_name, facts.package.get()),
            .id = self.id,
            .size = size,
            .sha256 = sha256,
        };
        const file = try out.createFile(self.io, info_name, .{ .permissions = repack.private_file });
        defer file.close(self.io);
        var buffer: [1024]u8 = undefined;
        var writer = file.writer(self.io, &buffer);
        try info.print(&writer.interface);
        try writer.interface.flush();
        try file.sync(self.io);
    }

    /// Moves the finished copy into its place, marked busy until apt has ended.
    fn placeCopy(self: *Job) !void {
        const folder = self.folder.?;
        const package = self.package.get();
        try self.repacked.folder.writeFile(self.io, .{ .sub_path = busy_name, .data = "", .flags = .{ .permissions = repack.private_file } });
        // An older copy of a package that is installed is of no use.
        deleteFolder(self.io, folder, package) catch |err| if (err != error.NoCopy) return err;
        var buffer: [64]u8 = undefined;
        try folder.rename(self.workName("", &buffer), folder, package, self.io);
        self.has_copy = true;
    }

    /// Says how much room the copy needs when the disk has less.
    fn checkSpace(self: *Job, free: ?u64) !void {
        const needed = self.repacked.neededSpace();
        if ((free orelse return) >= needed) return;
        self.note.print("The copy needs {d} MB, but {d} MB is free.", .{ (needed + (1 << 20) - 1) >> 20, free.? >> 20 });
        return error.NoSpaceLeft;
    }

    /// Finds the package again and asks apt again, as both may have changed since the question. It is the last step before apt too,
    /// since apt can't be told to remove one package and no other.
    fn checkPlan(self: *Job) !void {
        const package = &self.repacked;
        try package.find(self.entry.get());
        if (!package.facts.isSame(&self.shown)) return error.ChangedPackage;
        try package.simulate();
    }

    /// The steps of a removal up to apt. It comes back here after a password.
    fn prepareRemoval(self: *Job) !void {
        const package = &self.repacked;
        if (self.next == .look) {
            try self.checkPlan();
            self.package = package.facts.package;
            if (!self.keeps_copy) {
                self.next = .apt;
                return;
            }
            self.is_copying.store(true, .release);
            var buffer: [64]u8 = undefined;
            self.making = try self.folder.?.createDirPathOpen(self.io, self.workName("", &buffer), .{ .permissions = repack.private_folder });
            package.folder = self.making.?;
            try package.list();
            try self.checkSpace(kit.apt.freeSpace(self.folder.?));
            try package.pack();
            self.next = if (package.secrets.len > 0) .secrets else .build;
        }
        if (self.next == .secrets) {
            try package.packSecrets();
            // sudo took the password, and may want it again for apt after some minutes.
            self.given = false;
            self.next = .build;
        }
        if (self.next == .build) {
            try package.build();
            try package.check();
            try self.keepLooks(package.folder);
            try self.writeInfo(package.folder);
            try self.placeCopy();
            self.is_copying.store(false, .release);
            self.next = .check;
        }
        if (self.next == .check) {
            try self.checkPlan();
            self.next = .apt;
        }
    }

    /// Checks the copy before apt gets it, and again after the password.
    fn prepareReturn(self: *Job) !void {
        const name = self.package.get();
        if (!debian.isValidName(name)) return error.NoCopy;
        var copy = self.folder.?.openDir(self.io, name, .{ .follow_symlinks = false }) catch return error.NoCopy;
        defer copy.close(self.io);
        const info = Info.read(self.io, copy, name) catch |err| return if (err == error.FileNotFound) error.NoCopy else error.DamagedCopy;
        const size, const sha256 = try self.hashDeb(copy);
        if (size != info.size or !std.mem.eql(u8, &sha256, &info.sha256)) return error.DamagedCopy;
        const path = try copy.realPathFileAlloc(self.io, deb_name, self.repacked.arena);
        self.repacked.checkFields(path, &.{ .package = info.package, .version = info.version, .architecture = info.architecture }) catch |err| return if (err == error.BadCopy) error.DamagedCopy else err;
        const status: Status = try .read(self.io, self.repacked.arena, self.tools.status);
        // Then the copy isn't the only one, and apt could put an older version in its place.
        if (status.has(name)) return error.AlreadyInstalled;
        self.repacked.detail = path;
        try copy.writeFile(self.io, .{ .sub_path = busy_name, .data = "", .flags = .{ .permissions = repack.private_file } });
        self.has_copy = true;
        self.next = .apt;
    }

    fn work(self: *Job) void {
        self.result = switch (self.kind) {
            .remove_own => self.removeOwn(),
            else => if (self.next == .settle) self.settleCopy() else if (self.kind == .remove) self.prepareRemoval() else self.prepareReturn(),
        };
    }

    fn runApt(self: *Job) !void {
        const arguments: kit.apt.Arguments = if (self.kind == .remove) kit.apt.removeArguments(self.tools.apt, self.package.get()) else kit.apt.installArguments(self.tools.apt, self.repacked.detail);
        self.apt = try .start(self.io, self.log.?, arguments, .{ .is_fetching = false, .percent = 0 });
        self.phase = .running;
    }

    /// sudo refused for want of a password. The files stay for the next try.
    fn lock(self: *Job, said: []const u8) !void {
        if (!self.tools.asks or self.given) {
            // What sudo said, such as that it wants the password every time.
            self.note.set(kit.apt.firstLine(said));
            return error.NoRoot;
        }
        self.log.?.close(self.io);
        self.log = null;
        try self.openLog();
        self.phase = .locked;
    }

    /// Goes on after the user gave the password.
    pub fn unlock(self: *Job) void {
        if (self.phase != .locked) return;
        self.given = true;
        // A copy may have changed while the user typed, and so may what would go.
        if (self.kind == .bring_back) self.next = .look else if (self.next == .apt) self.next = .check;
        self.startTask();
    }

    /// Ends a locked job, with why sudo didn't take a password.
    pub fn refuse(self: *Job, message: []const u8) void {
        if (self.phase != .locked) return;
        self.note.print("{s}. " ++ kit.apt.nothing_changed, .{message});
        self.fail(error.NoRoot);
    }

    fn finishTask(self: *Job) !void {
        if (!self.task.finished(self.io)) {
            if (self.phase == .checking and self.is_copying.load(.acquire)) self.phase = .copying;
            return;
        }
        self.result catch |err| {
            if (err == error.NoRoot) return self.lock(self.repacked.detail);
            if (self.next != .settle) return err;
            // The copy keeps its mark, so the next start puts it right.
            std.log.info("can't look after the copy of {s}: {t}", .{ self.package.get(), err });
        };
        if (self.kind != .remove_own and self.next == .apt) return self.runApt();
        if (self.problem) |problem| return problem;
        self.clear(false);
        self.phase = .done;
    }

    fn finishApt(self: *Job) !void {
        self.apt.follow();
        const code = self.apt.ended() orelse return;
        if (code != 0) {
            var tail: [8 * 1024]u8 = undefined;
            const said = self.apt.said(&tail);
            const problem = kit.apt.reasonIn(said);
            if (problem == error.NoRoot and kit.apt.isOnlySudo(said)) return self.lock(said);
            if (problem == error.AptFailed) self.note.set(kit.apt.lastError(said));
            self.problem = problem;
        }
        self.apt.progress.percent = 100;
        self.next = .settle;
        // apt has done its work, so this can't be refused any more. It only reads dpkg's list and deletes the few files of the copy.
        self.task.start(self.io, self) catch self.task.runHere(self);
    }

    /// One step. The owner calls it on each tick while the job is busy.
    pub fn step(self: *Job) void {
        switch (self.phase) {
            .checking, .copying => self.finishTask() catch |err| self.fail(err),
            // After apt a task puts the copy right. An app of Qubix has only a task.
            .running => (if (self.task.future != null) self.finishTask() else self.finishApt()) catch |err| self.fail(err),
            else => {},
        }
    }

    /// Stops before apt and leaves everything as it was. It does nothing once apt runs.
    pub fn cancel(self: *Job) void {
        if (!self.canCancel()) return;
        self.task.stop(self.io);
        self.settleCopy() catch {};
        self.clear(false);
        self.phase = .cancelled;
    }

    /// Qubix quits: a running apt goes on by itself, and everything before it stops.
    pub fn leave(self: *Job) void {
        self.cancel();
        if (self.phase == .running) self.clear(self.kind != .remove_own and self.next != .settle);
        self.phase = .idle;
    }
};

const testing = std.testing;
const can_run = builtin.os.tag == .linux or builtin.os.tag == .macos;

/// A system in a folder for the tests: an installed package "tide-table" with a file that only root can
/// read, a settings file, scripts and links, and stand-ins for dpkg, apt and sudo.
pub const Fake = struct {
    directory: std.testing.TmpDir = undefined,
    buffer: [16 * 1024]u8 = undefined,
    arena: std.heap.FixedBufferAllocator = undefined,
    path: []const u8 = "",
    tools: Tools = .{},

    const io = testing.io;
    const entry = "/usr/share/APPLaunch/applications/tide-table.desktop";
    const secret = "/etc/sudoers.d/tide-table";

    /// The files, and what dpkg knows of them. md5 has another name on macOS.
    const setup =
        \\umask 022
        \\sum() { if command -v md5sum > /dev/null; then md5sum "$1" | cut -c1-32; else md5 -q "$1"; fi; }
        \\mkdir -p root/usr/share/APPLaunch/applications root/usr/share/APPLaunch/share/images root/opt/tide root/etc/sudoers.d root/usr/lib/tide info
        \\ln -s usr/lib root/lib
        \\cd root
        \\printf '[Desktop Entry]\nName=Tide Table\nExec=/opt/tide/tide\nIcon=share/images/tide.png\n' > usr/share/APPLaunch/applications/tide-table.desktop
        \\echo picture > usr/share/APPLaunch/share/images/tide.png
        \\printf '#!/bin/sh\necho tide\n' > opt/tide/tide
        \\chmod 755 opt/tide/tide
        \\ln -s tide opt/tide/link
        \\ln opt/tide/tide opt/tide/other
        \\: > 'opt/tide/a file, with [signs] and a \backslash'
        \\long=opt/tide/$(printf 'folder-with-a-long-name-%s/' 1 2 3 4 5 6)
        \\mkdir -p "$long"
        \\echo deep > "${long}file"
        \\echo height=metres > etc/tide.conf
        \\echo tides > usr/lib/tide/data
        \\echo rule > etc/sudoers.d/tide-table
        \\{ echo /.; find usr opt/tide etc lib/tide -print | sed 's|^|/|' | grep -v '^/usr/lib' ; echo /lib; echo /opt; } | sort > ../info/list
        \\find opt/tide lib/tide/data usr/share etc/sudoers.d -type f | while read -r file; do printf '%s  %s\n' "$(sum "$file")" "$file"; done > ../info/md5sums
        \\printf '%s  etc/tide.conf\n' 00000000000000000000000000000000 >> ../info/md5sums
        \\chmod 000 etc/sudoers.d/tide-table
        \\cd ../info
        \\echo /etc/tide.conf > conffiles
        \\printf '#!/bin/sh\nexit 0\n' > postinst
        \\printf 'interest-noawait /opt/tide\n' > triggers
        \\printf 'md5sums\npostinst\ntriggers\n' > names
        \\printf '1.2-3\narm64\n64\nno\n\ninstalled\n' > show
        \\printf 'Package: tide-table\nStatus: install ok installed\nInstalled-Size: 64\nMaintainer: Sample <sample@example.org>\nArchitecture: arm64\nVersion: 1.2-3\nConffiles:\n /etc/tide.conf 00000000000000000000000000000000\nDescription: tides\n A longer text.\n .\n Its end.\n' > stanza
        \\cp stanza ../status
    ;

    const query =
        \\case "$1" in
        \\--search) grep -qxF -- "$2" info/list && echo "tide-table: $2" || exit 1;;
        \\--showformat=*) cat info/show;;
        \\--listfiles) cat info/list;;
        \\--status) cat info/stanza;;
        \\--control-list) cat info/names;;
        \\--control-show) cat "info/$3";;
        \\esac
    ;

    /// Takes the ar archive apart by its places: the control files start at 132.
    const deb =
        \\deb="$2"
        \\control=$(tail -c +121 "$deb" | head -c 10 | tr -d ' ')
        \\data=$(tail -c +$((132 + control + 49)) "$deb" | head -c 10 | tr -d ' ')
        \\case "$1" in
        \\--field) tail -c +133 "$deb" | head -c "$control" | tar -xOf - ./control | grep -E '^(Package|Version|Architecture):';;
        \\--ctrl-tarfile) tail -c +133 "$deb" | head -c "$control";;
        \\--fsys-tarfile) tail -c +$((132 + control + 61)) "$deb" | head -c "$data" | gzip -dc;;
        \\esac
    ;

    /// The tar of macOS has other names for some options.
    const tar =
        \\if tar --version | grep -q GNU; then exec tar "$@"; fi
        \\for word in "$@"; do
        \\  shift
        \\  case "$word" in
        \\  --no-unquote) ;;
        \\  --format=gnu) set -- "$@" --format=gnutar;;
        \\  --create) set -- "$@" -c;;
        \\  --file=-) set -- "$@" -f -;;
        \\  --blocking-factor=1) set -- "$@" -b 1;;
        \\  --directory=*) set -- "$@" -C "${word#*=}";;
        \\  --files-from=-) set -- "$@" -T -;;
        \\  *) set -- "$@" "$word";;
        \\  esac
        \\done
        \\exec tar "$@"
    ;

    /// sudo asks for a password until the file "allowed" is there. The user of the tests isn't root,
    /// so the secret opens for the moment.
    const root_tar =
        \\echo "$@" >> root-commands
        \\[ -e allowed ] || { echo 'sudo: a password is required' >&2; exit 1; }
        \\chmod 440 root/etc/sudoers.d/tide-table
        \\sh ./tar.sh "$@"
        \\code=$?
        \\chmod 000 root/etc/sudoers.d/tide-table
        \\exit $code
    ;

    /// Removes the files of the package and puts them back, as apt does.
    const apt =
        \\echo "$@" >> apt-commands
        \\[ -e allowed ] || { echo 'sudo: a password is required' >&2; exit 1; }
        \\echo 'pmstatus:tide-table:50.0:Working'
        \\if [ "$1" = remove ]; then
        \\  rm -rf root/opt/tide root/etc/sudoers.d/tide-table root/usr/lib/tide root/usr/share/APPLaunch
        \\  sed 's/^Status: .*/Status: deinstall ok config-files/' info/stanza > status
        \\else
        \\  for path in "$@"; do :; done
        \\  sh ./deb.sh --fsys-tarfile "$path" | tar -xpPf - -C root
        \\  cp info/stanza status
        \\fi
    ;

    const simulate = "echo 'NOTE: This is only a simulation!'; echo 'Remv tide-table [1.2-3]'";

    /// Writes another stand-in: stand_in apt.sh 'exit 1'.
    const stand_in = "stand_in() { printf '#!/bin/sh\\ncd \"%s\"\\n%s\\n' \"$PWD\" \"$2\" > \"$1\"; }\n";

    fn shell(self: *Fake, script: []const u8) !void {
        const whole = try std.mem.concat(testing.allocator, u8, &.{ stand_in, script });
        defer testing.allocator.free(whole);
        const result = try std.process.run(testing.allocator, io, .{ .argv = &.{ "/bin/sh", "-c", whole }, .cwd = .{ .path = self.path } });
        defer testing.allocator.free(result.stdout);
        defer testing.allocator.free(result.stderr);
        if (result.term != .exited or result.term.exited != 0) {
            std.debug.print("{s}{s}", .{ result.stdout, result.stderr });
            return error.ScriptFailed;
        }
    }

    /// Writes a stand-in that runs in the folder, and gives the command for it.
    pub fn program(self: *Fake, name: []const u8, text: []const u8) ![]const u8 {
        const gpa = self.arena.allocator();
        const script = try std.fmt.allocPrint(gpa, "#!/bin/sh\ncd '{s}' || exit 9\n{s}\n", .{ self.path, text });
        try self.directory.dir.writeFile(io, .{ .sub_path = name, .data = script, .flags = .{ .permissions = .executable_file } });
        return std.fs.path.join(gpa, &.{ self.path, name });
    }

    fn command(self: *Fake, name: []const u8, text: []const u8) ![]const []const u8 {
        return self.arena.allocator().dupe([]const u8, &.{try self.program(name, text)});
    }

    pub fn init(self: *Fake) !void {
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        errdefer self.directory.cleanup();
        self.arena = .init(&self.buffer);
        self.path = try self.directory.dir.realPathFileAlloc(io, ".", self.arena.allocator());
        try self.shell(setup);
        const gpa = self.arena.allocator();
        self.tools = .{
            .query = try self.program("query.sh", query),
            .deb = try self.program("deb.sh", deb),
            .tar = try self.command("tar.sh", tar),
            .root_tar = try self.command("root-tar.sh", root_tar),
            .apt = try self.command("apt.sh", apt),
            .simulate = try self.command("simulate.sh", simulate),
            .root = try std.fs.path.join(gpa, &.{ self.path, "root" }),
            .status = try std.fs.path.join(gpa, &.{ self.path, "status" }),
            .trusted = if (builtin.os.tag == .linux) std.os.linux.getuid() else if (builtin.os.tag == .macos) std.c.getuid() else 0,
            .is_device = true,
        };
    }

    pub fn deinit(self: *Fake) void {
        self.directory.cleanup();
    }

    /// Gives the package one more app.
    pub fn addEntry(self: *Fake, comptime stem: []const u8, comptime name: []const u8) !void {
        const file = "usr/share/APPLaunch/applications/" ++ stem ++ ".desktop";
        try self.shell("printf '[Desktop Entry]\nName=" ++ name ++ "\nExec=/opt/tide/tide\n' > root/" ++ file ++ "; echo /" ++ file ++ " >> info/list");
    }

    fn copiesPath(self: *Fake) []const u8 {
        return std.fs.path.join(self.arena.allocator(), &.{ self.path, "removed" }) catch unreachable;
    }

    pub fn has(self: *Fake, path: []const u8) bool {
        return exists(io, self.directory.dir, path);
    }

    /// What a file has, without the last line's end, or "" when it isn't there.
    fn read(self: *Fake, path: []const u8, buffer: []u8) []const u8 {
        return std.mem.trimEnd(u8, self.directory.dir.readFile(io, path, buffer) catch "", "\n");
    }

    fn begin(self: *Fake, keeps_copy: bool) void {
        const shown: Facts = .{ .package = .init("tide-table"), .version = .init("1.2-3") };
        test_job.begin(io, self.tools, self.copiesPath(), .{ .entry = entry, .name = "Tide Table", .id = "official:tide-table", .keeps_copy = keeps_copy, .shown = shown });
    }

    /// Nothing is left of unfinished jobs.
    fn expectNoWork(self: *Fake) !void {
        var work = self.directory.dir.openDir(io, "removed/" ++ work_name, .{ .iterate = true }) catch return;
        defer work.close(io);
        var entries = work.iterate();
        if (try entries.next(io)) |left| {
            std.debug.print("left: {s}\n", .{left.name});
            return error.WorkLeft;
        }
    }
};

// Too large for the stack, with their buffers.
var fake: Fake = .{};
var test_job: Job = .{};
var test_copies: Copies = .{};

fn runUntilWaiting() !void {
    for (0..6000) |_| {
        test_job.step();
        if (!test_job.isBusy() or test_job.phase == .locked) return;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.TestTimedOut;
}

fn expectFailed(message: []const u8, note: []const u8) !void {
    try testing.expectEqualStrings(message, test_job.message.get());
    try testing.expectEqualStrings(note, test_job.note.get());
    try testing.expectEqual(Phase.failed, test_job.phase);
}

/// A listing of the installed files: names, modes, links and checksums.
const listing = "cd root && chmod 440 etc/sudoers.d/tide-table && find opt etc usr -print | sort | while read -r file; do ls -ld \"$file\" | cut -c1-10; echo \"$file\"; [ -f \"$file\" ] && cksum < \"$file\"; done > ../";

test "an app is removed with a copy, listed, and brought back as it was" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    try fake.shell(listing ++ "before; chmod 000 etc/sudoers.d/tide-table");
    fake.begin(true);
    // The rule in sudoers.d needs root, so the password comes before anything has changed.
    try runUntilWaiting();
    try testing.expectEqualStrings("", test_job.message.get());
    try testing.expectEqual(Phase.locked, test_job.phase);
    try testing.expect(test_job.canCancel() and !fake.has("apt-commands"));
    try fake.shell("touch allowed");
    test_job.unlock();
    try runUntilWaiting();
    try testing.expectEqualStrings("", test_job.message.get());
    try testing.expectEqual(Phase.done, test_job.phase);
    try testing.expect(!fake.has("root/opt/tide"));
    var buffer: [4096]u8 = undefined;
    try testing.expectEqualStrings("remove -y -o APT::Status-Fd=1 tide-table", fake.read("apt-commands", &buffer));
    // Root got the one path that the user can't read, and nothing else.
    const commands = fake.read("root-commands", &buffer);
    try testing.expect(std.mem.endsWith(u8, commands, " -- ./etc/sudoers.d/tide-table"));
    try testing.expectEqual(2, std.mem.count(u8, commands, " ./"));
    try fake.expectNoWork();

    test_copies.load(testing.io, &fake.tools, fake.copiesPath());
    try testing.expectEqual(1, test_copies.count);
    const copy = &test_copies.all()[0];
    try testing.expectEqualStrings("tide-table", copy.package.get());
    try testing.expectEqualStrings("1.2-3", copy.version.get());
    try testing.expectEqualStrings("Tide Table", copy.name.get());
    try testing.expectEqualStrings("official:tide-table", copy.id.get());
    try testing.expect(copy.size > 1000 and copy.has_picture and !copy.is_busy and !copy.is_installed);
    var path: [1200]u8 = undefined;
    try testing.expectEqualStrings("picture\n", try std.Io.Dir.cwd().readFile(testing.io, Copies.partPath(fake.copiesPath(), copy, .picture, &path).?, &buffer));
    try testing.expect(std.mem.startsWith(u8, try std.Io.Dir.cwd().readFile(testing.io, Copies.partPath(fake.copiesPath(), copy, .entry, &path).?, &buffer), "[Desktop Entry]"));
    // Only the user can read the copy, which has a file that others may not see.
    try testing.expectEqual(0o600, (try fake.directory.dir.statFile(testing.io, "removed/tide-table/copy.deb", .{})).permissions.toMode() & 0o777);

    test_job.beginBringBack(testing.io, fake.tools, fake.copiesPath(), copy);
    try runUntilWaiting();
    try testing.expectEqualStrings("", test_job.message.get());
    try testing.expectEqual(Phase.done, test_job.phase);
    try fake.shell(listing ++ "after; cd .. && diff before after");
    test_copies.load(testing.io, &fake.tools, fake.copiesPath());
    try testing.expectEqual(0, test_copies.count);
    try testing.expect(!fake.has("removed/tide-table"));
    try fake.expectNoWork();
}

test "an app that a store has goes without a copy" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    fake.begin(false);
    // apt asks here for the first time.
    try runUntilWaiting();
    try testing.expectEqual(Phase.locked, test_job.phase);
    try fake.shell("touch allowed");
    test_job.unlock();
    try runUntilWaiting();
    try testing.expectEqual(Phase.done, test_job.phase);
    try testing.expect(!fake.has("root/opt/tide") and !fake.has("root-commands") and !fake.has("removed/tide-table"));
    try fake.expectNoWork();
}

test "what the question didn't say stays: another package, another version and other apps" {
    if (!can_run) return error.SkipZigTest;
    const other_package = "stand_in query.sh 'case $1 in --search) echo \"harbour: $2\";; --listfiles) cat info/list;; *) cat info/show;; esac'";
    const cases = [_]struct { []const u8, []const u8 }{
        .{ other_package, "The package of the app was changed." },
        .{ "sed -i.old 's/^1.2-3$/1.2-4/' info/show", "The package of the app was changed." },
        .{ "echo /usr/share/APPLaunch/applications/tide-alarm.desktop >> info/list", "The package of the app was changed." },
        .{ "echo \"echo 'Remv harbour [2.0]'\" >> simulate.sh", "Other packages would go with it." },
    };
    // Before the work, and while the password is typed: with the copy ready, or right before apt.
    for (cases) |case| for ([_]enum { at_once, after_password, after_copy }{ .at_once, .after_password, .after_copy }) |when| {
        errdefer std.debug.print("{t}: {s}\n", .{ when, case[0] });
        try fake.init();
        defer fake.deinit();
        if (when == .at_once) try fake.shell(case[0]);
        fake.begin(when == .after_copy);
        try runUntilWaiting();
        if (when != .at_once) {
            try testing.expectEqual(Phase.locked, test_job.phase);
            try fake.shell("rm -f apt-commands; touch allowed");
            try fake.shell(case[0]);
            test_job.unlock();
            try runUntilWaiting();
        }
        try testing.expectEqualStrings(case[1], test_job.message.get());
        try testing.expectEqual(Phase.failed, test_job.phase);
        try testing.expect(!fake.has("apt-commands") and fake.has("root/opt/tide/tide") and !fake.has("removed/tide-table"));
        try fake.expectNoWork();
    };
}

test "the Store's list says whether it has a package" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(testing.io, .{ .sub_path = "registry.json", .data = "{\"apps\":[{\"download\":{\"package\": \"tide-table\"}},{\"download\":{\"package\":\"dice\"}}]}" });
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = buffer[0..try directory.dir.realPathFile(testing.io, "registry.json", &buffer)];
    for ([_][]const u8{ "tide-table", "dice" }) |name| try testing.expect(isOffered(testing.io, path, name));
    for ([_][]const u8{ "tide", "table", "dice2", "" }) |name| try testing.expect(!isOffered(testing.io, path, name));
    try testing.expect(!isOffered(testing.io, "", "dice"));
}

test "whatever is wrong with the app, nothing is removed and no copy stays" {
    if (!can_run) return error.SkipZigTest;
    const cases = [_]struct { []const u8, []const u8, []const u8 }{
        .{ "sed -i.old 's/^no$/yes/' info/show", "The system needs this package.", "Nothing changed." },
        .{ "printf '1.2-3\\narm64\\n64\\nno\\nyes\\ninstalled\\n' > info/show", "The system needs this package.", "Nothing changed." },
        .{ "printf '1.2-3\\narm64\\n64\\nno\\n\\nhalf-installed\\n' > info/show", "No single package has this app.", "Nothing changed." },
        .{ "cat info/show info/show > both; mv both info/show", "No single package has this app.", "Nothing changed." },
        .{ "echo '' > info/list", "No single package has this app.", "Nothing changed." },
        .{ "stand_in query.sh 'case $1 in --search) echo \"applaunch: $2\";; *) cat info/show;; esac'", "It is part of the stock launcher.", "Nothing changed." },
        .{ "echo /usr/lib/systemd/user/APPLaunch.service >> info/list", "It is part of the stock launcher.", "Nothing changed." },
        .{ "stand_in query.sh 'echo \"tide-table, other: $2\"'", "No single package has this app.", "Nothing changed." },
        .{ "echo \"echo 'Remv tide-tools [1.0]'; echo 'Remv harbour [2.0]'\" >> simulate.sh", "Other packages would go with it.", "tide-tools, harbour" },
        .{ "echo \"for i in 1 2 3 4 5 6; do echo Remv more-\\$i; done\" >> simulate.sh", "Other packages would go with it.", "more-1, more-2, more-3, more-4 and 2 more" },
        .{ "stand_in simulate.sh 'echo Nothing to do.'", "apt wouldn't remove it.", "Nothing changed." },
        .{ "stand_in simulate.sh 'echo E: Something new >&2; exit 100'", "apt failed.", "Something new" },
        .{ "stand_in query.sh 'exit 2'", "No single package has this app.", "Nothing changed." },
        .{ "rm root/opt/tide/link", "A file of the app is missing.", "Nothing was removed, because of /opt/tide/link." },
        .{ "echo changed > root/usr/share/APPLaunch/share/images/tide.png", "A file of the app was changed.", "Nothing was removed, because of /usr/share/APPLaunch/share/images/tide.png." },
        .{ "mkfifo root/opt/tide/pipe; echo /opt/tide/pipe >> info/list", "The app has a file of a rare kind.", "Nothing was removed, because of /opt/tide/pipe." },
        .{ "echo 'diverted by other to: /opt/tide/tide.other' >> info/list", "The app has a file of a rare kind.", "Nothing was removed, because of diverted by other to: /opt/tide/tide.other." },
        .{ "echo /opt/../../secret >> info/list", "The app has a file of a rare kind.", "Nothing was removed, because of /opt/../../secret." },
        .{ "echo ../../../secret >> info/names", "The app has a file of a rare kind.", "Nothing was removed." },
        .{ "stand_in tar.sh 'exit 3'", "The copy didn't work.", "Nothing was removed." },
        .{ "stand_in tar.sh 'printf half'", "The copy didn't work.", "Nothing was removed." },
        .{ "sed -i.old 's/gzip -dc/head -c 2000/' deb.sh", "The copy didn't work.", "Nothing was removed." },
        .{ "sed -i.old 's/gzip -dc/gzip -dc | head -c 4096/' deb.sh", "The copy didn't work.", "Nothing was removed." },
        .{ "sed -i.old 's/^--field).*/--field) printf \"Package: other\\\\nVersion: 1.2-3\\\\nArchitecture: arm64\\\\n\";;/' deb.sh", "The copy is another package.", "Nothing changed." },
        .{ "sed -i.old 's/^--field).*/--field) echo Package: tide-table;;/' deb.sh", "The copy didn't work.", "Nothing was removed." },
        .{ "sed -i.old 's/^--ctrl-tarfile).*/--ctrl-tarfile) echo other;;/' deb.sh", "The copy didn't work.", "Nothing was removed." },
        .{ "chmod 777 root/etc", "Others can change one of its folders.", "Nothing was removed, because of /etc/sudoers.d/tide-table." },
        .{ "mv root/etc/sudoers.d root/rules; ln -s ../rules root/etc/sudoers.d", "Others can change one of its folders.", "Nothing was removed, because of /etc/sudoers.d/tide-table." },
        .{ "stand_in apt.sh 'echo E: Something new >&2; exit 100'", "apt failed.", "Something new" },
        .{ "stand_in apt.sh 'echo E: Could not get lock >&2; exit 100'", "Another apt is running.", "Try again when it has finished." },
    };
    for (cases) |case| {
        try fake.init();
        defer fake.deinit();
        errdefer std.debug.print("after: {s}\n", .{case[0]});
        try fake.shell("touch allowed");
        try fake.shell(case[0]);
        fake.begin(true);
        try runUntilWaiting();
        try expectFailed(case[1], case[2]);
        try testing.expect(fake.has("root/opt/tide/tide") and !fake.has("removed/tide-table"));
        // Its own folder is as it was, whatever apt was asked.
        try testing.expect(std.mem.indexOf(u8, case[0], "apt.sh") != null or !fake.has("apt-commands"));
        try fake.expectNoWork();
    }
}

test "a program that is missing is named" {
    if (!can_run) return error.SkipZigTest;
    const Missing = enum { query, deb, gzip, tar };
    for (std.enums.values(Missing)) |missing| {
        try fake.init();
        defer fake.deinit();
        try fake.shell("touch allowed");
        const none = "qubix-no-such-program";
        switch (missing) {
            .query => fake.tools.query = none,
            .deb => fake.tools.deb = none,
            .gzip => fake.tools.gzip = none,
            .tar => fake.tools.tar = &.{none},
        }
        fake.begin(true);
        try runUntilWaiting();
        try expectFailed("This system has no dpkg or no tar.", "Nothing changed.");
        try fake.expectNoWork();
    }
}

test "the password can be refused, cancelled, or asked for twice" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    fake.begin(true);
    try runUntilWaiting();
    try testing.expectEqual(Phase.locked, test_job.phase);
    test_job.refuse("No Right to Use sudo");
    try expectFailed("sudo refused it.", "No Right to Use sudo. Nothing changed.");
    try fake.expectNoWork();

    fake.begin(true);
    try runUntilWaiting();
    test_job.cancel();
    try testing.expectEqual(Phase.cancelled, test_job.phase);
    try testing.expect(fake.has("root/opt/tide/tide") and !fake.has("removed/tide-table"));
    try fake.expectNoWork();

    // A sudo that refuses also after the password isn't asked for ever.
    fake.begin(true);
    try runUntilWaiting();
    test_job.unlock();
    try runUntilWaiting();
    try expectFailed("sudo refused it.", "sudo: a password is required");

    // It took the password for the copy, and wants it again for apt. The copy is made by then, and
    // goes again when the user leaves.
    fake.begin(true);
    try runUntilWaiting();
    try fake.shell("touch allowed; echo 'rm allowed' >> root-tar.sh; sed -i.old 's/^exit .code/rm allowed; exit $code/' root-tar.sh");
    test_job.unlock();
    try runUntilWaiting();
    try testing.expectEqual(Phase.locked, test_job.phase);
    try testing.expect(fake.has("removed/tide-table/busy"));
    test_job.cancel();
    try testing.expect(fake.has("root/opt/tide/tide") and !fake.has("removed/tide-table"));
    try fake.expectNoWork();
}

test "a folder that changes while the user types the password is noticed before root reads" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    fake.begin(true);
    try runUntilWaiting();
    try testing.expectEqual(Phase.locked, test_job.phase);
    try fake.shell("touch allowed; rm root-commands; chmod 777 root/etc/sudoers.d");
    test_job.unlock();
    try runUntilWaiting();
    try testing.expectEqual(Phase.failed, test_job.phase);
    try testing.expectEqualStrings("Others can change one of its folders.", test_job.message.get());
    try testing.expect(!fake.has("root-commands"));
}

test "a copy stays when apt stops halfway, and goes when the app is still there" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    try fake.shell("touch allowed; stand_in apt.sh 'echo E: Something new >&2; sed s/install.ok.installed/deinstall\\ reinstreq\\ half-installed/ info/stanza > status; exit 100'");
    fake.begin(true);
    try runUntilWaiting();
    try expectFailed("apt failed.", "It is half removed. Its copy stays.");
    test_copies.load(testing.io, &fake.tools, fake.copiesPath());
    try testing.expectEqual(1, test_copies.count);
    try testing.expect(!test_copies.all()[0].is_busy and !fake.has("removed/tide-table/busy"));
}

test "Qubix stops: apt goes on, and the next start puts the copy right" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    const io = testing.io;
    try fake.shell("touch allowed; sed -i.old 's/^if /touch started; while [ ! -e go ]; do sleep 0.02; done; if /' apt.sh");
    fake.begin(true);
    for (0..2000) |_| {
        test_job.step();
        if (fake.has("started")) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    } else return error.TestTimedOut;
    try testing.expectEqual(Phase.running, test_job.phase);
    try testing.expect(!test_job.canCancel());
    test_job.cancel();
    try testing.expectEqual(Phase.running, test_job.phase);
    test_job.leave();
    // The next start, while apt still runs.
    test_copies.load(io, &fake.tools, fake.copiesPath());
    try testing.expectEqual(1, test_copies.count);
    try testing.expect(test_copies.all()[0].is_busy);
    try testing.expectError(error.Busy, deleteCopy(io, fake.copiesPath(), "tide-table"));
    test_job.beginBringBack(io, fake.tools, fake.copiesPath(), &test_copies.all()[0]);
    try expectFailed("apt is still working on it.", "Try again when it has finished.");
    try fake.shell("touch go");
    for (0..2000) |_| {
        test_copies.load(io, &fake.tools, fake.copiesPath());
        try testing.expectEqual(1, test_copies.count);
        if (!test_copies.all()[0].is_busy) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    } else return error.TestTimedOut;
    try testing.expect(!fake.has("root/opt/tide"));
    try fake.expectNoWork();
    try deleteCopy(io, fake.copiesPath(), "tide-table");
    try testing.expectError(error.NoCopy, deleteCopy(io, fake.copiesPath(), "tide-table"));
    try testing.expectError(error.NoCopy, deleteCopy(io, fake.copiesPath(), "../root"));
    try testing.expect(fake.has("root/etc"));
    try fake.expectNoWork();
}

test "apt that ends while the copies are read doesn't take the only copy with it" {
    if (!can_run) return error.SkipZigTest;
    const io = testing.io;
    // apt removes the app, or stops before that. Then the app is there, and nobody needs the copy.
    for ([_]struct { apt: []const u8, is_gone: bool }{ .{ .apt = "", .is_gone = true }, .{ .apt = "touch finished; exit 100; ", .is_gone = false } }) |case| {
        try fake.init();
        defer fake.deinit();
        var script: [300]u8 = undefined;
        try fake.shell(try std.fmt.bufPrint(&script, "touch allowed; sed -i.old 's/^if /touch started; while [ ! -e go ]; do sleep 0.02; done; {s}if /' apt.sh; echo 'touch finished' >> apt.sh", .{case.apt}));
        fake.begin(true);
        for (0..2000) |_| {
            test_job.step();
            if (fake.has("started")) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        } else return error.TestTimedOut;
        test_job.leave();
        // dpkg's list is a pipe here: it gives what was true before, and ends when apt has ended.
        try fake.shell("mkfifo list; ( exec > /dev/null 2>&1 < /dev/null; { cat status; touch go; while [ ! -e finished ]; do sleep 0.02; done; sleep 0.3; } > list ) &");
        var tools = fake.tools;
        tools.status = try std.fs.path.join(fake.arena.allocator(), &.{ fake.path, "list" });
        test_copies.load(io, &tools, fake.copiesPath());
        try testing.expectEqual(1, test_copies.count);
        try testing.expect(test_copies.all()[0].is_busy and fake.has("removed/tide-table/copy.deb"));
        try testing.expectEqual(case.is_gone, !fake.has("root/opt/tide"));
        // The next look knows how it ended.
        test_copies.load(io, &fake.tools, fake.copiesPath());
        try testing.expectEqual(@as(usize, if (case.is_gone) 1 else 0), test_copies.count);
        try testing.expectEqual(case.is_gone, fake.has("removed/tide-table/copy.deb"));
        try testing.expect(!fake.has("removed/tide-table/busy"));
        try fake.expectNoWork();
    }
}

test "a job that stops before apt leaves nothing, and a power cut is cleared at the next start" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    try fake.shell("touch allowed; sed -i.old 's/^if /touch packing; sleep 5; if /' tar.sh");
    fake.begin(true);
    for (0..2000) |_| {
        test_job.step();
        if (fake.has("packing")) break;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    } else return error.TestTimedOut;
    test_job.step();
    try testing.expectEqual(Phase.copying, test_job.phase);
    test_job.leave();
    try testing.expectEqual(Phase.idle, test_job.phase);
    try fake.expectNoWork();
    // What a power cut leaves: files of a job, and a finished copy of an app that is still there.
    try fake.shell("mkdir -p removed/.work/job-7 removed/.work/old-tide-table; touch removed/.work/job-7.log removed/.work/job-7/files.tar");
    test_copies.load(testing.io, &fake.tools, fake.copiesPath());
    try testing.expectEqual(0, test_copies.count);
    try fake.expectNoWork();
}

/// Removes the app of the stand-in and lists its copy.
fn makeCopy() !*const Copy {
    try fake.init();
    try fake.shell("touch allowed");
    fake.begin(true);
    try runUntilWaiting();
    try testing.expectEqual(Phase.done, test_job.phase);
    test_copies.load(testing.io, &fake.tools, fake.copiesPath());
    try testing.expectEqual(1, test_copies.count);
    return &test_copies.list[0];
}

test "a copy that isn't what it was never reaches apt" {
    if (!can_run) return error.SkipZigTest;
    const cases = [_]struct { []const u8, []const u8 }{
        .{ "cd removed/tide-table; size=$(wc -c < copy.deb); head -c $((size - 1)) copy.deb > new; printf x >> new; mv new copy.deb", "The copy is damaged." },
        .{ "echo more >> removed/tide-table/copy.deb", "The copy is damaged." },
        .{ "rm removed/tide-table/info", "There is no copy of the app." },
        .{ "cd removed/tide-table; mv copy.deb real.deb; ln -s real.deb copy.deb", "The copy is damaged." },
        .{ "mv removed/tide-table other; ln -s ../other removed/tide-table", "There is no copy of the app." },
        .{ "rm -r removed/tide-table", "There is no copy of the app." },
        .{ "sed -i.old 's/^--field).*/--field) printf \"Package: other\\\\nVersion: 1.2-3\\\\nArchitecture: arm64\\\\n\";;/' deb.sh", "The copy is another package." },
        .{ "sed -i.old 's/^--field).*/--field) printf \"Package: tide-table\\\\nVersion: 9\\\\nArchitecture: arm64\\\\n\";;/' deb.sh", "The copy is another package." },
        .{ "cp info/stanza status", "It is installed already." },
    };
    for (cases) |case| {
        const copy = try makeCopy();
        defer fake.deinit();
        errdefer std.debug.print("after: {s}\n", .{case[0]});
        try fake.shell("rm apt-commands");
        try fake.shell(case[0]);
        test_job.beginBringBack(testing.io, fake.tools, fake.copiesPath(), copy);
        try runUntilWaiting();
        try expectFailed(case[1], "Nothing changed.");
        try testing.expect(!fake.has("apt-commands"));
        try fake.expectNoWork();
    }
}

test "a copy is checked again after the password, and stays when apt can't install it" {
    if (!can_run) return error.SkipZigTest;
    const copy = try makeCopy();
    defer fake.deinit();
    try fake.shell("rm allowed");
    test_job.beginBringBack(testing.io, fake.tools, fake.copiesPath(), copy);
    try runUntilWaiting();
    try testing.expectEqual(Phase.locked, test_job.phase);
    test_job.cancel();
    try testing.expect(fake.has("removed/tide-table/copy.deb") and !fake.has("removed/tide-table/busy"));

    test_job.beginBringBack(testing.io, fake.tools, fake.copiesPath(), copy);
    try runUntilWaiting();
    try fake.shell("touch allowed; cp removed/tide-table/copy.deb good; echo more >> removed/tide-table/copy.deb");
    test_job.unlock();
    try runUntilWaiting();
    try expectFailed("The copy is damaged.", "Nothing changed.");

    try fake.shell("cp good removed/tide-table/copy.deb; stand_in apt.sh 'echo E: Unable to correct problems, you have held broken packages. >&2; exit 100'");
    test_job.beginBringBack(testing.io, fake.tools, fake.copiesPath(), copy);
    try runUntilWaiting();
    try expectFailed("Packages it needs can't be installed.", "apt can't find them, or they clash.");
    try testing.expect(fake.has("removed/tide-table/copy.deb") and !fake.has("removed/tide-table/busy"));
}

test "folders that aren't whole copies are left out, and an app that is there again is marked" {
    if (!can_run) return error.SkipZigTest;
    _ = try makeCopy();
    defer fake.deinit();
    const damage = [_][]const u8{
        "mkdir removed/empty",
        "cp -R removed/tide-table removed/other-name",
        "cp -R removed/tide-table removed/no-package; rm removed/no-package/copy.deb",
        "mkdir removed/noise; head -c 3000 /dev/urandom > removed/noise/info",
        "mkdir 'removed/Not a package'; echo x > removed/file",
        "ln -s tide-table removed/link",
        "mkdir removed/pipe",
    };
    for (damage) |script| try fake.shell(script);
    var path: [std.fs.max_path_bytes]u8 = undefined;
    var pipes: kit.paths.TestPipes = try .make(testing.io, &.{try std.fmt.bufPrint(&path, "{s}/pipe/" ++ info_name, .{fake.copiesPath()})});
    test_copies.load(testing.io, &fake.tools, fake.copiesPath());
    try pipes.expectNoWait();
    try testing.expectEqual(1, test_copies.count);
    try fake.shell("cp info/stanza status");
    test_copies.load(testing.io, &fake.tools, fake.copiesPath());
    try testing.expect(test_copies.all()[0].is_installed);
    // Without dpkg's list the copies stay as they are.
    try fake.shell("rm status; touch removed/tide-table/busy");
    test_copies.load(testing.io, &fake.tools, fake.copiesPath());
    try testing.expect(test_copies.count == 1 and test_copies.all()[0].is_busy);
}

test "the menu learns of the package, and hostile paths never reach dpkg" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    try fake.shell("mv query.sh real-query.sh; stand_in query.sh 'echo \"$@\" >> queries; exec ./real-query.sh \"$@\"'; chmod 755 query.sh; echo /usr/share/APPLaunch/applications/second.desktop >> info/list");
    var look: Look = .{};
    const hostile = [_][]const u8{ "", "tide-table", "-W", "--showformat=x", "/usr/share/*/tide-table.desktop", "/a[b]", "/a?", "/a\\b", "/a\nb", "/" ++ @as([1100]u8, @splat('a')) };
    for (hostile) |entry| {
        look.start(testing.io, fake.tools, entry, "");
        while (!look.step()) try testing.io.sleep(.fromMilliseconds(2), .awake);
        try testing.expectEqual(null, look.answer());
    }
    try testing.expect(!fake.has("queries"));
    look.start(testing.io, fake.tools, Fake.entry, "");
    try testing.expectEqual(null, look.answer());
    while (!look.step()) try testing.io.sleep(.fromMilliseconds(2), .awake);
    const facts = look.answer().?;
    try testing.expectEqualStrings("tide-table", facts.package.get());
    try testing.expectEqualStrings("arm64", facts.architecture.get());
    try testing.expectEqual(64 << 10, facts.size);
    try testing.expectEqual(1, facts.other_apps);
    look.stop();
    // A menu that closes at once.
    look.start(testing.io, fake.tools, Fake.entry, "");
    look.stop();
    try testing.expectEqual(null, look.answer());
    fake.tools.is_device = false;
    look.start(testing.io, fake.tools, Fake.entry, "");
    while (!look.step()) try testing.io.sleep(.fromMilliseconds(2), .awake);
    try testing.expectEqual(null, look.answer());
}

test "without room for a task nothing is removed, the menu looks again, and the copy is still put right after apt" {
    if (!can_run) return error.SkipZigTest;
    try fake.init();
    defer fake.deinit();
    try fake.shell("touch allowed");
    var threaded: std.Io.Threaded = .init(testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    var look: Look = .{};
    look.start(threaded.io(), fake.tools, Fake.entry, "");
    for (0..3) |_| try testing.expect(!look.step() and look.isRunning());
    try testing.expectEqual(null, look.answer());
    look.io = testing.io;
    while (!look.step()) try testing.io.sleep(.fromMilliseconds(2), .awake);
    const facts = look.answer().?.*;

    test_job.begin(threaded.io(), fake.tools, fake.copiesPath(), .{ .entry = Fake.entry, .name = "Tide Table", .id = "official:tide-table", .keeps_copy = true, .shown = facts });
    try expectFailed("The system is busy. Close some apps.", "Nothing changed.");
    try fake.expectNoWork();
    try testing.expect(!fake.has("apt-commands"));

    // The next try goes on, and the room is gone again when apt has ended.
    fake.begin(true);
    for (0..6000) |_| {
        test_job.step();
        if (test_job.phase == .running) break;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    test_job.io = threaded.io();
    try runUntilWaiting();
    try testing.expectEqual(Phase.done, test_job.phase);
    try testing.expect(fake.has("removed/tide-table/copy.deb") and !fake.has("removed/tide-table/busy"));

    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try installWaveLog(directory.dir, "apps/wave-log");
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const folder = try directory.dir.realPathFileAlloc(testing.io, "apps", arena.allocator());
    const program = try std.fs.path.join(arena.allocator(), &.{ folder, "wave-log", installed.program_name });
    test_job.beginOwn(threaded.io(), folder, .{ .program = program, .name = "wave-log", .title = "Wave Log", .version = versionOf(program) });
    try expectFailed("The system is busy. Close some apps.", "Nothing changed.");
    _ = try directory.dir.statFile(testing.io, "apps/wave-log", .{});
}

/// Installs an app of Qubix in this folder, with a file of its own.
fn installWaveLog(directory: std.Io.Dir, comptime folder: []const u8) !void {
    try directory.createDirPath(testing.io, folder ++ "/data");
    try directory.writeFile(testing.io, .{ .sub_path = folder ++ "/app.conf", .data = "name = wave-log\nlanguage = zig\n" });
    try directory.writeFile(testing.io, .{ .sub_path = folder ++ "/" ++ installed.program_name, .data = "one", .flags = .{ .permissions = .executable_file } });
    try directory.writeFile(testing.io, .{ .sub_path = folder ++ "/data/log", .data = "x" });
}

/// What the question would have been about.
fn versionOf(program: []const u8) ?installed.Version {
    return if (ownAt(testing.io, program)) |own| own.version else null;
}

fn beginWaveLog(apps_folder: []const u8, program: []const u8, version: ?installed.Version) void {
    test_job.beginOwn(testing.io, apps_folder, .{ .program = program, .name = "wave-log", .title = "Wave Log", .version = version });
}

test "an app of Qubix goes with its folder, and nothing outside the apps folder does" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const io = testing.io;
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const root = try directory.dir.realPathFileAlloc(io, ".", arena.allocator());
    const folder = try std.fs.path.join(arena.allocator(), &.{ root, "apps" });
    try installWaveLog(directory.dir, "apps/wave-log");
    try directory.dir.createDirPath(io, "other/app");
    for ([_][]const []const u8{ &.{"app"}, &.{ "apps", "app" }, &.{ "other", "app", "app" }, &.{ "apps", "..", "app" }, &.{ "apps", ".hidden", "app" }, &.{ "apps", "wave-log", "data", "log" } }) |parts| {
        const program = try std.fs.path.join(arena.allocator(), &.{ root, try std.mem.join(arena.allocator(), std.fs.path.sep_str, parts) });
        beginWaveLog(folder, program, versionOf(program));
        try testing.expectEqualStrings("That isn't an installed app.", test_job.message.get());
    }
    const program = try std.fs.path.join(arena.allocator(), &.{ folder, "wave-log", installed.program_name });
    // An interrupted removal left a part of an older one.
    try directory.dir.createDirPath(io, store_work_name ++ "/removed-wave-log/data");
    beginWaveLog(folder, program, versionOf(program));
    try runUntilWaiting();
    try testing.expectEqual(Phase.done, test_job.phase);
    try testing.expectError(error.FileNotFound, directory.dir.statFile(io, "apps/wave-log", .{}));
    try testing.expectError(error.FileNotFound, directory.dir.statFile(io, store_work_name ++ "/removed-wave-log", .{}));
    _ = try directory.dir.statFile(io, "other/app", .{});
    beginWaveLog(folder, program, versionOf(program));
    try runUntilWaiting();
    try expectFailed("It isn't installed any more.", "Nothing changed.");
    if (!can_run) return;
    try directory.dir.symLink(io, "../other/app", "apps/wave-log", .{});
    beginWaveLog(folder, program, versionOf(program));
    try runUntilWaiting();
    try expectFailed("That isn't an installed app.", "Nothing changed.");
    _ = try directory.dir.statFile(io, "other/app", .{});
}

test "what took the place of an app stays, and so does an app behind a linked work folder" {
    if (!can_run) return error.SkipZigTest;
    const io = testing.io;
    const changed = "The folder of the app was changed.";
    // What happens to the folder after the question.
    const Case = enum { other_folder, only_notes, new_conf, new_program, folder_as_program, program_stays_shut, other_name, linked_conf, no_program, long_conf, linked_work };
    for (std.enums.values(Case)) |case| {
        errdefer std.debug.print("after: {t}\n", .{case});
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        var arena: std.heap.ArenaAllocator = .init(testing.allocator);
        defer arena.deinit();
        const root = try directory.dir.realPathFileAlloc(io, ".", arena.allocator());
        const folder = try std.fs.path.join(arena.allocator(), &.{ root, "apps" });
        const program = try std.fs.path.join(arena.allocator(), &.{ folder, "wave-log", installed.program_name });
        try installWaveLog(directory.dir, "apps/wave-log");
        const app = try directory.dir.openDir(io, "apps/wave-log", .{});
        defer app.close(io);
        const asked = versionOf(program);
        switch (case) {
            .other_folder, .only_notes => {
                // The old one stays somewhere, so that the new one can't get its number.
                try directory.dir.rename("apps/wave-log", directory.dir, "old", io);
                if (case == .other_folder) try installWaveLog(directory.dir, "apps/wave-log") else try directory.dir.createDirPath(io, "apps/wave-log");
            },
            // Another version came into the same folder.
            .new_conf => try app.writeFile(io, .{ .sub_path = "app.conf", .data = "name = wave-log\nlanguage = zig\ntitle = New\n" }),
            .new_program => try app.writeFile(io, .{ .sub_path = installed.program_name, .data = "two!", .flags = .{ .permissions = .executable_file } }),
            .folder_as_program => {
                try app.deleteFile(io, installed.program_name);
                try app.createDirPath(io, installed.program_name);
            },
            .program_stays_shut => {
                try app.deleteFile(io, installed.program_name);
                try app.writeFile(io, .{ .sub_path = installed.program_name, .data = "one" });
            },
            .other_name => try app.writeFile(io, .{ .sub_path = "app.conf", .data = "name = tide-log\n" }),
            .linked_conf => {
                try app.rename("app.conf", directory.dir, "app.conf", io);
                try app.symLink(io, "../../app.conf", "app.conf", .{});
            },
            .no_program => try app.deleteFile(io, installed.program_name),
            .long_conf => try app.writeFile(io, .{ .sub_path = "app.conf", .data = "name = wave-log\n#" ++ @as([installed.max_conf]u8, @splat('x')) }),
            .linked_work => {
                try directory.dir.createDirPath(io, "elsewhere/removed-wave-log");
                try directory.dir.symLink(io, "elsewhere", store_work_name, .{});
            },
        }
        try directory.dir.writeFile(io, .{ .sub_path = "apps/wave-log/personal.md", .data = "mine" });
        beginWaveLog(folder, program, asked);
        try runUntilWaiting();
        try expectFailed(if (case == .linked_work) "The work folder is a link." else changed, "Nothing was removed.");
        _ = try directory.dir.statFile(io, "apps/wave-log/personal.md", .{});
        if (case == .linked_work) _ = try directory.dir.statFile(io, "elsewhere/removed-wave-log", .{});
    }
}

test "an app stays while Store works, and goes once it has finished" {
    if (!can_run) return error.SkipZigTest;
    const io = testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const folder = try std.fs.path.join(arena.allocator(), &.{ try directory.dir.realPathFileAlloc(io, ".", arena.allocator()), "apps" });
    const program = try std.fs.path.join(arena.allocator(), &.{ folder, "wave-log", installed.program_name });
    try installWaveLog(directory.dir, "apps/wave-log");
    try directory.dir.createDirPath(io, store_work_name ++ "/unpack-tide-log");
    {
        // The lock belongs to this opening of the folder, so it holds within one program too.
        const store = try holdWork(io, directory.dir);
        defer store.close(io);
        beginWaveLog(folder, program, versionOf(program));
        try runUntilWaiting();
        try expectFailed("Store is working on an app.", "Try again when it has finished.");
        _ = try directory.dir.statFile(io, "apps/wave-log/data/log", .{});
    }
    beginWaveLog(folder, program, versionOf(program));
    try runUntilWaiting();
    try testing.expectEqual(Phase.done, test_job.phase);
    try testing.expectError(error.FileNotFound, directory.dir.statFile(io, "apps/wave-log", .{}));
    // What Store has there is Store's.
    _ = try directory.dir.statFile(io, store_work_name ++ "/unpack-tide-log", .{});
}

test "a folder that was moved aside by mistake goes back, and never over another one" {
    const io = testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_][]const u8{ "apps/notes/personal.md", "apps/notes-2/personal.md" }) |expected| {
        try directory.dir.createDirPath(io, "apps");
        try directory.dir.createDirPath(io, "aside");
        try directory.dir.writeFile(io, .{ .sub_path = "aside/personal.md", .data = "mine" });
        try putBack(io, directory.dir, "aside", directory.dir, "apps/notes");
        _ = try directory.dir.statFile(io, expected, .{});
        try testing.expectError(error.FileNotFound, directory.dir.statFile(io, "aside", .{}));
    }
}

test "a disk without room for the copy says how much it needs" {
    test_job = .{};
    test_job.repacked = .{ .io = testing.io, .arena = undefined, .tools = &test_job.tools, .percent = &test_job.copied, .facts = .{ .size = 40 << 20 } };
    try testing.expectError(error.NoSpaceLeft, test_job.checkSpace(50 << 20));
    try testing.expectEqualStrings("The copy needs 96 MB, but 50 MB is free.", test_job.note.get());
    try test_job.checkSpace(96 << 20);
    try test_job.checkSpace(null);
}

test "every message fits a line of the screen" {
    for ([_]anyerror{
        error.NotTheDevice,   error.NoFolder,               error.NoDpkg,      error.DpkgFailed,   error.NoPackage,   error.Essential,    error.Launcher,
        error.NotRemovable,   error.OthersGo,               error.NoRoot,      error.MissingFile,  error.ChangedFile, error.UnusualFile,  error.UnsafeFolder,
        error.BadCopy,        error.NoCopy,                 error.DamagedCopy, error.WrongPackage, error.Busy,        error.NotInstalled, error.AlreadyInstalled,
        error.NotAnApp,       error.ChangedApp,             error.LinkedWork,  error.StoreBusy,    error.NoSpaceLeft, error.AptFailed,    error.Unexpected,
        error.ChangedPackage, error.ConcurrencyUnavailable,
    }) |problem| {
        const reason = describe(problem);
        try testing.expect(reason.message.len > 0 and reason.message.len <= 38 and reason.note.len <= 38);
    }
}

test "the paths of an official app and of the copies" {
    var environment: std.process.Environ.Map = .init(testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try environment.put("HOME", "/home/pi");
    try testing.expectEqualStrings("/home/pi/.local/share/qubix/removed", folderPath(&environment, &buffer).?);
    try environment.put("QUBIX_DESKTOP_ENTRIES", "/share/launcher");
    try testing.expectEqualStrings("/share/launcher/tide-table.desktop", entryPath(&environment, "official:tide-table", &buffer).?);
    try testing.expectEqual(null, entryPath(&environment, "", &buffer));
}
