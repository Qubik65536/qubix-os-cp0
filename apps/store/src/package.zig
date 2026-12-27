//! Packages: an app's folder as a tar archive. The Store unpacks one only after its checksum
//! matches the catalogue, and only as plain files and folders inside the app's own folder.

const builtin = @import("builtin");
const std = @import("std");

pub const Sha256 = std.crypto.hash.sha2.Sha256;
pub const max_files = 64;
/// The most an unpacked app may take, so that a package can't fill the disk.
pub const max_unpacked = 64 << 20;
/// The most an app.conf may have. Home reads no more, so what comes after would do nothing there.
pub const max_conf = 2048;

/// The value of `key = ...` in an app.conf.
pub fn confValue(conf: []const u8, key: []const u8) ?[]const u8 {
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

/// A path inside the archive without a leading "./".
fn withoutDot(path: []const u8) []const u8 {
    var rest = path;
    while (std.mem.startsWith(u8, rest, "./")) rest = rest[2..];
    return std.mem.trimEnd(u8, rest, "/");
}

/// Relative, without .. or backslashes, so it stays inside the app's folder.
fn isSafePath(path: []const u8) bool {
    if (path.len == 0 or path[0] == '/' or std.mem.indexOfAny(u8, path, "\\:") != null) return false;
    var parts = std.mem.splitScalar(u8, path, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..")) return false;
    }
    return true;
}

fn permissions(mode: u32) std.Io.File.Permissions {
    const has_bit = std.Io.File.Permissions.has_executable_bit;
    return if (has_bit and mode & 0o100 != 0) .executable_file else .default_file;
}

/// What a package must be: the app the catalogue lists, at its version.
pub const Expected = struct {
    name: []const u8,
    version: []const u8,
};

/// The names of an app's program. Windows takes the device's program too, which only runs there.
const program_names = if (builtin.os.tag == .windows) [_][]const u8{ "app.exe", "app" } else [_][]const u8{"app"};

/// What lies where an app has its program, or null when nothing does. No link is followed, as what it leads to is no part of the app.
pub fn programIn(io: std.Io, folder: std.Io.Dir) !?std.Io.File.Stat {
    for (program_names) |name| return folder.statFile(io, name, .{ .follow_symlinks = false }) catch |err| if (err == error.FileNotFound) continue else return err;
    return null;
}

/// Whether Home can start that program: a file that isn't empty and may be run. Home and ./qubix ask the same.
pub fn canStart(program: std.Io.File.Stat) bool {
    if (program.kind != .file or program.size == 0) return false;
    return !std.Io.File.Permissions.has_executable_bit or program.permissions.toMode() & 0o100 != 0;
}

/// Whether the unpacked folder is that app: its app.conf names it and its version, and it has
/// a program that can run.
fn check(io: std.Io, folder: std.Io.Dir, expected: Expected) !void {
    // One more, to notice a longer one.
    var buffer: [max_conf + 1]u8 = undefined;
    const conf = folder.readFile(io, "app.conf", &buffer) catch return error.NoAppConf;
    if (conf.len > max_conf) return error.LongConf;
    if (!std.mem.eql(u8, confValue(conf, "name") orelse "", expected.name)) return error.WrongApp;
    if (!std.mem.eql(u8, confValue(conf, "version") orelse "", expected.version)) return error.WrongVersion;
    if (!canStart(try programIn(io, folder) orelse return error.NoProgram)) return error.NoProgram;
}

/// Writes one file of the archive. A failed write gives its own reason, such as a full disk.
fn writeFile(io: std.Io, entries: *std.tar.Iterator, entry: std.tar.Iterator.File, folder: std.Io.Dir, path: []const u8) !void {
    const file = folder.createFile(io, path, .{ .exclusive = true, .permissions = permissions(entry.mode) }) catch |err| return switch (err) {
        // The archive has the same path twice.
        error.PathAlreadyExists => error.BrokenPackage,
        else => err,
    };
    defer file.close(io);
    var buffer: [4096]u8 = undefined;
    var writer = file.writer(io, &buffer);
    entries.streamRemaining(entry, &writer.interface) catch |err| return if (err == error.WriteFailed) writer.err orelse err else err;
    writer.interface.flush() catch |err| return writer.err orelse err;
}

/// Unpacks a tar archive into `folder`, which should be empty. Links, devices and paths that
/// leave the folder are refused, and so is a folder that isn't the app it should be. On an error
/// the caller deletes the folder.
pub fn unpack(io: std.Io, archive: *std.Io.Reader, folder: std.Io.Dir, expected: Expected) !void {
    var name_buffer: [256]u8 = undefined;
    var link_buffer: [256]u8 = undefined;
    var entries: std.tar.Iterator = .init(archive, .{ .file_name_buffer = &name_buffer, .link_name_buffer = &link_buffer });
    var files: usize = 0;
    var total: u64 = 0;
    while (entries.next() catch |err| {
        if (err == error.ReadFailed) return err;
        std.log.info("the archive is broken: {t}", .{err});
        return error.BrokenPackage;
    }) |entry| {
        const path = withoutDot(entry.name);
        if (path.len == 0 and entry.kind == .directory) continue;
        if (!isSafePath(path)) return error.UnsafePath;
        switch (entry.kind) {
            .directory => try folder.createDirPath(io, path),
            .sym_link => return error.LinkInPackage,
            .file => {
                files += 1;
                total += entry.size;
                if (files > max_files) return error.TooManyFiles;
                if (total > max_unpacked) return error.TooBig;
                if (std.fs.path.dirname(path)) |parent| try folder.createDirPath(io, parent);
                try writeFile(io, &entries, entry, folder, path);
            },
        }
    }
    try check(io, folder, expected);
}

/// A package made in memory, for the tests.
pub fn testPackage(buffer: []u8, name: []const u8, version: []const u8, extra: ?[]const u8) ![]const u8 {
    var out: std.Io.Writer = .fixed(buffer);
    var archive: std.tar.Writer = .{ .underlying_writer = &out };
    var conf: [128]u8 = undefined;
    try archive.writeFileBytes("app.conf", try std.fmt.bufPrint(&conf, "name = {s}\nversion = {s}\nlanguage = sh\n", .{ name, version }), .{ .mode = 0o644 });
    try archive.writeFileBytes("icon.txt", "", .{ .mode = 0o644 });
    try archive.writeFileBytes("app", "#!/bin/sh\necho test\n", .{ .mode = 0o755 });
    if (extra) |path| try archive.writeFileBytes(path, "extra", .{ .mode = 0o644 });
    try archive.finishPedantically();
    return out.buffered();
}

fn unpackBytes(io: std.Io, bytes: []const u8, folder: std.Io.Dir, expected: Expected) !void {
    var reader: std.Io.Reader = .fixed(bytes);
    return unpack(io, &reader, folder, expected);
}

var test_archive: [16 * 1024]u8 = undefined;

test "a package unpacks into an app folder, with its program executable" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const bytes = try testPackage(&test_archive, "pocket-timer", "1.1.0", "data/sounds/beep.txt");
    try unpackBytes(io, bytes, directory.dir, .{ .name = "pocket-timer", .version = "1.1.0" });
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("extra", try directory.dir.readFile(io, "data/sounds/beep.txt", &buffer));
    if (std.Io.File.Permissions.has_executable_bit) {
        const stat = try directory.dir.statFile(io, "app", .{});
        try std.testing.expect(stat.permissions.toMode() & 0o100 != 0);
    }
}

test "a package that isn't the app, or leaves its folder, is refused" {
    const io = std.testing.io;
    const cases = [_]struct { name: []const u8, version: []const u8, extra: ?[]const u8, failure: anyerror }{
        .{ .name = "other-app", .version = "1.1.0", .extra = null, .failure = error.WrongApp },
        .{ .name = "pocket-timer", .version = "1.0.0", .extra = null, .failure = error.WrongVersion },
        .{ .name = "pocket-timer", .version = "1.1.0", .extra = "../escape.txt", .failure = error.UnsafePath },
        .{ .name = "pocket-timer", .version = "1.1.0", .extra = "/etc/escape.txt", .failure = error.UnsafePath },
    };
    for (cases) |case| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const bytes = try testPackage(&test_archive, case.name, case.version, case.extra);
        try std.testing.expectError(case.failure, unpackBytes(io, bytes, directory.dir, .{ .name = "pocket-timer", .version = "1.1.0" }));
    }
}

test "an app.conf that is longer than Home reads is refused" {
    const io = std.testing.io;
    const fields = "name = a\nversion = 1\n#";
    for ([_]usize{ max_conf, max_conf + 1 }) |size| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        var conf: [max_conf + 1]u8 = @splat('x');
        conf[0..fields.len].* = fields.*;
        var out: std.Io.Writer = .fixed(&test_archive);
        var archive: std.tar.Writer = .{ .underlying_writer = &out };
        try archive.writeFileBytes("app.conf", conf[0..size], .{ .mode = 0o644 });
        try archive.writeFileBytes("app", "#!/bin/sh\n", .{ .mode = 0o755 });
        try archive.finishPedantically();
        const result = unpackBytes(io, out.buffered(), directory.dir, .{ .name = "a", .version = "1" });
        if (size > max_conf) try std.testing.expectError(error.LongConf, result) else try result;
    }
}

test "a link or a broken archive is refused" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var out: std.Io.Writer = .fixed(&test_archive);
    var archive: std.tar.Writer = .{ .underlying_writer = &out };
    try archive.writeLink("app", "/bin/sh", .{});
    try archive.finishPedantically();
    try std.testing.expectError(error.LinkInPackage, unpackBytes(io, out.buffered(), directory.dir, .{ .name = "a", .version = "1" }));

    const bytes = try testPackage(&test_archive, "pocket-timer", "1.1.0", null);
    var broken: [1000]u8 = undefined;
    @memcpy(&broken, bytes[0..1000]);
    try std.testing.expect(std.meta.isError(unpackBytes(io, &broken, directory.dir, .{ .name = "pocket-timer", .version = "1.1.0" })));
}

test "a hard link, a file listed twice and a program that can't run are refused" {
    const io = std.testing.io;
    const expected: Expected = .{ .name = "pocket-timer", .version = "1.1.0" };
    {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const bytes = try testPackage(&test_archive, "pocket-timer", "1.1.0", "app");
        try std.testing.expectError(error.BrokenPackage, unpackBytes(io, bytes, directory.dir, expected));
    }
    {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const bytes = try testPackage(&test_archive, "pocket-timer", "1.1.0", null);
        // The first header becomes that of a hard link, with its checksum put right.
        const header = test_archive[0..512];
        const before = header[156];
        header[156] = '1';
        const sum = try std.fmt.parseInt(u32, std.mem.trim(u8, header[148..156], " \x00"), 8) + '1' - before;
        _ = try std.fmt.bufPrint(header[148..156], "{o:0>6}\x00 ", .{sum});
        try std.testing.expectError(error.BrokenPackage, unpackBytes(io, bytes, directory.dir, expected));
    }
    // An empty program, and one that may not be run.
    for ([_]struct { []const u8, u32 }{ .{ "", 0o755 }, .{ "#!/bin/sh\n", 0o644 } }) |case| {
        const program, const mode = case;
        if (mode == 0o644 and !std.Io.File.Permissions.has_executable_bit) continue;
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        var out: std.Io.Writer = .fixed(&test_archive);
        var archive: std.tar.Writer = .{ .underlying_writer = &out };
        try archive.writeFileBytes("app.conf", "name = pocket-timer\nversion = 1.1.0\n", .{ .mode = 0o644 });
        try archive.writeFileBytes("app", program, .{ .mode = mode });
        try archive.finishPedantically();
        try std.testing.expectError(error.NoProgram, unpackBytes(io, out.buffered(), directory.dir, expected));
    }
}

test "a write that fails gives its reason" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var out: std.Io.Writer = .fixed(&test_archive);
    var archive: std.tar.Writer = .{ .underlying_writer = &out };
    const program: [10_000]u8 = @splat('#');
    try archive.writeFileBytes("app", &program, .{ .mode = 0o755 });
    try archive.finishPedantically();
    // A limit on the size of files stands in for a full disk.
    const ignore: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.IGN }, .mask = std.posix.sigemptyset(), .flags = 0 };
    var action: std.posix.Sigaction = undefined;
    std.posix.sigaction(.XFSZ, &ignore, &action);
    defer std.posix.sigaction(.XFSZ, &action, null);
    const before = try std.posix.getrlimit(.FSIZE);
    try std.posix.setrlimit(.FSIZE, .{ .cur = 5000, .max = before.max });
    defer std.posix.setrlimit(.FSIZE, before) catch {};
    try std.testing.expectError(error.FileTooBig, unpackBytes(io, out.buffered(), directory.dir, .{ .name = "a", .version = "1" }));
}

test "app.conf values" {
    try std.testing.expectEqualStrings("1.0.0", confValue("# x\nname = a\nversion = 1.0.0\n", "version").?);
    try std.testing.expect(confValue("name = a\n", "version") == null);
    try std.testing.expect(confValue("version =\n", "version") == null);
}
