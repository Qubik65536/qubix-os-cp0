//! The apps on this device. Those that come with the system run when their program,
//! qubix-<name>, lies beside it. Installed apps each have a folder in the apps folder with their
//! app.conf, icon.txt and program, which ./qubix install puts there. The apps folder is
//! QUBIX_APPS, or else ~/.local/share/qubix/apps.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");

const App = apps.App;

/// The name of the program in an app's folder.
pub const program_name = if (builtin.os.tag == .windows) "app.exe" else "app";

/// The value of `key = ...` in an app.conf, or null when it has none.
fn valueIn(conf: []const u8, key: []const u8) ?[]const u8 {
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

/// Whether an app.conf has `background = yes`: the app keeps running out of the front.
pub fn runsInBackground(conf: []const u8) bool {
    const value = valueIn(conf, "background") orelse return false;
    return std.mem.eql(u8, value, "yes");
}

fn byName(_: void, a: App, b: App) bool {
    return std.mem.lessThan(u8, a.name, b.name);
}

fn appsFolder(gpa: std.mem.Allocator, environment: *const std.process.Environ.Map) ?[]const u8 {
    if (environment.get("QUBIX_APPS")) |folder| return folder;
    const home = environment.get("HOME") orelse environment.get("USERPROFILE") orelse return null;
    return std.fs.path.join(gpa, &.{ home, ".local", "share", "qubix", "apps" }) catch null;
}

fn indexOf(list: []const App, name: []const u8) ?usize {
    for (list, 0..) |*app, index| if (std.mem.eql(u8, app.name, name)) return index;
    return null;
}

pub const Installed = struct {
    const known = apps.bundled ++ apps.demos;

    /// The apps that come with the system, with the programs that were found. A demo is here
    /// only when it has one.
    bundled: [known.len]App = undefined,
    bundled_count: usize = 0,
    /// Two lists, so that the one that Home shows lasts while the other is read again.
    lists: [2][apps.max_apps]App = undefined,
    current: u1 = 0,
    count: usize = 0,

    /// Reads one app's folder. Its strings live as long as the system.
    fn read(gpa: std.mem.Allocator, io: std.Io, folder: std.Io.Dir, path: []const u8) !App {
        var buffer: [2048]u8 = undefined;
        const conf = try folder.readFile(io, "app.conf", &buffer);
        const name = try gpa.dupe(u8, kit.utf8.cut(nameIn(conf) orelse return error.NoName, apps.max_name));
        const program = try std.fs.path.join(gpa, &.{ path, program_name });
        _ = try folder.statFile(io, program_name, .{});
        const icon = if (folder.readFile(io, "icon.txt", &buffer)) |text| kit.IconBitmap.parse(text) catch null else |_| null;
        return .{ .name = name, .bitmap = icon, .program = program, .background = runsInBackground(conf) };
    }

    /// Adds an installed app, unless the system comes with an app of that name. That one runs
    /// the installed program when it has none of its own.
    fn add(self: *Installed, app: App) void {
        const list = &self.lists[self.current];
        if (indexOf(list[0..self.bundled_count], app.name)) |index| {
            const own = &list[index];
            if (own.program != null) return std.log.info("left out the app in {s}: {s} comes with the system", .{ app.program.?, app.name });
            own.program = app.program;
            own.background = app.background;
            return;
        }
        list[self.count] = app;
        self.count += 1;
    }

    /// Finds the installed apps, by name after those that come with the system. One that can't
    /// be read is left out, and the log says why. Call findBundled first.
    pub fn load(self: *Installed, gpa: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) void {
        self.current +%= 1;
        self.count = self.bundled_count;
        const list = &self.lists[self.current];
        @memcpy(list[0..self.count], self.bundled[0..self.count]);
        const path = appsFolder(gpa, environment) orelse return;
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
            const app_path = std.fs.path.join(gpa, &.{ path, entry.name }) catch continue;
            self.add(read(gpa, io, app_folder, app_path) catch |err| {
                std.log.info("left out the app in {s}: {t}", .{ app_path, err });
                continue;
            });
        }
        std.mem.sort(App, list[self.bundled_count..self.count], {}, byName);
    }

    /// Gives each app that comes with the system its program, if one lies in `folder`.
    pub fn findBundled(self: *Installed, gpa: std.mem.Allocator, io: std.Io, folder: ?[]const u8) void {
        self.bundled_count = 0;
        for (known) |app| {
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
            if (app.kind == .demos and found.program == null) continue;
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
        try self.environment.put("QUBIX_APPS", try self.directory.dir.realPathFileAlloc(std.testing.io, ".", self.arena.allocator()));
    }

    fn deinit(self: *Sample) void {
        self.arena.deinit();
        self.directory.cleanup();
    }

    fn write(self: *Sample, comptime path: []const u8, arguments: anytype, data: []const u8) !void {
        var buffer: [128]u8 = undefined;
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = try std.fmt.bufPrint(&buffer, path, arguments), .data = data });
    }

    fn install(self: *Sample, name: []const u8, rest: []const u8) !void {
        try self.directory.dir.createDirPath(std.testing.io, name);
        try self.write("{s}/app.conf", .{name}, try std.fmt.allocPrint(self.arena.allocator(), "name = {s}\n{s}", .{ name, rest }));
        try self.write("{s}/{s}", .{ name, program_name }, "");
    }

    fn load(self: *Sample, installed: *Installed) void {
        installed.load(self.arena.allocator(), std.testing.io, &self.environment);
    }
};

test "an app that comes with the system runs when its program lies beside it, and a demo shows only then" {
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

test "an app asks to run in the background in its app.conf" {
    try std.testing.expect(runsInBackground("name = logger\nbackground = yes\n"));
    try std.testing.expect(!runsInBackground("name = logger\nbackground = no\n"));
    try std.testing.expect(!runsInBackground("name = logger\n# background = yes\n"));
    var running: usize = 0;
    for (apps.bundled) |app| {
        if (app.background) running += 1;
    }
    // GPS, Messages, Terminal, the recorder, the tracker and Camera.
    try std.testing.expectEqual(6, running);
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
    try sample.install("long", "");
    try sample.write("long/app.conf", .{}, "name = " ++ @as([200]u8, @splat('n')));
    var installed: Installed = .{};
    installed.findBundled(sample.arena.allocator(), std.testing.io, null);
    sample.load(&installed);
    try std.testing.expectEqual(apps.max_name, installed.all()[apps.bundled.len].name.len);
}
