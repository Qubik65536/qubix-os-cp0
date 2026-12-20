//! Where this app keeps its files: in .config/qubix of the home folder, which QUBIX_HOME or else
//! HOME names. Files are written beside the old one and renamed, so a failed save loses nothing.

const std = @import("std");

/// The path of a file of this app, or null without a home folder.
pub fn path(environment: *const std.process.Environ.Map, name: []const u8, buffer: []u8) ?[]const u8 {
    const home = nonEmpty(environment.get("QUBIX_HOME")) orelse nonEmpty(environment.get("HOME")) orelse return null;
    return std.fmt.bufPrint(buffer, "{s}/.config/qubix/{s}", .{ home, name }) catch null;
}

fn nonEmpty(text: ?[]const u8) ?[]const u8 {
    const value = text orelse return null;
    return if (value.len == 0) null else value;
}

/// The text of a file, or null when it is missing or can't be read.
pub fn load(io: std.Io, file_path: []const u8, buffer: []u8) ?[]const u8 {
    return std.Io.Dir.cwd().readFile(io, file_path, buffer) catch null;
}

pub fn save(io: std.Io, file_path: []const u8, data: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    if (std.fs.path.dirname(file_path)) |folder| try cwd.createDirPath(io, folder);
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

test "the path follows QUBIX_HOME, then HOME" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqual(null, path(&environment, "keyboard-macros.txt", &buffer));
    try environment.put("HOME", "/home/pi");
    try std.testing.expectEqualStrings("/home/pi/.config/qubix/keyboard-macros.txt", path(&environment, "keyboard-macros.txt", &buffer).?);
    try environment.put("QUBIX_HOME", "sample");
    try std.testing.expectEqualStrings("sample/.config/qubix/keyboard.conf", path(&environment, "keyboard.conf", &buffer).?);
    try environment.put("QUBIX_HOME", "");
    try std.testing.expectEqualStrings("/home/pi/.config/qubix/keyboard.conf", path(&environment, "keyboard.conf", &buffer).?);
}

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
