//! Which of the languages' tools are installed: each is looked up in the folders of PATH,
//! as the shell in Terminal would find it.

const builtin = @import("builtin");
const std = @import("std");
const language = @import("language.zig");

const separator = if (builtin.os.tag == .windows) ';' else ':';
const suffix = if (builtin.os.tag == .windows) ".exe" else "";

/// Whether a program of this name is in one of the folders of `path`.
fn isInPath(io: std.Io, path: []const u8, name: []const u8) bool {
    var folders = std.mem.tokenizeScalar(u8, path, separator);
    while (folders.next()) |folder| {
        var buffer: [1024]u8 = undefined;
        const candidate = std.fmt.bufPrint(&buffer, "{s}/{s}{s}", .{ folder, name, suffix }) catch continue;
        const stat = std.Io.Dir.cwd().statFile(io, candidate, .{}) catch continue;
        if (stat.kind == .directory) continue;
        std.Io.Dir.cwd().access(io, candidate, .{ .execute = true }) catch continue;
        return true;
    }
    return false;
}

/// The tools found in `path`, the value of PATH.
pub fn find(io: std.Io, path: []const u8) language.Tools {
    var tools: language.Tools = .empty;
    for (std.enums.values(language.Tool)) |tool| {
        if (isInPath(io, path, @tagName(tool))) tools.insert(tool);
    }
    return tools;
}

test "a tool is found in any folder of PATH, and only if it can run" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.createDirPath(io, "bin");
    try directory.dir.createDirPath(io, "other/ocaml");
    try directory.dir.writeFile(io, .{ .sub_path = "bin/python3", .data = "#!/bin/sh\n", .flags = .{ .permissions = .executable_file } });
    try directory.dir.writeFile(io, .{ .sub_path = "bin/rustc", .data = "not a program" });
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [2048]u8 = undefined;
    const root = buffer[0..length];
    const path = try std.fmt.bufPrint(&path_buffer, "/no/such/folder::{s}/other:{s}/bin", .{ root, root });
    const tools = find(io, path);
    try std.testing.expect(tools.contains(.python3));
    // A folder named as a tool isn't one, nor a file that can't run.
    try std.testing.expect(!tools.contains(.ocaml));
    try std.testing.expect(!tools.contains(.rustc));
    try std.testing.expect(find(io, "").count() == 0);
}
