//! What an entry was when a question showed it. The answer to the question acts on that entry only,
//! and not on another that got its name meanwhile.

const builtin = @import("builtin");
const std = @import("std");

const Dir = std.Io.Dir;
const File = std.Io.File;

pub const Identity = struct {
    kind: File.Kind,
    inode: File.INode,
    size: u64,
    modified: std.Io.Timestamp,
    /// When it was created, in nanoseconds, where the file system knows it. Linux gives the number
    /// of a deleted file to the next one, and then only this tells them apart.
    born: ?i128,

    fn bornAt(parent: Dir, name: []const u8) ?i128 {
        if (builtin.os.tag != .linux) return null;
        const linux = std.os.linux;
        const path = std.posix.toPosixPath(name) catch return null;
        var found = std.mem.zeroes(linux.Statx);
        const result = linux.statx(parent.handle, &path, linux.AT.SYMLINK_NOFOLLOW, .{ .BTIME = true }, &found);
        if (linux.errno(result) != .SUCCESS or !found.mask.BTIME) return null;
        return @as(i128, found.btime.sec) * std.time.ns_per_s + found.btime.nsec;
    }

    /// A link counts as itself, not as what it points to.
    pub fn of(io: std.Io, parent: Dir, name: []const u8) !Identity {
        const stat = try parent.statFile(io, name, .{ .follow_symlinks = false });
        return .{ .kind = stat.kind, .inode = stat.inode, .size = stat.size, .modified = stat.mtime, .born = bornAt(parent, name) };
    }

    /// Whether it is still the same entry. What is in it may have changed.
    pub fn isSame(self: Identity, other: Identity) bool {
        if (self.kind != other.kind or !std.meta.eql(self.born, other.born)) return false;
        // FAT can give an entry that nobody changed a new number.
        return self.inode == other.inode or (self.size == other.size and self.modified.nanoseconds == other.modified.nanoseconds);
    }
};

test "an entry stays the same while it is written, and another with its name isn't" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    try dir.writeFile(io, .{ .sub_path = "a", .data = "one" });
    const seen: Identity = try .of(io, dir, "a");
    try std.testing.expect(seen.isSame(try .of(io, dir, "a")));
    try dir.writeFile(io, .{ .sub_path = "a", .data = "longer" });
    try std.testing.expect(seen.isSame(try .of(io, dir, "a")));
    // Another file with the name, also when it gets the number of the old one.
    try dir.deleteFile(io, "a");
    io.sleep(.fromMilliseconds(20), .awake) catch {};
    try dir.writeFile(io, .{ .sub_path = "a", .data = "another" });
    try std.testing.expect(!seen.isSame(try .of(io, dir, "a")));
    try dir.deleteFile(io, "a");
    try dir.createDir(io, "a", .default_dir);
    try std.testing.expect(!seen.isSame(try .of(io, dir, "a")));
}
