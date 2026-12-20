//! Paths as Files builds and shows them: a folder inside another, the parent, and the title.
//! Paths are absolute and use "/", as on Linux.

const std = @import("std");

pub const max_path = 4096;

/// The length of the parent of an absolute path: "/a/b" gives "/a", and "/a" gives "/".
pub fn parentLength(path: []const u8) usize {
    const slash = std.mem.lastIndexOfScalar(u8, path, '/') orelse return 0;
    return if (slash == 0) 1 else slash;
}

/// Adds "/name" to the path of `length` bytes in `buffer`. Returns the new length, or null
/// when it doesn't fit.
pub fn join(buffer: []u8, length: usize, name: []const u8) ?usize {
    const needs_slash = length == 0 or buffer[length - 1] != '/';
    const total = length + @intFromBool(needs_slash) + name.len;
    if (total > buffer.len) return null;
    var end = length;
    if (needs_slash) {
        buffer[end] = '/';
        end += 1;
    }
    @memcpy(buffer[end..total], name);
    return total;
}

/// The folder as the title shows it: `home` as ~, ending in a slash as folders do in the list.
/// The path stays whole; the title bar cuts a long one and ends it in ~, as every title.
pub fn title(path: []const u8, home: []const u8, buffer: *[max_path + 2]u8) []const u8 {
    const is_home = std.mem.startsWith(u8, path, home) and
        (path.len == home.len or path[home.len] == '/' or std.mem.endsWith(u8, home, "/"));
    const rest = if (is_home) path[home.len..] else path;
    const prefix = if (!is_home) "" else if (rest.len > 0 and rest[0] != '/') "~/" else "~";
    const slash = if (std.mem.endsWith(u8, rest, "/") or (rest.len == 0 and prefix.len == 0)) "" else "/";
    @memcpy(buffer[0..prefix.len], prefix);
    @memcpy(buffer[prefix.len..][0..rest.len], rest);
    @memcpy(buffer[prefix.len + rest.len ..][0..slash.len], slash);
    return buffer[0 .. prefix.len + rest.len + slash.len];
}

test "the parent of a path" {
    try std.testing.expectEqual(2, parentLength("/a/b"));
    try std.testing.expectEqual(1, parentLength("/a"));
    try std.testing.expectEqual(1, parentLength("/"));
}

test "a name joins a path with one slash" {
    var buffer: [8]u8 = undefined;
    @memcpy(buffer[0..2], "/a");
    const length = join(&buffer, 2, "bc").?;
    try std.testing.expectEqualStrings("/a/bc", buffer[0..length]);
    buffer[0] = '/';
    try std.testing.expectEqualStrings("/bc", buffer[0..join(&buffer, 1, "bc").?]);
    try std.testing.expectEqual(null, join(&buffer, 5, "long"));
}

test "the title writes home as ~ and keeps a long path whole" {
    var buffer: [max_path + 2]u8 = undefined;
    try std.testing.expectEqualStrings("~/", title("/home/user", "/home/user", &buffer));
    try std.testing.expectEqualStrings("~/notes/", title("/home/user/notes", "/home/user", &buffer));
    // A folder that only starts with the same letters isn't inside home.
    try std.testing.expectEqualStrings("/home/user2/", title("/home/user2", "/home/user", &buffer));
    try std.testing.expectEqualStrings("~/", title("/", "/", &buffer));
    try std.testing.expectEqualStrings("~/etc/", title("/etc", "/", &buffer));
    const long = title("/home/user/projects/qubix/apps/files/src", "/home/user", &buffer);
    try std.testing.expectEqualStrings("~/projects/qubix/apps/files/src/", long);
}
