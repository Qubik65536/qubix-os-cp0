//! The apps Home shows. The built-in ones run when their program, qubix-<name>, lies beside the
//! system. Installed apps each have a folder in the apps folder with their app.conf, icon.txt and
//! program, which ./qubix install puts there. The apps folder is QUBIX_APPS, or else
//! ~/.local/share/qubix/apps.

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

pub const Installed = struct {
    /// The built-in apps, with the programs that were found.
    built_in: [apps.built_in_count]App = undefined,
    apps: [apps.max_installed]App = undefined,
    count: usize = 0,
    page_list: [apps.max_pages][]const App = undefined,
    page_count: usize = 0,

    /// Reads one app's folder. Its strings live as long as the system.
    fn read(gpa: std.mem.Allocator, io: std.Io, folder: std.Io.Dir, path: []const u8) !App {
        var buffer: [2048]u8 = undefined;
        const conf = try folder.readFile(io, "app.conf", &buffer);
        const name = try gpa.dupe(u8, nameIn(conf) orelse return error.NoName);
        const program = try std.fs.path.join(gpa, &.{ path, program_name });
        _ = try folder.statFile(io, program_name, .{});
        const icon = if (folder.readFile(io, "icon.txt", &buffer)) |text| kit.IconBitmap.parse(text) catch null else |_| null;
        return .{ .name = name, .bitmap = icon, .program = program, .background = runsInBackground(conf) };
    }

    /// Finds the installed apps. One that can't be read is left out, and the log says why.
    /// Call findBuiltIn first.
    pub fn load(self: *Installed, gpa: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) void {
        defer self.arrange();
        const path = appsFolder(gpa, environment) orelse return;
        var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
        defer folder.close(io);
        var entries = folder.iterate();
        while (entries.next(io) catch null) |entry| {
            if (entry.kind != .directory or self.count == apps.max_installed) continue;
            var app_folder = folder.openDir(io, entry.name, .{}) catch continue;
            defer app_folder.close(io);
            const app_path = std.fs.path.join(gpa, &.{ path, entry.name }) catch continue;
            self.apps[self.count] = read(gpa, io, app_folder, app_path) catch |err| {
                std.log.info("left out the app in {s}: {t}", .{ app_path, err });
                continue;
            };
            self.count += 1;
        }
    }

    /// Reads the installed apps again, such as after the Store installed or removed one.
    pub fn reload(self: *Installed, gpa: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) void {
        self.count = 0;
        self.load(gpa, io, environment);
    }

    /// Gives each built-in app its program, if one lies in `folder`.
    pub fn findBuiltIn(self: *Installed, gpa: std.mem.Allocator, io: std.Io, folder: ?[]const u8) void {
        var index: usize = 0;
        for (apps.built_in) |group| for (group) |app| {
            self.built_in[index] = app;
            if (folder) |path| {
                const suffix = if (builtin.os.tag == .windows) ".exe" else "";
                const name = std.fmt.allocPrint(gpa, "qubix-{s}{s}", .{ app.name, suffix }) catch null;
                if (name) |file| if (std.Io.Dir.cwd().openDir(io, path, .{})) |dir| {
                    var opened = dir;
                    defer opened.close(io);
                    if (opened.statFile(io, file, .{})) |_| {
                        self.built_in[index].program = std.fs.path.join(gpa, &.{ path, file }) catch null;
                    } else |_| {}
                } else |_| {};
            }
            index += 1;
        };
    }

    /// The built-in pages, then the installed apps by name, six to a page.
    fn arrange(self: *Installed) void {
        const installed = self.apps[0..self.count];
        std.mem.sort(App, installed, {}, byName);
        var start_of_group: usize = 0;
        for (apps.built_in, 0..) |group, index| {
            self.page_list[index] = self.built_in[start_of_group..][0..group.len];
            start_of_group += group.len;
        }
        self.page_count = apps.built_in.len;
        var start: usize = 0;
        while (start < installed.len) : (start += apps.per_page) {
            self.page_list[self.page_count] = installed[start..@min(start + apps.per_page, installed.len)];
            self.page_count += 1;
        }
    }

    pub fn pages(self: *const Installed) apps.Pages {
        return self.page_list[0..self.page_count];
    }
};

test "a built-in app runs when its program lies beside the system" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const suffix = if (builtin.os.tag == .windows) ".exe" else "";
    try directory.dir.writeFile(io, .{ .sub_path = "qubix-calculator" ++ suffix, .data = "" });
    const path = try directory.dir.realPathFileAlloc(io, ".", arena.allocator());
    var installed: Installed = .{};
    installed.findBuiltIn(arena.allocator(), io, path);
    var environment: std.process.Environ.Map = .init(arena.allocator());
    try environment.put("QUBIX_APPS", "/no/such/folder");
    installed.load(arena.allocator(), io, &environment);
    for (installed.pages()) |page| for (page) |app| {
        if (std.mem.eql(u8, app.name, "calculator")) {
            try std.testing.expect(std.mem.endsWith(u8, app.program.?, "qubix-calculator" ++ suffix));
        } else try std.testing.expect(app.program == null);
    };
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
    for (apps.built_in) |group| for (group) |app| {
        if (app.background) running += 1;
    };
    // GPS, Messages, Terminal, the recorder, the tracker and Camera.
    try std.testing.expectEqual(6, running);
}

test "installed apps come after the built-in pages, six to a page" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const names = [_][]const u8{ "zebra", "alpha", "b1", "b2", "b3", "b4", "b5" };
    for (names) |name| {
        var buffer: [64]u8 = undefined;
        try directory.dir.createDirPath(io, name);
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&buffer, "{s}/app.conf", .{name}), .data = try std.fmt.bufPrint(buffer[32..], "name = {s}\nbackground = {s}\n", .{ name, if (std.mem.eql(u8, name, "zebra")) "yes" else "no" }) });
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&buffer, "{s}/{s}", .{ name, program_name }), .data = "" });
    }
    try directory.dir.createDirPath(io, "broken"); // no app.conf: left out
    const path = try directory.dir.realPathFileAlloc(io, ".", arena.allocator());
    var environment: std.process.Environ.Map = .init(arena.allocator());
    try environment.put("QUBIX_APPS", path);

    var installed: Installed = .{};
    installed.findBuiltIn(arena.allocator(), io, null);
    installed.load(arena.allocator(), io, &environment);
    const pages = installed.pages();
    try std.testing.expectEqual(apps.built_in.len + 2, pages.len);
    try std.testing.expectEqualStrings("alpha", pages[apps.built_in.len][0].name);
    try std.testing.expectEqualStrings("zebra", pages[apps.built_in.len + 1][0].name);
    try std.testing.expect(pages[apps.built_in.len + 1][0].background and !pages[apps.built_in.len][0].background);
    try std.testing.expect(std.mem.endsWith(u8, pages[apps.built_in.len][0].program.?, program_name));
}
