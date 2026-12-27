//! What an entry was when the user chose it. What follows acts on that entry only, and not on
//! another that got its name meanwhile.

const builtin = @import("builtin");
const std = @import("std");

const Dir = std.Io.Dir;
const File = std.Io.File;

/// The tests say here that the numbers of entries don't last, as on FAT.
pub var is_trial_without_numbers = false;

/// How sure it is that two looks saw the same entry.
pub const Likeness = enum {
    same,
    other,
    /// It looks the same, but the file system can't say so. Only the user can.
    unsure,
};

pub const Identity = struct {
    kind: File.Kind,
    inode: File.INode,
    size: u64,
    modified: std.Io.Timestamp,
    /// The disk it is on, as two disks can give the same number.
    device: u64 = 0,
    /// When it was created, in nanoseconds, where the file system knows it. Linux gives the number
    /// of a deleted file to the next one, and then only this tells them apart.
    born: ?i128 = null,
    /// Whether an entry keeps its number while nobody changes it.
    has_lasting_number: bool = true,

    /// FAT has no numbers. Linux makes them up, and may do so again when it needs the memory.
    fn lasts(parent: Dir) bool {
        if (is_trial_without_numbers) return false;
        if (builtin.os.tag != .linux) return true;
        // struct statfs: its first word says which file system it is.
        var words: [64]usize = @splat(0);
        const result = std.os.linux.syscall2(.fstatfs, @bitCast(@as(isize, parent.handle)), @intFromPtr(&words));
        if (std.os.linux.errno(result) != .SUCCESS) return false;
        return switch (words[0]) {
            // FAT, exFAT, and those that a program provides.
            0x4d44, 0x2011bab0, 0x65735546 => false,
            else => true,
        };
    }

    /// Adds what only the system itself tells.
    fn addDetails(self: *Identity, parent: Dir, name: []const u8) void {
        self.has_lasting_number = lasts(parent);
        const path = std.posix.toPosixPath(name) catch return;
        if (builtin.os.tag == .linux) {
            const linux = std.os.linux;
            var found = std.mem.zeroes(linux.Statx);
            const result = linux.statx(parent.handle, &path, linux.AT.SYMLINK_NOFOLLOW, .{ .BTIME = true }, &found);
            if (linux.errno(result) != .SUCCESS) return;
            self.device = @as(u64, found.dev_major) << 32 | found.dev_minor;
            if (found.mask.BTIME) self.born = @as(i128, found.btime.sec) * std.time.ns_per_s + found.btime.nsec;
        } else if (builtin.os.tag.isDarwin()) {
            var found: std.c.Stat = undefined;
            if (std.c.fstatat(parent.handle, &path, &found, std.c.AT.SYMLINK_NOFOLLOW) == 0) self.device = @intCast(@as(u32, @bitCast(found.dev)));
        }
    }

    /// A link counts as itself, not as what it points to.
    pub fn of(io: std.Io, parent: Dir, name: []const u8) !Identity {
        const stat = try parent.statFile(io, name, .{ .follow_symlinks = false });
        var found: Identity = .{ .kind = stat.kind, .inode = stat.inode, .size = stat.size, .modified = stat.mtime };
        found.addDetails(parent, name);
        return found;
    }

    /// Whether it is still the same entry. What is in it may have changed.
    pub fn compare(self: Identity, found: Identity) Likeness {
        if (self.kind != found.kind or self.device != found.device) return .other;
        const has_numbers = self.has_lasting_number and found.has_lasting_number;
        if (!is_trial_without_numbers and !std.meta.eql(self.born, found.born)) return .other;
        if (self.inode == found.inode) return .same;
        if (has_numbers or self.size != found.size or self.modified.nanoseconds != found.modified.nanoseconds) return .other;
        return .unsure;
    }
};

test "an entry stays the same while it is written, and another with its name isn't" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const dir = directory.dir;
    try dir.writeFile(io, .{ .sub_path = "a", .data = "one" });
    const seen: Identity = try .of(io, dir, "a");
    try std.testing.expectEqual(.same, seen.compare(try .of(io, dir, "a")));
    try dir.writeFile(io, .{ .sub_path = "a", .data = "longer" });
    try std.testing.expectEqual(.same, seen.compare(try .of(io, dir, "a")));
    // Another file with the name, also when it gets the number of the old one.
    try dir.deleteFile(io, "a");
    io.sleep(.fromMilliseconds(20), .awake) catch {};
    try dir.writeFile(io, .{ .sub_path = "a", .data = "another" });
    try std.testing.expectEqual(.other, seen.compare(try .of(io, dir, "a")));
    try dir.deleteFile(io, "a");
    try dir.createDir(io, "a", .default_dir);
    try std.testing.expectEqual(.other, seen.compare(try .of(io, dir, "a")));
}

test "size and time decide nothing alone, and on FAT they leave a doubt" {
    const file: Identity = .{ .kind = .file, .inode = 7, .size = 4, .modified = .fromNanoseconds(100), .device = 1 };
    var other = file;
    other.inode = 8;
    try std.testing.expectEqual(.other, file.compare(other));
    // The same number on another disk is another file.
    var elsewhere = file;
    elsewhere.device = 2;
    try std.testing.expectEqual(.other, file.compare(elsewhere));
    var on_fat = file;
    on_fat.has_lasting_number = false;
    other.has_lasting_number = false;
    try std.testing.expectEqual(.same, on_fat.compare(on_fat));
    try std.testing.expectEqual(.unsure, on_fat.compare(other));
    other.size = 5;
    try std.testing.expectEqual(.other, on_fat.compare(other));
}
