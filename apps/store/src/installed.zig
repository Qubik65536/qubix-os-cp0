//! The apps folder: which apps are installed, and installing, updating and removing them so
//! that Home never finds half an app. The work happens in .qubix-store, a folder beside the apps
//! folder on the same disk, and an app moves into the apps folder or out of it with a rename.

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

pub const App = struct {
    name: Text(catalogues.max_name) = .{},
    /// What its app.conf says, or its name in the way people read it.
    title: Text(catalogues.max_title) = .{},
    /// Empty when its app.conf doesn't say, as for an app that ./qubix installed.
    version: Text(versions.max_length) = .{},
    icon: ?kit.IconBitmap = null,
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

/// Where an app goes while it is replaced, from the parent folder. It comes back if the new one doesn't.
fn oldPath(name: []const u8, buffer: *[max_path]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{s}/old-{s}", .{ work_name, name }) catch unreachable;
}

/// Where an app goes while it is deleted, from the parent folder. It never comes back, as half of it
/// may be gone.
fn gonePath(name: []const u8, buffer: *[max_path]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{s}/gone-{s}", .{ work_name, name }) catch unreachable;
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

    /// What has the name of an app now. No link is followed, so a link to an app is someone's own.
    fn occupantIn(self: Folders, parent: std.Io.Dir, name: []const u8) !Occupant {
        var path: [max_path]u8 = undefined;
        const app = self.appPath(name, &path);
        const found = parent.statFile(self.io, app, .{ .follow_symlinks = false }) catch |err| return if (err == error.FileNotFound) .nothing else err;
        if (found.kind != .directory) return .other;
        var folder = try parent.openDir(self.io, app, .{ .follow_symlinks = false });
        defer folder.close(self.io);
        var buffer: [2048]u8 = undefined;
        const conf = folder.readFile(self.io, "app.conf", &buffer) catch return .other;
        return if (isOf(conf, name)) .app else .other;
    }

    /// Fails when an app can't go into the apps folder, because something else has its name.
    pub fn checkFree(self: Folders, name: []const u8) !void {
        var parent = try self.openParent();
        defer parent.close(self.io);
        if (try self.occupantIn(parent, name) == .other) return error.FolderInTheWay;
    }

    fn readApp(io: std.Io, folder: std.Io.Dir, name: []const u8) !App {
        var buffer: [2048]u8 = undefined;
        const conf = try folder.readFile(io, "app.conf", &buffer);
        if (!isOf(conf, name)) return error.WrongApp;
        var title: [catalogues.max_title]u8 = undefined;
        var app: App = .{ .name = .init(name), .title = .init(titleIn(conf) orelse kit.appTitle(name, &title)) };
        if (package.confValue(conf, "version")) |version| {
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

    /// Finishes what an interruption left in the work folder. An app that was being replaced goes
    /// back if its folder is missing. Downloads, unpacked folders and removed apps go.
    pub fn recover(self: Folders) void {
        var parent = self.openParent() catch return;
        defer parent.close(self.io);
        var work = parent.openDir(self.io, work_name, .{ .iterate = true, .follow_symlinks = false }) catch return;
        defer work.close(self.io);
        // Read first, then change: a folder shouldn't change while it is read.
        var names: [16]Text(64) = undefined;
        var count: usize = 0;
        var entries = work.iterate();
        while (entries.next(self.io) catch null) |entry| {
            if (count == names.len) break;
            names[count] = .init(entry.name);
            count += 1;
        }
        for (names[0..count]) |*text| {
            const name = text.get();
            if (std.mem.startsWith(u8, name, "old-") and catalogues.isValidName(name["old-".len..])) {
                var app_buffer: [max_path]u8 = undefined;
                var old_buffer: [max_path]u8 = undefined;
                const app = self.appPath(name["old-".len..], &app_buffer);
                const old = oldPath(name["old-".len..], &old_buffer);
                // Without the new app there, it is the only copy: if it can't go back now, it waits.
                switch (self.occupantIn(parent, name["old-".len..]) catch .other) {
                    .app => {},
                    .other => continue,
                    .nothing => {
                        parent.createDirPath(self.io, self.apps) catch {};
                        parent.rename(old, parent, app, self.io) catch |err| std.log.info("can't put {s} back: {t}", .{ name["old-".len..], err });
                        continue;
                    },
                }
            }
            work.deleteTree(self.io, name) catch {};
        }
    }

    /// Makes the work folder and clears what an interruption left there.
    pub fn prepare(self: Folders) !void {
        try std.Io.Dir.cwd().createDirPath(self.io, self.parent);
        var parent = try self.openParent();
        defer parent.close(self.io);
        try parent.createDirPath(self.io, work_name);
        // Everything in the work folder is deleted, so it must not lead to someone's own folder.
        if ((try parent.statFile(self.io, work_name, .{ .follow_symlinks = false })).kind != .directory) return error.NotDir;
        try parent.createDirPath(self.io, self.apps);
        self.recover();
    }

    /// Moves an unpacked app into the apps folder, in place of the one there. The old one moves
    /// out first, and comes back if the new one can't move in. A folder that isn't the app stays.
    pub fn commit(self: Folders, name: []const u8) !void {
        var parent = try self.openParent();
        defer parent.close(self.io);
        try parent.createDirPath(self.io, self.apps);
        // Again, as the download took a while.
        if (try self.occupantIn(parent, name) == .other) return error.FolderInTheWay;
        var app_buffer: [max_path]u8 = undefined;
        var old_buffer: [max_path]u8 = undefined;
        var new_buffer: [max_path]u8 = undefined;
        const app = self.appPath(name, &app_buffer);
        const old = oldPath(name, &old_buffer);
        const new = unpackPath(name, &new_buffer);
        parent.deleteTree(self.io, old) catch {};
        const had_old = if (parent.rename(app, parent, old, self.io)) true else |err| switch (err) {
            error.FileNotFound => false,
            else => return err,
        };
        parent.rename(new, parent, app, self.io) catch |err| {
            if (had_old) parent.rename(old, parent, app, self.io) catch {};
            return err;
        };
        parent.deleteTree(self.io, old) catch {};
    }

    /// Moves the app out of the apps folder, then deletes it. A folder that isn't the app stays.
    pub fn remove(self: Folders, name: []const u8) !void {
        if (!catalogues.isValidName(name)) return error.BadName;
        var parent = try self.openParent();
        defer parent.close(self.io);
        switch (try self.occupantIn(parent, name)) {
            .nothing => return error.NotInstalled,
            .other => return error.FolderInTheWay,
            .app => {},
        }
        try parent.createDirPath(self.io, work_name);
        var app_buffer: [max_path]u8 = undefined;
        var gone_buffer: [max_path]u8 = undefined;
        const gone = gonePath(name, &gone_buffer);
        parent.deleteTree(self.io, gone) catch {};
        try parent.rename(self.appPath(name, &app_buffer), parent, gone, self.io);
        parent.deleteTree(self.io, gone) catch {};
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
    try folders.prepare();
    try testInstall(io, directory.dir, "apps/pocket-timer", "1.0.0");
    try testInstall(io, directory.dir, ".qubix-store/unpack-pocket-timer", "1.1.0");
    try folders.commit("pocket-timer");
    var installed: Installed = .{};
    folders.load(&installed);
    try std.testing.expectEqualStrings("1.1.0", installed.apps[0].version.get());
    try folders.remove("pocket-timer");
    folders.load(&installed);
    try std.testing.expectEqual(0, installed.count);
    try std.testing.expectError(error.NotInstalled, folders.remove("pocket-timer"));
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
        try folders.prepare();
        try testInstall(io, directory.dir, try std.fmt.bufPrint(&buffer, ".qubix-store/unpack-{s}", .{name}), "2.0.0");
        try std.testing.expectError(error.FolderInTheWay, folders.commit(name));
        try std.testing.expectError(error.FolderInTheWay, folders.remove(name));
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
    try folders.remove("wave-log");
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
    try testInstall(io, directory.dir, ".qubix-store/old-pocket-timer", "1.0.0");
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
    try testInstall(io, directory.dir, ".qubix-store/old-pocket-timer", "1.0.0");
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
    try testInstall(io, directory.dir, ".qubix-store/old-pocket-timer", "1.0.0");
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
