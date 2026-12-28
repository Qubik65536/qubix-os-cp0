//! Reading a file into a document, and saving it so that a failed save leaves the old file
//! as it was, and never what another program wrote there. Drafts are saved the same way.

const std = @import("std");
const kit = @import("kit");
const text = @import("text.zig");

/// Words for the errors that files and the clipboard meet most often.
pub fn describeError(err: anyerror) []const u8 {
    return switch (err) {
        error.AccessDenied, error.PermissionDenied => "no permission",
        error.NoSpaceLeft, error.DiskQuota => "a full disk",
        error.FileNotFound => "no such folder",
        error.ReadOnlyFileSystem => "read-only storage",
        error.NameTooLong => "the name is too long",
        error.PathAlreadyExists, error.IsDir => "a folder is in the way",
        error.NotAFile => "it isn't a regular file",
        // Of the clipboard, which takes less than a file.
        error.InvalidUtf8 => "not UTF-8",
        error.TooLong => "too long",
        error.TooManyDrafts => "too many of this file",
        error.NoFolder => "no home folder",
        error.ReadFailed => "a read error",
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

/// What a path has on the disk. Two that differ mean that another program wrote the file. Its time
/// alone doesn't say so: a copy keeps the old one, and some disks count in steps of two seconds.
pub const Content = union(enum) {
    missing,
    bytes: struct { size: u64, hash: u64 },

    pub fn of(bytes: []const u8) Content {
        return .{ .bytes = .{ .size = bytes.len, .hash = std.hash.Wyhash.hash(0, bytes) } };
    }

    pub fn eql(self: Content, other: Content) bool {
        return std.meta.eql(self, other);
    }
};

/// Reads a whole file, of any size, for what it has.
fn contentOf(io: std.Io, folder: std.Io.Dir, name: []const u8) !Content {
    const stat = folder.statFile(io, name, .{}) catch |err| return if (err == error.FileNotFound) .missing else err;
    // Opening a pipe would wait for a writer.
    if (stat.kind == .directory) return error.IsDir;
    if (stat.kind != .file) return error.NotAFile;
    const file = folder.openFile(io, name, .{}) catch |err| return if (err == error.FileNotFound) .missing else err;
    defer file.close(io);
    var hash: std.hash.Wyhash = .init(0);
    var size: u64 = 0;
    var chunk: [4096]u8 = undefined;
    while (true) {
        const got = try file.readPositionalAll(io, &chunk, size);
        if (got == 0) break;
        hash.update(chunk[0..got]);
        size += got;
    }
    return .{ .bytes = .{ .size = size, .hash = hash.final() } };
}

/// What a path has on the disk now.
pub fn contentAt(io: std.Io, path: []const u8) !Content {
    return contentOf(io, std.Io.Dir.cwd(), path);
}

pub const Loaded = union(enum) {
    /// Its text is in the buffer. When every line ends in CRLF, they are LF there; a file with
    /// both kinds of line ends keeps them as they are. The content is that of the disk.
    text: struct { len: usize, crlf: bool, content: Content },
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
    const on_disk: Content = .of(content);
    const crlf_count = std.mem.count(u8, content, "\r\n");
    const crlf = crlf_count > 0 and crlf_count == std.mem.count(u8, content, "\n");
    return .{ .text = .{ .len = if (crlf) dropCarriageReturns(content) else content.len, .crlf = crlf, .content = on_disk } };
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

/// What a save may replace.
pub const Over = union(enum) {
    /// Whatever has the name.
    anything,
    /// Only a file with this content, or nothing where there was nothing. For anything else the
    /// save fails with error.Changed.
    content: Content,
    /// Nothing at all: the name must be free, or the save fails with error.PathAlreadyExists.
    nothing,
};

/// Who may read what a save writes.
pub const Readers = enum {
    /// Those who may read the file that it replaces. A new file is like any other new one.
    as_before,
    /// Only the user. For a copy of a text whose own file may be private.
    owner,
};

const temporary_length = ".qubix-editor-0123456789abcdef.new".len;

/// Creates the file that a save writes first. Its name is new, so it is never the file of someone
/// else, and it says which program left it when the power goes.
fn createTemporary(io: std.Io, folder: std.Io.Dir, permissions: std.Io.File.Permissions, name: *[temporary_length]u8) !std.Io.File {
    while (true) {
        var random: u64 = undefined;
        io.random(@ptrCast(&random));
        _ = std.fmt.bufPrint(name, ".qubix-editor-{x:0>16}.new", .{random}) catch unreachable;
        return folder.createFile(io, name, .{ .exclusive = true, .permissions = permissions }) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
    }
}

/// Gives a file its name without replacing one that has it.
fn renameToFree(io: std.Io, folder: std.Io.Dir, temporary: []const u8, name: []const u8) !void {
    folder.renamePreserve(temporary, folder, name, io) catch |err| switch (err) {
        // Some file systems can't do both in one step, such as FAT.
        error.OperationUnsupported => {
            if (folder.statFile(io, name, .{ .follow_symlinks = false })) |_| return error.PathAlreadyExists else |_| {}
            try folder.rename(temporary, folder, name, io);
        },
        else => return err,
    };
}

/// Puts the written file in its place, as far as it may replace what is there.
fn place(io: std.Io, folder: std.Io.Dir, temporary: []const u8, name: []const u8, over: Over) !void {
    switch (over) {
        .anything => {},
        .nothing => return renameToFree(io, folder, temporary, name),
        // As late as possible, so that hardly any time is left for another program.
        .content => |expected| {
            if (!expected.eql(try contentOf(io, folder, name))) return error.Changed;
            if (expected == .missing) {
                if (renameToFree(io, folder, temporary, name)) return else |err| if (err != error.PathAlreadyExists) return err;
                // Only a link that points to nothing has the name and no content. It is replaced.
                if (try contentOf(io, folder, name) != .missing) return error.Changed;
            }
        },
    }
    try folder.rename(temporary, folder, name, io);
}

/// Writes the text to a temporary file next to the original, then renames it over the
/// original. A save that fails at any point leaves the original file as it was. The header comes
/// before the text, such as the one that says whose draft it is. Returns what the disk has now.
/// With `held` the new file stays open there, locked from before it has its name.
pub fn saveFor(io: std.Io, readers: Readers, path: []const u8, header: []const u8, bytes: []const u8, crlf: bool, over: Over, held: ?*?std.Io.File) !Content {
    const cwd = std.Io.Dir.cwd();
    // Through a symbolic link, the file it points to changes and the link stays.
    var real_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const real = if (cwd.realPathFile(io, path, &real_buffer)) |length| real_buffer[0..length] else |_| path;
    if (over == .nothing and real.ptr != path.ptr) return error.PathAlreadyExists;
    var folder = try cwd.openDir(io, std.fs.path.dirname(real) orelse ".", .{});
    defer folder.close(io);
    const name = std.fs.path.basename(real);
    const old: ?std.Io.File.Permissions = if (folder.statFile(io, name, .{})) |stat| stat.permissions else |_| null;
    // A rename would replace a file that may not be written.
    if (old != null) try folder.access(io, name, .{ .write = true });

    const wanted = if (readers == .owner) kit.paths.private_file else old;
    var temporary: [temporary_length]u8 = undefined;
    const file = try createTemporary(io, folder, wanted orelse .default_file, &temporary);
    errdefer folder.deleteFile(io, &temporary) catch {};
    const is_locked = held != null and (file.tryLock(io, .exclusive) catch false);
    errdefer if (is_locked) file.close(io);
    {
        defer if (!is_locked) file.close(io);
        // A new file loses the permissions that the umask holds back.
        if (wanted) |permissions| file.setPermissions(io, permissions) catch {};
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
    const written = try contentOf(io, folder, &temporary);
    try place(io, folder, &temporary, name, over);
    if (held) |there| there.* = if (is_locked) file else null;
    return written;
}

pub fn save(io: std.Io, path: []const u8, header: []const u8, bytes: []const u8, crlf: bool, over: Over) !Content {
    return saveFor(io, .as_before, path, header, bytes, crlf, over, null);
}

/// The path of a copy beside a file, such as "notes 2.md" for "notes.md". Null when it doesn't fit.
pub fn numbered(path: []const u8, number: usize, buffer: []u8) ?[]const u8 {
    const ending = std.fs.path.extension(path);
    const copy = std.fmt.bufPrint(buffer, "{s} {d}{s}", .{ path[0 .. path.len - ending.len], number, ending }) catch return null;
    return if (std.fs.path.basename(copy).len > 255) null else copy;
}

/// A path in a fresh folder for a test, relative to the working directory.
fn testPath(directory: *const std.testing.TmpDir, name: []const u8, buffer: []u8) ![]const u8 {
    return std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}/{s}", .{ directory.sub_path, name });
}

var test_bytes: [text.max_bytes]u8 = undefined;

fn saveText(io: std.Io, path: []const u8, bytes: []const u8, crlf: bool) !void {
    _ = try save(io, path, "", bytes, crlf, .anything);
}

/// The folder has these entries and no others, such as a temporary file.
fn expectOnly(folder: std.Io.Dir, names: []const []const u8) !void {
    const io = std.testing.io;
    var listed = try folder.openDir(io, ".", .{ .iterate = true });
    defer listed.close(io);
    var entries = listed.iterate();
    var count: usize = 0;
    while (try entries.next(io)) |_| count += 1;
    try std.testing.expectEqual(names.len, count);
    for (names) |name| _ = try folder.statFile(io, name, .{});
}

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
    try saveText(io, path, "one\nthree\n", loaded.crlf);
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("one\r\nthree\r\n", try directory.dir.readFile(io, "notes.txt", &read_buffer));
    try expectOnly(directory.dir, &.{"notes.txt"});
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
    try saveText(io, path, test_bytes[0..loaded.len], loaded.crlf);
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
    try saveText(io, path, "new", false);
    try std.testing.expectEqual(0o666, (try directory.dir.statFile(io, "shared.txt", .{})).permissions.toMode() & 0o777);

    try setMode(directory.dir, 0o444);
    // Root may write any file.
    directory.dir.access(io, "shared.txt", .{ .write = true }) catch {
        if (saveText(io, path, "changed", false)) |_| return error.ShouldHaveFailed else |err| try std.testing.expectEqualStrings("no permission", describeError(err));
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
    try saveText(io, path, "# New\n", false);
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("# New\n", try directory.dir.readFile(io, "new.md", &read_buffer));
}

test "a save touches no other file, whatever its name" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "old" });
    // Names that an editor could take for its own.
    const others = [_][]const u8{ ".notes.md.save", "notes.md~", ".qubix-editor-1.new" };
    for (others) |name| try directory.dir.writeFile(io, .{ .sub_path = name, .data = "a backup" });
    var path_buffer: [256]u8 = undefined;
    try saveText(io, try testPath(&directory, "notes.md", &path_buffer), "new", false);
    var read_buffer: [64]u8 = undefined;
    for (others) |name| try std.testing.expectEqualStrings("a backup", try directory.dir.readFile(io, name, &read_buffer));
    try expectOnly(directory.dir, &(others ++ .{"notes.md"}));
}

test "a save replaces only what it expects" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const path = try testPath(&directory, "notes.md", &path_buffer);
    var read_buffer: [64]u8 = undefined;
    // Nothing was there when it was opened, and then another program made the file.
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "theirs" });
    try std.testing.expectError(error.Changed, save(io, path, "", "mine", false, .{ .content = .missing }));
    try std.testing.expectError(error.PathAlreadyExists, save(io, path, "", "mine", false, .nothing));
    const loaded = load(io, path, &test_bytes).text;
    // As long as before, so only what is in it tells the difference.
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "THEIRS" });
    try std.testing.expectError(error.Changed, save(io, path, "", "mine", false, .{ .content = loaded.content }));
    try std.testing.expectEqualStrings("THEIRS", try directory.dir.readFile(io, "notes.md", &read_buffer));
    try expectOnly(directory.dir, &.{"notes.md"});
    // What a save wrote is expected by the next one, also with CRLF line ends.
    const first = try save(io, path, "", "mine\n", true, .{ .content = try contentAt(io, path) });
    const second = try save(io, path, "", "mine\ntoo", true, .{ .content = first });
    try std.testing.expectEqualStrings("mine\r\ntoo", try directory.dir.readFile(io, "notes.md", &read_buffer));
    try directory.dir.deleteFile(io, "notes.md");
    try std.testing.expectError(error.Changed, save(io, path, "", "mine", false, .{ .content = second }));
    try std.testing.expectEqual(Content.missing, try contentAt(io, path));
    _ = try save(io, path, "", "mine", false, .nothing);
    try expectOnly(directory.dir, &.{"notes.md"});
}

test "a link that points to nothing is replaced by the first save" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.symLink(io, "gone.md", "link.md", .{});
    var path_buffer: [256]u8 = undefined;
    const path = try testPath(&directory, "link.md", &path_buffer);
    try std.testing.expectEqual(Loaded.missing, load(io, path, &test_bytes));
    _ = try save(io, path, "", "new", false, .{ .content = .missing });
    var read_buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("new", try directory.dir.readFile(io, "link.md", &read_buffer));
}

test "a copy gets a number before its ending" {
    var buffer: [300]u8 = undefined;
    try std.testing.expectEqualStrings("a.b/notes 2.md", numbered("a.b/notes.md", 2, &buffer).?);
    try std.testing.expectEqualStrings("a.b/Makefile 3", numbered("a.b/Makefile", 3, &buffer).?);
    try std.testing.expectEqualStrings(".profile 2", numbered(".profile", 2, &buffer).?);
    const long: [254]u8 = @splat('n');
    try std.testing.expectEqual(null, numbered(&long, 2, &buffer));
}

test "a failed save leaves the original intact" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "original" });
    var path_buffer: [256]u8 = undefined;
    // A folder that has the name in the meantime makes the last step fail.
    try directory.dir.createDirPath(io, "folder/inside");
    if (saveText(io, try testPath(&directory, "folder", &path_buffer), "changed", false)) |_| return error.ShouldHaveFailed else |_| {}
    try expectOnly(directory.dir, &.{ "main.zig", "folder" });
    // A folder that doesn't exist fails too, and creates nothing.
    const nowhere = try testPath(&directory, "missing/main.zig", &path_buffer);
    try std.testing.expectError(error.FileNotFound, saveText(io, nowhere, "changed", false));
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
    try std.testing.expectError(error.NoSpaceLeft, saveText(io, path, "a longer text", false));
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("original", try directory.dir.readFile(io, "main.zig", &read_buffer));
    try expectOnly(directory.dir, &.{"main.zig"});
    // What fits is saved.
    _ = try save(io, path, "#", "ab", false, .anything);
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
