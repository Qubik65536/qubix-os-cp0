//! The apps folder: which apps are installed, and installing, updating and removing them so
//! that Home never finds half an app. The work happens in .qubix-store, a folder beside the apps
//! folder on the same disk, and an app moves into the apps folder or out of it with a rename.
//!
//! Every apps folder with the same parent shares the work folder. One Store at a time holds it, with
//! a lock that ends with the program. An app that is replaced or removed goes there as old-<name>, and
//! the file old-<name>.for has the name of the apps folder that it came from. After an interruption it
//! goes back there and nowhere else. A copy without that file, such as one of an older version, stays.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const catalogues = @import("catalogue.zig");
const home = @import("home.zig");
const package = @import("package.zig");
const versions = @import("version.zig");
const Text = kit.Text;

pub const work_name = ".qubix-store";
/// How many apps the list has room for. The folder can have more than Home shows, such as copies made by hand, and all
/// have to be here so that they can be removed.
pub const max_installed = 2 * home.room;
/// The longest path the Store builds inside the work folder, from the parent folder.
const max_path = 160;
/// The same inside the apps folder, which can have any name that the disk takes.
const max_app_path = std.Io.Dir.max_name_bytes + 1 + catalogues.max_name;
/// Entries of the work folder that are looked at after an interruption.
const max_left = 64;
/// How many old copies of an app may wait, such as those of other apps folders.
const max_old = 9;
const old_start = "old-";
/// The ending of the file that says where an old copy came from.
const place_ending = ".for";
/// Home removes apps through the work folder too. It holds the same lock now, but an older Qubix OS took none. What that
/// left is older than this.
const removal_ns = 10 * std.time.ns_per_min;

/// The name of an entry in the work folder.
const Entry = Text(old_start.len + catalogues.max_name + "-9".len + place_ending.len);

/// What a file of an app was when the Store read it.
const Part = struct {
    inode: std.Io.File.INode,
    size: u64,
    modified: i96,

    fn of(stat: std.Io.File.Stat) Part {
        return .{ .inode = stat.inode, .size = stat.size, .modified = stat.mtime.nanoseconds };
    }
};

/// Which app a folder had when the Store read it. An app that was installed anew differs, also when
/// it has the same version.
pub const Seen = struct {
    folder: std.Io.File.INode,
    conf: Part,
    conf_hash: u64,
    /// Null when nothing lies where the program should be.
    program: ?Part,

    fn isSame(self: Seen, other: Seen) bool {
        return std.meta.eql(self, other);
    }
};

pub const App = struct {
    name: Text(catalogues.max_name) = .{},
    /// What its app.conf says, or its name in the way people read it.
    title: Text(catalogues.max_title) = .{},
    /// Empty when its app.conf doesn't say, as for an app that ./qubix installed.
    version: Text(versions.max_length) = .{},
    icon: ?kit.IconBitmap = null,
    /// Home can't start it: its app.conf is too long, or it has no program that runs.
    is_damaged: bool = false,
    /// Null for a picture, which has no folder.
    seen: ?Seen = null,
};

fn byName(_: void, a: App, b: App) bool {
    return std.mem.lessThan(u8, a.name.get(), b.name.get());
}

pub const Installed = struct {
    apps: [max_installed]App = undefined,
    count: usize = 0,

    pub fn list(self: *const Installed) []const App {
        return self.apps[0..self.count];
    }

    pub fn find(self: *const Installed, name: []const u8) ?usize {
        for (self.list(), 0..) |app, index| if (std.mem.eql(u8, app.name.get(), name)) return index;
        return null;
    }
};

/// The title that an app.conf gives, if it is one that can show.
fn titleIn(conf: []const u8) ?[]const u8 {
    const title = package.confValue(conf, "title") orelse return null;
    return if (catalogues.isPlainText(title, catalogues.max_title)) title else null;
}

/// The work folder's path for the download of an app's package, from the parent folder.
pub fn downloadPath(name: []const u8, buffer: *[max_path]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{s}/{s}.tar", .{ work_name, name }) catch unreachable;
}

/// The work folder's path for an app while it is unpacked, from the parent folder.
pub fn unpackPath(name: []const u8, buffer: *[max_path]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{s}/unpack-{s}", .{ work_name, name }) catch unreachable;
}

/// The name of an old copy in the work folder. The first is the one that older versions know.
fn oldEntry(name: []const u8, number: usize) Entry {
    var entry: Entry = .{};
    if (number == 1) entry.print(old_start ++ "{s}", .{name}) else entry.print(old_start ++ "{s}-{d}", .{ name, number });
    return entry;
}

fn placeEntry(old: []const u8) Entry {
    var entry: Entry = .{};
    entry.print("{s}" ++ place_ending, .{old});
    return entry;
}

fn exists(io: std.Io, folder: std.Io.Dir, name: []const u8) bool {
    return if (folder.statFile(io, name, .{ .follow_symlinks = false })) |_| true else |err| err != error.FileNotFound;
}

/// What has the name of an app in the apps folder.
const Occupant = union(enum) {
    nothing,
    /// The app, which the Store may replace and delete.
    app: Seen,
    /// The app, but Home can't start it. It never counts as a newer version of one that works.
    damaged: Seen,
    /// Someone's own folder, a link or a file. The Store leaves it alone.
    other,

    /// Fails unless it is what the user saw: this app, or null for a free place.
    fn expect(self: Occupant, seen: ?Seen) !void {
        switch (self) {
            .nothing => if (seen != null) return error.Changed,
            .app, .damaged => |found| if (!found.isSame(seen orelse return error.Changed)) return error.Changed,
            .other => return error.FolderInTheWay,
        }
    }
};

/// Whether an app.conf is that of the app with this name.
fn isOf(conf: []const u8, name: []const u8) bool {
    return std.mem.eql(u8, package.confValue(conf, "name") orelse return false, name);
}

/// An app in its folder.
const Reading = struct {
    /// Its app.conf. The line that is cut is left out of one that is too long.
    conf: []const u8,
    is_damaged: bool,
    seen: Seen,

    /// No link is followed, as the folder would then be someone's own.
    fn of(io: std.Io, folder: std.Io.Dir, buffer: *[package.max_conf + 1]u8) !Reading {
        const stat = try folder.statFile(io, "app.conf", .{ .follow_symlinks = false });
        if (stat.kind != .file) return error.NoAppConf;
        const all = try folder.readFile(io, "app.conf", buffer);
        const is_long = all.len > package.max_conf;
        const program = try package.programIn(io, folder);
        return .{
            .conf = if (is_long) all[0 .. std.mem.findScalarLast(u8, all, '\n') orelse 0] else all,
            .is_damaged = is_long or program == null or !package.canStart(program.?),
            .seen = .{
                .folder = (try folder.stat(io)).inode,
                .conf = .of(stat),
                .conf_hash = std.hash.Wyhash.hash(0, all),
                .program = if (program) |found| .of(found) else null,
            },
        };
    }
};

/// What has the name of an app at a path. No link is followed, so a link to an app is someone's own.
fn occupantAt(io: std.Io, parent: std.Io.Dir, path: []const u8, name: []const u8) !Occupant {
    const found = parent.statFile(io, path, .{ .follow_symlinks = false }) catch |err| return if (err == error.FileNotFound) .nothing else err;
    if (found.kind != .directory) return .other;
    var folder = try parent.openDir(io, path, .{ .follow_symlinks = false });
    defer folder.close(io);
    var buffer: [package.max_conf + 1]u8 = undefined;
    const found_app = Reading.of(io, folder, &buffer) catch return .other;
    if (!isOf(found_app.conf, name)) return .other;
    return if (found_app.is_damaged) .{ .damaged = found_app.seen } else .{ .app = found_app.seen };
}

/// The work folder while one Store holds it. What an interruption left there is then nobody's.
pub const Work = struct {
    io: std.Io,
    dir: std.Io.Dir,

    /// Gives it back, which happens too when the program ends.
    pub fn close(self: Work) void {
        self.dir.close(self.io);
    }

    fn delete(self: Work, entry: []const u8) void {
        self.dir.deleteTree(self.io, entry) catch |err| std.log.info("can't delete {s}: {t}", .{ entry, err });
    }

    /// The name of the apps folder that an old copy came from, or null when nothing says it.
    fn placeOf(self: Work, old: []const u8, buffer: *[std.Io.Dir.max_name_bytes + 1]u8) ?[]const u8 {
        const name = kit.paths.readFile(self.io, self.dir, placeEntry(old).get(), buffer) catch return null;
        return if (name.len < buffer.len) name else null;
    }

    /// Deletes an app that was moved here. Half of it must never come back, so it loses the name of
    /// an old copy first.
    fn discard(self: Work, old: []const u8, name: []const u8) void {
        var gone: Entry = .{};
        gone.print("gone-{s}", .{name});
        self.delete(gone.get());
        self.dir.rename(old, self.dir, gone.get(), self.io) catch |err| return std.log.info("can't delete {s}: {t}", .{ old, err });
        self.delete(placeEntry(old).get());
        self.delete(gone.get());
    }
};

/// The apps folder and the folder that holds it, where the work folder goes too.
pub const Folders = struct {
    io: std.Io,
    parent: []const u8,
    /// The apps folder's name in the parent folder.
    apps: []const u8,

    pub fn init(io: std.Io, apps_path: []const u8) Folders {
        const trimmed = std.mem.trimEnd(u8, apps_path, "/\\");
        const path = if (trimmed.len == 0) apps_path else trimmed;
        return .{ .io = io, .parent = std.fs.path.dirname(path) orelse ".", .apps = std.fs.path.basename(path) };
    }

    pub fn openParent(self: Folders) !std.Io.Dir {
        return std.Io.Dir.cwd().openDir(self.io, self.parent, .{});
    }

    /// The path of an app from the parent folder. It fails only when no folder can have the name of the apps folder.
    fn appPath(self: Folders, name: []const u8, buffer: *[max_app_path]u8) error{NameTooLong}![]const u8 {
        return std.fmt.bufPrint(buffer, "{s}/{s}", .{ self.apps, name }) catch error.NameTooLong;
    }

    /// What has the name of an app now.
    fn occupantIn(self: Folders, parent: std.Io.Dir, name: []const u8) !Occupant {
        var path: [max_app_path]u8 = undefined;
        return occupantAt(self.io, parent, try self.appPath(name, &path), name);
    }

    /// How many installed apps Home shows, without the one of this name. The others are counted in the folder, as
    /// Home also shows apps whose names the Store doesn't take.
    fn othersOnHome(self: Folders, parent: std.Io.Dir, name: []const u8) !usize {
        var folder = parent.openDir(self.io, self.apps, .{ .iterate = true }) catch |err| return if (err == error.FileNotFound) 0 else err;
        defer folder.close(self.io);
        var count: usize = 0;
        var entries = folder.iterate();
        while (try entries.next(self.io)) |entry| {
            if (entry.kind != .directory or std.mem.eql(u8, entry.name, name) or home.isTaken(entry.name)) continue;
            const found = occupantAt(self.io, folder, entry.name, entry.name) catch continue;
            if (found == .app) count += 1;
        }
        return count;
    }

    /// Fails unless Home would show the app, and its place is as the user saw it: with this app, or null for a free one.
    fn checkIn(self: Folders, parent: std.Io.Dir, name: []const u8, seen: ?Seen) !void {
        if (home.isTaken(name)) return error.NameTaken;
        const found = try self.occupantIn(parent, name);
        try found.expect(seen);
        // One that works is on Home already. A damaged one isn't.
        if (found != .app and try self.othersOnHome(parent, name) >= home.room) return error.HomeIsFull;
    }

    /// Whether an app may be installed or replaced now. The Store asks this before a download, and again before the move.
    pub fn check(self: Folders, name: []const u8, seen: ?Seen) !void {
        var parent = try self.openParent();
        defer parent.close(self.io);
        try self.checkIn(parent, name, seen);
    }

    fn readApp(io: std.Io, folder: std.Io.Dir, name: []const u8) !App {
        var buffer: [package.max_conf + 1]u8 = undefined;
        const found = try Reading.of(io, folder, &buffer);
        if (!isOf(found.conf, name)) return error.WrongApp;
        var title: [catalogues.max_title]u8 = undefined;
        var app: App = .{ .name = .init(name), .title = .init(titleIn(found.conf) orelse kit.appTitle(name, &title)), .is_damaged = found.is_damaged, .seen = found.seen };
        if (package.confValue(found.conf, "version")) |version| {
            if (versions.isValid(version)) app.version.set(version);
        }
        if (kit.paths.readFile(io, folder, "icon.txt", &buffer)) |text| {
            app.icon = kit.IconBitmap.parse(text) catch null;
        } else |_| {}
        return app;
    }

    /// Reads the apps folder, by name. Folders without the app.conf of an app of that name are
    /// left out: the Store neither replaces nor removes them. A folder that isn't there has no apps. One
    /// that can't be read is an error, and leaves the list as it was.
    pub fn load(self: Folders, installed: *Installed) !void {
        var found: Installed = .{};
        read: {
            var parent = self.openParent() catch |err| if (err == error.FileNotFound) break :read else return err;
            defer parent.close(self.io);
            var folder = parent.openDir(self.io, self.apps, .{ .iterate = true }) catch |err| if (err == error.FileNotFound) break :read else return err;
            defer folder.close(self.io);
            var entries = folder.iterate();
            while (try entries.next(self.io)) |entry| {
                if (entry.kind != .directory or !catalogues.isValidName(entry.name)) continue;
                if (found.count == max_installed) {
                    std.log.info("the list has {d} apps, so others in the apps folder are left out", .{max_installed});
                    break;
                }
                var app_folder = folder.openDir(self.io, entry.name, .{}) catch |err| {
                    std.log.info("can't read {s}: {t}", .{ entry.name, err });
                    continue;
                };
                defer app_folder.close(self.io);
                found.apps[found.count] = readApp(self.io, app_folder, entry.name) catch continue;
                found.count += 1;
            }
        }
        std.mem.sort(App, found.apps[0..found.count], {}, byName);
        installed.* = found;
    }

    /// Holds the work folder, or fails with error.StoreIsBusy when another Store has it.
    fn hold(self: Folders, parent: std.Io.Dir) !Work {
        // What is in the work folder gets deleted, so it must not lead to someone's own folder.
        if ((try parent.statFile(self.io, work_name, .{ .follow_symlinks = false })).kind != .directory) return error.NotDir;
        const work: Work = .{ .io = self.io, .dir = try parent.openDir(self.io, work_name, .{ .iterate = true, .follow_symlinks = false }) };
        errdefer work.close();
        // The lock is on the folder itself, so no file for it can be deleted. Windows has none for a
        // folder, and there Qubix is only tried out.
        if (builtin.os.tag == .windows) return work;
        const itself: std.Io.File = .{ .handle = work.dir.handle, .flags = .{ .nonblocking = false } };
        const is_held = itself.tryLock(self.io, .exclusive) catch |err| if (err == error.FileLocksUnsupported) true else return err;
        if (!is_held) return error.StoreIsBusy;
        return work;
    }

    /// Puts an old copy back into the apps folder. If it can't go now, it waits.
    fn putBack(self: Folders, parent: std.Io.Dir, work: Work, old: []const u8, name: []const u8) void {
        var buffer: [max_app_path]u8 = undefined;
        const app = self.appPath(name, &buffer) catch |err| return std.log.info("can't put {s} back: {t}", .{ name, err });
        work.dir.rename(old, parent, app, self.io) catch |err| return std.log.info("can't put {s} back: {t}", .{ name, err });
        work.delete(placeEntry(old).get());
    }

    /// Whether what has moved into the work folder is what the user saw.
    fn checkMoved(self: Folders, work: Work, old: []const u8, name: []const u8, seen: ?Seen) !void {
        try (try occupantAt(self.io, work.dir, old, name)).expect(seen);
    }

    /// Moves the app out of the apps folder, and says before from where. Returns its name in the work
    /// folder, or null when the place was free. What isn't as the user saw it stays.
    fn moveOut(self: Folders, parent: std.Io.Dir, work: Work, name: []const u8, seen: ?Seen) !?Entry {
        var buffer: [max_app_path]u8 = undefined;
        const app = try self.appPath(name, &buffer);
        try (try occupantAt(self.io, parent, app, name)).expect(seen);
        if (seen == null) return null;
        // An old copy that waits for another apps folder keeps its name.
        const old = for (1..max_old + 1) |number| {
            const entry = oldEntry(name, number);
            if (!exists(self.io, work.dir, entry.get())) break entry;
        } else return error.TooManyOldCopies;
        const place = placeEntry(old.get());
        {
            const file = try work.dir.createFile(self.io, place.get(), .{});
            defer file.close(self.io);
            errdefer work.delete(place.get());
            try file.writeStreamingAll(self.io, self.apps);
            try file.sync(self.io);
        }
        parent.rename(app, work.dir, old.get(), self.io) catch |err| {
            work.delete(place.get());
            return if (err == error.FileNotFound) error.Changed else err;
        };
        // Something else can have taken the name right before the rename.
        self.checkMoved(work, old.get(), name, seen) catch |err| {
            self.putBack(parent, work, old.get(), name);
            return err;
        };
        return old;
    }

    /// Finishes with an old copy that an interruption left. It goes back to the apps folder that it
    /// came from if the app is missing there. It waits while the app there is damaged, as it may be
    /// the last one that works. Without a word on where it came from, it stays.
    fn settleOld(self: Folders, parent: std.Io.Dir, work: Work, old: []const u8) !void {
        var place_buffer: [std.Io.Dir.max_name_bytes + 1]u8 = undefined;
        const place = work.placeOf(old, &place_buffer) orelse return error.UnknownPlace;
        if (!std.mem.eql(u8, place, self.apps)) return error.OtherPlace;
        var conf_buffer: [package.max_conf + 1]u8 = undefined;
        const conf = conf: {
            var folder = try work.dir.openDir(self.io, old, .{ .follow_symlinks = false });
            defer folder.close(self.io);
            break :conf (try Reading.of(self.io, folder, &conf_buffer)).conf;
        };
        const name = package.confValue(conf, "name") orelse return error.WrongApp;
        if (!catalogues.isValidName(name) or !std.mem.startsWith(u8, old[old_start.len..], name)) return error.WrongApp;
        switch (try self.occupantIn(parent, name)) {
            // The new one had moved in before the interruption.
            .app => work.discard(old, name),
            .damaged => return error.DamagedApp,
            .other => return error.FolderInTheWay,
            .nothing => {
                parent.createDirPath(self.io, self.apps) catch {};
                self.putBack(parent, work, old, name);
            },
        }
    }

    /// The same for every old copy of one app.
    fn settleOldOnes(self: Folders, parent: std.Io.Dir, work: Work, name: []const u8) void {
        for (1..max_old + 1) |number| {
            const old = oldEntry(name, number);
            if (!exists(self.io, work.dir, old.get())) continue;
            self.settleOld(parent, work, old.get()) catch |err| std.log.info("{s} stays: {t}", .{ old.get(), err });
        }
    }

    /// Whether an entry of the work folder is of no use once nobody works there.
    fn isLeftover(io: std.Io, work: Work, name: []const u8) bool {
        if (std.mem.startsWith(u8, name, "unpack-") or std.mem.startsWith(u8, name, "gone-") or std.mem.endsWith(u8, name, ".tar")) return true;
        if (std.mem.startsWith(u8, name, old_start) and std.mem.endsWith(u8, name, place_ending)) return !exists(io, work.dir, name[0 .. name.len - place_ending.len]);
        if (!std.mem.startsWith(u8, name, "removed-")) return false;
        const stat = work.dir.statFile(io, name, .{ .follow_symlinks = false }) catch return false;
        return std.Io.Clock.real.now(io).nanoseconds - stat.ctime.nanoseconds > removal_ns;
    }

    fn sweep(self: Folders, parent: std.Io.Dir, work: Work) void {
        // Read first, then change: a folder shouldn't change while it is read.
        var names: [max_left]Text(64) = undefined;
        var count: usize = 0;
        var entries = work.dir.iterate();
        while (entries.next(self.io) catch null) |entry| {
            if (count == names.len) break;
            // The Store makes no longer name.
            if (entry.name.len > 64) continue;
            names[count] = .init(entry.name);
            count += 1;
        }
        for (names[0..count]) |*text| {
            const name = text.get();
            if (isLeftover(self.io, work, name)) {
                work.delete(name);
            } else if (std.mem.startsWith(u8, name, old_start) and !std.mem.endsWith(u8, name, place_ending)) {
                self.settleOld(parent, work, name) catch |err| std.log.info("{s} stays: {t}", .{ name, err });
            }
        }
    }

    /// Finishes what an interruption left in the work folder. An app that was being replaced goes
    /// back if its folder is missing. Downloads, unpacked folders and removed apps go. While another
    /// Store works there, nothing happens.
    pub fn recover(self: Folders) void {
        var parent = self.openParent() catch return;
        defer parent.close(self.io);
        const work = self.hold(parent) catch |err| return if (err != error.FileNotFound) std.log.info("the work folder stays as it is: {t}", .{err});
        defer work.close();
        self.sweep(parent, work);
    }

    /// Makes the work folder, holds it for a job and clears what an interruption left there. The job
    /// closes it.
    pub fn prepare(self: Folders) !Work {
        try std.Io.Dir.cwd().createDirPath(self.io, self.parent);
        var parent = try self.openParent();
        defer parent.close(self.io);
        try parent.createDirPath(self.io, work_name);
        const work = try self.hold(parent);
        errdefer work.close();
        try parent.createDirPath(self.io, self.apps);
        self.sweep(parent, work);
        return work;
    }

    /// Moves an unpacked app into the apps folder, in place of the one that the user saw there, or null for a
    /// free place. The old one moves out first, and comes back if the new one can't move in. Whatever else is
    /// there now stays.
    pub fn commit(self: Folders, work: Work, name: []const u8, seen: ?Seen) !void {
        var parent = try self.openParent();
        defer parent.close(self.io);
        try parent.createDirPath(self.io, self.apps);
        var app_buffer: [max_app_path]u8 = undefined;
        const app = try self.appPath(name, &app_buffer);
        // It looks at the folder again, as the download took a while.
        try self.checkIn(parent, name, seen);
        const old = try self.moveOut(parent, work, name, seen);
        var new_buffer: [max_path]u8 = undefined;
        parent.rename(unpackPath(name, &new_buffer), parent, app, self.io) catch |err| {
            if (old) |entry| self.putBack(parent, work, entry.get(), name);
            return if (err == error.DirNotEmpty or err == error.PathAlreadyExists) error.Changed else err;
        };
        if (old) |entry| work.discard(entry.get(), name);
        // One that waited behind a damaged app has no use now.
        self.settleOldOnes(parent, work, name);
    }

    /// Moves the app that the user saw out of the apps folder, then deletes it. A folder that isn't the
    /// app stays, and so does the app when it was installed anew meanwhile. Returns whether the version
    /// before a damaged app is back.
    pub fn remove(self: Folders, name: []const u8, seen: Seen) !bool {
        if (!catalogues.isValidName(name)) return error.BadName;
        var parent = try self.openParent();
        defer parent.close(self.io);
        const found = try self.occupantIn(parent, name);
        if (found == .nothing) return error.NotInstalled;
        try found.expect(seen);
        try parent.createDirPath(self.io, work_name);
        const work = try self.hold(parent);
        defer work.close();
        // An old copy of an app that works must not come back.
        self.settleOldOnes(parent, work, name);
        const old = (try self.moveOut(parent, work, name, seen)).?;
        work.discard(old.get(), name);
        self.settleOldOnes(parent, work, name);
        return (self.occupantIn(parent, name) catch .nothing) == .app;
    }
};

/// Writes an app's folder as ./qubix install would, with a version.
pub fn testInstall(io: std.Io, folder: std.Io.Dir, path: []const u8, version: ?[]const u8) !void {
    var buffer: [128]u8 = undefined;
    try folder.createDirPath(io, path);
    var app = try folder.openDir(io, path, .{});
    defer app.close(io);
    var name = std.fs.path.basename(path);
    for ([_][]const u8{ "unpack-", "old-" }) |start| name = std.mem.cutPrefix(u8, name, start) orelse name;
    const conf = if (version) |known|
        try std.fmt.bufPrint(&buffer, "name = {s}\nversion = {s}\n", .{ name, known })
    else
        try std.fmt.bufPrint(&buffer, "name = {s}\n", .{name});
    try app.writeFile(io, .{ .sub_path = "app.conf", .data = conf });
    try app.writeFile(io, .{ .sub_path = "app", .data = "#!/bin/sh\n", .flags = .{ .permissions = .executable_file } });
}

/// Which app the Store sees in the apps folder, or null for a free place.
fn testSeen(folders: Folders, name: []const u8) !?Seen {
    var installed: Installed = .{};
    try folders.load(&installed);
    return installed.apps[installed.find(name) orelse return null].seen;
}

fn testRemove(folders: Folders, name: []const u8) !bool {
    return folders.remove(name, (try testSeen(folders, name)) orelse return error.NotInstalled);
}

/// An old copy as an interrupted update of an apps folder leaves it.
fn testOld(io: std.Io, folder: std.Io.Dir, old: []const u8, place: []const u8) !void {
    var buffer: [128]u8 = undefined;
    try testInstall(io, folder, try std.fmt.bufPrint(&buffer, work_name ++ "/{s}", .{old}), "1.0.0");
    try folder.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&buffer, work_name ++ "/{s}" ++ place_ending, .{old}), .data = place });
}

fn testFolders(directory: *std.testing.TmpDir, buffer: []u8) !Folders {
    const length = try directory.dir.realPath(std.testing.io, buffer);
    const apps = try std.fmt.bufPrint(buffer[length..], "{s}/apps", .{buffer[0..length]});
    return .init(std.testing.io, apps);
}

test "the apps folder is read by name, with versions and without stray folders" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try testInstall(io, directory.dir, "apps/wave-log", "1.2.0");
    try testInstall(io, directory.dir, "apps/christmas-tree", null);
    try directory.dir.createDirPath(io, "apps/no-conf");
    try directory.dir.createDirPath(io, "apps/.hidden");
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    var installed: Installed = .{};
    try folders.load(&installed);
    try std.testing.expectEqual(2, installed.count);
    try std.testing.expectEqualStrings("christmas-tree", installed.apps[0].name.get());
    try std.testing.expectEqualStrings("Christmas Tree", installed.apps[0].title.get());
    try std.testing.expectEqualStrings("", installed.apps[0].version.get());
    try std.testing.expectEqualStrings("1.2.0", installed.apps[1].version.get());
}

test "an app whose icon is a pipe is listed without one" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try testInstall(io, directory.dir, "apps/wave-log", "1.2.0");
    var paths: [2][1024]u8 = undefined;
    var pipes: kit.paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&paths[0], ".zig-cache/tmp/{s}/apps/wave-log/icon.txt", .{directory.sub_path})});
    var installed: Installed = .{};
    try (try testFolders(&directory, &paths[1])).load(&installed);
    try pipes.expectNoWait();
    try std.testing.expectEqual(1, installed.count);
    try std.testing.expectEqual(null, installed.apps[0].icon);
}

test "commit replaces an app, and remove takes it out, leaving no work behind" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    {
        const work = try folders.prepare();
        defer work.close();
        try testInstall(io, directory.dir, "apps/pocket-timer", "1.0.0");
        try testInstall(io, directory.dir, ".qubix-store/unpack-pocket-timer", "1.1.0");
        try folders.commit(work, "pocket-timer", try testSeen(folders, "pocket-timer"));
    }
    var installed: Installed = .{};
    try folders.load(&installed);
    try std.testing.expectEqualStrings("1.1.0", installed.apps[0].version.get());
    const seen = installed.apps[0].seen.?;
    try std.testing.expect(!try folders.remove("pocket-timer", seen));
    try folders.load(&installed);
    try std.testing.expectEqual(0, installed.count);
    try std.testing.expectError(error.NotInstalled, folders.remove("pocket-timer", seen));
    var work = try directory.dir.openDir(io, ".qubix-store", .{ .iterate = true });
    defer work.close(io);
    var entries = work.iterate();
    try std.testing.expect(try entries.next(io) == null);
}

test "a folder that isn't the app is neither moved nor deleted" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    // Someone's project, an app of another name, a link to a real app, and a file.
    try directory.dir.createDirPath(io, "apps/project");
    try directory.dir.writeFile(io, .{ .sub_path = "apps/project/thesis.txt", .data = "years of work" });
    try directory.dir.createDirPath(io, "apps/renamed");
    try directory.dir.writeFile(io, .{ .sub_path = "apps/renamed/app.conf", .data = "name = another\n" });
    try testInstall(io, directory.dir, "linked", "1.0.0");
    try directory.dir.symLink(io, "../linked", "apps/linked", .{ .is_directory = true });
    try directory.dir.writeFile(io, .{ .sub_path = "apps/file", .data = "" });
    try testInstall(io, directory.dir, "apps/wave-log", "1.0.0");
    const seen = (try testSeen(folders, "wave-log")).?;
    var buffer: [64]u8 = undefined;
    for ([_][]const u8{ "project", "renamed", "linked", "file" }) |name| {
        try std.testing.expectError(error.FolderInTheWay, folders.check(name, null));
        {
            const work = try folders.prepare();
            defer work.close();
            try testInstall(io, directory.dir, try std.fmt.bufPrint(&buffer, ".qubix-store/unpack-{s}", .{name}), "2.0.0");
            try std.testing.expectError(error.FolderInTheWay, folders.commit(work, name, null));
        }
        try std.testing.expectError(error.FolderInTheWay, folders.remove(name, seen));
        _ = try directory.dir.statFile(io, try std.fmt.bufPrint(&buffer, "apps/{s}", .{name}), .{ .follow_symlinks = false });
    }
    try std.testing.expectEqualStrings("years of work", try directory.dir.readFile(io, "apps/project/thesis.txt", &buffer));
    _ = try directory.dir.statFile(io, "linked/app", .{});
    var installed: Installed = .{};
    try folders.load(&installed);
    try std.testing.expectEqual(1, installed.count);
    try folders.check("nothing-here", null);
}

test "removing an app follows no link, and an interrupted removal ends at the next start" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try directory.dir.createDirPath(io, "pictures");
    try directory.dir.writeFile(io, .{ .sub_path = "pictures/cat.txt", .data = "" });
    try testInstall(io, directory.dir, "apps/wave-log", "1.0.0");
    try directory.dir.symLink(io, "../../pictures", "apps/wave-log/pictures", .{ .is_directory = true });
    try std.testing.expect(!try testRemove(folders, "wave-log"));
    _ = try directory.dir.statFile(io, "pictures/cat.txt", .{});
    // Half of an app that was being deleted has no app.conf any more, and must not come back.
    try directory.dir.createDirPath(io, ".qubix-store/gone-wave-log");
    try directory.dir.writeFile(io, .{ .sub_path = ".qubix-store/gone-wave-log/app", .data = "" });
    folders.recover();
    try folders.check("wave-log", null);
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, ".qubix-store/gone-wave-log", .{}));
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "apps/wave-log", .{}));
    // A work folder that is a link is not used, as everything in it would be deleted.
    try directory.dir.deleteTree(io, ".qubix-store");
    try directory.dir.symLink(io, "pictures", ".qubix-store", .{ .is_directory = true });
    folders.recover();
    try std.testing.expectError(error.NotDir, folders.prepare());
    _ = try directory.dir.statFile(io, "pictures/cat.txt", .{});
}

test "an old copy waits while someone's folder has the app's name" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try testOld(io, directory.dir, "old-pocket-timer", "apps");
    try directory.dir.createDirPath(io, "apps/pocket-timer");
    folders.recover();
    _ = try directory.dir.statFile(io, ".qubix-store/old-pocket-timer/app", .{});
}

test "an app moved out by an interrupted update comes back" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try directory.dir.createDirPath(io, "apps");
    try testOld(io, directory.dir, "old-pocket-timer", "apps");
    try testInstall(io, directory.dir, ".qubix-store/unpack-pocket-timer", "1.1.0");
    try directory.dir.writeFile(io, .{ .sub_path = ".qubix-store/pocket-timer.tar", .data = "part" });
    folders.recover();
    var installed: Installed = .{};
    try folders.load(&installed);
    try std.testing.expectEqualStrings("1.0.0", installed.apps[0].version.get());
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, ".qubix-store/pocket-timer.tar", .{}));
}

test "an app that can't come back yet is kept" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try testOld(io, directory.dir, "old-pocket-timer", "apps");
    // A file where the apps folder should be, so nothing can move there.
    try directory.dir.writeFile(io, .{ .sub_path = "apps", .data = "" });
    folders.recover();
    _ = try directory.dir.statFile(io, ".qubix-store/old-pocket-timer/app", .{});
    var installed: Installed = .{};
    // It isn't a folder without apps, so the list from before stays.
    installed.count = 3;
    try std.testing.expectError(error.NotDir, folders.load(&installed));
    try std.testing.expectEqual(3, installed.count);
    try directory.dir.deleteFile(io, "apps");
    folders.recover();
    try folders.load(&installed);
    try std.testing.expectEqual(1, installed.count);
}

/// The folders of a second apps folder beside the first one.
fn beside(folders: Folders, apps: []const u8) Folders {
    return .{ .io = folders.io, .parent = folders.parent, .apps = apps };
}

test "an apps folder with a long name works like any other" {
    const io = std.testing.io;
    // The longest that Linux and macOS take, in Latin and in Chinese, and one whose path to an app once was too long.
    const names = [_][]const u8{ &@as([155]u8, @splat('a')), &@as([156]u8, @splat('a')), &@as([255]u8, @splat('a')), std.mem.asBytes(&@as([52][3]u8, @splat("\u{5e94}".*))), std.mem.asBytes(&@as([85][3]u8, @splat("\u{5e94}".*))) };
    for (names) |name| {
        errdefer std.debug.print("{d} bytes\n", .{name.len});
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const dir = directory.dir;
        var path: [1024]u8 = undefined;
        const folders = beside(try testFolders(&directory, &path), name);
        // An interrupted update goes back.
        try testOld(io, dir, "old-test", name);
        folders.recover();
        const first = (try testSeen(folders, "test")).?;
        try std.testing.expectError(error.FileNotFound, dir.statFile(io, ".qubix-store/old-test", .{}));
        {
            const work = try folders.prepare();
            defer work.close();
            // There is no new version to move in, so the old one comes back.
            try std.testing.expectError(error.FileNotFound, folders.commit(work, "test", first));
            try folders.check("test", first);
            try testInstall(io, dir, ".qubix-store/unpack-test", "2.0.0");
            try folders.commit(work, "test", first);
            try testInstall(io, dir, ".qubix-store/unpack-wave-log", "1.0.0");
            try folders.commit(work, "wave-log", null);
        }
        var installed: Installed = .{};
        try folders.load(&installed);
        try std.testing.expectEqual(2, installed.count);
        try std.testing.expectEqualStrings("2.0.0", installed.apps[0].version.get());
        try std.testing.expect(!try testRemove(folders, "test"));
        try folders.load(&installed);
        try std.testing.expectEqual(1, installed.count);
    }
}

test "a name that no folder can have is an error, and nothing moves" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = beside(try testFolders(&directory, &path), &@as([4000]u8, @splat('a')));
    try testOld(io, directory.dir, "old-test", "apps");
    folders.recover();
    try std.testing.expectError(error.NameTooLong, folders.check("test", null));
    // This error is the system's own, and Windows calls such a name a bad one.
    try std.testing.expectError(if (builtin.os.tag == .windows) error.BadPathName else error.NameTooLong, folders.prepare());
    _ = try directory.dir.statFile(io, ".qubix-store/old-test/app", .{});
}

test "an old copy whose origin is a pipe stays, and the others go back" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    var paths: [2][1024]u8 = undefined;
    const folders = try testFolders(&directory, &paths[0]);
    try testOld(io, dir, "old-pocket-timer", "apps");
    try testInstall(io, dir, ".qubix-store/old-tide-table", "1.0.0");
    try testInstall(io, dir, ".qubix-store/old-wave-log", "1.0.0");
    var pipes: kit.paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&paths[1], ".zig-cache/tmp/{s}/.qubix-store/old-tide-table.for", .{directory.sub_path})});
    try dir.symLink(io, "old-tide-table.for", ".qubix-store/old-wave-log.for", .{});
    folders.recover();
    try pipes.expectNoWait();
    var installed: Installed = .{};
    try folders.load(&installed);
    try std.testing.expectEqual(1, installed.count);
    try std.testing.expectEqualStrings("pocket-timer", installed.apps[0].name.get());
    _ = try dir.statFile(io, ".qubix-store/old-tide-table/app", .{});
    _ = try dir.statFile(io, ".qubix-store/old-wave-log/app", .{});
}

test "an old copy goes back only to the apps folder that it came from" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    const other = beside(folders, "apps-b");
    try dir.createDirPath(io, "apps");
    try dir.createDirPath(io, "apps-b");
    try testOld(io, dir, "old-pocket-timer", "apps");
    // One of an older version, which didn't write down where it came from.
    try testInstall(io, dir, ".qubix-store/old-wave-log", "1.0.0");
    other.recover();
    try std.testing.expectError(error.FileNotFound, dir.statFile(io, "apps-b/pocket-timer", .{}));
    _ = try dir.statFile(io, ".qubix-store/old-pocket-timer/app", .{});

    // The other folder has that app too, and replaces and removes its own, twice.
    try testInstall(io, dir, "apps-b/pocket-timer", "1.0.0");
    {
        const work = try other.prepare();
        defer work.close();
        try testInstall(io, dir, ".qubix-store/unpack-pocket-timer", "2.0.0");
        try other.commit(work, "pocket-timer", try testSeen(other, "pocket-timer"));
    }
    try std.testing.expect(!try testRemove(other, "pocket-timer"));
    _ = try dir.statFile(io, ".qubix-store/old-pocket-timer/app", .{});

    folders.recover();
    var installed: Installed = .{};
    try folders.load(&installed);
    try std.testing.expectEqual(1, installed.count);
    try std.testing.expectEqualStrings("1.0.0", installed.apps[0].version.get());
    _ = try dir.statFile(io, ".qubix-store/old-wave-log/app", .{});
    for ([_][]const u8{ "old-pocket-timer", "old-pocket-timer.for" }) |name| {
        var buffer: [64]u8 = undefined;
        try std.testing.expectError(error.FileNotFound, dir.statFile(io, try std.fmt.bufPrint(&buffer, ".qubix-store/{s}", .{name}), .{}));
    }
}

test "a second old copy goes back under the name of its app" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try testOld(io, dir, "old-pocket-timer", "elsewhere");
    try testInstall(io, dir, "apps/pocket-timer", "1.0.0");
    // An update stops right after the app moved out.
    {
        var parent = try folders.openParent();
        defer parent.close(io);
        const work = try folders.prepare();
        defer work.close();
        const old = (try folders.moveOut(parent, work, "pocket-timer", try testSeen(folders, "pocket-timer"))).?;
        try std.testing.expectEqualStrings("old-pocket-timer-2", old.get());
    }
    try std.testing.expectError(error.FileNotFound, dir.statFile(io, "apps/pocket-timer", .{}));
    folders.recover();
    _ = try dir.statFile(io, "apps/pocket-timer/app", .{});
    _ = try dir.statFile(io, ".qubix-store/old-pocket-timer/app", .{});
}

test "the work of another Store is never swept" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    const other = beside(folders, "apps-b");
    try testInstall(io, dir, "apps/wave-log", "1.0.0");
    const work = try other.prepare();
    try dir.writeFile(io, .{ .sub_path = ".qubix-store/pocket-timer.tar", .data = "part" });
    try testInstall(io, dir, ".qubix-store/unpack-pocket-timer", "1.1.0");
    folders.recover();
    try std.testing.expectError(error.StoreIsBusy, folders.prepare());
    try std.testing.expectError(error.StoreIsBusy, testRemove(folders, "wave-log"));
    _ = try dir.statFile(io, "apps/wave-log/app", .{});
    try other.commit(work, "pocket-timer", null);
    _ = try dir.statFile(io, ".qubix-store/pocket-timer.tar", .{});
    work.close();
    // An older Home works there without a lock, so what it moved in just now stays. So does what nobody knows.
    try testInstall(io, dir, ".qubix-store/removed-wave-log", null);
    try dir.writeFile(io, .{ .sub_path = ".qubix-store/notes", .data = "" });
    folders.recover();
    try std.testing.expectError(error.FileNotFound, dir.statFile(io, ".qubix-store/pocket-timer.tar", .{}));
    _ = try dir.statFile(io, ".qubix-store/removed-wave-log/app", .{});
    _ = try dir.statFile(io, ".qubix-store/notes", .{});
    try std.testing.expect(!try testRemove(folders, "wave-log"));
}

test "only the app that was seen is removed" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try testInstall(io, dir, "apps/wave-log", "1.0.0");
    const seen = (try testSeen(folders, "wave-log")).?;
    // Installed anew, with the same version.
    try dir.rename("apps/wave-log", dir, "first", io);
    try testInstall(io, dir, "apps/wave-log", "1.0.0");
    try std.testing.expectError(error.Changed, folders.remove("wave-log", seen));
    // Someone's folder has the name.
    try dir.deleteTree(io, "apps/wave-log");
    try dir.createDirPath(io, "apps/wave-log");
    try dir.writeFile(io, .{ .sub_path = "apps/wave-log/personal.md", .data = "mine" });
    try std.testing.expectError(error.FolderInTheWay, folders.remove("wave-log", seen));
    // Its app.conf is a link to that of an app.
    try dir.symLink(io, "../../first/app.conf", "apps/wave-log/app.conf", .{});
    try std.testing.expectError(error.FolderInTheWay, folders.remove("wave-log", seen));
    _ = try dir.statFile(io, "apps/wave-log/personal.md", .{});
    try dir.deleteTree(io, "apps/wave-log");
    try dir.rename("first", dir, "apps/wave-log", io);
    try std.testing.expect(!try folders.remove("wave-log", seen));
    try folders.check("wave-log", null);
}

test "only what was seen is replaced, and a free place must still be free" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try testInstall(io, dir, "apps/wave-log", "1.0.0");
    const seen = (try testSeen(folders, "wave-log")).?;
    const work = try folders.prepare();
    defer work.close();
    try testInstall(io, dir, ".qubix-store/unpack-wave-log", "2.0.0");
    // The page showed a free place.
    try std.testing.expectError(error.Changed, folders.commit(work, "wave-log", null));
    // Another program got in place, in the same folder.
    try dir.writeFile(io, .{ .sub_path = "apps/wave-log/app", .data = "#!/bin/sh\necho mine\n" });
    try std.testing.expectError(error.Changed, folders.commit(work, "wave-log", seen));
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("#!/bin/sh\necho mine\n", try dir.readFile(io, "apps/wave-log/app", &buffer));
    // The app is gone.
    try dir.deleteTree(io, "apps/wave-log");
    try std.testing.expectError(error.Changed, folders.commit(work, "wave-log", seen));
    try std.testing.expectEqual(null, try testSeen(folders, "wave-log"));
    try folders.commit(work, "wave-log", null);
    try folders.check("wave-log", (try testSeen(folders, "wave-log")).?);
}

test "a damaged app shows as damaged, and the version before it waits until a new one works" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    const io = std.testing.io;
    const Damage = enum { no_program, empty_program, program_may_not_run, program_is_folder, program_is_link, long_conf };
    for (std.enums.values(Damage)) |damage| for ([_]bool{ true, false }) |repairs| {
        errdefer std.debug.print("{t}, {}\n", .{ damage, repairs });
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const dir = directory.dir;
        var path: [1024]u8 = undefined;
        const folders = try testFolders(&directory, &path);
        try testOld(io, dir, "old-wave-log", "apps");
        try testInstall(io, dir, "apps/wave-log", "2.0.0");
        if (damage != .long_conf) try dir.deleteFile(io, "apps/wave-log/app");
        switch (damage) {
            .no_program => {},
            .empty_program => try dir.writeFile(io, .{ .sub_path = "apps/wave-log/app", .data = "", .flags = .{ .permissions = .executable_file } }),
            .program_may_not_run => try dir.writeFile(io, .{ .sub_path = "apps/wave-log/app", .data = "#!/bin/sh\n" }),
            .program_is_folder => try dir.createDirPath(io, "apps/wave-log/app"),
            .program_is_link => try dir.symLink(io, "/bin/sh", "apps/wave-log/app", .{}),
            .long_conf => {
                const conf: [package.max_conf + 1]u8 = @splat('x');
                try dir.writeFile(io, .{ .sub_path = "apps/wave-log/app.conf", .data = "name = wave-log\nversion = 2.0.0\n# " ++ conf });
            },
        }
        folders.recover();
        _ = try dir.statFile(io, ".qubix-store/old-wave-log/app", .{});
        var installed: Installed = .{};
        try folders.load(&installed);
        try std.testing.expectEqual(1, installed.count);
        try std.testing.expect(installed.apps[0].is_damaged);
        try std.testing.expectEqualStrings("2.0.0", installed.apps[0].version.get());
        if (repairs) {
            const work = try folders.prepare();
            defer work.close();
            _ = try dir.statFile(io, ".qubix-store/old-wave-log/app", .{});
            try testInstall(io, dir, ".qubix-store/unpack-wave-log", "2.0.0");
            try folders.commit(work, "wave-log", installed.apps[0].seen);
        } else try std.testing.expect(try folders.remove("wave-log", installed.apps[0].seen.?));
        try folders.load(&installed);
        try std.testing.expectEqual(1, installed.count);
        try std.testing.expect(!installed.apps[0].is_damaged);
        try std.testing.expectEqualStrings(if (repairs) "2.0.0" else "1.0.0", installed.apps[0].version.get());
        // Nothing waits any more, so removing the app that works is the end of it.
        try std.testing.expectError(error.FileNotFound, dir.statFile(io, ".qubix-store/old-wave-log", .{}));
        try std.testing.expect(!try testRemove(folders, "wave-log"));
    };
}

test "a version before an app that works doesn't come back when that one is removed" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try testOld(io, directory.dir, "old-wave-log", "apps");
    try testInstall(io, directory.dir, "apps/wave-log", "2.0.0");
    try std.testing.expect(!try testRemove(folders, "wave-log"));
    folders.recover();
    try std.testing.expectEqual(null, try testSeen(folders, "wave-log"));
}

test "an app.conf that is too long is read without the line that is cut, and the app is damaged" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const folders = try testFolders(&directory, &path);
    try directory.dir.createDirPath(io, "apps/wave-log");
    const start = "name = wave-log\n# ";
    const version = "\nversion = 1.10.0\n";
    const comment: [package.max_conf - start.len - version.len + 3]u8 = @splat('x');
    try directory.dir.writeFile(io, .{ .sub_path = "apps/wave-log/app.conf", .data = start ++ comment ++ version });
    var installed: Installed = .{};
    try folders.load(&installed);
    try std.testing.expectEqual(1, installed.count);
    try std.testing.expect(installed.apps[0].is_damaged);
    try std.testing.expectEqualStrings("", installed.apps[0].version.get());
}
