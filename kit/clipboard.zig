//! The clipboard: one text that every app can copy to and paste from.
//!
//!     try kit.clipboard.write(io, environment, "text");
//!     var buffer: [kit.clipboard.max_bytes]u8 = undefined; // large: not on the stack
//!     const text = try kit.clipboard.read(io, environment, &buffer);
//!
//! It is a file that only the user can read, "clipboard" in $XDG_RUNTIME_DIR/qubix, which is
//! gone after a restart. Without XDG_RUNTIME_DIR, and with QUBIX_HOME, it is in the folder of
//! paths.state. It is written whole and renamed into place, so an app never reads half of it.
//!
//! It holds text only, in UTF-8. Text that is too long is refused, never cut. In the browser
//! build there are no files: writing does nothing, and the clipboard is always empty.

const builtin = @import("builtin");
const std = @import("std");
const paths = @import("paths.zig");

const Map = std.process.Environ.Map;

/// The longest text, the size of Editor's documents.
pub const max_bytes = 256 * 1024;

const has_files = builtin.os.tag != .freestanding;
const file_name = "clipboard";

/// Where the clipboard is.
fn pathOf(environment: *const Map, buffer: []u8) ?[]const u8 {
    return paths.runtime(environment, file_name, buffer);
}

/// Puts a text on the clipboard, in place of the last one. Fails with error.TooLong past
/// max_bytes, error.InvalidUtf8, error.NoFolder without a home folder, or as writing a file
/// does; the last text then stays.
pub fn write(io: std.Io, environment: *const Map, text: []const u8) !void {
    if (!has_files) return;
    if (text.len > max_bytes) return error.TooLong;
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
    var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const place = pathOf(environment, &path) orelse return error.NoFolder;
    // The file is new each time, so it never keeps the permissions of an older one.
    var file = try std.Io.Dir.cwd().createFileAtomic(io, place, .{
        .permissions = if (builtin.os.tag == .windows) .default_file else .fromMode(0o600),
        .make_path = true,
        .replace = true,
    });
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, text);
    try file.replace(io);
}

/// The text on the clipboard, in the buffer, or "" when nothing was copied. A buffer of
/// max_bytes always has room; a smaller one fails with error.TooLong for a longer text.
pub fn read(io: std.Io, environment: *const Map, buffer: []u8) ![]const u8 {
    if (!has_files) return "";
    var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const place = pathOf(environment, &path) orelse return "";
    const file = paths.openFile(io, .cwd(), place, .{}) catch |err| return if (err == error.FileNotFound) "" else err;
    defer file.close(io);
    var reader = file.reader(io, &.{});
    const text = buffer[0..try reader.interface.readSliceShort(buffer)];
    var more: [1]u8 = undefined;
    if (try reader.interface.readSliceShort(&more) > 0) return error.TooLong;
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
    return text;
}

/// Too large for the stack.
var test_text: [max_bytes + 1]u8 = undefined;
var test_buffer: [max_bytes]u8 = undefined;

/// The folder of a test, by its whole path.
fn folderOf(directory: *std.testing.TmpDir, buffer: []u8) ![]const u8 {
    return buffer[0..try directory.dir.realPathFile(std.testing.io, ".", buffer)];
}

test "a text is read as it was written, and the next one takes its place" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{ .iterate = true });
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("XDG_RUNTIME_DIR", try folderOf(&directory, &folder));

    try std.testing.expectEqualStrings("", try read(io, &environment, &test_buffer));
    try write(io, &environment, "first, and longer");
    try write(io, &environment, "你好\n");
    try std.testing.expectEqualStrings("你好\n", try read(io, &environment, &test_buffer));
    try write(io, &environment, "");
    try std.testing.expectEqualStrings("", try read(io, &environment, &test_buffer));

    // One file, which only the user can read, and nothing left of the writing.
    if (builtin.os.tag != .windows) {
        const stat = try directory.dir.statFile(io, "qubix/clipboard", .{});
        try std.testing.expectEqual(0o600, stat.permissions.toMode() & 0o777);
    }
    var qubix = try directory.dir.openDir(io, "qubix", .{ .iterate = true });
    defer qubix.close(io);
    var entries = qubix.iterate();
    var count: usize = 0;
    while (try entries.next(io)) |_| count += 1;
    try std.testing.expectEqual(1, count);
}

test "a pipe in the place of the clipboard holds nothing up, and the next text takes its place" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("XDG_RUNTIME_DIR", try folderOf(&directory, &folder));
    try directory.dir.createDirPath(io, "qubix");
    var path: [std.Io.Dir.max_path_bytes]u8 = undefined;
    var pipes: paths.TestPipes = try .make(io, &.{pathOf(&environment, &path).?});
    const text = read(io, &environment, &test_buffer);
    const written = write(io, &environment, "new");
    try pipes.expectNoWait();
    try std.testing.expectError(error.NotAFile, text);
    try written;
    try std.testing.expectEqualStrings("new", try read(io, &environment, &test_buffer));
}

test "a text that is too long or not UTF-8 is refused, and the last one stays" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_HOME", try folderOf(&directory, &folder));

    @memset(&test_text, 'x');
    try write(io, &environment, test_text[0..max_bytes]);
    try std.testing.expectEqual(max_bytes, (try read(io, &environment, &test_buffer)).len);
    try write(io, &environment, "kept");
    try std.testing.expectError(error.TooLong, write(io, &environment, &test_text));
    try std.testing.expectError(error.InvalidUtf8, write(io, &environment, "a\xff"));
    try std.testing.expectEqualStrings("kept", try read(io, &environment, &test_buffer));
    // A buffer without room for all of it gets an error, not a part.
    var exact: [4]u8 = undefined;
    try std.testing.expectEqualStrings("kept", try read(io, &environment, &exact));
    var small: [3]u8 = undefined;
    try std.testing.expectError(error.TooLong, read(io, &environment, &small));
    // What another program left there is checked too.
    try directory.dir.writeFile(io, .{ .sub_path = ".local/state/qubix/clipboard", .data = "\xff" });
    try std.testing.expectError(error.InvalidUtf8, read(io, &environment, &test_buffer));
}

test "the clipboard is in the runtime folder, else with the state, and QUBIX_HOME moves it" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqual(null, pathOf(&environment, &buffer));
    try std.testing.expectError(error.NoFolder, write(std.testing.io, &environment, "x"));
    try std.testing.expectEqualStrings("", try read(std.testing.io, &environment, &buffer));
    try environment.put("HOME", "/home/pi");
    try environment.put("XDG_RUNTIME_DIR", "run");
    try std.testing.expectEqualStrings("/home/pi/.local/state/qubix/clipboard", pathOf(&environment, &buffer).?);
    try environment.put("XDG_RUNTIME_DIR", "/run/user/1000");
    try std.testing.expectEqualStrings("/run/user/1000/qubix/clipboard", pathOf(&environment, &buffer).?);
    try environment.put("QUBIX_HOME", "/tmp/try");
    try std.testing.expectEqualStrings("/tmp/try/.local/state/qubix/clipboard", pathOf(&environment, &buffer).?);
}
