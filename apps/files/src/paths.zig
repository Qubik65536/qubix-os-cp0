//! Paths as Files builds and shows them: a folder inside another, the parent, and the title.
//! Paths are absolute and use "/", as on Linux.

const std = @import("std");
const kit = @import("kit");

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
/// A long path is cut from the left to `room` characters, after "...". The cut moves to a
/// slash when it can, so that only whole names show.
pub fn title(path: []const u8, home: []const u8, room: usize, buffer: []u8) []const u8 {
    std.debug.assert(room >= 4 and buffer.len >= room);
    const is_home = std.mem.startsWith(u8, path, home) and
        (path.len == home.len or path[home.len] == '/' or std.mem.endsWith(u8, home, "/"));
    const rest = if (is_home) path[home.len..] else path;
    const prefix = if (!is_home) "" else if (rest.len > 0 and rest[0] != '/') "~/" else "~";
    const slash = if (std.mem.endsWith(u8, rest, "/") or (rest.len == 0 and prefix.len == 0)) "" else "/";
    if (prefix.len + rest.len + slash.len <= room) {
        @memcpy(buffer[0..prefix.len], prefix);
        @memcpy(buffer[prefix.len..][0..rest.len], rest);
        @memcpy(buffer[prefix.len + rest.len ..][0..slash.len], slash);
        return buffer[0 .. prefix.len + rest.len + slash.len];
    }
    const marker = "...";
    var start = rest.len - (room - marker.len - slash.len);
    // A character of several bytes stays whole.
    while (!kit.utf8.isBoundary(rest, start)) start += 1;
    var tail = rest[start..];
    if (std.mem.indexOfScalar(u8, tail, '/')) |index| {
        if (index > 0 and index + 1 < tail.len) tail = tail[index..];
    }
    @memcpy(buffer[0..marker.len], marker);
    @memcpy(buffer[marker.len..][0..tail.len], tail);
    @memcpy(buffer[marker.len + tail.len ..][0..slash.len], slash);
    return buffer[0 .. marker.len + tail.len + slash.len];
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

test "the title writes home as ~ and cuts a long path from the left" {
    var buffer: [24]u8 = undefined;
    try std.testing.expectEqualStrings("~/", title("/home/user", "/home/user", 24, &buffer));
    try std.testing.expectEqualStrings("~/notes/", title("/home/user/notes", "/home/user", 24, &buffer));
    // A folder that only starts with the same letters isn't inside home.
    try std.testing.expectEqualStrings("/home/user2/", title("/home/user2", "/home/user", 24, &buffer));
    try std.testing.expectEqualStrings("~/", title("/", "/", 24, &buffer));
    try std.testing.expectEqualStrings("~/etc/", title("/etc", "/", 24, &buffer));
    const cut = title("/home/user/projects/qubix/apps/files/src", "/home/user", 24, &buffer);
    try std.testing.expectEqualStrings(".../apps/files/src/", cut);
    try std.testing.expect(cut.len <= 24);
    const one_long_name = title("/home/user/a-folder-with-a-very-long-name", "/home/user", 12, &buffer);
    try std.testing.expectEqualStrings("...ong-name/", one_long_name);
    const chinese = title("/h/\u{4f60}\u{597d}\u{4e16}\u{754c}", "/h", 12, &buffer);
    try std.testing.expectEqualStrings("...\u{4e16}\u{754c}/", chinese);
}
