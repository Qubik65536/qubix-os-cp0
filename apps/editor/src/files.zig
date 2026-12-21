//! Reading a file into a document, and saving it so that a failed save leaves the old file
//! as it was. Drafts are saved the same way.

const std = @import("std");
const text = @import("text.zig");

/// Words for the errors that files and the clipboard meet most often.
pub fn describeError(err: anyerror) []const u8 {
    return switch (err) {
        error.AccessDenied, error.PermissionDenied => "no permission",
        error.NoSpaceLeft, error.DiskQuota => "the disk is full",
        error.FileNotFound => "no such folder",
        error.ReadOnlyFileSystem => "read-only storage",
        error.NameTooLong => "the name is too long",
        error.PathAlreadyExists, error.IsDir => "a folder is in the way",
        // Of the clipboard, which takes less than a file.
        error.InvalidUtf8 => "not UTF-8",
        error.TooLong => "too long",
        error.NoFolder => "no home folder",
        error.ReadFailed => "reading failed",
        else => @errorName(err),
    };
}

/// Why a file wasn't opened.
pub const Refusal = union(enum) {
    too_large,
    /// It has NUL bytes, which text never has.
    binary,
    folder,
    not_a_file,
    /// The error that reading it gave.
    unreadable: anyerror,

    pub fn describe(self: Refusal, buffer: []u8) []const u8 {
        return switch (self) {
            .too_large => "It is larger than 256 KiB.",
            .binary => "It has NUL bytes, so it isn't text.",
            .folder => "It is a folder.",
            .not_a_file => "It isn't a regular file.",
            .unreadable => |err| std.fmt.bufPrint(buffer, "Reading it failed: {s}.", .{describeError(err)}) catch "Reading it failed.",
        };
    }
};

pub const Loaded = union(enum) {
    /// Its text is in the buffer. When every line ends in CRLF, they are LF there; a file with
    /// both kinds of line ends keeps them as they are.
    text: struct { len: usize, crlf: bool },
    /// There is no file yet: the first save creates it.
    missing,
    refused: Refusal,
};

/// Turns each CRLF into LF in place and returns the new length.
fn dropCarriageReturns(bytes: []u8) usize {
    var length: usize = 0;
    for (bytes, 0..) |byte, index| {
        if (byte == '\r' and index + 1 < bytes.len and bytes[index + 1] == '\n') continue;
        bytes[length] = byte;
        length += 1;
    }
    return length;
}

pub fn load(io: std.Io, path: []const u8, buffer: *[text.max_bytes]u8) Loaded {
    const cwd = std.Io.Dir.cwd();
    const stat = cwd.statFile(io, path, .{}) catch |err| return switch (err) {
        error.FileNotFound => .missing,
        else => .{ .refused = .{ .unreadable = err } },
    };
    switch (stat.kind) {
        .file => {},
        .directory => return .{ .refused = .folder },
        else => return .{ .refused = .not_a_file },
    }
    if (stat.size > text.max_bytes) return .{ .refused = .too_large };
    const content = cwd.readFile(io, path, buffer) catch |err| return .{ .refused = .{ .unreadable = err } };
    if (std.mem.findScalar(u8, content, 0) != null) return .{ .refused = .binary };
    const crlf_count = std.mem.count(u8, content, "\r\n");
    const crlf = crlf_count > 0 and crlf_count == std.mem.count(u8, content, "\n");
    return .{ .text = .{ .len = if (crlf) dropCarriageReturns(content) else content.len, .crlf = crlf } };
}

/// For tests: how many bytes fit before the disk is full, or null for room enough. A save
/// that needs more writes that many, then fails as a full disk makes it fail.
pub var simulated_room: ?usize = null;

fn writeText(writer: *std.Io.Writer, bytes: []const u8, crlf: bool) std.Io.Writer.Error!void {
    if (!crlf) return writer.writeAll(bytes);
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    var first = true;
    while (lines.next()) |line| {
        if (!first) try writer.writeAll("\r\n");
        try writer.writeAll(line);
        first = false;
    }
}

/// Writes the header and the text as far as the simulated room allows, then fails.
fn writeUntilFull(writer: *std.Io.Writer, room: usize, header: []const u8, bytes: []const u8) !void {
    const header_part = header[0..@min(room, header.len)];
    try writer.writeAll(header_part);
    try writer.writeAll(bytes[0..@min(room - header_part.len, bytes.len)]);
    try writer.flush();
    return error.NoSpaceLeft;
}

/// Writes the text to a temporary file next to the original, then renames it over the
/// original. A save that fails at any point leaves the original file as it was.
pub fn save(io: std.Io, path: []const u8, bytes: []const u8, crlf: bool) !void {
    return saveWithHeader(io, path, "", bytes, crlf);
}

/// The same, with a header before the text, such as the one that says whose draft it is.
pub fn saveWithHeader(io: std.Io, path: []const u8, header: []const u8, bytes: []const u8, crlf: bool) !void {
    const cwd = std.Io.Dir.cwd();
    // Through a symbolic link, the file it points to changes and the link stays.
    var real_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const real = if (cwd.realPathFile(io, path, &real_buffer)) |length| real_buffer[0..length] else |_| path;
    var folder = try cwd.openDir(io, std.fs.path.dirname(real) orelse ".", .{});
    defer folder.close(io);
    const name = std.fs.path.basename(real);
    const old: ?std.Io.File.Permissions = if (folder.statFile(io, name, .{})) |stat| stat.permissions else |_| null;
    // A rename would replace a file that may not be written.
    if (old != null) try folder.access(io, name, .{ .write = true });

    var temporary_buffer: [std.Io.Dir.max_name_bytes]u8 = undefined;
    const temporary = std.fmt.bufPrint(&temporary_buffer, ".{s}.save", .{name}) catch return error.NameTooLong;
    // One left behind by a save that was cut short.
    folder.deleteFile(io, temporary) catch {};
    const file = try folder.createFile(io, temporary, .{ .exclusive = true, .permissions = old orelse .default_file });
    errdefer folder.deleteFile(io, temporary) catch {};
    {
        defer file.close(io);
        // A new file loses the permissions that the umask holds back.
        if (old) |permissions| file.setPermissions(io, permissions) catch {};
        var buffer: [4096]u8 = undefined;
        var writer = file.writer(io, &buffer);
        if (simulated_room) |room| if (header.len + bytes.len > room) {
            writeUntilFull(&writer.interface, room, header, bytes) catch |err| return writer.err orelse err;
        };
        writer.interface.writeAll(header) catch return writer.err orelse error.WriteFailed;
        writeText(&writer.interface, bytes, crlf) catch return writer.err orelse error.WriteFailed;
        writer.interface.flush() catch return writer.err orelse error.WriteFailed;
        // On disk before the rename, so that a power cut can't leave an empty file.
        try file.sync(io);
    }
    try folder.rename(temporary, folder, name, io);
}

/// A path in a fresh folder for a test, relative to the working directory.
fn testPath(directory: *const std.testing.TmpDir, name: []const u8, buffer: []u8) ![]const u8 {
    return std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}/{s}", .{ directory.sub_path, name });
}

var test_bytes: [text.max_bytes]u8 = undefined;

test "a save replaces the file and keeps CRLF line ends" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "notes.txt", .data = "one\r\ntwo\r\n" });
    var path_buffer: [256]u8 = undefined;
    const path = try testPath(&directory, "notes.txt", &path_buffer);

    const loaded = load(io, path, &test_bytes).text;
    try std.testing.expect(loaded.crlf);
    try std.testing.expectEqualStrings("one\ntwo\n", test_bytes[0..loaded.len]);
    try save(io, path, "one\nthree\n", loaded.crlf);
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("one\r\nthree\r\n", try directory.dir.readFile(io, "notes.txt", &read_buffer));
    // No temporary file is left.
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, ".notes.txt.save", .{}));
}

test "a file with both kinds of line ends keeps each" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const mixed = "one\r\ntwo\nthree\r\n";
    try directory.dir.writeFile(io, .{ .sub_path = "mixed.txt", .data = mixed });
    var path_buffer: [256]u8 = undefined;
    const path = try testPath(&directory, "mixed.txt", &path_buffer);
    const loaded = load(io, path, &test_bytes).text;
    try save(io, path, test_bytes[0..loaded.len], loaded.crlf);
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings(mixed, try directory.dir.readFile(io, "mixed.txt", &read_buffer));
}

test "a save keeps a file's permissions, and a read-only or unreadable file says why" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "shared.txt", .data = "old" });
    var path_buffer: [256]u8 = undefined;
    const path = try testPath(&directory, "shared.txt", &path_buffer);
    const setMode = struct {
        fn set(folder: std.Io.Dir, mode: std.posix.mode_t) !void {
            const file = try folder.openFile(std.testing.io, "shared.txt", .{});
            defer file.close(std.testing.io);
            try file.setPermissions(std.testing.io, .fromMode(mode));
        }
    }.set;
    try setMode(directory.dir, 0o666);
    try save(io, path, "new", false);
    try std.testing.expectEqual(0o666, (try directory.dir.statFile(io, "shared.txt", .{})).permissions.toMode() & 0o777);

    try setMode(directory.dir, 0o444);
    // Root may write any file.
    directory.dir.access(io, "shared.txt", .{ .write = true }) catch {
        if (save(io, path, "changed", false)) |_| return error.ShouldHaveFailed else |err| try std.testing.expectEqualStrings("no permission", describeError(err));
        var read_buffer: [64]u8 = undefined;
        try std.testing.expectEqualStrings("new", try directory.dir.readFile(io, "shared.txt", &read_buffer));
        try setMode(directory.dir, 0);
        var reason: [64]u8 = undefined;
        try std.testing.expectEqualStrings("Reading it failed: no permission.", load(io, path, &test_bytes).refused.describe(&reason));
    };
}

test "a missing file is created by the first save" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const path = try testPath(&directory, "new.md", &path_buffer);
    try std.testing.expectEqual(Loaded.missing, load(io, path, &test_bytes));
    try save(io, path, "# New\n", false);
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("# New\n", try directory.dir.readFile(io, "new.md", &read_buffer));
}

test "a failed save leaves the original intact" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "original" });
    // A folder where the temporary file must go makes the save fail before the rename.
    try directory.dir.createDir(io, ".main.zig.save", .default_dir);
    var path_buffer: [256]u8 = undefined;
    const path = try testPath(&directory, "main.zig", &path_buffer);
    if (save(io, path, "changed", false)) |_| return error.ShouldHaveFailed else |_| {}
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("original", try directory.dir.readFile(io, "main.zig", &read_buffer));
    // A folder that doesn't exist fails too, and creates nothing.
    const nowhere = try testPath(&directory, "missing/main.zig", &path_buffer);
    try std.testing.expectError(error.FileNotFound, save(io, nowhere, "changed", false));
}

test "a disk that fills up during a save leaves the original intact" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "original" });
    var path_buffer: [256]u8 = undefined;
    const path = try testPath(&directory, "main.zig", &path_buffer);
    simulated_room = 3;
    defer simulated_room = null;
    try std.testing.expectError(error.NoSpaceLeft, save(io, path, "a longer text", false));
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("original", try directory.dir.readFile(io, "main.zig", &read_buffer));
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, ".main.zig.save", .{}));
    // What fits is saved.
    try saveWithHeader(io, path, "#", "ab", false);
    try std.testing.expectEqualStrings("#ab", try directory.dir.readFile(io, "main.zig", &read_buffer));
}

test "large files, binary files and folders are refused" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    @memset(&test_bytes, 'a');
    const large = try directory.dir.createFile(io, "large.txt", .{});
    try large.setLength(io, text.max_bytes + 1);
    large.close(io);
    try directory.dir.writeFile(io, .{ .sub_path = "image.png", .data = "PNG\x00\x01" });
    try directory.dir.writeFile(io, .{ .sub_path = "exact.txt", .data = &test_bytes });
    var path_buffer: [256]u8 = undefined;
    try std.testing.expectEqual(Refusal.too_large, load(io, try testPath(&directory, "large.txt", &path_buffer), &test_bytes).refused);
    try std.testing.expectEqual(Refusal.binary, load(io, try testPath(&directory, "image.png", &path_buffer), &test_bytes).refused);
    try std.testing.expectEqual(Refusal.folder, load(io, try testPath(&directory, "", &path_buffer), &test_bytes).refused);
    try std.testing.expectEqual(text.max_bytes, load(io, try testPath(&directory, "exact.txt", &path_buffer), &test_bytes).text.len);
}
