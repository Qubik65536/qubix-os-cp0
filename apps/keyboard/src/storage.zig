//! Reads and writes this app's files, which lie where kit.paths.config puts them. A save
//! replaces the file in one step, so a failed one loses nothing.

const std = @import("std");
const kit = @import("kit");

/// The text of a file, or null when it is missing. One that fills the buffer can go on after it, so it
/// counts as one that can't be read: a save would cut its end off.
pub fn load(io: std.Io, file_path: []const u8, buffer: []u8) !?[]const u8 {
    const text = kit.paths.readFile(io, .cwd(), file_path, buffer) catch |err| return if (err == error.FileNotFound) null else err;
    return if (text.len < buffer.len) text else error.FileTooBig;
}

pub fn save(io: std.Io, file_path: []const u8, data: []const u8) !void {
    try kit.paths.replaceFile(io, file_path, data);
}

/// A file and the means to read and write it.
pub const File = struct {
    io: std.Io,
    path: []const u8,
    /// The file is there, but couldn't be read. What the app knows then isn't what the file has, so nothing
    /// is saved over it until it can be read.
    is_unread: bool = false,

    /// The text, or null when there is none or `is_unread`.
    pub fn read(self: *File, buffer: []u8) ?[]const u8 {
        const text = load(self.io, self.path, buffer);
        self.is_unread = std.meta.isError(text);
        return text catch |err| {
            std.log.info("can't read {s}: {t}", .{ self.path, err });
            return null;
        };
    }

    pub fn write(self: File, data: []const u8) !void {
        if (self.is_unread) return error.Unread;
        try save(self.io, self.path, data);
    }
};

test "a file is saved, replaced and read again" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, "{s}/qubix/test.txt", .{buffer[0..length]});
    var read: [64]u8 = undefined;
    try std.testing.expectEqual(null, try load(io, file_path, &read));
    try save(io, file_path, "one");
    try save(io, file_path, "two");
    try std.testing.expectEqualStrings("two", (try load(io, file_path, &read)).?);
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "qubix/test.txt.new", .{}));
}

test "nothing is saved over a file that can't be read, until it can be" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1100]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1200]u8 = undefined;
    var file: File = .{ .io = io, .path = try std.fmt.bufPrint(&path_buffer, "{s}/test.txt", .{buffer[0..length]}) };
    var read: [8]u8 = undefined;
    try std.testing.expectEqual(null, file.read(&read));
    try std.testing.expect(!file.is_unread);
    // Longer than the app reads.
    try directory.dir.writeFile(io, .{ .sub_path = "test.txt", .data = "the user's own" });
    try std.testing.expectEqual(null, file.read(&read));
    try std.testing.expectError(error.Unread, file.write("mine"));
    var whole: [32]u8 = undefined;
    try std.testing.expectEqualStrings("the user's own", try directory.dir.readFile(io, "test.txt", &whole));
    try directory.dir.writeFile(io, .{ .sub_path = "test.txt", .data = "short" });
    try std.testing.expectEqualStrings("short", file.read(&read).?);
    try file.write("mine");
    // Windows has no Unix modes, and root reads everything.
    if (@import("builtin").os.tag == .windows) return;
    try directory.dir.setFilePermissions(io, "test.txt", .fromMode(0), .{});
    if (directory.dir.readFile(io, "test.txt", &whole)) |_| return else |_| {}
    try std.testing.expectEqual(null, file.read(&read));
    try std.testing.expectError(error.Unread, file.write("lost"));
    try directory.dir.setFilePermissions(io, "test.txt", .fromMode(0o600), .{});
    try std.testing.expectEqualStrings("mine", file.read(&read).?);
}
