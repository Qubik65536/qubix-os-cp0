//! A store folder and an apps folder made on the spot, for the tests: the five sample apps, and
//! Wave Log, Pocket Timer and Trail Log installed, Pocket Timer at an older version.

const std = @import("std");
const catalogues = @import("catalogue.zig");
const installed_apps = @import("installed.zig");
const package = @import("package.zig");

pub const App = struct { name: []const u8, title: []const u8, version: []const u8, code: []const u8 };

pub const apps = [_]App{
    .{ .name = "field-notes", .title = "Field Notes", .version = "1.0.0", .code = "N42" },
    .{ .name = "wave-log", .title = "Wave Log", .version = "1.2.0", .code = "W17" },
    .{ .name = "pocket-timer", .title = "Pocket Timer", .version = "1.1.0", .code = "P08" },
    .{ .name = "trail-map", .title = "Trail Map", .version = "0.9.0", .code = "M23" },
    .{ .name = "trail-log", .title = "Trail Log", .version = "1.0.3", .code = "T51" },
};

/// Something wrong with one package.
pub const Damage = enum {
    none,
    /// The index lists another checksum.
    wrong_checksum,
    /// The archive ends early. Its size and checksum match the index.
    broken_archive,
};

pub const Paths = struct { store: []const u8, apps: []const u8 };

var store_path: [1024]u8 = undefined;
var apps_path: [1024]u8 = undefined;
var archive: [16 * 1024]u8 = undefined;
var index: [8 * 1024]u8 = undefined;

/// Writes the package of an app into the store folder, and its block into the index.
fn add(store: std.Io.Dir, out: *std.Io.Writer, app: App, damage: Damage) !void {
    var bytes = try package.testPackage(&archive, app.name, app.version, null);
    if (damage == .broken_archive) bytes = bytes[0..1000];
    var digest: [32]u8 = undefined;
    package.Sha256.hash(bytes, &digest, .{});
    if (damage == .wrong_checksum) digest[0] +%= 1;
    var path_buffer: [96]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "packages/{s}.tar", .{app.name});
    try store.writeFile(std.testing.io, .{ .sub_path = path, .data = bytes });
    try out.print("\napp {s}\ntitle = {s}\nversion = {s}\nsize = {d}\ncode = {s}\npackage = {s}\nsha256 = {s}\n", .{
        app.name, app.title, app.version, bytes.len, app.code, path, &std.fmt.bytesToHex(digest, .lower),
    });
}

/// Puts a catalogue with this app alone into the store folder.
pub fn offer(directory: *std.testing.TmpDir, app: App) !void {
    var store = try directory.dir.openDir(std.testing.io, "store", .{});
    defer store.close(std.testing.io);
    var out: std.Io.Writer = .fixed(&index);
    try out.writeAll(catalogues.header ++ "\n");
    try add(store, &out, app, .none);
    try store.writeFile(std.testing.io, .{ .sub_path = "index", .data = out.buffered() });
}

pub fn make(directory: *std.testing.TmpDir, damaged: ?[]const u8, damage: Damage) !Paths {
    const io = std.testing.io;
    try directory.dir.createDirPath(io, "store/packages");
    var store = try directory.dir.openDir(io, "store", .{});
    defer store.close(io);
    var out: std.Io.Writer = .fixed(&index);
    try out.writeAll(catalogues.header ++ "\n");
    for (apps) |app| {
        const is_damaged = if (damaged) |name| std.mem.eql(u8, name, app.name) else false;
        try add(store, &out, app, if (is_damaged) damage else .none);
    }
    try store.writeFile(io, .{ .sub_path = "index", .data = out.buffered() });
    try installed_apps.testInstall(io, directory.dir, "apps/wave-log", "1.2.0");
    try installed_apps.testInstall(io, directory.dir, "apps/pocket-timer", "1.0.0");
    try installed_apps.testInstall(io, directory.dir, "apps/trail-log", "1.0.3");
    const root = try directory.dir.realPath(io, &store_path);
    @memcpy(apps_path[0..root], store_path[0..root]);
    return .{
        .store = try std.fmt.bufPrint(store_path[root..], "{s}/store", .{store_path[0..root]}),
        .apps = try std.fmt.bufPrint(apps_path[root..], "{s}/apps", .{apps_path[0..root]}),
    };
}
