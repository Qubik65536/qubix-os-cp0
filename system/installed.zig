//! The apps on this device. Those that come with the system run when their program,
//! qubix-<name>, lies beside it. Installed apps each have a folder in the apps folder with their
//! app.conf, icon.txt and program, which ./qubix install puts there. The apps folder is
//! QUBIX_APPS, or else ~/.local/share/qubix/apps. After them come the official apps that have a
//! desktop entry (see desktop.zig).

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const desktop = @import("desktop.zig");
const Strings = @import("strings.zig").Strings;

const App = apps.App;

/// The name of the program in an app's folder.
pub const program_name = if (builtin.os.tag == .windows) "app.exe" else "app";

/// The most that an app.conf may have. The Store and ./qubix have the same limit.
pub const max_conf = 2048;

/// Reads the app.conf in an app's folder. The start of a longer one could miss a line, and nobody would see why.
pub fn readConf(io: std.Io, folder: std.Io.Dir, buffer: *[max_conf + 1]u8) ![]const u8 {
    const conf = try folder.readFile(io, "app.conf", buffer);
    return if (conf.len > max_conf) error.ConfTooLong else conf;
}

/// The value of `key = ...` in an app.conf, or null when it has none.
pub fn valueIn(conf: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.tokenizeAny(u8, conf, "\r\n");
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t");
        if (trimmed.len == 0 or trimmed[0] == '#') continue;
        const equals = std.mem.indexOfScalar(u8, trimmed, '=') orelse continue;
        if (!std.mem.eql(u8, std.mem.trim(u8, trimmed[0..equals], " \t"), key)) continue;
        const value = std.mem.trim(u8, trimmed[equals + 1 ..], " \t");
        return if (value.len == 0) null else value;
    }
    return null;
}

/// The value of `name = ...` in an app.conf.
pub fn nameIn(conf: []const u8) ?[]const u8 {
    return valueIn(conf, "name");
}

/// What a file of an app was at one moment.
const Part = struct {
    inode: std.Io.File.INode,
    size: u64,
    modified: std.Io.Timestamp,

    /// Of the file itself: a link doesn't count, as what it leads to is no part of the app.
    fn of(folder: std.Io.Dir, io: std.Io, name: []const u8) !struct { Part, std.Io.File.Stat } {
        const stat = try folder.statFile(io, name, .{ .follow_symlinks = false });
        if (stat.kind != .file) return error.UnusualFile;
        return .{ .{ .inode = stat.inode, .size = stat.size, .modified = stat.mtime }, stat };
    }
};

/// Which version of an app a folder has: another folder, app.conf or program is another version.
pub const Version = struct {
    folder: std.Io.File.INode,
    conf: Part,
    conf_hash: u64,
    program: Part,
};

/// Looks at the app in a folder, and fails unless Home can start it: the app.conf has the name of the folder and up to max_conf
/// bytes, and the program is a file that isn't empty and may be run. The Store and ./qubix ask the same, so that an app that Home
/// leaves out never takes the place of one that works. The buffer keeps the app.conf.
pub fn check(io: std.Io, folder: std.Io.Dir, name: []const u8, buffer: *[max_conf + 1]u8) !struct { []const u8, Version } {
    const place = try folder.stat(io);
    const conf_part, _ = try Part.of(folder, io, "app.conf");
    const conf = try readConf(io, folder, buffer);
    if (!std.mem.eql(u8, nameIn(conf) orelse return error.NoName, name)) return error.OtherName;
    const program, const stat = Part.of(folder, io, program_name) catch |err| return if (err == error.FileNotFound) error.NoProgram else err;
    if (stat.size == 0) return error.EmptyProgram;
    if (std.Io.File.Permissions.has_executable_bit and stat.permissions.toMode() & 0o100 == 0) return error.NotExecutable;
    return .{ conf, .{ .folder = place.inode, .conf = conf_part, .conf_hash = std.hash.Wyhash.hash(0, conf), .program = program } };
}

/// Whether an app.conf says yes to something.
fn saysYes(conf: []const u8, name: []const u8) bool {
    return std.mem.eql(u8, valueIn(conf, name) orelse return false, "yes");
}

/// Whether an app.conf has `background = yes`: the app keeps running out of the front.
pub fn runsInBackground(conf: []const u8) bool {
    return saysYes(conf, "background");
}

/// Whether an app.conf has `keep-screen-on = yes`: no screen timeout while the app is in front.
fn keepsScreenOn(conf: []const u8) bool {
    return saysYes(conf, "keep-screen-on");
}

fn byName(_: void, a: App, b: App) bool {
    return std.mem.lessThan(u8, a.name, b.name);
}

/// The icon of the app in a folder, or null without a readable one.
fn readIcon(io: std.Io, folder: std.Io.Dir, buffer: []u8) ?kit.IconBitmap {
    // Reading a pipe would wait for ever.
    const stat = folder.statFile(io, "icon.txt", .{}) catch return null;
    if (stat.kind != .file) return null;
    return kit.IconBitmap.parse(folder.readFile(io, "icon.txt", buffer) catch return null) catch null;
}

fn indexOf(list: []const App, name: []const u8) ?usize {
    for (list, 0..) |*app, index| if (std.mem.eql(u8, app.name, name)) return index;
    return null;
}

pub const Installed = struct {
    const known = apps.bundled ++ apps.optional;

    /// The apps that come with the system, with the programs that were found. An optional
    /// one is here only when it has one.
    bundled: [known.len]App = undefined,
    bundled_count: usize = 0,
    /// Two lists, so that the one that Home shows lasts while the other is read again.
    lists: [2][apps.max_apps]App = undefined,
    current: u1 = 0,
    count: usize = 0,
    official: desktop.Entries = .{},
    /// The names and the paths of all apps. Reading the same apps again needs no memory.
    strings: Strings = .{},

    /// Reads one app's folder. Its strings live as long as the system.
    fn read(self: *Installed, gpa: std.mem.Allocator, scratch: std.mem.Allocator, io: std.Io, folder: std.Io.Dir, path: []const u8) !App {
        var buffer: [max_conf + 1]u8 = undefined;
        const conf, _ = try check(io, folder, std.fs.path.basename(path), &buffer);
        const name = try self.strings.keep(gpa, kit.utf8.cut(nameIn(conf).?, apps.max_name));
        if (std.mem.startsWith(u8, name, apps.official_prefix)) return error.ReservedName;
        const own_title = try self.strings.keep(gpa, kit.utf8.cut(valueIn(conf, "title") orelse "", apps.max_name));
        const program = try self.strings.keep(gpa, try std.fs.path.join(scratch, &.{ path, program_name }));
        // conf lies in the buffer, which the icon takes next.
        var app: App = .{ .name = name, .own_title = own_title, .program = program, .background = runsInBackground(conf), .keeps_screen_on = keepsScreenOn(conf) };
        app.bitmap = readIcon(io, folder, &buffer);
        return app;
    }

    /// Adds an installed app, unless the system comes with an app of that name. That one runs
    /// the installed program when it has none of its own.
    fn add(self: *Installed, app: App) void {
        const list = &self.lists[self.current];
        if (indexOf(list[0..self.bundled_count], app.name)) |index| {
            const own = &list[index];
            if (own.program != null) return std.log.info("left out the app in {s}: {s} comes with the system", .{ app.program.?, app.name });
            own.program = app.program;
            own.own_title = app.own_title;
            own.background = app.background;
            own.keeps_screen_on = app.keeps_screen_on;
            return;
        }
        list[self.count] = app;
        self.count += 1;
    }

    /// Adds the apps in the apps folder.
    fn addOwn(self: *Installed, gpa: std.mem.Allocator, scratch: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) void {
        const path = kit.paths.installedApps(scratch, environment) orelse return;
        var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
        defer folder.close(io);
        var entries = folder.iterate();
        while (entries.next(io) catch null) |entry| {
            if (entry.kind != .directory) continue;
            if (self.count == self.bundled_count + apps.max_installed) {
                std.log.info("left out the app in {s}/{s}: Home has {d} already", .{ path, entry.name, apps.max_installed });
                continue;
            }
            var app_folder = folder.openDir(io, entry.name, .{}) catch continue;
            defer app_folder.close(io);
            const app_path = std.fs.path.join(scratch, &.{ path, entry.name }) catch continue;
            self.add(self.read(gpa, scratch, io, app_folder, app_path) catch |err| {
                if (err == error.ConfTooLong)
                    std.log.info("The app in {s} isn't used, because its app.conf has more than {d} bytes.", .{ app_path, max_conf })
                else
                    std.log.info("left out the app in {s}: {t}", .{ app_path, err });
                continue;
            });
        }
    }

    /// Adds the official apps. One for a terminal runs in Terminal, and needs it.
    fn addOfficial(self: *Installed) void {
        const list = &self.lists[self.current];
        const terminal = if (indexOf(list[0..self.bundled_count], "terminal")) |index| list[index].program else null;
        for (self.official.all()) |found| {
            var app = found;
            if (!app.foreign) app.program = terminal;
            if (app.program == null or self.count == self.bundled_count + apps.max_installed) {
                std.log.info("left out {s}: {s}", .{ app.id, if (app.program == null) "Terminal is missing" else "Home is full" });
                continue;
            }
            list[self.count] = app;
            self.count += 1;
        }
    }

    /// Finds the installed apps, those of Qubix by name after those that come with the system, then
    /// the official ones by name. One that can't be read is left out, and the log says why. Call
    /// findBundled first. The system calls it each time an app quits, so only texts that are new stay
    /// in the memory of `gpa`.
    pub fn load(self: *Installed, gpa: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) void {
        self.current +%= 1;
        self.count = self.bundled_count;
        const list = &self.lists[self.current];
        @memcpy(list[0..self.count], self.bundled[0..self.count]);
        var scratch: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer scratch.deinit();
        self.addOwn(gpa, scratch.allocator(), io, environment);
        std.mem.sort(App, list[self.bundled_count..self.count], {}, byName);
        self.official.refresh(gpa, scratch.allocator(), io, environment, &self.strings);
        self.addOfficial();
    }

    /// Gives each app that comes with the system its program, if one lies in `folder`.
    pub fn findBundled(self: *Installed, gpa: std.mem.Allocator, io: std.Io, folder: ?[]const u8) void {
        self.bundled_count = 0;
        for (known, 0..) |app, index| {
            var found = app;
            if (folder) |path| {
                const suffix = if (builtin.os.tag == .windows) ".exe" else "";
                const name = std.fmt.allocPrint(gpa, "qubix-{s}{s}", .{ app.name, suffix }) catch null;
                if (name) |file| if (std.Io.Dir.cwd().openDir(io, path, .{})) |dir| {
                    var opened = dir;
                    defer opened.close(io);
                    if (opened.statFile(io, file, .{})) |_| {
                        found.program = std.fs.path.join(gpa, &.{ path, file }) catch null;
                    } else |_| {}
                } else |_| {};
            }
            const is_optional = index >= apps.bundled.len;
            if (is_optional and found.program == null) continue;
            self.bundled[self.bundled_count] = found;
            self.bundled_count += 1;
        }
    }

    /// The apps, until load has run twice more.
    pub fn all(self: *const Installed) []const App {
        return self.lists[self.current][0..self.count];
    }
};

/// A folder of installed apps for a test, and the environment that names it.
const Sample = struct {
    directory: std.testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    environment: std.process.Environ.Map = undefined,

    fn init(self: *Sample) !void {
        self.* = .{ .directory = std.testing.tmpDir(.{}), .arena = .init(std.testing.allocator) };
        self.environment = .init(self.arena.allocator());
        const folder = try self.directory.dir.realPathFileAlloc(std.testing.io, ".", self.arena.allocator());
        try self.environment.put("QUBIX_APPS", folder);
        // Missing until a test makes it, also on a device that has official apps.
        try self.environment.put("QUBIX_DESKTOP_ENTRIES", try std.fs.path.join(self.arena.allocator(), &.{ folder, "launcher", "applications" }));
    }

    fn deinit(self: *Sample) void {
        self.arena.deinit();
        self.directory.cleanup();
    }

    fn write(self: *Sample, comptime path: []const u8, arguments: anytype, data: []const u8) !void {
        var buffer: [256]u8 = undefined;
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = try std.fmt.bufPrint(&buffer, path, arguments), .data = data });
    }

    fn install(self: *Sample, name: []const u8, rest: []const u8) !void {
        try self.directory.dir.createDirPath(std.testing.io, name);
        try self.write("{s}/app.conf", .{name}, try std.fmt.allocPrint(self.arena.allocator(), "name = {s}\n{s}", .{ name, rest }));
        var buffer: [256]u8 = undefined;
        const program = try std.fmt.bufPrint(&buffer, "{s}/{s}", .{ name, program_name });
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = program, .data = "program", .flags = .{ .permissions = .executable_file } });
    }

    fn load(self: *Sample, installed: *Installed) void {
        installed.load(self.arena.allocator(), std.testing.io, &self.environment);
    }
};

test "an app that comes with the system runs when its program lies beside it, and an optional one shows only then" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    const suffix = if (builtin.os.tag == .windows) ".exe" else "";
    try sample.write("qubix-calculator" ++ suffix, .{}, "");
    try sample.write("qubix-christmas-tree" ++ suffix, .{}, "");
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, sample.environment.get("QUBIX_APPS").?);
    sample.load(&installed);
    const list = installed.all();
    try std.testing.expectEqual(apps.bundled.len + 1, list.len);
    for (list) |app| {
        const is_found = std.mem.eql(u8, app.name, "calculator") or std.mem.eql(u8, app.name, "christmas-tree");
        try std.testing.expectEqual(is_found, app.program != null);
    }
    try std.testing.expect(std.mem.endsWith(u8, list[indexOf(list, "calculator").?].program.?, "qubix-calculator" ++ suffix));
    try std.testing.expectEqual(null, indexOf(list, "catalogue"));
}

test "an added app doesn't show twice when the system comes with one of its name" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    const suffix = if (builtin.os.tag == .windows) ".exe" else "";
    try sample.write("qubix-christmas-tree" ++ suffix, .{}, "");
    try sample.install("christmas-tree", "");
    try sample.install("catalogue", "");
    try sample.install("go", "");
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, sample.environment.get("QUBIX_APPS").?);
    sample.load(&installed);
    const list = installed.all();
    try std.testing.expectEqual(apps.bundled.len + 2, list.len);
    try std.testing.expect(std.mem.endsWith(u8, list[indexOf(list, "christmas-tree").?].program.?, "qubix-christmas-tree" ++ suffix));
    // Without a program of the system the added app runs: Go in its own place, the demo as any
    // installed app.
    try std.testing.expect(std.mem.endsWith(u8, list[indexOf(list, "go").?].program.?, program_name));
    try std.testing.expectEqual(apps.Kind.code, list[indexOf(list, "go").?].kind.?);
    try std.testing.expectEqual(null, list[indexOf(list, "catalogue").?].kind);
}

test "the name comes from app.conf" {
    try std.testing.expectEqualStrings("christmas-tree", nameIn("# an app\nname = christmas-tree\nlanguage = rust\n").?);
    try std.testing.expect(nameIn("language = zig\n") == null);
    try std.testing.expect(nameIn("name =\n") == null);
}

test "an app.conf may say more about the app, which changes nothing" {
    const about = "# name = other\nsummary = background = yes, name = nice\nauthor = Ada\nlicence = Apache-2.0\n";
    try std.testing.expectEqualStrings("tree", nameIn(about ++ "name = tree\n").?);
    try std.testing.expect(!runsInBackground(about ++ "name = tree\n"));
}

fn expectNames(installed: *const Installed, names: []const []const u8) !void {
    const list = installed.all()[apps.bundled.len..];
    try std.testing.expectEqual(names.len, list.len);
    for (names, list) |name, app| try std.testing.expectEqualStrings(name, app.name);
}

test "an app.conf has up to 2,048 bytes, and an app with a longer one is left out whole" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    const last = "\nbackground = yes\n";
    // The last line ends with the last byte, and one byte later.
    inline for (.{ "whole", "long" }, .{ max_conf, max_conf + 1 }) |name, size| {
        const start = "name = " ++ name ++ "\n#";
        const text = start ++ @as([size - start.len - last.len]u8, @splat('.')) ++ last;
        try sample.install(name, "");
        try sample.write("{s}/app.conf", .{name}, text);
    }
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    try expectNames(&installed, &.{"whole"});
    try std.testing.expect(installed.all()[apps.bundled.len].background);
}

test "an app that isn't complete is left out" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    const io = std.testing.io;
    for ([_][]const u8{ "missing", "folder", "empty", "shut", "linked", "other", "linked-conf", "whole" }) |name| try sample.install(name, "");
    const dir = sample.directory.dir;
    try dir.deleteFile(io, "missing/" ++ program_name);
    try dir.deleteFile(io, "folder/" ++ program_name);
    try dir.createDirPath(io, "folder/" ++ program_name);
    try sample.write("empty/{s}", .{program_name}, "");
    // Its program is whole, but isn't one that may be run.
    try dir.deleteFile(io, "shut/" ++ program_name);
    try sample.write("shut/{s}", .{program_name}, "program");
    if (!std.Io.File.Permissions.has_executable_bit) try dir.deleteTree(io, "shut");
    try dir.deleteFile(io, "linked/" ++ program_name);
    try dir.deleteFile(io, "linked-conf/app.conf");
    if (builtin.os.tag != .windows) {
        try dir.symLink(io, "../whole/" ++ program_name, "linked/" ++ program_name, .{});
        try sample.write("conf", .{}, "name = linked-conf\n");
        try dir.symLink(io, "../conf", "linked-conf/app.conf", .{});
    }
    // The Store and ./qubix find an app by the name of its folder.
    try sample.write("other/app.conf", .{}, "name = another\n");
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), io, null);
    sample.load(&installed);
    try expectNames(&installed, &.{"whole"});
}

/// Makes a pipe that nobody writes into, so opening it to read would wait for ever.
fn makePipe(sample: *Sample, path: []const u8) !void {
    const full = try std.fs.path.join(sample.arena.allocator(), &.{ sample.environment.get("QUBIX_APPS").?, path });
    var child = std.process.spawn(std.testing.io, .{ .argv = &.{ "mkfifo", full } }) catch return error.SkipZigTest;
    _ = try child.wait(std.testing.io);
}

test "a pipe in the place of a file of an app holds nothing up" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    for ([_][]const u8{ "conf", "icon", "program" }) |name| try sample.install(name, "");
    try sample.directory.dir.deleteFile(std.testing.io, "conf/app.conf");
    try sample.directory.dir.deleteFile(std.testing.io, "program/" ++ program_name);
    for ([_][]const u8{ "conf/app.conf", "icon/icon.txt", "program/" ++ program_name }) |path| try makePipe(&sample, path);
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    // An app without its own picture is still complete.
    try expectNames(&installed, &.{"icon"});
    try std.testing.expectEqual(null, installed.all()[apps.bundled.len].bitmap);
}

test "an app with an icon keeps what its app.conf asks for" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    try sample.install("logger", "background = yes\nkeep-screen-on = yes\n");
    try sample.write("logger/icon.txt", .{}, @embedFile("snake-icon"));
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    const app = installed.all()[apps.bundled.len];
    try std.testing.expect(app.bitmap != null and app.background and app.keeps_screen_on);
}

test "without a home folder no app is installed" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    try sample.install("pet", "");
    try sample.environment.put("QUBIX_APPS", "");
    try sample.environment.put("HOME", "");
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    try expectNames(&installed, &.{});
}

test "an app.conf may give the app a title, which changes nothing of its name" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    try sample.install("pet", "title = My Pet\n");
    try sample.install("tide-table", "");
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    var buffer: [apps.max_name]u8 = undefined;
    for (installed.all()[apps.bundled.len..], [_][2][]const u8{ .{ "pet", "My Pet" }, .{ "tide-table", "Tide Table" } }) |app, expected| {
        try std.testing.expectEqualStrings(expected[0], app.key());
        try std.testing.expectEqualStrings(expected[1], app.title(&buffer));
    }
}

test "an app asks to run in the background in its app.conf" {
    try std.testing.expect(runsInBackground("name = logger\nbackground = yes\n"));
    try std.testing.expect(!runsInBackground("name = logger\nbackground = no\n"));
    try std.testing.expect(!runsInBackground("name = logger\n# background = yes\n"));
    var running: usize = 0;
    for (apps.bundled) |app| {
        if (app.background) running += 1;
    }
    // Keyboard, Files, GPS, Messages, Terminal, Music, the recorder, the tracker, Camera, Aircraft
    // and Radio.
    try std.testing.expectEqual(11, running);
}

test "an app asks to keep the screen on in its app.conf" {
    try std.testing.expect(keepsScreenOn("name = scope\nkeep-screen-on = yes\n"));
    try std.testing.expect(!keepsScreenOn("name = scope\nkeep-screen-on = no\n"));
    try std.testing.expect(!keepsScreenOn("name = scope\n"));
}

test "installed apps come by name after those of the system, up to the most Home shows" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    try sample.install("zebra", "background = yes\n");
    try sample.install("alpha", "background = no\n");
    try sample.directory.dir.createDirPath(std.testing.io, "broken"); // no app.conf: left out
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    const before = installed.all();
    try std.testing.expectEqual(apps.bundled.len + 2, before.len);
    try std.testing.expectEqualStrings("alpha", before[apps.bundled.len].name);
    try std.testing.expectEqualStrings("zebra", before[apps.bundled.len + 1].name);
    try std.testing.expect(before[apps.bundled.len + 1].background and !before[apps.bundled.len].background);
    try std.testing.expect(std.mem.endsWith(u8, before[apps.bundled.len].program.?, program_name));

    for (0..apps.max_installed + 1) |index| {
        var buffer: [8]u8 = undefined;
        try sample.install(try std.fmt.bufPrint(&buffer, "b{d}", .{index}), "");
    }
    sample.load(&installed);
    try std.testing.expectEqual(apps.bundled.len + apps.max_installed, installed.all().len);
    // The list from before is still whole, for Home to find its tiles in the new one.
    try std.testing.expectEqualStrings("alpha", before[apps.bundled.len].name);
    try std.testing.expectEqualStrings("zebra", before[apps.bundled.len + 1].name);
}

test "a very long name is cut" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    try sample.install(&@as([200]u8, @splat('n')), "");
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    try std.testing.expectEqual(apps.max_name, installed.all()[apps.bundled.len].name.len);
}

/// Installs an official app into the folder of the desktop entries.
fn addEntry(sample: *Sample, comptime file: []const u8, text: []const u8) !void {
    try sample.directory.dir.createDirPath(std.testing.io, "launcher/applications");
    try sample.write("launcher/applications/" ++ file, .{}, text);
}

test "official apps come by name after the installed ones, and broken entries are left out" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    const suffix = if (builtin.os.tag == .windows) ".exe" else "";
    try sample.write("qubix-terminal" ++ suffix, .{}, "");
    try sample.install("zebra", "");
    // The name is reserved. Its folder has another one, as Windows allows no colon there.
    try sample.directory.dir.createDirPath(std.testing.io, "reserved");
    try sample.write("reserved/app.conf", .{}, "name = official:zebra\n");
    try sample.write("reserved/{s}", .{program_name}, "");
    try addEntry(&sample, "tide.desktop", "[Desktop Entry]\nName=tide table\nExec=/opt/tide/tide --now\nCategories=Education\n");
    // The name of a built-in app, which has another id.
    try addEntry(&sample, "org.example.files.desktop", "[Desktop Entry]\nName=files\nExec=/opt/files\n");
    try addEntry(&sample, "log.desktop", "[Desktop Entry]\nName=Log\nExec=/usr/bin/tail -f log\nTerminal=true\n");
    try addEntry(&sample, "new.desktop.temple", "[Desktop Entry]\nName=template\nExec=/opt/new\n");
    try addEntry(&sample, "empty.desktop", "");
    try addEntry(&sample, "qubix.desktop", "[Desktop Entry]\nName=Qubix\nExec=/usr/bin/qubix launcher open qubix\n");
    try addEntry(&sample, "long.desktop", "[Desktop Entry]\nName=long\nExec=/opt/long\n" ++ @as([64 * 1024]u8, @splat('#')));
    try addEntry(&sample, "notes.txt", "[Desktop Entry]\nName=notes\nExec=/opt/notes\n");
    try sample.directory.dir.createDirPath(std.testing.io, "launcher/applications/folder.desktop");
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, sample.environment.get("QUBIX_APPS").?);
    sample.load(&installed);
    try expectNames(&installed, &.{ "zebra", "files", "Log", "tide table" });
    const list = installed.all()[apps.bundled.len..];
    try std.testing.expectEqualStrings("official:org.example.files", list[1].key());
    try std.testing.expect(std.mem.endsWith(u8, list[2].launch().?.path, "qubix-terminal" ++ suffix));
    const tide = list[3].launch().?;
    try std.testing.expectEqualStrings("/opt/tide/tide", tide.path);
    try std.testing.expect(std.mem.endsWith(u8, tide.folder.?, "launcher"));
    // Without Terminal, an app for it can't run.
    installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    try expectNames(&installed, &.{ "zebra", "files", "tide table" });
}

/// A picture of one row: a dark and a bright pixel.
fn pictureFile(buffer: []u8) ![]const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    try kit.png.writeStart(&writer, .{ .width = 2, .height = 1, .kind = .grey });
    try kit.png.writeStored(&writer, &.{ 0, 50, 90 });
    try kit.png.writeChunk(&writer, "IEND", "");
    return writer.buffered();
}

test "official apps show their pictures, and one that can't be read leaves the icon" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    var buffer: [128]u8 = undefined;
    const file = try pictureFile(&buffer);
    try sample.directory.dir.createDirPath(std.testing.io, "launcher/share/images/folder.png");
    try sample.write("launcher/share/images/one.png", .{}, file);
    try sample.write("launcher/share/images/cut.png", .{}, file[0 .. file.len - 20]);
    try sample.write("launcher/share/images/empty.png", .{}, "");
    try sample.write("launcher/share/images/large.png", .{}, &@as([kit.picture.max_file + 1]u8, @splat(0)));
    const start = "[Desktop Entry]\nCategories=Game\nExec=/opt/app\nIcon=";
    try addEntry(&sample, "a.desktop", start ++ "share/images/one.png\n");
    try addEntry(&sample, "b.desktop", start ++ "one.png\n");
    const absolute = try std.fs.path.join(sample.arena.allocator(), &.{ sample.environment.get("QUBIX_APPS").?, "launcher", "share", "images", "one.png" });
    // A backslash of Windows is an escape in an entry.
    const written = try std.mem.replaceOwned(u8, sample.arena.allocator(), absolute, "\\", "\\\\");
    try addEntry(&sample, "c.desktop", try std.mem.concat(sample.arena.allocator(), u8, &.{ start, written, "\n" }));
    for ([_][]const u8{ "cut", "empty", "large", "folder", "missing" }) |name| {
        try sample.write("launcher/applications/{s}.desktop", .{name}, try std.fmt.allocPrint(sample.arena.allocator(), "{s}{s}.png\n", .{ start, name }));
    }
    try addEntry(&sample, "none.desktop", "[Desktop Entry]\nExec=/opt/app\nCategories=Game\n");
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    try expectNames(&installed, &.{ "a", "b", "c", "cut", "empty", "folder", "large", "missing", "none" });
    for (installed.all()[apps.bundled.len..], 0..) |app, index| {
        try std.testing.expectEqual(index < 3, app.picture != null);
        try std.testing.expectEqual(kit.Icon.trace, app.icon);
        const picture = app.picture orelse continue;
        // The row lies in the middle of its square.
        try std.testing.expectEqual(0, picture.opacity[0]);
        const middle = kit.picture.size * kit.picture.size / 2;
        try std.testing.expectEqual(255, picture.opacity[middle]);
        try std.testing.expect(picture.brightness[middle] < picture.brightness[middle + kit.picture.size - 1]);
    }
}

test "the pictures of the list before last while the entries are read again" {
    if (builtin.os.tag == .windows) return error.SkipZigTest; // see the next test
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    var buffer: [128]u8 = undefined;
    try sample.directory.dir.createDirPath(std.testing.io, "launcher/share/images");
    try sample.write("launcher/share/images/one.png", .{}, try pictureFile(&buffer));
    try addEntry(&sample, "b.desktop", "[Desktop Entry]\nExec=/opt/b\nIcon=one.png\n");
    const old: std.Io.File.SetTimestamp = .{ .new = .{ .nanoseconds = 1_000_000_000 * std.time.ns_per_s } };
    try sample.directory.dir.setTimestamps(std.testing.io, "launcher/applications", .{ .modify_timestamp = old });
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    const before = installed.all()[apps.bundled.len].picture.?;
    const copy = before.*;
    try addEntry(&sample, "a.desktop", "[Desktop Entry]\nExec=/opt/a\n");
    sample.load(&installed);
    try expectNames(&installed, &.{ "a", "b" });
    const list = installed.all()[apps.bundled.len..];
    try std.testing.expectEqual(null, list[0].picture);
    try std.testing.expect(list[1].picture.? != before);
    try std.testing.expectEqualDeep(copy, before.*);
    try std.testing.expectEqualDeep(copy, list[1].picture.?.*);
}

test "reading the same apps again takes no more memory, and what an older list named stays" {
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    try sample.install("pet", "title = My Pet\n");
    try addEntry(&sample, "tide.desktop", "[Desktop Entry]\nName=tide\nExec=/opt/tide --now \"a b\"\n");
    try addEntry(&sample, "log.desktop", "[Desktop Entry]\nName=log\nExec=/usr/bin/tail -f log\nTerminal=true\n");
    var counted: std.testing.FailingAllocator = .init(sample.arena.allocator(), .{});
    const gpa = counted.allocator();
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    installed.load(gpa, std.testing.io, &sample.environment);
    const pet = installed.all()[apps.bundled.len];
    const allocated = counted.allocated_bytes;
    for (0..20) |_| installed.load(gpa, std.testing.io, &sample.environment);
    // Also when the entries are read again.
    for (0..20) |_| {
        installed.official.seen = null;
        installed.load(gpa, std.testing.io, &sample.environment);
    }
    try std.testing.expectEqual(allocated, counted.allocated_bytes);
    try std.testing.expectEqual(pet.name.ptr, installed.all()[apps.bundled.len].name.ptr);
    try sample.directory.dir.deleteTree(std.testing.io, "pet");
    for (0..3) |_| installed.load(gpa, std.testing.io, &sample.environment);
    try std.testing.expectEqualStrings("My Pet", pet.own_title);
}

test "the entries are read again only after a change, also one in place" {
    // Official apps are for Linux, and Windows may date a folder late.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var sample: Sample = undefined;
    try sample.init();
    defer sample.deinit();
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), io, null);
    sample.load(&installed);
    try expectNames(&installed, &.{});
    try addEntry(&sample, "tide.desktop", "[Desktop Entry]\nName=tide\nExec=/opt/tide\n");
    // Long ago, so that the next change has another time also where a file system counts coarsely.
    const old: std.Io.File.SetTimestamp = .{ .new = .{ .nanoseconds = 1_000_000_000 * std.time.ns_per_s } };
    try sample.directory.dir.setTimestamps(io, "launcher/applications", .{ .modify_timestamp = old });
    sample.load(&installed);
    try expectNames(&installed, &.{"tide"});
    // Without a change nothing is read: the pictures stay in their set.
    const set = installed.official.set;
    sample.load(&installed);
    try std.testing.expectEqual(set, installed.official.set);
    // A file written in place doesn't change its folder.
    try addEntry(&sample, "tide.desktop", "[Desktop Entry]\nName=low tide\nExec=/opt/tide\nIcon=tide.png\n");
    try sample.directory.dir.setTimestamps(io, "launcher/applications", .{ .modify_timestamp = old });
    sample.load(&installed);
    try expectNames(&installed, &.{"low tide"});
    try std.testing.expectEqual(null, installed.all()[apps.bundled.len].picture);
    // Nor does its picture, which came later, and then changed too.
    var buffer: [128]u8 = undefined;
    const picture = try pictureFile(&buffer);
    try sample.directory.dir.createDirPath(io, "launcher/share/images");
    try sample.write("launcher/share/images/tide.png", .{}, picture);
    sample.load(&installed);
    try std.testing.expect(installed.all()[apps.bundled.len].picture != null);
    try sample.write("launcher/share/images/tide.png", .{}, picture[0 .. picture.len - 20]);
    sample.load(&installed);
    try std.testing.expectEqual(null, installed.all()[apps.bundled.len].picture);
    try addEntry(&sample, "chart.desktop", "[Desktop Entry]\nName=chart\nExec=/opt/chart\n");
    sample.load(&installed);
    try expectNames(&installed, &.{ "chart", "low tide" });
    try sample.directory.dir.deleteTree(io, "launcher");
    sample.load(&installed);
    try expectNames(&installed, &.{});
}
