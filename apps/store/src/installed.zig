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
const package = @import("package.zig");
const versions = @import("version.zig");
const Text = kit.Text;

pub const work_name = ".qubix-store";
pub const max_installed = 64;
/// The longest path the Store builds inside the parent folder.
const max_path = 160;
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

/// Which app a folder had when the Store read it. An app that was installed anew differs, also when
/// it has the same version.
pub const Seen = struct {
    folder: std.Io.File.INode,
    conf: std.Io.File.INode,
    modified: i96,
    hash: u64,
};

pub const App = struct {
    name: Text(catalogues.max_name) = .{},
    /// What its app.conf says, or its name in the way people read it.
    title: Text(catalogues.max_title) = .{},
    /// Empty when its app.conf doesn't say, as for an app that ./qubix installed.
    version: Text(versions.max_length) = .{},
    icon: ?kit.IconBitmap = null,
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
const Occupant = enum {
    nothing,
    /// The app, which the Store may replace and delete.
    app,
    /// Someone's own folder, a link or a file. The Store leaves it alone.
    other,
};

/// Whether an app.conf is that of the app with this name.
fn isOf(conf: []const u8, name: []const u8) bool {
    return std.mem.eql(u8, package.confValue(conf, "name") orelse return false, name);
}

/// An app.conf as Home reads it, but without a line that is cut. A link isn't followed, as the folder
/// would then be someone's own.
fn readConf(io: std.Io, folder: std.Io.Dir, buffer: *[package.max_conf + 1]u8) !struct { text: []const u8, seen: Seen } {
    const stat = try folder.statFile(io, "app.conf", .{ .follow_symlinks = false });
    if (stat.kind != .file) return error.NoAppConf;
    const all = try folder.readFile(io, "app.conf", buffer);
    const text = if (all.len <= package.max_conf) all else all[0 .. std.mem.findScalarLast(u8, all, '\n') orelse 0];
    return .{ .text = text, .seen = .{
        .folder = (try folder.stat(io)).inode,
        .conf = stat.inode,
        .modified = stat.mtime.nanoseconds,
        .hash = std.hash.Wyhash.hash(0, all),
    } };
}

/// What has the name of an app at a path. No link is followed, so a link to an app is someone's own.
/// Fails with error.Changed when it is that app, but not the one that was seen.
fn occupantAt(io: std.Io, parent: std.Io.Dir, path: []const u8, name: []const u8, seen: ?Seen) !Occupant {
    const found = parent.statFile(io, path, .{ .follow_symlinks = false }) catch |err| return if (err == error.FileNotFound) .nothing else err;
    if (found.kind != .directory) return .other;
    var folder = try parent.openDir(io, path, .{ .follow_symlinks = false });
    defer folder.close(io);
    var buffer: [package.max_conf + 1]u8 = undefined;
    const conf = readConf(io, folder, &buffer) catch return .other;
    if (!isOf(conf.text, name)) return .other;
    if (seen) |known| if (!std.meta.eql(known, conf.seen)) return error.Changed;
    return .app;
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
    fn placeOf(self: Work, old: []const u8, buffer: *[256]u8) ?[]const u8 {
        const name = self.dir.readFile(self.io, placeEntry(old).get(), buffer) catch return null;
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

    fn appPath(self: Folders, name: []const u8, buffer: *[max_path]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{s}/{s}", .{ self.apps, name }) catch unreachable;
    }

    /// What has the name of an app now.
    fn occupantIn(self: Folders, parent: std.Io.Dir, name: []const u8) !Occupant {
        var path: [max_path]u8 = undefined;
        return occupantAt(self.io, parent, self.appPath(name, &path), name, null);
    }

    /// Fails when an app can't go into the apps folder, because something else has its name.
    pub fn checkFree(self: Folders, name: []const u8) !void {
        var parent = try self.openParent();
        defer parent.close(self.io);
        if (try self.occupantIn(parent, name) == .other) return error.FolderInTheWay;
    }

    fn readApp(io: std.Io, folder: std.Io.Dir, name: []const u8) !App {
        var buffer: [package.max_conf + 1]u8 = undefined;
        const conf = try readConf(io, folder, &buffer);
        if (!isOf(conf.text, name)) return error.WrongApp;
        var title: [catalogues.max_title]u8 = undefined;
        var app: App = .{ .name = .init(name), .title = .init(titleIn(conf.text) orelse kit.appTitle(name, &title)), .seen = conf.seen };
        if (package.confValue(conf.text, "version")) |version| {
            if (versions.isValid(version)) app.version.set(version);
        }
        if (folder.readFile(io, "icon.txt", &buffer)) |text| {
            app.icon = kit.IconBitmap.parse(text) catch null;
        } else |_| {}
        return app;
    }

    /// Reads the apps folder, by name. Folders without the app.conf of an app of that name are
    /// left out: the Store neither replaces nor removes them.
    pub fn load(self: Folders, installed: *Installed) void {
        installed.count = 0;
        var parent = self.openParent() catch return;
        defer parent.close(self.io);
        var folder = parent.openDir(self.io, self.apps, .{ .iterate = true }) catch return;
        defer folder.close(self.io);
        var entries = folder.iterate();
        while (entries.next(self.io) catch null) |entry| {
            if (entry.kind != .directory or !catalogues.isValidName(entry.name)) continue;
            if (installed.count == max_installed) break;
            var app_folder = folder.openDir(self.io, entry.name, .{}) catch continue;
            defer app_folder.close(self.io);
            installed.apps[installed.count] = readApp(self.io, app_folder, entry.name) catch continue;
            installed.count += 1;
        }
        std.mem.sort(App, installed.apps[0..installed.count], {}, byName);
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
        var buffer: [max_path]u8 = undefined;
        work.dir.rename(old, parent, self.appPath(name, &buffer), self.io) catch |err| return std.log.info("can't put {s} back: {t}", .{ name, err });
        work.delete(placeEntry(old).get());
    }

    /// Moves the app out of the apps folder, and says before from where. Returns its name in the work
    /// folder, or null when there was none. What isn't the app, or not the one that was seen, stays.
    fn moveOut(self: Folders, parent: std.Io.Dir, work: Work, name: []const u8, seen: ?Seen) !?Entry {
        var buffer: [max_path]u8 = undefined;
        const app = self.appPath(name, &buffer);
        switch (try occupantAt(self.io, parent, app, name, seen)) {
            .nothing => return null,
            .other => return error.FolderInTheWay,
            .app => {},
        }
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
            return if (err == error.FileNotFound) null else err;
        };
        // Something else can have taken the name right before the rename.
        const moved = occupantAt(self.io, work.dir, old.get(), name, seen) catch |err| {
            self.putBack(parent, work, old.get(), name);
            return err;
        };
        if (moved == .app) return old;
        self.putBack(parent, work, old.get(), name);
        return error.FolderInTheWay;
    }

    /// Finishes with an old copy that an interruption left. It goes back to the apps folder that it
    /// came from if the app is missing there. Without a word on where that is, it stays.
    fn settleOld(self: Folders, parent: std.Io.Dir, work: Work, old: []const u8) !void {
        var place_buffer: [256]u8 = undefined;
        const place = work.placeOf(old, &place_buffer) orelse return error.UnknownPlace;
        if (!std.mem.eql(u8, place, self.apps)) return error.OtherPlace;
        var conf_buffer: [package.max_conf + 1]u8 = undefined;
        const conf = conf: {
            var folder = try work.dir.openDir(self.io, old, .{ .follow_symlinks = false });
            defer folder.close(self.io);
            break :conf try readConf(self.io, folder, &conf_buffer);
        };
        const name = package.confValue(conf.text, "name") orelse return error.WrongApp;
        if (!catalogues.isValidName(name) or !std.mem.startsWith(u8, old[old_start.len..], name)) return error.WrongApp;
        switch (try self.occupantIn(parent, name)) {
            // The new one had moved in before the interruption.
            .app => work.discard(old, name),
            .other => return error.FolderInTheWay,
            .nothing => {
                parent.createDirPath(self.io, self.apps) catch {};
                self.putBack(parent, work, old, name);
            },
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

    /// Moves an unpacked app into the apps folder, in place of the one there. The old one moves
    /// out first, and comes back if the new one can't move in. A folder that isn't the app stays.
    pub fn commit(self: Folders, work: Work, name: []const u8) !void {
        var parent = try self.openParent();
        defer parent.close(self.io);
        try parent.createDirPath(self.io, self.apps);
        // It looks at the folder again, as the download took a while.
        const old = try self.moveOut(parent, work, name, null);
        var app_buffer: [max_path]u8 = undefined;
        var new_buffer: [max_path]u8 = undefined;
        parent.rename(unpackPath(name, &new_buffer), parent, self.appPath(name, &app_buffer), self.io) catch |err| {
            if (old) |entry| self.putBack(parent, work, entry.get(), name);
            return err;
        };
        if (old) |entry| work.discard(entry.get(), name);
    }

    /// Moves the app that the user saw out of the apps folder, then deletes it. A folder that isn't the
    /// app stays, and so does the app when it was installed anew meanwhile.
    pub fn remove(self: Folders, name: []const u8, seen: ?Seen) !void {
        if (!catalogues.isValidName(name)) return error.BadName;
        var parent = try self.openParent();
        defer parent.close(self.io);
        switch (try self.occupantIn(parent, name)) {
            .nothing => return error.NotInstalled,
            .other => return error.FolderInTheWay,
            .app => {},
        }
        try parent.createDirPath(self.io, work_name);
        const work = try self.hold(parent);
        defer work.close();
        const old = try self.moveOut(parent, work, name, seen) orelse return error.NotInstalled;
        work.discard(old.get(), name);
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
    try app.writeFile(io, .{ .sub_path = "app", .data = "" });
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
    folders.load(&installed);
    try std.testing.expectEqual(2, installed.count);
    try std.testing.expectEqualStrings("christmas-tree", installed.apps[0].name.get());
    try std.testing.expectEqualStrings("Christmas Tree", installed.apps[0].title.get());
    try std.testing.expectEqualStrings("", installed.apps[0].version.get());
    try std.testing.expectEqualStrings("1.2.0", installed.apps[1].version.get());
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
        try folders.commit(work, "pocket-timer");
    }
    var installed: Installed = .{};
    folders.load(&installed);
    try std.testing.expectEqualStrings("1.1.0", installed.apps[0].version.get());
    try folders.remove("pocket-timer", null);
    folders.load(&installed);
    try std.testing.expectEqual(0, installed.count);
    try std.testing.expectError(error.NotInstalled, folders.remove("pocket-timer", null));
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
    var buffer: [64]u8 = undefined;
    for ([_][]const u8{ "project", "renamed", "linked", "file" }) |name| {
        try std.testing.expectError(error.FolderInTheWay, folders.checkFree(name));
        {
            const work = try folders.prepare();
            defer work.close();
            try testInstall(io, directory.dir, try std.fmt.bufPrint(&buffer, ".qubix-store/unpack-{s}", .{name}), "2.0.0");
            try std.testing.expectError(error.FolderInTheWay, folders.commit(work, name));
        }
        try std.testing.expectError(error.FolderInTheWay, folders.remove(name, null));
        _ = try directory.dir.statFile(io, try std.fmt.bufPrint(&buffer, "apps/{s}", .{name}), .{ .follow_symlinks = false });
    }
    try std.testing.expectEqualStrings("years of work", try directory.dir.readFile(io, "apps/project/thesis.txt", &buffer));
    _ = try directory.dir.statFile(io, "linked/app", .{});
    var installed: Installed = .{};
    folders.load(&installed);
    try std.testing.expectEqual(0, installed.count);
    try folders.checkFree("nothing-here");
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
    try folders.remove("wave-log", null);
    _ = try directory.dir.statFile(io, "pictures/cat.txt", .{});
    // Half of an app that was being deleted has no app.conf any more, and must not come back.
    try directory.dir.createDirPath(io, ".qubix-store/gone-wave-log");
    try directory.dir.writeFile(io, .{ .sub_path = ".qubix-store/gone-wave-log/app", .data = "" });
    folders.recover();
    try folders.checkFree("wave-log");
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
    folders.load(&installed);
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
    try directory.dir.deleteFile(io, "apps");
    folders.recover();
    var installed: Installed = .{};
    folders.load(&installed);
    try std.testing.expectEqual(1, installed.count);
}

/// The folders of a second apps folder beside the first one.
fn beside(folders: Folders, apps: []const u8) Folders {
    return .{ .io = folders.io, .parent = folders.parent, .apps = apps };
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
        try other.commit(work, "pocket-timer");
    }
    try other.remove("pocket-timer", null);
    _ = try dir.statFile(io, ".qubix-store/old-pocket-timer/app", .{});

    folders.recover();
    var installed: Installed = .{};
    folders.load(&installed);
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
        const old = (try folders.moveOut(parent, work, "pocket-timer", null)).?;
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
    try std.testing.expectError(error.StoreIsBusy, folders.remove("wave-log", null));
    _ = try dir.statFile(io, "apps/wave-log/app", .{});
    try other.commit(work, "pocket-timer");
    _ = try dir.statFile(io, ".qubix-store/pocket-timer.tar", .{});
    work.close();
    // An older Home works there without a lock, so what it moved in just now stays. So does what nobody knows.
    try testInstall(io, dir, ".qubix-store/removed-wave-log", null);
    try dir.writeFile(io, .{ .sub_path = ".qubix-store/notes", .data = "" });
    folders.recover();
    try std.testing.expectError(error.FileNotFound, dir.statFile(io, ".qubix-store/pocket-timer.tar", .{}));
    _ = try dir.statFile(io, ".qubix-store/removed-wave-log/app", .{});
    _ = try dir.statFile(io, ".qubix-store/notes", .{});
    try folders.remove("wave-log", null);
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
    var installed: Installed = .{};
    folders.load(&installed);
    const seen = installed.apps[0].seen;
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
    try folders.remove("wave-log", seen);
    try folders.checkFree("wave-log");
}

test "an app.conf that is too long is read without the line that is cut" {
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
    folders.load(&installed);
    try std.testing.expectEqual(1, installed.count);
    try std.testing.expectEqualStrings("", installed.apps[0].version.get());
}
