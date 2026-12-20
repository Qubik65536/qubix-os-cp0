//! Reads and writes this app's files, which lie where kit.paths.config puts them. Files are
//! written beside the old one and renamed, so a failed save loses nothing.

const std = @import("std");
const kit = @import("kit");

/// The text of a file, or null when it is missing or can't be read.
pub fn load(io: std.Io, file_path: []const u8, buffer: []u8) ?[]const u8 {
    return std.Io.Dir.cwd().readFile(io, file_path, buffer) catch null;
}

pub fn save(io: std.Io, file_path: []const u8, data: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    try kit.paths.makeParent(io, file_path);
    var temporary_buffer: [1100]u8 = undefined;
    const temporary = try std.fmt.bufPrint(&temporary_buffer, "{s}.new", .{file_path});
    cwd.writeFile(io, .{ .sub_path = temporary, .data = data }) catch |err| {
        cwd.deleteFile(io, temporary) catch {};
        return err;
    };
    try cwd.rename(temporary, cwd, file_path, io);
}

/// A file and the means to write it.
pub const File = struct {
    io: std.Io,
    path: []const u8,

    pub fn write(self: File, data: []const u8) !void {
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
    try std.testing.expectEqual(null, load(io, file_path, &read));
    try save(io, file_path, "one");
    try save(io, file_path, "two");
    try std.testing.expectEqualStrings("two", load(io, file_path, &read).?);
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "qubix/test.txt.new", .{}));
}
